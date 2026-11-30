// CFLAGS: -framework Foundation -framework AppKit
//
// -interpretKeyEvents: delivers the typed characters to a responder that only
// implements -insertText:replacementRange: (the NSTextInputClient form), and
// still prefers -insertText: when both exist. Not run on macOS or in a Darling
// runtime when written; the expected values come from the NSTextInputClient
// contract (NSNotFound location means "replace the current selection").
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

@interface RangeOnlyView : NSView {
  @public
    NSString *text;
    NSRange range;
}
@end
@implementation RangeOnlyView
- (void) insertText: (id) string replacementRange: (NSRange) replacement {
    text = [string copy];
    range = replacement;
}
@end

@interface BothView : NSView {
  @public
    NSString *plain;
    NSString *ranged;
}
@end
@implementation BothView
- (void) insertText: (id) string {
    plain = [string copy];
}
- (void) insertText: (id) string replacementRange: (NSRange) replacement {
    ranged = [string copy];
}
@end

static NSEvent *keyEvent(NSString *characters)
{
    return [NSEvent keyEventWithType: NSEventTypeKeyDown
                            location: NSZeroPoint
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: 0
                             context: nil
                          characters: characters
         charactersIgnoringModifiers: characters
                           isARepeat: NO
                             keyCode: 0];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    RangeOnlyView *rangeOnly = [[[RangeOnlyView alloc] initWithFrame: NSZeroRect] autorelease];
    [rangeOnly interpretKeyEvents: [NSArray arrayWithObject: keyEvent(@"a")]];
    expect([rangeOnly->text isEqual: @"a"], "a range-only responder receives the typed character");
    expect(rangeOnly->range.location == NSNotFound, "and is told to replace the current selection");

    BothView *both = [[[BothView alloc] initWithFrame: NSZeroRect] autorelease];
    [both interpretKeyEvents: [NSArray arrayWithObject: keyEvent(@"b")]];
    expect([both->plain isEqual: @"b"], "a responder with both forms gets -insertText:");
    expect(both->ranged == nil, "and not the ranged form");

    [pool release];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
