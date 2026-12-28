// CFLAGS: -framework Foundation -framework AppKit
//
// -interpretKeyEvents: never inserts function key characters, control
// characters or DEL; an unbound key left with no text is the command noop:.
// Not run on macOS: the expected values come from public AppKit documentation.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

@interface RangeOnlyView : NSView {
  @public
    NSMutableArray *log;
}
@end
@implementation RangeOnlyView
- (void) insertText: (id) string replacementRange: (NSRange) replacement {
    [log addObject: [@"text " stringByAppendingString: string]];
}
- (void) doCommandBySelector: (SEL) selector {
    [log addObject: NSStringFromSelector(selector)];
}
@end

@interface PlainView : RangeOnlyView
@end
@implementation PlainView
- (void) insertText: (id) string {
    [log addObject: [@"text " stringByAppendingString: string]];
}
@end

// Records nothing itself: the inherited -doCommandBySelector: runs.
@interface InheritedCommandView : NSView {
  @public
    int inserted;
}
@end
@implementation InheritedCommandView
- (void) insertText: (id) string {
    inserted++;
}
@end

@interface CompletingDelegate : NSObject <NSTextViewDelegate>
@end
@implementation CompletingDelegate
- (NSArray *) textView: (NSTextView *) view
                completions: (NSArray *) words
        forPartialWordRange: (NSRange) range
        indexOfSelectedItem: (NSInteger *) index {
    *index = 0;
    return [NSArray arrayWithObject: @"objective"];
}
@end

static NSEvent *keyEvent(NSString *characters, NSString *unmodified, NSUInteger flags)
{
    return [NSEvent keyEventWithType: NSEventTypeKeyDown
                            location: NSZeroPoint
                       modifierFlags: flags
                           timestamp: 0
                        windowNumber: 0
                             context: nil
                          characters: characters
         charactersIgnoringModifiers: unmodified
                           isARepeat: NO
                             keyCode: 0];
}

static void expectLog(Class viewClass, NSArray *events, NSArray *wanted, const char *name)
{
    RangeOnlyView *view = [[[viewClass alloc] initWithFrame: NSZeroRect] autorelease];
    view->log = [NSMutableArray array];
    [view interpretKeyEvents: events];
    BOOL ok = [view->log isEqual: wanted];
    printf("%s %s: %s got %s\n", ok ? "PASS" : "FAIL", [NSStringFromClass(viewClass) UTF8String], name,
           [[view->log componentsJoinedByString: @", "] UTF8String]);
    if (!ok)
        failures++;
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSEvent *f11 = keyEvent(@"\uF70E", @"\uF70E", NSEventModifierFlagFunction);
    NSEvent *controlF11 = keyEvent(@"\uF70E", @"\uF70E", NSEventModifierFlagFunction | NSEventModifierFlagControl);
    NSEvent *controlG = keyEvent(@"\x07", @"g", NSEventModifierFlagControl);
    NSEvent *controlDelete = keyEvent(@"\x7F", @"\x7F", NSEventModifierFlagControl);
    NSEvent *letter = keyEvent(@"a", @"a", 0);
    NSEvent *mixed = keyEvent(@"a\uF70E" "b\x07\x7F" "c", @"a", 0);
    NSEvent *returnKey = keyEvent(@"\r", @"\r", 0);
    NSArray *noop = [NSArray arrayWithObject: @"noop:"];

    // Both ends of the function key range and the characters next to them,
    // other non-ASCII text and a surrogate pair.
    const unichar typed[] = {0xF700, ' ', 0x00E9, 'e', 0x0301, 0xD83D, 0xDE00, 0xF6FF, 0xF747, 0xF748, 0xF8FF};
    const unichar kept[] = {' ', 0x00E9, 'e', 0x0301, 0xD83D, 0xDE00, 0xF6FF, 0xF748, 0xF8FF};
    NSEvent *unicode = keyEvent([NSString stringWithCharacters: typed length: sizeof typed / sizeof *typed], @"a", 0);

    NSString *unicodeText = [@"text " stringByAppendingString: [NSString stringWithCharacters: kept length: sizeof kept / sizeof *kept]];

    for (Class viewClass in [NSArray arrayWithObjects: [PlainView class], [RangeOnlyView class], nil]) {
        expectLog(viewClass, [NSArray arrayWithObject: f11], noop, "F11");
        expectLog(viewClass, [NSArray arrayWithObject: controlF11], noop, "Control-F11");
        expectLog(viewClass, [NSArray arrayWithObject: controlG], noop, "unbound control character");
        expectLog(viewClass, [NSArray arrayWithObject: controlDelete], noop, "unbound DEL");
        expectLog(viewClass, [NSArray arrayWithObject: letter], [NSArray arrayWithObject: @"text a"], "letter");
        expectLog(viewClass, [NSArray arrayWithObject: mixed], [NSArray arrayWithObject: @"text abc"], "mixed string");
        expectLog(viewClass, [NSArray arrayWithObject: unicode], [NSArray arrayWithObject: unicodeText], "unicode");
        expectLog(viewClass, [NSArray arrayWithObject: returnKey], [NSArray arrayWithObject: @"insertNewline:"], "bound key");
        expectLog(viewClass, [NSArray arrayWithObjects: f11, letter, nil],
              [NSArray arrayWithObjects: @"noop:", @"text a", nil], "several events");
    }

    // An F11 that accepted the completion would leave nothing to cancel.
    NSTextView *textView = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [textView setDelegate: [[[CompletingDelegate alloc] init] autorelease]];
    [textView setString: @"obj"];
    [textView setSelectedRange: NSMakeRange(3, 0)];
    [textView complete: nil];
    BOOL offered = [[textView string] isEqual: @"objective"];
    [textView interpretKeyEvents: [NSArray arrayWithObject: f11]];
    [textView cancelOperation: nil];
    BOOL restored = offered && [[textView string] isEqual: @"obj"];
    printf("%s F11 leaves a completion open: offered %d, after cancel %s\n", restored ? "PASS" : "FAIL", offered,
           [[textView string] UTF8String]);
    if (!restored)
        failures++;

    InheritedCommandView *inherited = [[[InheritedCommandView alloc] initWithFrame: NSZeroRect] autorelease];
    [inherited interpretKeyEvents: [NSArray arrayWithObject: f11]];
    BOOL ok = inherited->inserted == 0;
    printf("%s the inherited noop: returns and inserts nothing\n", ok ? "PASS" : "FAIL");
    if (!ok)
        failures++;

    [pool release];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
