// Copyright (C) 2026 Lubos Dolezel
//
// -[NSScrollView addFloatingSubview:forAxis:] places floating subviews in an
// axis-specific clipping container above contentView, pinned along the floating
// axis and scrolling with the clip view along the orthogonal axis.
//
// Documented: https://developer.apple.com/documentation/appkit/nsscrollview/addfloatingsubview(_:for:)
//
// Build: clang -framework AppKit appkit-scrollview-floating-subview.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
            failures++; \
        } \
    } while (0)

@interface FlippedDocView : NSView
@end

@implementation FlippedDocView
- (BOOL) isFlipped {
    return YES;
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSScrollView *scrollView = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    [scrollView setHasVerticalScroller: YES];
    [scrollView setHasHorizontalScroller: YES];
    FlippedDocView *docView = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(0, 0, 800, 600)] autorelease];
    [scrollView setDocumentView: docView];
    [scrollView tile];

    // No container exists before a floating subview is added (observed on macOS 10.14.4 and 26.7.3).
    NSUInteger plainSubviewCount = [[scrollView subviews] count];
    CHECK([scrollView _floatingSubviewsContainerForAxis: NSEventGestureAxisHorizontal] == nil);
    CHECK([scrollView _floatingSubviewsContainerForAxis: NSEventGestureAxisVertical] == nil);
    CHECK([[scrollView subviews] count] == plainSubviewCount);

    FlippedDocView *gutter = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(0, 0, 40, 600)] autorelease];
    [scrollView addFloatingSubview: gutter forAxis: NSEventGestureAxisHorizontal];

    NSView *hContainer = [gutter superview];
    CHECK(hContainer != nil);
    CHECK([scrollView _floatingSubviewsContainerForAxis: NSEventGestureAxisHorizontal] == hContainer);
    CHECK(hContainer != scrollView);
    CHECK([hContainer superview] == scrollView);
    CHECK([hContainer clipsToBounds]);
    CHECK(![hContainer autoresizesSubviews]);
    CHECK([hContainer isFlipped] == [[scrollView contentView] isFlipped]);
    CHECK(NSEqualRects([hContainer frame], [[scrollView contentView] frame]));
    CHECK([scrollView _floatingSubviewsContainerForAxis: NSEventGestureAxisVertical] == nil);
    CHECK([[scrollView subviews] count] == plainSubviewCount + 1);

    NSArray *subviews = [scrollView subviews];
    NSUInteger clipIdx = [subviews indexOfObjectIdenticalTo: [scrollView contentView]];
    NSUInteger hIdx = [subviews indexOfObjectIdenticalTo: hContainer];
    CHECK(clipIdx != NSNotFound && hIdx != NSNotFound && hIdx > clipIdx);

    FlippedDocView *banner = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(0, 0, 800, 24)] autorelease];
    [scrollView addFloatingSubview: banner forAxis: NSEventGestureAxisVertical];

    NSView *vContainer = [banner superview];
    CHECK(vContainer != nil);
    CHECK([scrollView _floatingSubviewsContainerForAxis: NSEventGestureAxisVertical] == vContainer);
    CHECK([scrollView _floatingSubviewsContainerForAxis: NSEventGestureAxisNone] == nil);
    CHECK(vContainer != scrollView);
    CHECK(vContainer != hContainer);
    CHECK([vContainer superview] == scrollView);
    CHECK([vContainer clipsToBounds]);
    CHECK(NSEqualRects([vContainer frame], [[scrollView contentView] frame]));

    NSUInteger vIdx = [[scrollView subviews] indexOfObjectIdenticalTo: vContainer];
    CHECK(vIdx != NSNotFound && vIdx > clipIdx);

    // Scroll horizontally and vertically:
    // - horizontal-axis floating subview stays pinned horizontally, scrolls vertically;
    // - vertical-axis floating subview stays pinned vertically, scrolls horizontally.
    [[scrollView contentView] scrollToPoint: NSMakePoint(120, 80)];
    [scrollView reflectScrolledClipView: [scrollView contentView]];

    CHECK(fabs([hContainer bounds].origin.x - 0.0) < 0.01);
    CHECK(fabs([hContainer bounds].origin.y - 80.0) < 0.01);
    NSPoint gutterInScroll = [gutter convertPoint: NSZeroPoint toView: scrollView];
    NSPoint clipOrigin = [[scrollView contentView] frame].origin;
    CHECK(fabs(gutterInScroll.x - clipOrigin.x) < 0.01);
    CHECK(fabs(gutterInScroll.y - (clipOrigin.y - 80.0)) < 0.01);

    CHECK(fabs([vContainer bounds].origin.x - 120.0) < 0.01);
    CHECK(fabs([vContainer bounds].origin.y - 0.0) < 0.01);
    NSPoint bannerInScroll = [banner convertPoint: NSZeroPoint toView: scrollView];
    CHECK(fabs(bannerInScroll.x - (clipOrigin.x - 120.0)) < 0.01);
    CHECK(fabs(bannerInScroll.y - clipOrigin.y) < 0.01);

    // Resize updates container frames to match clipView.
    [scrollView setFrameSize: NSMakeSize(300, 250)];
    CHECK(NSEqualRects([hContainer frame], [[scrollView contentView] frame]));
    CHECK(NSEqualRects([vContainer frame], [[scrollView contentView] frame]));

    // Hit testing: -hitTest: expects points in the view's superview coordinates.
    // Place scrollView inside a flipped host so (10, 40) and (100, 100) are in
    // scrollView coordinates: (10, 40) hits gutter, (100, 100) falls through
    // the floating container background to docView.
    FlippedDocView *host = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(0, 0, 300, 250)] autorelease];
    [host addSubview: scrollView];
    CHECK([scrollView hitTest: NSMakePoint(10, 40)] == gutter);
    CHECK([scrollView hitTest: NSMakePoint(100, 100)] == docView);

    // Replacing contentView keeps floating containers ordered above the new clipView.
    NSClipView *newClip = [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 300, 250)] autorelease];
    [scrollView setContentView: newClip];
    NSArray *afterClipSubviews = [scrollView subviews];
    NSUInteger newClipIdx = [afterClipSubviews indexOfObjectIdenticalTo: newClip];
    CHECK(newClipIdx != NSNotFound);
    CHECK([afterClipSubviews indexOfObjectIdenticalTo: hContainer] > newClipIdx);
    CHECK([afterClipSubviews indexOfObjectIdenticalTo: vContainer] > newClipIdx);

    // Edge cases: nil view and NSEventGestureAxisNone do not crash.
    [scrollView addFloatingSubview: nil forAxis: NSEventGestureAxisHorizontal];
    NSView *noneView = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [scrollView addFloatingSubview: noneView forAxis: NSEventGestureAxisNone];
    CHECK([noneView superview] == nil);

    // Floating containers with contentInsets (macOS 26.1, Mac probe X43a):
    // Both containers have frame = clipView.frame inset by contentInsets, while
    // hContainer.bounds.origin.y tracks vertical scroll and vContainer.bounds.origin.x tracks horizontal scroll.
    NSScrollView *insetSV = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 561, 900)] autorelease];
    [insetSV setHasVerticalScroller: YES];
    [insetSV setHasHorizontalScroller: YES];
    [insetSV setAutomaticallyAdjustsContentInsets: NO];
    [insetSV setContentInsets: NSEdgeInsetsMake(29, 0, 28, 0)];
    FlippedDocView *insetDoc = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(0, 0, 800, 1200)] autorelease];
    [insetSV setDocumentView: insetDoc];
    FlippedDocView *insetGutter = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(11, -29, 30, 797.5)] autorelease];
    FlippedDocView *insetHeader = [[[FlippedDocView alloc] initWithFrame: NSMakeRect(0, 0, 561, 20)] autorelease];
    [insetSV addFloatingSubview: insetGutter forAxis: NSEventGestureAxisHorizontal];
    [insetSV addFloatingSubview: insetHeader forAxis: NSEventGestureAxisVertical];
    [insetSV tile];

    NSClipView *insetClip = [insetSV contentView];
    NSView *insetH = [insetGutter superview];
    NSView *insetV = [insetHeader superview];
    NSRect clipF = [insetClip frame];
    NSRect expectedFrame = NSMakeRect(clipF.origin.x, clipF.origin.y + 29, clipF.size.width, clipF.size.height - 57);

    // At top scroll ({0, -29}): gutter placed at y = -29 aligns vertically with docView y = 0 (both at y = 29 in scrollView).
    [insetClip scrollToPoint: NSMakePoint(0, -29)];
    [insetSV reflectScrolledClipView: insetClip];
    CHECK(NSEqualRects([insetH frame], expectedFrame));
    CHECK(NSEqualRects([insetV frame], expectedFrame));
    CHECK(NSEqualSizes([insetH bounds].size, expectedFrame.size));
    CHECK(NSEqualSizes([insetV bounds].size, expectedFrame.size));
    CHECK(fabs([insetH bounds].origin.x - 0.0) < 0.01 && fabs([insetH bounds].origin.y - (-29.0)) < 0.01);
    CHECK(fabs([insetV bounds].origin.x - 0.0) < 0.01 && fabs([insetV bounds].origin.y - 0.0) < 0.01);
    NSRect docTop = [insetDoc convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    NSRect gutTop = [insetGutter convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    NSRect hdrTop = [insetHeader convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    CHECK(fabs(docTop.origin.y - (clipF.origin.y + 29.0)) < 0.01);
    CHECK(fabs(gutTop.origin.x - (clipF.origin.x + 11.0)) < 0.01);
    CHECK(fabs(gutTop.origin.y - docTop.origin.y) < 0.01);
    CHECK(fabs(hdrTop.origin.x - clipF.origin.x) < 0.01 && fabs(hdrTop.origin.y - (clipF.origin.y + 29.0)) < 0.01);

    // Scrolled to {40, 100}: gutter tracks vertical scroll (-100) and stays pinned horizontally (x = 11);
    // header tracks horizontal scroll (-40) and stays pinned vertically (y = 29).
    [insetClip scrollToPoint: NSMakePoint(40, 100)];
    [insetSV reflectScrolledClipView: insetClip];
    CHECK(fabs([insetH bounds].origin.x - 0.0) < 0.01 && fabs([insetH bounds].origin.y - 100.0) < 0.01);
    CHECK(fabs([insetV bounds].origin.x - 40.0) < 0.01 && fabs([insetV bounds].origin.y - 0.0) < 0.01);
    NSRect docScr = [insetDoc convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    NSRect gutScr = [insetGutter convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    NSRect hdrScr = [insetHeader convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    CHECK(fabs(gutScr.origin.x - (clipF.origin.x + 11.0)) < 0.01);
    CHECK(fabs(gutScr.origin.y - docScr.origin.y) < 0.01);
    CHECK(fabs(hdrScr.origin.x - (clipF.origin.x - 40.0)) < 0.01 && fabs(hdrScr.origin.y - (clipF.origin.y + 29.0)) < 0.01);

    // Updating contentInsets directly on scrollView or clipView immediately updates floating container frames,
    // including non-zero left/right insets.
    [insetSV setContentInsets: NSEdgeInsetsMake(10, 12, 14, 16)];
    NSRect expectedUpdated = NSMakeRect(clipF.origin.x + 12, clipF.origin.y + 10,
                                        clipF.size.width - 28, clipF.size.height - 24);
    CHECK(NSEqualRects([insetH frame], expectedUpdated));
    CHECK(NSEqualRects([insetV frame], expectedUpdated));
    CHECK(NSEqualSizes([insetH bounds].size, expectedUpdated.size));
    NSRect hdrLeft = [insetHeader convertRect: NSMakeRect(0, 0, 10, 10) toView: insetSV];
    CHECK(fabs(hdrLeft.origin.x - (clipF.origin.x + 12.0 - 40.0)) < 0.01);
    CHECK(fabs(hdrLeft.origin.y - (clipF.origin.y + 10.0)) < 0.01);

    [insetClip setContentInsets: NSEdgeInsetsMake(5, 6, 7, 8)];
    NSRect expectedClipUpdated = NSMakeRect(clipF.origin.x + 6, clipF.origin.y + 5,
                                            clipF.size.width - 14, clipF.size.height - 12);
    CHECK(NSEqualRects([insetH frame], expectedClipUpdated));
    CHECK(NSEqualRects([insetV frame], expectedClipUpdated));

    // A non-contentView NSClipView child (like _headerClipView) must not disturb the scroll view's containers.
    NSClipView *extraClip = [[[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 50, 20)] autorelease];
    [insetSV addSubview: extraClip];
    [extraClip setContentInsets: NSEdgeInsetsMake(100, 100, 100, 100)];
    CHECK(NSEqualRects([insetH frame], expectedClipUpdated));
    CHECK(NSEqualRects([insetV frame], expectedClipUpdated));
    [extraClip removeFromSuperview];

    // Non-finite insets are ignored and leave existing insets and container frames intact.
    [insetSV setContentInsets: NSEdgeInsetsMake(NAN, 0, INFINITY, 0)];
    CHECK(NSEqualRects([insetH frame], expectedClipUpdated));
    CHECK([insetSV contentInsets].top == 5.0 && [insetSV contentInsets].bottom == 7.0);

    // Over-large insets clamp floating container dimensions to 0 rather than going negative,
    // and restoring normal insets recovers both frame and bounds size cleanly.
    [insetSV setContentInsets: NSEdgeInsetsMake(500, 400, 500, 400)];
    CHECK([insetH frame].size.width == 0.0 && [insetH frame].size.height == 0.0);
    CHECK([insetV frame].size.width == 0.0 && [insetV frame].size.height == 0.0);
    [insetSV setContentInsets: NSEdgeInsetsMake(29, 0, 28, 0)];
    CHECK(NSEqualRects([insetH frame], expectedFrame));
    CHECK(NSEqualSizes([insetH bounds].size, expectedFrame.size));
    CHECK(NSEqualRects([insetV frame], expectedFrame));
    CHECK(NSEqualSizes([insetV bounds].size, expectedFrame.size));

    // Nil contentView does not crash or collapse container frames when syncing floating containers.
    [insetSV setContentView: nil];
    [insetSV tile];
    CHECK(NSEqualRects([insetH frame], expectedFrame));

    [pool drain];
    if (failures == 0)
        printf("PASS appkit-scrollview-floating-subview\n");
    return failures != 0;
}
