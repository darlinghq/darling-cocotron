// Copyright (C) 2026 Darling contributors
//
// The alpha of -[NSVisualEffectView maskImage] cuts out what the view draws. The image is stretched over the bounds by
// its cap insets. Without an image the whole view is drawn.
//
// Needs no window. All checks pass on macOS 26.7.3 (arm64).
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *name) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    failures += !ok;
}

@interface Cover : NSView
@end

@implementation Cover
- (void) drawRect: (NSRect) rect {
    [[NSColor blueColor] setFill];
    NSRectFill([self bounds]);
}
@end

// Draws the view, which has 100 x 60 points, and gives the alpha at a point from the top left.
static CGFloat alphaAt(NSView *view, NSInteger x, NSInteger y) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    NSInteger scale = [rep pixelsWide] / 100;
    [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
    return [[rep colorAtX: x * scale y: y * scale] alphaComponent];
}

// How the corners, the middle of the edges and the middle are covered.
static BOOL drawn(NSView *view, CGFloat corners) {
    BOOL ok = YES;
    for (int i = 0; i < 4; i++)
        ok &= fabs(alphaAt(view, i & 1 ? 98 : 1, i & 2 ? 58 : 1) - corners) < 0.01;
    return ok && alphaAt(view, 50, 1) == 1 && alphaAt(view, 50, 58) == 1 && alphaAt(view, 1, 30) == 1 &&
           alphaAt(view, 98, 30) == 1 && alphaAt(view, 50, 30) == 1;
}

int main(void) {
    @autoreleasepool {
        NSImage *mask = [[[NSImage alloc] initWithSize: NSMakeSize(41, 41)] autorelease];
        [mask lockFocus];
        [[NSColor blackColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect: NSMakeRect(0, 0, 41, 41) xRadius: 20 yRadius: 20] fill];
        [mask unlockFocus];
        [mask setCapInsets: NSEdgeInsetsMake(20, 20, 20, 20)];
        [mask setResizingMode: NSImageResizingModeStretch];

        NSVisualEffectView *view = [[NSVisualEffectView alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)];
        expect([view maskImage] == nil && drawn(view, 1), "without a mask image all is drawn");
        [view setMaskImage: mask];
        expect([view maskImage] == mask && ![view isOpaque], "maskImage is set, the view is not opaque");
        expect(drawn(view, 0), "with it the corners are clear");
        [view setMaskImage: nil];
        expect(drawn(view, 1), "maskImage = nil: all is drawn again");

        [view setMaskImage: mask];
        NSView *cover = [[[Cover alloc] initWithFrame: [view bounds]] autorelease];
        [view addSubview: cover];
        expect(drawn(view, 1), "a subview is not cut");
        [view release];
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
