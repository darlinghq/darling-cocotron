// Verifies NSClipView avoids redundant NSScrollView -tile recursion when
// scroller visibility does not change, while still re-tiling when an
// autohiding scroller appears or hides (including when scrolled away from origin).
// Built without ARC: clang -framework AppKit appkit-clipview-tile-no-recursion.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

@interface CountingScrollView : NSScrollView {
@public
    int tileCount;
}
@end

@implementation CountingScrollView
- (void)tile {
    tileCount++;
    [super tile];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CountingScrollView *sv = [[[CountingScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 120)] autorelease];
        [sv setHasVerticalScroller:YES];
        // Legacy scrollers take room from the content view (overlay scrollers, the default on a recent macOS, do not).
        [sv setScrollerStyle:NSScrollerStyleLegacy];
        [sv setAutohidesScrollers:YES];

        NSView *doc = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 60)] autorelease];
        [doc setPostsFrameChangedNotifications:YES];
        [doc setPostsBoundsChangedNotifications:YES];
        [sv setDocumentView:doc];
        [sv tile];

        CGFloat widthWithoutScroller = NSWidth([[sv contentView] frame]);

        // 1. Growing document shows vertical scroller -> tile must run once to narrow contentView.
        sv->tileCount = 0;
        [doc setFrameSize:NSMakeSize(200, 300)];
        EXPECT(sv->tileCount == 1);
        EXPECT(NSWidth([[sv contentView] frame]) < widthWithoutScroller);

        // 2. Bounds change while scroller stays visible must NOT call tile.
        sv->tileCount = 0;
        [doc setBoundsOrigin:NSMakePoint(0, 10)];
        EXPECT(sv->tileCount == 0);

        // 3. Scroll down, then shrink document so scroller hides -> tile must run to widen contentView back.
        [[sv contentView] scrollToPoint:NSMakePoint(0, 100)];
        sv->tileCount = 0;
        [doc setFrameSize:NSMakeSize(200, 40)];
        EXPECT(sv->tileCount >= 1);
        EXPECT(NSWidth([[sv contentView] frame]) >= widthWithoutScroller - 0.5);

        // 4. Setting the document view lays out the scroll view: the header of a table is placed on top
        // of the content, with nothing but the scroll view's own size changing (macOS 10.14.4 and 26.7.3).
        NSScrollView *tableScroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
        NSTableView *table = [[[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"c"] autorelease];
        [table addTableColumn:column];
        [tableScroll setDocumentView:table];
        NSRect header = [[table headerView] convertRect:[[table headerView] bounds] toView:tableScroll];
        EXPECT(NSHeight(header) > 0);
        EXPECT(NSWidth(header) == 300);
        EXPECT(NSMinY(header) == 0 || NSMaxY(header) == 200); // on top: flipped or not
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
