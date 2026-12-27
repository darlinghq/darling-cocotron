// CFLAGS: -framework AppKit
//
// Page up and page down move the caret by the visible height less 8 points, at least a line, and keep its x position past shorter
// lines. The scroll commands move the view by the visible height less 20 points. Measured on macOS 26 (black-box) with Helvetica 20,
// whose lines are 24 points high there; the expected values derive from the line height here.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
static NSTextView *view;
static CGFloat lineHeight;

static NSString *const wideLine = @"WWWWWWWWWW\n";

static void fill(BOOL shortLines, CGFloat visibleLines, CGFloat before, CGFloat after) {
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 60; i++)
        [text appendString: shortLines && i % 2 == 0 ? @"i\n" : wideLine];
    [text deleteCharactersInRange: NSMakeRange([text length] - 1, 1)];
    [view setString: text];
    [view setFont: [NSFont fontWithName: @"Helvetica" size: 20]];
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setParagraphSpacingBefore: before];
    [style setParagraphSpacing: after];
    [[view textStorage] addAttribute: NSParagraphStyleAttributeName value: style range: NSMakeRange(0, [text length])];
    // This selects TextKit 1 on macOS. With TextKit 2 its commands called like this forget the x position.
    [[view layoutManager] ensureLayoutForTextContainer: [view textContainer]];
    [view sizeToFit];
    // The first line has no spacing before it, and the last one none after it.
    lineHeight = NSHeight([[view layoutManager] lineFragmentRectForGlyphAtIndex: [text length] / 2 effectiveRange: NULL]) - before - after;
    [[view enclosingScrollView] setFrameSize: NSMakeSize(400, round(visibleLines * lineHeight))];
    [view scrollPoint: NSZeroPoint];
}

static NSUInteger at(NSUInteger line, NSUInteger column) {
    NSString *text = [view string];
    NSUInteger index = 0;
    while (line > 0)
        if ([text characterAtIndex: index++] == '\n')
            line--;
    return index + column;
}

static void expect(const char *what, SEL command, NSUInteger location, NSUInteger end) {
    [view doCommandBySelector: command];
    NSRange range = [view selectedRange];
    if (range.location != location || NSMaxRange(range) != end) {
        failures++;
        printf("FAIL %s: %lu to %lu, expected %lu to %lu\n", what, (unsigned long) range.location, (unsigned long) NSMaxRange(range),
               (unsigned long) location, (unsigned long) end);
    }
    if (range.length == 0) {
        NSRect caret = [[view layoutManager] boundingRectForGlyphRange: NSMakeRange(MIN(range.location, [[view string] length] - 1), 1)
                                                       inTextContainer: [view textContainer]];
        NSRect visible = [view visibleRect];
        if (NSMidY(caret) < NSMinY(visible) || NSMidY(caret) > NSMaxY(visible)) {
            failures++;
            printf("FAIL %s: the caret at %g is out of sight, %g to %g\n", what, NSMidY(caret), NSMinY(visible), NSMaxY(visible));
        }
    }
}

static void expectTop(const char *what, SEL command, CGFloat top) {
    NSRange before = [view selectedRange];
    [view doCommandBySelector: command];
    if (fabs(NSMinY([view visibleRect]) - top) > 1 || !NSEqualRanges(before, [view selectedRange])) {
        failures++;
        printf("FAIL %s: the view starts at %g, expected %g\n", what, NSMinY([view visibleRect]), top);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SEL down = @selector(pageDown:), up = @selector(pageUp:);
        SEL extendDown = @selector(pageDownAndModifySelection:), extendUp = @selector(pageUpAndModifySelection:);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400) styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
        view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 380, 300)] autorelease];
        [view setVerticallyResizable: YES];
        [view setMaxSize: NSMakeSize(1e6, 1e6)];
        [scroll setDocumentView: view];
        // The page scroll of the scroll view makes no difference.
        [scroll setVerticalPageScroll: 30];
        [[window contentView] addSubview: scroll];
        [window makeFirstResponder: view];

        // Nine lines and a half in sight.
        fill(NO, 9.6, 0, 0);
        CGFloat height = NSHeight([view visibleRect]);
        [view setSelectedRange: NSMakeRange(at(2, 5), 0)];
        expect("down", down, at(11, 5), at(11, 5));
        expect("down again", down, at(20, 5), at(20, 5));
        expect("up", up, at(11, 5), at(11, 5));
        expect("up again", up, at(2, 5), at(2, 5));
        expect("up to the start", up, 0, 0);
        [view setSelectedRange: NSMakeRange(at(50, 5), 0)];
        expect("near the end", down, at(59, 5), at(59, 5));
        [view setSelectedRange: NSMakeRange(at(30, 5), 0)];
        [view scrollPoint: NSZeroPoint];
        expect("a caret out of sight", down, at(39, 5), at(39, 5));
        [view setSelectedRange: NSMakeRange(at(2, 5), 14)];
        expect("down from a selection", down, at(12, 5), at(12, 5));
        [view setSelectedRange: NSMakeRange(at(22, 5), 14)];
        expect("up from a selection", up, at(13, 5), at(13, 5));

        [view setSelectedRange: NSMakeRange(at(2, 5), 0)];
        expect("extend down", extendDown, at(2, 5), at(11, 5));
        expect("extend down again", extendDown, at(2, 5), at(20, 5));
        // The end that moved is in the middle now; macOS is off by 3 points.
        CGFloat top = NSMinY([view visibleRect]), middle = 20.5 * lineHeight - height / 2;
        if (fabs(top - middle) > 4) {
            failures++;
            printf("FAIL extend down again: the view starts at %g, expected %g\n", top, middle);
        }
        expect("extend up", extendUp, at(2, 5), at(11, 5));
        expect("extend up again", extendUp, at(2, 5), at(2, 5));
        expect("extend up to the start", extendUp, 0, at(2, 5));

        [view scrollPoint: NSZeroPoint];
        expectTop("scroll down", @selector(scrollPageDown:), height - 20);
        expectTop("scroll down again", @selector(scrollPageDown:), 2 * (height - 20));
        expectTop("scroll up", @selector(scrollPageUp:), height - 20);

        // Every other line is short.
        fill(YES, 9.6, 0, 0);
        [view setSelectedRange: NSMakeRange(at(1, 7), 0)];
        expect("down to a short line", down, at(10, 1), at(10, 1));
        expect("a line down", @selector(moveDown:), at(11, 7), at(11, 7));
        expect("a second line down", @selector(moveDown:), at(12, 1), at(12, 1));
        expect("down from a short line", down, at(21, 7), at(21, 7));
        expect("up to a short line", up, at(12, 1), at(12, 1));

        // A page that ends between two lines goes on to the next one.
        for (int i = 0; i < 2; i++) {
            fill(NO, 9, i == 0 ? 20 : 0, i == 0 ? 0 : 20);
            [scroll setFrameSize: NSMakeSize(400, round(1.5 * lineHeight + 30 + 8))];
            [view setSelectedRange: NSMakeRange(at(10, 5), 0)];
            expect(i == 0 ? "down into the spacing before" : "down into the spacing after", down, at(12, 5), at(12, 5));
            [view setSelectedRange: NSMakeRange(at(20, 5), 0)];
            expect(i == 0 ? "up into the spacing before" : "up into the spacing after", up, at(18, 5), at(18, 5));
        }

        // Less than a line in sight.
        fill(NO, 0.85, 0, 0);
        [view setSelectedRange: NSMakeRange(at(2, 5), 0)];
        [view doCommandBySelector: down];
        if ([view selectedRange].location != at(3, 5)) {
            failures++;
            printf("FAIL one line at least: %lu\n", (unsigned long) [view selectedRange].location);
        }
    }
    printf(failures ? "FAILED %d\n" : "PASS\n", failures);
    return failures != 0;
}
