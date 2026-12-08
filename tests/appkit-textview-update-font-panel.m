/*
Regression test for -[NSTextView updateFontPanel] using longestEffectiveRange:inRange:
so a selection spanning multiple attribute runs that share the same NSFont sets isMultiple:NO.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSTextView (UpdateFontPanel)
- (void) updateFontPanel;
@end

static int failures;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    NSTextStorage *ts = [tv textStorage];
    NSFontManager *fm = [NSFontManager sharedFontManager];

    NSFont *fontA = [NSFont systemFontOfSize: 13];
    NSFont *fontB = [NSFont systemFontOfSize: 18];

    // Two attribute runs with the same NSFont but different NSUnderlineStyleAttributeName.
    [ts replaceCharactersInRange: NSMakeRange(0, 0) withString: @"hello world"];
    [ts setAttributes: [NSDictionary dictionaryWithObjectsAndKeys:
                                fontA, NSFontAttributeName,
                                [NSNumber numberWithInteger: NSUnderlineStyleSingle],
                                NSUnderlineStyleAttributeName, nil]
                range: NSMakeRange(0, 5)];
    [ts setAttributes: [NSDictionary dictionaryWithObjectsAndKeys:
                                fontA, NSFontAttributeName, nil]
                range: NSMakeRange(5, 6)];

    [tv setSelectedRange: NSMakeRange(0, 11)];
    [tv updateFontPanel];
    expect([[fm selectedFont] isEqual: fontA], "uniform font across attribute runs sets selectedFont");
    expect([fm isMultiple] == NO, "uniform font across attribute runs sets isMultiple NO");

    // Different fonts inside the selection must still report isMultiple: YES.
    [ts addAttribute: NSFontAttributeName value: fontB range: NSMakeRange(6, 5)];
    [tv setSelectedRange: NSMakeRange(0, 11)];
    [tv updateFontPanel];
    expect([fm isMultiple] == YES, "mixed fonts across selection sets isMultiple YES");

    // Caret-only selection uses typingAttributes with isMultiple: NO.
    [tv setSelectedRange: NSMakeRange(0, 0)];
    [fm setSelectedFont: fontA isMultiple: YES];
    [tv setTypingAttributes: [NSDictionary dictionaryWithObject: fontB forKey: NSFontAttributeName]];
    [tv updateFontPanel];
    expect([[fm selectedFont] isEqual: fontB], "caret selection uses typingAttributes font");
    expect([fm isMultiple] == NO, "caret selection sets isMultiple NO");

    [tv release];
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
