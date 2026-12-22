/*
Regression test for -[NSTextView updateFontPanel]: what the font manager is told about the
selection. The selected font is the font at the start of the selection, and isMultiple is YES only
when another font occurs in the selection. Runs that differ in other attributes (underline,
colour) are the same font; a run without a font attribute uses the view's font.

The expected values are what macOS 10.14.4 does (black box, public API: NSTextView in a window,
first responder, font panel visible). macOS 26.7.3 gives the same answers except that it does not
treat two fonts of the same face and different sizes as multiple; the older behaviour is the
reference here.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSTextView (UpdateFontPanel)
- (void) updateFontPanel;
@end

static int failures;
static NSTextView *tv;
static NSTextStorage *ts;
static NSFontManager *fm;
static NSFont *sentinel;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

static void fillRuns(NSFont *first, NSDictionary *firstExtra, NSFont *second, NSDictionary *secondExtra) {
    NSMutableDictionary *a = [NSMutableDictionary dictionaryWithDictionary: firstExtra];
    NSMutableDictionary *b = [NSMutableDictionary dictionaryWithDictionary: secondExtra];
    if (first != nil)
        [a setObject: first forKey: NSFontAttributeName];
    if (second != nil)
        [b setObject: second forKey: NSFontAttributeName];
    [ts setAttributes: a range: NSMakeRange(0, 6)];
    [ts setAttributes: b range: NSMakeRange(6, 6)];
}

// Runs updateFontPanel for the selection and reports what the font manager got.
static void update(NSRange selection, NSFont **selected, BOOL *multiple) {
    [fm setSelectedFont: sentinel isMultiple: YES];
    [tv setSelectedRange: selection];
    [tv updateFontPanel];
    *selected = [fm selectedFont];
    *multiple = [fm isMultiple];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    fm = [NSFontManager sharedFontManager];
    sentinel = [NSFont fontWithName: @"Courier" size: 7];
    NSFont *helv13 = [NSFont fontWithName: @"Helvetica" size: 13];
    NSFont *helv20 = [NSFont fontWithName: @"Helvetica" size: 20];
    NSFont *helvBold13 = [NSFont fontWithName: @"Helvetica-Bold" size: 13];
    NSFont *times13 = [NSFont fontWithName: @"Times-Roman" size: 13];

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [window setContentView: tv];
    [window makeKeyAndOrderFront: nil];
    [window makeFirstResponder: tv];
    [[NSFontPanel sharedFontPanel] orderFront: nil];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
    ts = [tv textStorage];
    [ts replaceCharactersInRange: NSMakeRange(0, 0) withString: @"hello world!"];
    NSFont *viewFont = [tv font];
    NSFont *font;
    BOOL multiple;
    NSRange all = NSMakeRange(0, 12);

    // The same font in runs that differ in other attributes: not multiple.
    fillRuns(helv13, [NSDictionary dictionaryWithObject: [NSNumber numberWithInteger: NSUnderlineStyleSingle]
                                                 forKey: NSUnderlineStyleAttributeName],
             helv13, nil);
    update(all, &font, &multiple);
    expect([font isEqual: helv13], "same font, underline differs: font is selectedFont");
    expect(multiple == NO, "same font, underline differs: isMultiple NO");

    fillRuns(helv13, [NSDictionary dictionaryWithObject: [NSColor redColor] forKey: NSForegroundColorAttributeName],
             helv13, nil);
    update(all, &font, &multiple);
    expect([font isEqual: helv13] && multiple == NO, "same font, colour differs: not multiple");

    // Different fonts: the font at the start of the selection, isMultiple YES.
    fillRuns(helv13, nil, times13, nil);
    update(all, &font, &multiple);
    expect([font isEqual: helv13] && multiple == YES, "two fonts: first font, multiple");
    update(NSMakeRange(6, 6), &font, &multiple);
    expect([font isEqual: times13] && multiple == NO, "selection inside the second font: that font, not multiple");
    update(NSMakeRange(3, 6), &font, &multiple);
    expect([font isEqual: helv13] && multiple == YES, "selection across the boundary: multiple");
    update(NSMakeRange(1, 3), &font, &multiple);
    expect([font isEqual: helv13] && multiple == NO, "selection inside one run: not multiple");

    fillRuns(helvBold13, nil, helv13, nil);
    update(all, &font, &multiple);
    expect([font isEqual: helvBold13] && multiple == YES, "bold then regular face: first font, multiple");

    // A font that is not the same value (another size) is another font (macOS 10.14.4).
    fillRuns(helv13, nil, helv20, nil);
    update(all, &font, &multiple);
    expect([font isEqual: helv13] && multiple == YES, "same face, other size: multiple");

    // A font that comes back after another one still makes the selection multiple.
    [ts setAttributes: [NSDictionary dictionaryWithObject: helv13 forKey: NSFontAttributeName] range: NSMakeRange(0, 4)];
    [ts setAttributes: [NSDictionary dictionaryWithObject: times13 forKey: NSFontAttributeName] range: NSMakeRange(4, 4)];
    [ts setAttributes: [NSDictionary dictionaryWithObject: helv13 forKey: NSFontAttributeName] range: NSMakeRange(8, 4)];
    update(all, &font, &multiple);
    expect([font isEqual: helv13] && multiple == YES, "font, other font, first font again: multiple");
    update(NSMakeRange(4, 8), &font, &multiple);
    expect([font isEqual: times13] && multiple == YES, "selection starting in the middle run: that font, multiple");

    // Runs without a font attribute use the view's font.
    fillRuns(nil, nil, nil, nil);
    update(all, &font, &multiple);
    expect([font isEqual: viewFont] && multiple == NO, "no font attribute anywhere: the view's font, not multiple");
    fillRuns(viewFont, nil, nil, nil);
    update(all, &font, &multiple);
    expect([font isEqual: viewFont] && multiple == NO, "view's font then no font attribute: not multiple");
    fillRuns(nil, nil, viewFont, nil);
    update(all, &font, &multiple);
    expect([font isEqual: viewFont] && multiple == NO, "no font attribute then the view's font: not multiple");
    fillRuns(nil, nil, times13, nil);
    update(all, &font, &multiple);
    expect([font isEqual: viewFont] && multiple == YES, "no font attribute then another font: view's font, multiple");
    fillRuns(helv13, nil, nil, nil);
    update(all, &font, &multiple);
    expect([font isEqual: helv13] && multiple == YES, "font then no font attribute (another font than the view's): multiple");

    // A caret uses the typing attributes and is never multiple.
    [tv setSelectedRange: NSMakeRange(0, 0)];
    [fm setSelectedFont: helv13 isMultiple: YES];
    [tv setTypingAttributes: [NSDictionary dictionaryWithObject: helv20 forKey: NSFontAttributeName]];
    [tv updateFontPanel];
    expect([[fm selectedFont] isEqual: helv20], "caret selection uses typingAttributes font");
    expect([fm isMultiple] == NO, "caret selection sets isMultiple NO");

    // Without the font panel use the font manager is not touched.
    fillRuns(helv13, nil, times13, nil);
    [tv setUsesFontPanel: NO];
    update(all, &font, &multiple);
    expect([font isEqual: sentinel] && multiple == YES, "usesFontPanel NO leaves the font manager alone");
    [tv setUsesFontPanel: YES];

    [window orderOut: nil];
    [tv release];
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
