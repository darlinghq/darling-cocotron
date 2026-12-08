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

    [pool drain];
    if (failures == 0)
        printf("PASS appkit-scrollview-floating-subview\n");
    return failures != 0;
}
