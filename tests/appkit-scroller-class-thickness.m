// Copyright (C) 2026 Lubos Dolezel
//
// A scroll view tiles its scrollers with the thickness their own class reports: a scroller subclass
// that overrides +scrollerWidthForControlSize:scrollerStyle: takes that much room from the content,
// none for 0. GoPro Player's timeline scrubber installs such a scroller (it reports the smallest
// positive width) and pins its clip view's bottom edge to the scroll view's bottom edge; with the
// scroller sized as an NSScroller the clip view ends 15 points short of it and that constraint
// conflicts with the clip view's frame.
// The class methods that size a scroll view for its content (and the content for a frame) use the
// classes they are given the same way, and a scroll view that has no scroller yet keeps the width
// of a standard one for its corner view.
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

    // The class methods take the thickness from the class of each scroller.
    Class plainClass = [NSScroller class];
    NSSize frame = NSMakeSize(200, 100);
    CHECK(NSEqualSizes([NSScrollView contentSizeForFrameSize: frame horizontalScrollerClass: plainClass
                                       verticalScrollerClass: plainClass borderType: NSNoBorder
                                                 controlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy],
                       NSMakeSize(200 - legacy, 100 - legacy)));
    CHECK(NSEqualSizes([NSScrollView contentSizeForFrameSize: frame horizontalScrollerClass: [ZeroWidthScroller class]
                                       verticalScrollerClass: plainClass borderType: NSNoBorder
                                                 controlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy],
                       NSMakeSize(200 - legacy, 100)));
    CHECK(NSEqualSizes([NSScrollView contentSizeForFrameSize: frame horizontalScrollerClass: plainClass
                                       verticalScrollerClass: [ZeroWidthScroller class] borderType: NSNoBorder
                                                 controlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy],
                       NSMakeSize(200, 100 - legacy)));
    CHECK(NSEqualSizes([NSScrollView frameSizeForContentSize: frame horizontalScrollerClass: [ZeroWidthScroller class]
                                       verticalScrollerClass: plainClass borderType: NSNoBorder
                                                 controlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy],
                       NSMakeSize(200 + legacy, 100)));
    CHECK(NSEqualSizes([NSScrollView frameSizeForContentSize: frame horizontalScrollerClass: plainClass
                                       verticalScrollerClass: [ZeroWidthScroller class] borderType: NSNoBorder
                                                 controlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy],
                       NSMakeSize(200, 100 + legacy)));
    // No class, no scroller: nothing is taken.
    CHECK(NSEqualSizes([NSScrollView contentSizeForFrameSize: frame horizontalScrollerClass: Nil
                                       verticalScrollerClass: Nil borderType: NSNoBorder
                                                 controlSize: NSControlSizeRegular scrollerStyle: NSScrollerStyleLegacy],
                       frame));

    // A table in a scroll view with no vertical scroller: its corner view is as wide as a standard
    // scroller and one point more.
    NSScrollView *bare = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 330, 200)] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
    [table addTableColumn: column];
    [bare setScrollerStyle: NSScrollerStyleLegacy];
    [bare setDocumentView: table];
    [bare tile];
    CHECK([bare verticalScroller] == nil);
    CHECK([[table cornerView] frame].size.width == legacy + 1);
    CHECK([[table cornerView] frame].origin.x == 330 - legacy);

    if (failures == 0)
        printf("PASS appkit-scroller-class-thickness\n");
    [pool release];
    return failures != 0;
}
