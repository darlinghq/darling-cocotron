// CFLAGS: -framework AppKit
// The text container of a text view follows the size of the view in the directions in which it tracks it, and keeps the
// size it was given in the others, whether or not the view resizes to fit its text. The expected values are those of
// macOS 26.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, NSTextView *view, NSSize given) {
    NSTextContainer *container = [view textContainer];
    NSSize size = [container containerSize], inset = [view textContainerInset], expected = given;
    if ([container widthTracksTextView])
        expected.width = NSWidth([view frame]) - 2 * inset.width;
    if ([container heightTracksTextView])
        expected.height = NSHeight([view frame]) - 2 * inset.height;
    if (fabs(size.width - expected.width) > 0.5 || fabs(size.height - expected.height) > 0.5) {
        failures++;
        printf("FAIL %s, tracks %d %d, resizable %d %d: container %g x %g, expected %g x %g\n", what,
               [container widthTracksTextView], [container heightTracksTextView], [view isHorizontallyResizable],
               [view isVerticallyResizable], size.width, size.height, expected.width, expected.height);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSString *text = @"WWWWWWWWWW WWWWWWWWWW WWWWWWWWWW WWWWWWWWWW\nW\nW\nW\nW\nW\nW\nW\nW\nW\nW";
        NSSize given = NSMakeSize(300, 150);
        for (int bits = 0; bits < 16; bits++) {
            NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
            NSTextContainer *container = [view textContainer];
            [view layoutManager]; // TextKit 1 on macOS
            [container setWidthTracksTextView: (bits & 1) != 0];
            [container setHeightTracksTextView: (bits & 2) != 0];
            [view setHorizontallyResizable: (bits & 4) != 0];
            [view setVerticallyResizable: (bits & 8) != 0];
            [view setMaxSize: NSMakeSize(1e6, 1e6)];
            [container setContainerSize: given];
            [view setString: text];
            [view sizeToFit];
            if ((bits & 3) == 0)
                expect("text", view, given);
            [view setFrameSize: NSMakeSize(250, 120)];
            expect("new size", view, given);
            [view setFrame: NSMakeRect(0, 0, 260, 130)];
            expect("new frame", view, given);
        }

        // Text that does not wrap, longer than the view is wide.
        NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSLayoutManager *layoutManager = [view layoutManager];
        [[view textContainer] setWidthTracksTextView: NO];
        [[view textContainer] setContainerSize: NSMakeSize(1e7, 1e7)];
        [view setString: [@"" stringByPaddingToLength: 500 withString: @"W" startingAtIndex: 0]];
        NSRange line = NSMakeRange(0, 0);
        [layoutManager ensureLayoutForTextContainer: [view textContainer]];
        [layoutManager lineFragmentRectForGlyphAtIndex: 0 effectiveRange: &line];
        if (line.length != 500) {
            failures++;
            printf("FAIL the long line wraps after %lu characters\n", (unsigned long) line.length);
        }
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
