// CFLAGS: -framework AppKit
//
// Up and down take the insertion point nearest to the x position where the movement began, also past shorter lines, and never one
// inside an emoji. The places were measured on macOS 26 (black-box) with Helvetica; the widths here leave them clear.
// A place for the caret at a point, as for a click, is before or after an emoji too.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static NSTextView *view;

static void setText(NSString *string) {
    [view setString: string];
    [view setFont: [NSFont fontWithName: @"Helvetica" size: 20]];
}

static void expect(const char *what, SEL command, NSUInteger location, NSUInteger length) {
    [view doCommandBySelector: command];
    NSRange range = [view selectedRange];
    if (range.location != location || range.length != length) {
        failures++;
        printf("FAIL %s: {%lu, %lu}, expected {%lu, %lu}\n", what, (unsigned long) range.location, (unsigned long) range.length,
               (unsigned long) location, (unsigned long) length);
    }
}

static void place(const char *what, CGFloat x, NSUInteger expected) {
    NSUInteger index = [view characterIndexForInsertionAtPoint: NSMakePoint(x, 10)];
    if (index != expected) {
        failures++;
        printf("FAIL %s: %lu, expected %lu\n", what, (unsigned long) index, (unsigned long) expected);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SEL down = @selector(moveDown:), up = @selector(moveUp:), right = @selector(moveRight:);
        SEL extendDown = @selector(moveDownAndModifySelection:), extendUp = @selector(moveUpAndModifySelection:);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered defer: NO];
        view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
        [[window contentView] addSubview: view];
        [window makeFirstResponder: view];
        // This selects TextKit 1 on macOS. With TextKit 2 its commands called like this forget the x position.
        [view layoutManager];

        // Ten narrow letters are as wide as three wide ones.
        setText(@"iiiiiiiiii\nWWWW\niiiiiiiiii");
        [view setSelectedRange: NSMakeRange(8, 0)];
        expect("wide letters", down, 13, 0);
        expect("narrow letters", down, 24, 0);
        expect("down on the last line", down, 27 - 1, 0);
        expect("up again", up, 13, 0);
        expect("the first line", up, 8, 0);
        expect("up on the first line", up, 0, 0);

        setText(@"WWWWWW\ni\nWWWWWW");
        [view setSelectedRange: NSMakeRange(5, 0)];
        expect("a short line", down, 8, 0);
        expect("past a short line", down, 14, 0);
        [view setSelectedRange: NSMakeRange(8, 0)];
        expect("a new start", down, 9, 0);
        [view setSelectedRange: NSMakeRange(5, 0)];
        expect("a short line", down, 8, 0);
        expect("right", right, 9, 0);
        expect("up after right", up, 7, 0);

        setText(@"WWWWWW\n\nWWWWWW\n");
        [view setSelectedRange: NSMakeRange(4, 0)];
        expect("an empty line", down, 7, 0);
        expect("past an empty line", down, 12, 0);
        expect("the empty last line", down, 15, 0);
        expect("down at the end", down, 15, 0);
        expect("up from the end", up, 12, 0);
        expect("up to the empty line", up, 7, 0);
        expect("up to the first line", up, 4, 0);

        // Selections: one end stays.
        setText(@"WWWWWW\nWWWWWW\nWWWWWW\nWWWWWW");
        [view setSelectedRange: NSMakeRange(10, 0)];
        expect("extend down", extendDown, 10, 7);
        expect("extend down twice", extendDown, 10, 14);
        expect("extend down on the last line", extendDown, 10, 17);
        expect("shrink up", extendUp, 10, 7);
        expect("shrink to nothing", extendUp, 10, 0);
        expect("extend up", extendUp, 3, 7);
        expect("extend up on the first line", extendUp, 0, 10);
        [view setSelectedRange: NSMakeRange(8, 3)];
        expect("down from a selection", down, 15, 0);
        [view setSelectedRange: NSMakeRange(8, 3)];
        expect("up from a selection", up, 1, 0);

        // Wrapped lines of five characters.
        [view setFrameSize: NSMakeSize(100, 300)];
        setText(@"WWWW WWWW WWWW WWWW");
        [view setSelectedRange: NSMakeRange(2, 0)];
        expect("a wrapped line", down, 7, 0);
        expect("the next wrapped line", down, 12, 0);
        expect("back", up, 7, 0);
        [view setSelectedRange: NSMakeRange(4, 0)];
        expect("the end of a wrapped line", down, 9, 0);
        [view setFrameSize: NSMakeSize(400, 300)];

        // Tabs, also in the last line.
        setText(@"ab\n\tcd\nef\n\t\tgh");
        [view setSelectedRange: NSMakeRange(0, 0)];
        expect("before a tab", down, 3, 0);
        expect("after a tab line", down, 7, 0);
        expect("before two tabs", down, 10, 0);
        [view setSelectedRange: NSMakeRange(6, 0)];
        expect("from the end of a tab line", down, 9, 0);
        expect("past two tabs", down, 12, 0);
        expect("up from two tabs", up, 9, 0);
        expect("up to the tab line", up, 6, 0);

        // Hebrew runs from the right, and its first letter is above the first one of the next line. macOS goes one letter further
        // except from the end of the line; the letter below is right too.
        setText(@"\u05D0\u05D0\u05D0\u05D0\n\u05D0\u05D0\u05D0\u05D0\n");
        for (NSUInteger i = 0; i <= 4; i++) {
            [view setSelectedRange: NSMakeRange(i, 0)];
            [view moveDown: nil];
            NSUInteger place = [view selectedRange].location;
            if (place != i + 5 && (place != i + 6 || i == 4)) {
                failures++;
                printf("FAIL Hebrew, down from %lu: %lu\n", (unsigned long) i, (unsigned long) place);
            }
        }

        // A line of 20,000 characters that does not wrap.
        NSString *longLine = [@"" stringByPaddingToLength: 20000 withString: @"W" startingAtIndex: 0];
        [[view textContainer] setWidthTracksTextView: NO];
        [[view textContainer] setContainerSize: NSMakeSize(1e7, 1e7)];
        setText([NSString stringWithFormat: @"WWWW\n%@\nWWWW", longLine]);
        [view setSelectedRange: NSMakeRange(3, 0)];
        expect("into a long line", down, 8, 0);
        expect("out of a long line", down, 20009, 0);
        [[view textContainer] setContainerSize: NSMakeSize(400, 1e7)];
        [[view textContainer] setWidthTracksTextView: YES];

        // No place is inside an emoji: units 1-2 and 3-4 of the last line.
        setText(@"WWWWWW\na\U0001F600\U0001F600");
        for (NSUInteger i = 0; i <= 6; i++) {
            [view setSelectedRange: NSMakeRange(i, 0)];
            [view moveDown: nil];
            NSUInteger place = [view selectedRange].location - 7;
            if (place == 2 || place == 4) {
                failures++;
                printf("FAIL down from %lu: inside an emoji\n", (unsigned long) i);
            }
        }

        // The emoji begins after the "a" and is about 20 points wide.
        setText(@"a\U0001F600b");
        CGFloat before = [[view layoutManager] boundingRectForGlyphRange: NSMakeRange(0, 1) inTextContainer: [view textContainer]].size.width;
        CGFloat start = [view textContainerOrigin].x + [[view textContainer] lineFragmentPadding] + before;
        place("left part of the letter", start - before + 2, 0);
        place("left part of the emoji", start + 3, 1);
        place("right part of the emoji", start + 16, 3);
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
