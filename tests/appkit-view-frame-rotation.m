// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation -framework QuartzCore
// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// Regression tests for -[NSView setFrameRotation:] / -frameRotation:
// transform and flip semantics, angle normalization, notifications, convertPoint/Size/Rect,
// hitTest:, visibleRect, cacheDisplayInRect: drawing and ancestor clipping, wantsLayer parity,
// nested rotated views, and reset to 0. No ARC.

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void check(BOOL cond, const char *name, int line) {
    if (!cond) {
        fprintf(stderr, "FAIL line %d: %s\n", line, name);
        failures++;
    }
}
#define CHECK(c, name) check((c), (name), __LINE__)

static BOOL near(CGFloat a, CGFloat b, CGFloat tol) {
    return fabs(a - b) <= tol;
}
static BOOL nearPt(NSPoint a, NSPoint b, CGFloat tol) {
    return near(a.x, b.x, tol) && near(a.y, b.y, tol);
}
static BOOL nearSz(NSSize a, NSSize b, CGFloat tol) {
    return near(a.width, b.width, tol) && near(a.height, b.height, tol);
}
static BOOL nearRc(NSRect a, NSRect b, CGFloat tol) {
    return near(a.origin.x, b.origin.x, tol) && near(a.origin.y, b.origin.y, tol) &&
           near(a.size.width, b.size.width, tol) && near(a.size.height, b.size.height, tol);
}

@interface FlipView : NSView {
  @public
    BOOL flipped;
}
@end
@implementation FlipView
- (BOOL) isFlipped { return flipped; }
@end

@interface FillView : NSView {
  @public
    NSColor *color;
    NSRect fillRect;
    BOOL fillWholeBounds;
}
@end
@implementation FillView
- (void) drawRect: (NSRect) rect {
    [color set];
    NSRectFill(fillWholeBounds ? [self bounds] : fillRect);
}
@end

@interface NotifCounter : NSObject {
  @public
    int count;
}
@end
@implementation NotifCounter
- (void) onFrameChanged: (NSNotification *) n {
    (void) n;
    count++;
}
@end

static NSBitmapImageRep *makeBitmap(NSInteger w, NSInteger h) {
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                    pixelsWide: w
                                                    pixelsHigh: h
                                                 bitsPerSample: 8
                                               samplesPerPixel: 4
                                                      hasAlpha: YES
                                                      isPlanar: NO
                                                colorSpaceName: NSDeviceRGBColorSpace
                                                   bytesPerRow: 0
                                                  bitsPerPixel: 0] autorelease];
}

static BOOL isRedPixel(NSBitmapImageRep *bm, NSInteger x, NSInteger y) {
    NSColor *c = [[bm colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    return [c redComponent] > 0.8 && [c greenComponent] < 0.2 && [c blueComponent] < 0.2;
}

static BOOL isWhitePixel(NSBitmapImageRep *bm, NSInteger x, NSInteger y) {
    NSColor *c = [[bm colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    return [c redComponent] > 0.8 && [c greenComponent] > 0.8 && [c blueComponent] > 0.8;
}

static void testFlipPairsAndLayers(void) {
    const CGFloat rad = 30.0 * (M_PI / 180.0);
    const CGFloat c = cos(rad), s = sin(rad);
    const NSPoint corners[4] = {
        {0, 0}, {40, 0}, {0, 20}, {40, 20}
    };

    for (int layerMode = 0; layerMode < 3; layerMode++) {
        for (int sf = 0; sf <= 1; sf++) {
            for (int vf = 0; vf <= 1; vf++) {
                FlipView *S = [[[FlipView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
                S->flipped = sf;
                FlipView *V = [[[FlipView alloc] initWithFrame: NSMakeRect(100, 100, 40, 20)] autorelease];
                V->flipped = vf;
                [S addSubview: V];
                if (layerMode == 1)
                    [V setWantsLayer: YES];
                else if (layerMode == 2)
                    [S setWantsLayer: YES];

                [V setFrameRotation: 30];

                for (int i = 0; i < 4; i++) {
                    CGFloat lx = corners[i].x;
                    CGFloat ly = (sf != vf) ? (20.0 - corners[i].y) : corners[i].y;
                    NSPoint expected = NSMakePoint(100.0 + lx * c - ly * s,
                                                   100.0 + lx * s + ly * c);
                    NSPoint got = [V convertPoint: corners[i] toView: S];
                    CHECK(nearPt(got, expected, 1e-3), "flip pair + layer mode corner conversion");
                }

                if (layerMode >= 1 && [V layer] != nil) {
                    CGAffineTransform t = [[V layer] affineTransform];
                    CHECK(!CGAffineTransformIsIdentity(t), "layer has rotation transform");
                    CHECK(near(t.a, c, 1e-3) && near(t.d, c, 1e-3), "layer cos matches 30 deg");
                    if (sf == 0)
                        CHECK(near(t.b, s, 1e-3) && near(t.c, -s, 1e-3), "unflipped superview layer sin is +s");
                    else
                        CHECK(near(fabs(t.b), s, 1e-3) && near(t.c, -t.b, 1e-3), "flipped superview layer sin matches 30 deg");

                    [V setFrameRotation: 0];
                    CHECK(CGAffineTransformIsIdentity([[V layer] affineTransform]),
                          "layer transform resets to identity at 0 deg");
                }
            }
        }
    }
}

static void test90And30Geometry(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(100, 50, 40, 20)] autorelease];
    [S addSubview: V];

    // Normalization
    [V setFrameRotation: 450];
    CHECK(near([V frameRotation], 90, 1e-6), "450 normalizes to 90");
    CHECK(NSEqualRects([V frame], NSMakeRect(100, 50, 40, 20)), "frame preserved after rotation");
    CHECK(NSEqualRects([V bounds], NSMakeRect(0, 0, 40, 20)), "bounds preserved after rotation");
    CHECK(near([V boundsRotation], 0, 1e-6), "boundsRotation preserved");

    [V setFrameRotation: -450];
    CHECK(near([V frameRotation], -90, 1e-6), "-450 normalizes to -90");
    [V setFrameRotation: -90];
    CHECK(near([V frameRotation], -90, 1e-6), "-90 stays -90");
    [V setFrameRotation: 360];
    CHECK(near([V frameRotation], 0, 1e-6), "360 normalizes to 0");

    // 90 degrees exact
    [V setFrameRotation: 90];
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(100, 50), 1e-6), "90 (0,0)");
    CHECK(nearPt([V convertPoint: NSMakePoint(40, 0) toView: S], NSMakePoint(100, 90), 1e-6), "90 (40,0)");
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 20) toView: S], NSMakePoint(80, 50), 1e-6), "90 (0,20)");
    CHECK(nearPt([V convertPoint: NSMakePoint(40, 20) toView: S], NSMakePoint(80, 90), 1e-6), "90 (40,20)");
    CHECK(nearRc([V convertRect: [V bounds] toView: S], NSMakeRect(80, 50, 20, 40), 1e-6), "90 convertRect");
    CHECK(nearSz([V convertSize: NSMakeSize(10, 0) toView: S], NSMakeSize(0, 10), 1e-6), "90 convertSize (10,0)");
    CHECK(nearSz([V convertSize: NSMakeSize(0, 10) toView: S], NSMakeSize(10, 0), 1e-6), "90 convertSize (0,10)");
    CHECK([S hitTest: NSMakePoint(90, 70)] == V, "90 hitTest center");
    CHECK([S hitTest: NSMakePoint(120, 60)] == S, "90 hitTest outside");

    // 30 degrees geometry, negative size convertRect, hitTest corners/edges, visibleRect
    [V setFrame: NSMakeRect(100, 100, 40, 20)];
    [V setFrameRotation: 30];
    const CGFloat c = cos(30.0 * M_PI / 180.0), s = 0.5;
    CHECK(nearRc([V convertRect: [V bounds] toView: S],
                 NSMakeRect(90, 100, 40 * c + 10, 20 + 20 * c), 1e-3),
          "30 convertRect to S");
    CHECK(nearRc([V convertRect: NSMakeRect(100, 100, 10, 10) fromView: S],
                 NSMakeRect(0, -5, 10 * c + 5, 5 + 10 * c), 1e-3),
          "30 inverse convertRect from S");
    CHECK(nearRc([V convertRect: NSMakeRect(10, 5, -10, -5) toView: S],
                 [V convertRect: NSMakeRect(0, 0, 10, 5) toView: S], 1e-3),
          "30 convertRect negative width/height");
    CHECK(nearSz([V convertSize: NSMakeSize(10, 5) toView: S],
                 NSMakeSize(fabs(10 * c - 5 * s), fabs(10 * s + 5 * c)), 1e-3),
          "30 convertSize unflipped");
    CHECK(nearRc([V visibleRect], NSMakeRect(0, 0, 40, 20), 1e-3), "30 visibleRect inside superview");

    // hitTest: bounding box corners outside V, and near-edge inside/outside
    CHECK([S hitTest: NSMakePoint(91, 101)] == S, "30 hitTest bbox bottom-left corner outside");
    CHECK([S hitTest: NSMakePoint(133, 101)] == S, "30 hitTest bbox bottom-right corner outside");
    CHECK([S hitTest: NSMakePoint(100 + 20 * c - s, 100 + 20 * s + c)] == V, "30 hitTest inside bottom edge");
    CHECK([S hitTest: NSMakePoint(100 + 20 * c + s, 100 + 20 * s - c)] == S, "30 hitTest outside bottom edge");

    // Flipped child convertSize at 30 deg
    FlipView *FV = [[[FlipView alloc] initWithFrame: NSMakeRect(100, 100, 40, 20)] autorelease];
    FV->flipped = YES;
    [S addSubview: FV];
    [FV setFrameRotation: 30];
    CHECK(nearSz([FV convertSize: NSMakeSize(10, 5) toView: S],
                 NSMakeSize(fabs(10 * c + 5 * s), fabs(10 * s - 5 * c)), 1e-3),
          "30 convertSize flipped child");

    // Overhanging visibleRect
    NSView *V2 = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 40, 20)] autorelease];
    [S addSubview: V2];
    [V2 setFrameRotation: 90];
    CHECK(nearRc([V2 visibleRect], NSMakeRect(0, 0, 40, 10), 1e-3), "90 overhanging visibleRect");

    // Reset 90 -> 0 returns exact never-rotated results
    [V setFrame: NSMakeRect(100, 50, 40, 20)];
    [V setFrameRotation: 90];
    [V setFrameRotation: 0];
    CHECK(nearPt([V convertPoint: NSMakePoint(40, 20) toView: S], NSMakePoint(140, 70), 1e-6), "reset 0 point");
    CHECK(nearSz([V convertSize: NSMakeSize(10, 5) toView: S], NSMakeSize(10, 5), 1e-6), "reset 0 size");
    CHECK(nearRc([V convertRect: [V bounds] toView: S], NSMakeRect(100, 50, 40, 20), 1e-6), "reset 0 rect");
    CHECK([S hitTest: NSMakePoint(120, 60)] == V, "reset 0 hitTest inside");
    CHECK([S hitTest: NSMakePoint(90, 70)] == S, "reset 0 hitTest outside");
    CHECK(nearRc([V visibleRect], NSMakeRect(0, 0, 40, 20), 1e-6), "reset 0 visibleRect");
}

static void testNestedRotatedViews(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSView *A = [[[NSView alloc] initWithFrame: NSMakeRect(50, 50, 100, 100)] autorelease];
    NSView *B = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 30, 10)] autorelease];
    [S addSubview: A];
    [A addSubview: B];
    [A setFrameRotation: 90];
    [B setFrameRotation: 90];

    CHECK(nearPt([B convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(30, 60), 1e-6), "nested (0,0)");
    CHECK(nearPt([B convertPoint: NSMakePoint(30, 0) toView: S], NSMakePoint(0, 60), 1e-6), "nested (30,0)");
    CHECK(nearPt([B convertPoint: NSMakePoint(0, 10) toView: S], NSMakePoint(30, 50), 1e-6), "nested (0,10)");
    CHECK(nearPt([B convertPoint: NSMakePoint(30, 10) toView: S], NSMakePoint(0, 50), 1e-6), "nested (30,10)");
    CHECK(nearRc([B convertRect: [B bounds] toView: S], NSMakeRect(0, 50, 30, 10), 1e-6), "nested convertRect");
}

static void testNotificationsAndNeedsDisplay(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 40, 20)] autorelease];
    [S addSubview: V];
    [S setNeedsDisplay: NO];
    [V setNeedsDisplay: NO];

    NotifCounter *counter = [[[NotifCounter alloc] init] autorelease];
    [[NSNotificationCenter defaultCenter] addObserver: counter
                                             selector: @selector(onFrameChanged:)
                                                 name: NSViewFrameDidChangeNotification
                                               object: V];

    [V setFrameRotation: 0];
    CHECK(counter->count == 0, "0->0 posts 0 notifications");
    CHECK(![V needsDisplay] && ![S needsDisplay], "0->0 does not mark needsDisplay");

    [V setFrameRotation: 90];
    CHECK(counter->count == 1, "0->90 posts 1 notification");
    CHECK(![V needsDisplay] && ![S needsDisplay], "0->90 does not mark needsDisplay");

    [V setFrameRotation: 90];
    CHECK(counter->count == 2, "90->90 posts 1 notification");
    CHECK(![V needsDisplay] && ![S needsDisplay], "90->90 does not mark needsDisplay");

    [V setFrameRotation: 0];
    CHECK(counter->count == 3, "90->0 posts 1 notification");
    CHECK(![V needsDisplay] && ![S needsDisplay], "90->0 does not mark needsDisplay");

    [V setPostsFrameChangedNotifications: NO];
    [V setFrameRotation: 90];
    CHECK(counter->count == 3, "disabled notifications posts 0");

    [[NSNotificationCenter defaultCenter] removeObserver: counter];
}

static void testCacheDisplayAndAncestorClip(void) {
    // C: rotated red patch at 90 degrees
    FillView *S = [[[FillView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    S->color = [NSColor whiteColor];
    S->fillWholeBounds = YES;

    FillView *V = [[[FillView alloc] initWithFrame: NSMakeRect(100, 50, 40, 20)] autorelease];
    V->color = [NSColor redColor];
    V->fillRect = NSMakeRect(0, 0, 10, 5);
    [S addSubview: V];
    [V setFrameRotation: 90];

    NSBitmapImageRep *bm = makeBitmap(200, 200);
    [S cacheDisplayInRect: [S bounds] toBitmapImageRep: bm];
    // R90((0,0,10,5)) + (100,50) = x 95..100, y 50..60; bitmap y is top-down
    CHECK(isRedPixel(bm, 97, 144), "cacheDisplay 90 deg red patch at S(97,55)");
    CHECK(isWhitePixel(bm, 105, 147), "cacheDisplay 90 deg unrotated spot stays white at S(105,52)");

    // D: rotated child filled at 30 degrees, clipped by ancestor S2
    FillView *Sclip = [[[FillView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    Sclip->color = [NSColor whiteColor];
    Sclip->fillWholeBounds = YES;

    FillView *S2 = [[[FillView alloc] initWithFrame: NSMakeRect(50, 50, 100, 100)] autorelease];
    S2->color = [NSColor whiteColor];
    S2->fillWholeBounds = YES;
    [S2 setClipsToBounds: YES];
    [Sclip addSubview: S2];

    FillView *V30 = [[[FillView alloc] initWithFrame: NSMakeRect(5, 10, 40, 20)] autorelease];
    V30->color = [NSColor redColor];
    V30->fillWholeBounds = YES;
    [S2 addSubview: V30];
    [V30 setFrameRotation: 30];

    NSBitmapImageRep *bm2 = makeBitmap(200, 200);
    [Sclip cacheDisplayInRect: [Sclip bounds] toBitmapImageRep: bm2];
    // Local (2,18) -> S(47.73,76.59) -> pixel (48,123) outside S2 left edge (x=50): clipped white
    // Local (15,10) -> S(62.99,76.16) -> pixel (63,124) inside S2 and V30: red
    CHECK(isWhitePixel(bm2, 48, 123), "cacheDisplay 30 deg overhang clipped outside S2");
    CHECK(isRedPixel(bm2, 63, 124), "cacheDisplay 30 deg interior inside S2 is red");
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    testFlipPairsAndLayers();
    test90And30Geometry();
    testNestedRotatedViews();
    testNotificationsAndNeedsDisplay();
    testCacheDisplayAndAncestorClip();

    [pool release];
    if (failures == 0) {
        printf("PASS appkit-view-frame-rotation\n");
        return 0;
    }
    fprintf(stderr, "FAILED %d check(s)\n", failures);
    return 1;
}
