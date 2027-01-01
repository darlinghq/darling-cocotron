// Copyright (C) 2026 Lubos Dolezel
//
// -_setAllowsContentUnderLegacyScrollers: (private; sent by Preview): the clip view reaches under the legacy
// scrollers, which stay where they were and lie on top, also of floating subviews, are drawn again after the content,
// and the column header keeps its width. Not measured on macOS: the meaning is read from the name.
// Build: clang -framework AppKit appkit-scroll-view-content-under-legacy-scrollers.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSScrollView (PrivateUnderScrollers)
- (void) _setAllowsContentUnderLegacyScrollers: (BOOL) flag;
@end

// Counts the times it is drawn on its own.
@interface CountingScroller : NSScroller {
  @public
    int draws;
}
@end
@implementation CountingScroller
- (void) displayRectIgnoringOpacity: (NSRect) rect {
    draws++;
    [super displayRectIgnoringOpacity: rect];
}
@end

// A document with a column header, which is what gives a scroll view a header.
@interface HeaderDocument : NSView {
  @public
    NSView *header;
}
@end
@implementation HeaderDocument
- (NSView *) headerView {
    return header;
}
@end

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL above(NSScrollView *scroll, NSView *upper, NSView *lower) {
    return [[scroll subviews] indexOfObjectIdenticalTo: upper] > [[scroll subviews] indexOfObjectIdenticalTo: lower];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    [scroll setScrollerStyle: NSScrollerStyleLegacy];
    [scroll setHasVerticalScroller: YES];
    [scroll setHasHorizontalScroller: YES];
    [scroll setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)] autorelease]];
    // A new content view is added after the scrollers.
    [scroll setContentView: [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease]];
    [scroll setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)] autorelease]];
    [scroll tile];

    NSRect vertical = [[scroll verticalScroller] frame], horizontal = [[scroll horizontalScroller] frame];
    NSRect beside = [[scroll contentView] frame];
    CHECK(NSWidth(beside) < 200 && NSHeight(beside) < 100);

    [scroll _setAllowsContentUnderLegacyScrollers: YES];
    CHECK(NSEqualRects([[scroll contentView] frame], NSMakeRect(0, 0, 200, 100)));
    CHECK(NSEqualRects([[scroll verticalScroller] frame], vertical));
    CHECK(NSEqualRects([[scroll horizontalScroller] frame], horizontal));
    CHECK(above(scroll, [scroll verticalScroller], [scroll contentView]));
    CHECK(above(scroll, [scroll horizontalScroller], [scroll contentView]));

    [scroll setContentView: [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease]];
    CHECK(NSEqualRects([[scroll contentView] frame], NSMakeRect(0, 0, 200, 100)));
    CHECK(above(scroll, [scroll verticalScroller], [scroll contentView]));

    [scroll _setAllowsContentUnderLegacyScrollers: NO];
    CHECK(NSEqualRects([[scroll contentView] frame], beside));

    // Floating subviews lie under the scrollers, also after a new content view.
    [scroll _setAllowsContentUnderLegacyScrollers: YES];
    NSView *floating = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
    [scroll addFloatingSubview: floating forAxis: NSEventGestureAxisVertical];
    [scroll setContentView: [[[NSClipView alloc] initWithFrame: NSZeroRect] autorelease]];
    CHECK(above(scroll, [floating superview], [scroll contentView]));
    CHECK(above(scroll, [scroll verticalScroller], [floating superview]));
    CHECK(above(scroll, [scroll horizontalScroller], [floating superview]));
    [scroll _setAllowsContentUnderLegacyScrollers: NO];

    // The header keeps the width it has beside the vertical scroller.
    HeaderDocument *document = [[[HeaderDocument alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)] autorelease];
    document->header = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 20)] autorelease];
    [scroll setDocumentView: document];
    [scroll tile];
    CGFloat headerWidth = NSWidth([[document->header superview] frame]);
    CHECK(headerWidth > 0 && headerWidth < 200);
    [scroll _setAllowsContentUnderLegacyScrollers: YES];
    CHECK(NSWidth([[document->header superview] frame]) == headerWidth);
    CHECK(NSWidth([[scroll contentView] frame]) == 200);

    // A redraw of the content alone draws the scrollers again; without it, or without the flag, it does not.
    CountingScroller *counting = [[[CountingScroller alloc] initWithFrame: [[scroll verticalScroller] frame]] autorelease];
    [scroll setVerticalScroller: counting];
    [scroll tile];
    [scroll displayIfNeeded];
    counting->draws = 0;
    [document setNeedsDisplay: YES];
    [scroll displayIfNeeded];
    CHECK(counting->draws == 1);
    [scroll displayIfNeeded];
    CHECK(counting->draws == 1);
    [scroll _setAllowsContentUnderLegacyScrollers: NO];
    [scroll displayIfNeeded];
    counting->draws = 0;
    [document setNeedsDisplay: YES];
    [scroll displayIfNeeded];
    CHECK(counting->draws == 0);

    // Overlay scrollers take no space either way.
    [scroll setScrollerStyle: NSScrollerStyleOverlay];
    [scroll tile];
    NSRect overlay = [[scroll contentView] frame];
    [scroll _setAllowsContentUnderLegacyScrollers: YES];
    CHECK(NSEqualRects([[scroll contentView] frame], overlay));

    if (failures == 0)
        printf("PASS appkit-scroll-view-content-under-legacy-scrollers\n");
    [pool release];
    return failures != 0;
}
