#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures = 0;

static BOOL near(CGFloat a, CGFloat b)
{
    return fabs(a - b) < 0.01;
}

static void reportCheck(const char *label, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        failures++;
}

static BOOL insetsEqual(NSEdgeInsets a, NSEdgeInsets b)
{
    return near(a.top, b.top) && near(a.left, b.left) &&
           near(a.bottom, b.bottom) && near(a.right, b.right);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
    [scrollView setBorderType:NSNoBorder];
    [scrollView setScrollerStyle:NSScrollerStyleLegacy];
    [scrollView setHasVerticalScroller:YES];
    [scrollView setHasHorizontalScroller:YES];
    // Without a document view macOS leaves the scrollers out of the layout; give it one.
    NSView *document = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 1000, 1000)];
    [scrollView setDocumentView:document];
    [document release];
    [scrollView tile];

    reportCheck("default scrollerInsets is zero",
          insetsEqual([scrollView scrollerInsets], NSEdgeInsetsMake(0, 0, 0, 0)));

    NSRect baseClip = [[scrollView contentView] frame];
    NSRect baseV = [[scrollView verticalScroller] frame];
    NSRect baseH = [[scrollView horizontalScroller] frame];
    CGFloat vThick = baseV.size.width;
    CGFloat hThick = baseH.size.height;

    NSEdgeInsets insets = NSEdgeInsetsMake(10, 20, 30, 40);
    [scrollView setScrollerInsets:insets];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    reportCheck("scrollerInsets getter returns assigned value",
          insetsEqual([scrollView scrollerInsets], insets));

    NSRect vFrame = [[scrollView verticalScroller] frame];
    NSRect hFrame = [[scrollView horizontalScroller] frame];
    NSRect clipFrame = [[scrollView contentView] frame];

    reportCheck("verticalScroller x inset by right",
          near(vFrame.origin.x, 300 - vThick - 40));
    reportCheck("verticalScroller y inset by top",
          near(vFrame.origin.y, 10));
    reportCheck("verticalScroller height inset by top + bottom",
          near(vFrame.size.height, 200 - 10 - 30 - hThick));
    reportCheck("horizontalScroller x inset by left",
          near(hFrame.origin.x, 20));
    reportCheck("horizontalScroller y inset by bottom",
          near(hFrame.origin.y, 200 - hThick - 30));
    reportCheck("horizontalScroller width inset by left + right",
          near(hFrame.size.width, 300 - 20 - 40 - vThick));
    reportCheck("contentView frame is unchanged by scrollerInsets",
          NSEqualRects(clipFrame, baseClip));

    // Non-finite insets are rejected here, preserving the prior insets and frames. macOS stores them and then fails in
    // the layer geometry, so this is a safety choice of this implementation, not macOS behaviour.
    [scrollView setScrollerInsets:NSEdgeInsetsMake(NAN, 1, 2, 3)];
    reportCheck("NaN scrollerInsets is rejected",
          insetsEqual([scrollView scrollerInsets], insets));
    [scrollView setScrollerInsets:NSEdgeInsetsMake(1, INFINITY, 2, 3)];
    reportCheck("+INFINITY scrollerInsets is rejected",
          insetsEqual([scrollView scrollerInsets], insets));
    [scrollView setScrollerInsets:NSEdgeInsetsMake(1, 2, -INFINITY, 3)];
    reportCheck("-INFINITY scrollerInsets is rejected",
          insetsEqual([scrollView scrollerInsets], insets));

    // Resize re-tiling preserves scrollerInsets.
    [scrollView setFrameSize:NSMakeSize(400, 260)];
    reportCheck("resize re-tiles verticalScroller with scrollerInsets",
          near([[scrollView verticalScroller] frame].origin.x, 400 - vThick - 40) &&
          near([[scrollView verticalScroller] frame].size.height, 260 - 10 - 30 - hThick));
    reportCheck("resize re-tiles horizontalScroller with scrollerInsets",
          near([[scrollView horizontalScroller] frame].origin.y, 260 - hThick - 30) &&
          near([[scrollView horizontalScroller] frame].size.width, 400 - 20 - 40 - vThick));

    [scrollView setFrameSize:NSMakeSize(300, 200)];

    // Overlay scrollers do not subtract orthogonal scroller thickness.
    [scrollView setScrollerStyle:NSScrollerStyleOverlay];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    NSRect ovV = [[scrollView verticalScroller] frame];
    NSRect ovH = [[scrollView horizontalScroller] frame];
    CGFloat ovVThick = ovV.size.width;
    CGFloat ovHThick = ovH.size.height;
    reportCheck("overlay verticalScroller ignores orthogonal scroller thickness",
          near(ovV.origin.x, 300 - ovVThick - 40) &&
          near(ovV.size.height, 200 - 10 - 30));
    reportCheck("overlay horizontalScroller ignores orthogonal scroller thickness",
          near(ovH.origin.y, 200 - ovHThick - 30) &&
          near(ovH.size.width, 300 - 20 - 40));

    // NSBezelBorder uses insetBounds (1pt inset on each edge).
    [scrollView setScrollerStyle:NSScrollerStyleLegacy];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    [scrollView setBorderType:NSBezelBorder];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    NSRect bzV = [[scrollView verticalScroller] frame];
    NSRect bzH = [[scrollView horizontalScroller] frame];
    reportCheck("NSBezelBorder verticalScroller uses insetBounds + scrollerInsets",
          near(bzV.origin.x, 299 - vThick - 40) &&
          near(bzV.origin.y, 1 + 10) &&
          near(bzV.size.height, 198 - 10 - 30 - hThick));
    reportCheck("NSBezelBorder horizontalScroller uses insetBounds + scrollerInsets",
          near(bzH.origin.x, 1 + 20) &&
          near(bzH.origin.y, 199 - hThick - 30) &&
          near(bzH.size.width, 298 - 20 - 40 - vThick));

    // Negative finite insets expand scrollers outward from insetBounds.
    [scrollView setBorderType:NSNoBorder];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    [scrollView setScrollerInsets:NSEdgeInsetsMake(-5, -6, -7, -8)];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    NSRect negV = [[scrollView verticalScroller] frame];
    NSRect negH = [[scrollView horizontalScroller] frame];
    reportCheck("negative finite scrollerInsets expands verticalScroller",
          near(negV.origin.x, 300 - vThick + 8) &&
          near(negV.origin.y, -5) &&
          near(negV.size.height, 200 + 5 + 7 - hThick));
    reportCheck("negative finite scrollerInsets expands horizontalScroller",
          near(negH.origin.x, -6) &&
          near(negH.origin.y, 200 - hThick + 7) &&
          near(negH.size.width, 300 + 6 + 8 - vThick));

    // Insets larger than the view: the extents are clamped to 0 here; macOS 10.14.4 and 26.7.3 answer differently (and
    // differ from each other), so only a non-negative size is part of the contract of this implementation.
    [scrollView setScrollerInsets:NSEdgeInsetsMake(150, 200, 150, 200)];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    reportCheck("excessive scrollerInsets clamps vertical height to 0",
          near([[scrollView verticalScroller] frame].size.height, 0));
    reportCheck("excessive scrollerInsets clamps horizontal width to 0",
          near([[scrollView horizontalScroller] frame].size.width, 0));

    [scrollView setScrollerInsets:NSEdgeInsetsMake(0, 0, 0, 0)];
    [scrollView tile]; // macOS needs the explicit layout pass; this implementation also tiles by itself
    reportCheck("resetting scrollerInsets to zero restores verticalScroller frame",
          NSEqualRects([[scrollView verticalScroller] frame], baseV));
    reportCheck("resetting scrollerInsets to zero restores horizontalScroller frame",
          NSEqualRects([[scrollView horizontalScroller] frame], baseH));

    [scrollView release];
    [pool drain];
    return failures == 0 ? 0 : 1;
}
