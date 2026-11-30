// Copyright (C) 2026 Lubos Dolezel
//
// A scroll view tiles its scrollers with the thickness their own class reports: a scroller subclass
// that overrides +scrollerWidthForControlSize:scrollerStyle: takes that much room from the content,
// none for 0. GoPro Player's timeline scrubber installs such a scroller (it reports the smallest
// positive width) and pins its clip view's bottom edge to the scroll view's bottom edge; with the
// scroller sized as an NSScroller the clip view ends 15 points short of it and that constraint
// conflicts with the clip view's frame.
// Not yet measured on macOS: the expected values follow from that application working there.
// Build: clang -framework AppKit appkit-scroller-class-thickness.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface ZeroWidthScroller : NSScroller
@end

@implementation ZeroWidthScroller
+ (CGFloat) scrollerWidthForControlSize: (NSControlSize) controlSize scrollerStyle: (NSScrollerStyle) scrollerStyle {
    return 0;
}
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSScrollView *makeScrollView(Class horizontalScrollerClass) {
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSView *doc = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 100)] autorelease];

    [scroll setScrollerStyle: NSScrollerStyleLegacy];
    [scroll setHasHorizontalScroller: YES];
    if (horizontalScrollerClass != Nil)
        [scroll setHorizontalScroller: [[[horizontalScrollerClass alloc] initWithFrame: NSMakeRect(0, 0, 100, 15)] autorelease]];
    [scroll setDocumentView: doc];
    [scroll tile];
    return scroll;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    // A plain scroller takes its legacy width from the bottom of the content.
    CGFloat legacy = [NSScroller scrollerWidthForControlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy];
    NSScrollView *plain = makeScrollView(Nil);
    CHECK(legacy > 0);
    CHECK([[plain contentView] frame].size.height == 100 - legacy);
    CHECK([[plain horizontalScroller] frame].size.height == legacy);

    // A scroller class that reports no width leaves the whole height to the content.
    NSScrollView *zero = makeScrollView([ZeroWidthScroller class]);
    CHECK([[zero contentView] frame].size.height == 100);
    CHECK([[zero horizontalScroller] frame].size.height == 0);

    if (failures == 0)
        printf("PASS appkit-scroller-class-thickness\n");
    [pool release];
    return failures != 0;
}
