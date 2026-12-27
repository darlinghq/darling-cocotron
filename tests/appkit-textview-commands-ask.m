// CFLAGS: -framework AppKit
// Commands that change text ask once through each of the two methods an application can override, not at all if they have
// nothing to change, and change nothing if the answer is NO or the view is not editable. Passes on macOS 26 too.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures, single, several, changes;
static BOOL answer;
static NSString *asked;

@interface AskedView : NSTextView
@end

@implementation AskedView
- (BOOL) shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string
{
    single++;
    return [super shouldChangeTextInRange: range replacementString: string];
}

- (BOOL) shouldChangeTextInRanges: (NSArray *) ranges replacementStrings: (NSArray *) strings
{
    several++;
    [asked release];
    asked = [[NSString alloc] initWithFormat: @"%@ \"%@\"", NSStringFromRange([[ranges objectAtIndex: 0] rangeValue]), [strings objectAtIndex: 0]];
    return answer && [super shouldChangeTextInRanges: ranges replacementStrings: strings];
}

- (void) didChangeText
{
    changes++;
    [super didChangeText];
}
@end

static NSString *text = @"one two\nthree four five\nsix";

static AskedView *createView(NSWindow *window, NSRange selection)
{
    AskedView *view = [[[AskedView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [view setAllowsUndo: YES];
    [window setContentView: view];
    [window makeFirstResponder: view];
    [view setString: text];
    [view setSelectedRange: selection];
    single = several = changes = 0;
    [asked release];
    asked = nil;
    return view;
}

// expected is nil if the command has nothing to change
static void checkCommand(NSString *command, NSRange selection, NSString *expected, NSString *result)
{
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: 0 backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSString *name = [NSString stringWithFormat: @"%@ %@", command, NSStringFromRange(selection)];
    int times = expected != nil;

    answer = YES;
    AskedView *view = createView(window, selection);
    [view performSelector: NSSelectorFromString(command) withObject: nil];
    if (single != times || several != times || changes != times || (asked != expected && ![asked isEqual: expected])) {
        printf("FAIL: %s: asked %d and %d times (%s), %d changes, expected %d (%s)\n", [name UTF8String], single, several,
               [asked UTF8String] ?: "nothing", changes, times, [expected UTF8String] ?: "nothing");
        failures++;
    }
    if (![[view string] isEqual: result ?: text]) {
        printf("FAIL: %s: the text is \"%s\"\n", [name UTF8String], [[view string] UTF8String]);
        failures++;
    }
    if (times) {
        [[view undoManager] undo];
        if (![[view string] isEqual: text]) {
            printf("FAIL: %s: undone to \"%s\"\n", [name UTF8String], [[view string] UTF8String]);
            failures++;
        }
    }

    answer = NO;
    view = createView(window, selection);
    [view performSelector: NSSelectorFromString(command) withObject: nil];
    if (![[view string] isEqual: text] || changes != 0) {
        printf("FAIL: %s: changes the text though the answer is NO\n", [name UTF8String]);
        failures++;
    }
    answer = YES;
    view = createView(window, selection);
    [view setEditable: NO];
    [view performSelector: NSSelectorFromString(command) withObject: nil];
    if (![[view string] isEqual: text]) {
        printf("FAIL: %s: changes a view that is not editable\n", [name UTF8String]);
        failures++;
    }
}

static void checkWord(NSUInteger caret, NSUInteger previous, NSUInteger next, NSRange completion)
{
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: 0 backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    AskedView *view = createView(window, NSMakeRange(caret, 0));
    NSRange range = [view rangeForUserCompletion];
    [view moveWordBackward: nil];
    NSUInteger before = [view selectedRange].location;
    [view setSelectedRange: NSMakeRange(caret, 0)];
    [view moveWordForward: nil];
    NSUInteger after = [view selectedRange].location;
    if (before != previous || after != next || !NSEqualRanges(range, completion)) {
        printf("FAIL: words around %d in \"%s\": %d, %d, completion %s\n", (int) caret, [text UTF8String], (int) before, (int) after,
               [NSStringFromRange(range) UTF8String]);
        failures++;
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRange start = NSMakeRange(0, 0), line = NSMakeRange(8, 0), word = NSMakeRange(8, 5), caret = NSMakeRange(13, 0), end = NSMakeRange(27, 0);
        NSString *noWord = @"one two\n four five\nsix";
        for (NSString *command in [NSArray arrayWithObjects: @"cut:", @"deleteBackward:", @"deleteForward:", @"deleteWordBackward:", @"deleteWordForward:",
                                                             @"deleteToBeginningOfLine:", @"deleteToEndOfLine:", @"deleteToBeginningOfParagraph:",
                                                             @"deleteToEndOfParagraph:", nil])
            checkCommand(command, word, @"{8, 5} \"\"", noWord);
        checkCommand(@"cut:", caret, nil, nil);
        checkCommand(@"deleteBackward:", caret, @"{12, 1} \"\"", @"one two\nthre four five\nsix");
        checkCommand(@"deleteBackward:", start, nil, nil);
        checkCommand(@"deleteForward:", caret, @"{13, 1} \"\"", @"one two\nthreefour five\nsix");
        checkCommand(@"deleteForward:", end, nil, nil);
        checkCommand(@"deleteWordBackward:", caret, @"{8, 5} \"\"", noWord);
        checkCommand(@"deleteWordBackward:", start, nil, nil);
        checkCommand(@"deleteWordForward:", caret, @"{13, 5} \"\"", @"one two\nthree five\nsix");
        checkCommand(@"deleteWordForward:", end, nil, nil);
        checkCommand(@"deleteToBeginningOfLine:", caret, @"{8, 5} \"\"", noWord);
        checkCommand(@"deleteToBeginningOfLine:", line, nil, nil);
        checkCommand(@"deleteToEndOfLine:", caret, @"{13, 10} \"\"", @"one two\nthree\nsix");
        checkCommand(@"deleteToEndOfLine:", end, nil, nil);
        checkCommand(@"deleteToBeginningOfParagraph:", line, nil, nil);
        checkCommand(@"deleteToEndOfParagraph:", caret, @"{13, 10} \"\"", @"one two\nthree\nsix");
        checkCommand(@"deleteToEndOfParagraph:", end, nil, nil);
        checkCommand(@"transpose:", caret, @"{12, 2} \" e\"", @"one two\nthre efour five\nsix");
        checkCommand(@"transpose:", end, @"{25, 2} \"xi\"", @"one two\nthree four five\nsxi");
        checkCommand(@"transpose:", start, nil, nil);
        checkCommand(@"transpose:", word, nil, nil);
        checkCommand(@"transpose:", NSMakeRange(7, 0), @"{5, 2} \"ow\"", @"one tow\nthree four five\nsix");
        text = @"a\U0001F600b";
        checkCommand(@"transpose:", NSMakeRange(1, 0), @"{0, 3} \"\U0001F600a\"", @"\U0001F600ab");
        checkCommand(@"transpose:", NSMakeRange(4, 0), @"{1, 3} \"b\U0001F600\"", @"ab\U0001F600");
        text = @"a.b c-d don't  x";
        checkCommand(@"deleteWordBackward:", NSMakeRange(3, 0), @"{0, 3} \"\"", @" c-d don't  x");
        checkCommand(@"deleteWordBackward:", NSMakeRange(7, 0), @"{6, 1} \"\"", @"a.b c- don't  x");
        checkCommand(@"deleteWordBackward:", NSMakeRange(15, 0), @"{8, 7} \"\"", @"a.b c-d x");
        checkCommand(@"deleteWordForward:", NSMakeRange(3, 0), @"{3, 2} \"\"", @"a.b-d don't  x");
        checkCommand(@"deleteWordForward:", NSMakeRange(8, 0), @"{8, 5} \"\"", @"a.b c-d   x");
        text = @"obj.me a";
        checkWord(8, 7, 8, NSMakeRange(7, 1));
        checkWord(7, 0, 8, NSMakeRange(7, 0));
        checkWord(6, 0, 8, NSMakeRange(0, 6));
        checkWord(4, 0, 6, NSMakeRange(0, 4));
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
