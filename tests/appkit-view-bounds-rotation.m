// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// Regression tests for -[NSView setBoundsRotation:] and -[NSView rotateByAngle:]:
// bounds AABB and corner conversions at 90/30 deg with zero and non-zero bounds origin,
// post-rotation setBoundsOrigin:/setBoundsSize:/setFrameSize:, anisotropic rotateByAngle:,
// notifications, needsDisplay, isRotatedFromBase, and cacheDisplayInRect:. No ARC.

#import <AppKit/AppKit.h>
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
static BOOL nearRc(NSRect a, NSRect b, CGFloat tol) {
    return near(a.origin.x, b.origin.x, tol) && near(a.origin.y, b.origin.y, tol) &&
           near(a.size.width, b.size.width, tol) && near(a.size.height, b.size.height, tol);
}

@interface BoundsFillView : NSView {
  @public
    NSColor *color;
    NSRect fillRect;
    BOOL fillWholeBounds;
}
@end
@implementation BoundsFillView
- (void) drawRect: (NSRect) rect {
    (void) rect;
    [color set];
    NSRectFill(fillWholeBounds ? [self bounds] : fillRect);
}
@end

@interface BoundsNotifObserver : NSObject {
  @public
    int boundsCount;
    int frameCount;
}
@end
@implementation BoundsNotifObserver
- (void) onBounds: (NSNotification *) n { (void) n; boundsCount++; }
- (void) onFrame: (NSNotification *) n { (void) n; frameCount++; }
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

static void testZeroOriginRotation(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(100, 100, 40, 20)] autorelease];
    [S addSubview: V];

    [V setBoundsRotation: 90.0];
    CHECK(NSEqualRects([V frame], NSMakeRect(100, 100, 40, 20)), "90 preserves frame");
    CHECK(near([V frameRotation], 0.0, 1e-6), "90 preserves frameRotation");
    CHECK(near([V boundsRotation], 90.0, 1e-6), "90 boundsRotation");
    CHECK(nearRc([V bounds], NSMakeRect(0, -40, 20, 40), 1e-4), "90 bounds == (0,-40,20,40)");
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(100, 100), 1e-4), "90 (0,0)->(100,100)");
    CHECK(nearPt([V convertPoint: NSMakePoint(0, -40) toView: S], NSMakePoint(140, 100), 1e-4), "90 (0,-40)->(140,100)");
    CHECK(nearPt([V convertPoint: NSMakePoint(20, 0) toView: S], NSMakePoint(100, 120), 1e-4), "90 (20,0)->(100,120)");
    CHECK(nearPt([V convertPoint: NSMakePoint(20, -40) toView: S], NSMakePoint(140, 120), 1e-4), "90 (20,-40)->(140,120)");

    [V setBoundsRotation: 30.0];
    CHECK(near([V boundsRotation], 30.0, 1e-6), "30 boundsRotation");
    CHECK(nearRc([V bounds], NSMakeRect(0, -20, 44.6410, 37.3205), 1e-3), "30 bounds AABB");
    const CGFloat c = cos(30.0 * M_PI / 180.0);
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(100, 100), 1e-3), "30 (0,0)");
    CHECK(nearPt([V convertPoint: NSMakePoint(40 * c, -20) toView: S], NSMakePoint(140, 100), 1e-3), "30 BR corner");
    CHECK(nearPt([V convertPoint: NSMakePoint(10, 20 * c) toView: S], NSMakePoint(100, 120), 1e-3), "30 TL corner");
    CHECK(nearPt([V convertPoint: NSMakePoint(40 * c + 10, 20 * c - 20) toView: S], NSMakePoint(140, 120), 1e-3), "30 TR corner");
}

static void testNonZeroOriginAndPostMutation(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(100, 100, 40, 20)] autorelease];
    [S addSubview: V];

    [V setBoundsOrigin: NSMakePoint(10, 20)];
    [V setBoundsRotation: 90.0];
    CHECK(nearRc([V bounds], NSMakeRect(20, -50, 20, 40), 1e-3), "origin=(10,20) at 90 bounds");
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(90, 80), 1e-3), "origin=(10,20) at 90 local (0,0)->(90,80)");

    [V setBoundsRotation: 30.0];
    CHECK(nearRc([V bounds], NSMakeRect(18.6603, -7.6795, 44.6410, 37.3205), 1e-3), "origin=(10,20) at 30 bounds");
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(90, 80), 1e-3), "origin=(10,20) at 30 local (0,0)->(90,80)");

    // Post-rotation setBoundsOrigin:, setBoundsSize:, setFrameSize: preserve boundsRotation
    [V setBoundsRotation: 90.0];
    [V setBounds: NSMakeRect(0, 0, 40, 20)];
    CHECK(near([V boundsRotation], 90.0, 1e-6), "setBounds: keeps boundsRotation");
    CHECK(nearRc([V bounds], NSMakeRect(0, -40, 20, 40), 1e-3), "setBounds: at 90 bounds");
    CHECK(nearPt([V convertPoint: NSMakePoint(10, 0) toView: S], NSMakePoint([V frame].origin.x, [V frame].origin.y + 10), 1e-3),
          "setBounds: at 90 local (10,0)");
    [V setBounds: NSMakeRect(0, 0, 80, 40)];
    CHECK(nearRc([V bounds], NSMakeRect(0, -80, 40, 80), 1e-3), "setBounds: at 90 with half the scale");
    [V setBoundsRotation: 0];
    [V setBounds: NSMakeRect(0, 0, 40, 20)];
    CHECK(near([V boundsRotation], 0.0, 1e-6) && nearRc([V bounds], NSMakeRect(0, 0, 40, 20), 1e-6), "setBounds: without a rotation");
    [V setBoundsRotation: 90.0];

    [V setBoundsOrigin: NSMakePoint(10, 20)];
    CHECK(near([V boundsRotation], 90.0, 1e-6), "post-rotation setBoundsOrigin preserves rotation");
    CHECK(nearRc([V bounds], NSMakeRect(20, -50, 20, 40), 1e-3), "post-rotation setBoundsOrigin recomputes bounds");
    CHECK(nearPt([V convertPoint: NSMakePoint(0, 0) toView: S], NSMakePoint(90, 80), 1e-3), "post-rotation setBoundsOrigin (0,0)->(90,80)");

    [V setBoundsOrigin: NSMakePoint(0, 0)];
    [V setBoundsSize: NSMakeSize(80, 40)];
    CHECK(near([V boundsRotation], 90.0, 1e-6), "post-rotation setBoundsSize preserves rotation");
    CHECK(nearRc([V bounds], NSMakeRect(0, -80, 40, 80), 1e-3), "post-rotation setBoundsSize recomputes bounds");

    [V setFrameSize: NSMakeSize(80, 40)];
    CHECK(near([V boundsRotation], 90.0, 1e-6), "post-rotation setFrameSize preserves rotation");
    CHECK(nearRc([V bounds], NSMakeRect(0, -160, 80, 160), 1e-3), "post-rotation setFrameSize recomputes bounds");

    // Scaled view with _hasBoundsTransform preserves scale in setBoundsOrigin:
    NSView *scaled = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)] autorelease];
    [scaled setBoundsRotation: 0.0];
    [scaled setBoundsSize: NSMakeSize(80, 30)]; // sx = 0.5, sy = 2/3
    [scaled setBoundsOrigin: NSMakePoint(10, 20)];
    CHECK(nearRc([scaled bounds], NSMakeRect(10, 20, 80, 30), 1e-3),
          "scaled setBoundsOrigin with _hasBoundsTransform preserves origin");
}

static void testAnisotropicRotateByAngle(void) {
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)] autorelease];
    [V setBoundsSize: NSMakeSize(80, 30)]; // sx = 0.5, sy = 2/3

    [V rotateByAngle: 30.0];
    CHECK(near([V boundsRotation], 37.5891, 1e-3), "anisotropic rotateByAngle: 30 #1 == 37.5891");

    [V rotateByAngle: 30.0];
    CHECK(near([V boundsRotation], 66.5868, 1e-3), "anisotropic rotateByAngle: 30 #2 == 66.5868");
}

static void testNotificationsNeedsDisplayAndBaseQueries(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(20, 20, 40, 20)] autorelease];
    NSView *C = [[[NSView alloc] initWithFrame: NSMakeRect(5, 5, 10, 10)] autorelease];
    [S addSubview: V];
    [V addSubview: C];
    [S setNeedsDisplay: NO];
    [V setNeedsDisplay: NO];

    BoundsNotifObserver *obs = [[[BoundsNotifObserver alloc] init] autorelease];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver: obs selector: @selector(onBounds:) name: NSViewBoundsDidChangeNotification object: V];
    [nc addObserver: obs selector: @selector(onFrame:) name: NSViewFrameDidChangeNotification object: V];

    [V setBoundsRotation: 0.0];
    CHECK(obs->boundsCount == 1 && obs->frameCount == 0, "setBoundsRotation: 0 posts 1 bounds notif");
    CHECK(![V needsDisplay] && ![S needsDisplay], "setBoundsRotation: 0 keeps needsDisplay NO");

    [V setBoundsRotation: 30.0];
    CHECK(obs->boundsCount == 2, "setBoundsRotation: 30 posts 1 bounds notif");
    CHECK([V isRotatedFromBase] && [C isRotatedFromBase], "isRotatedFromBase YES on self and child");
    CHECK([V isRotatedOrScaledFromBase] && [C isRotatedOrScaledFromBase], "isRotatedOrScaledFromBase YES");

    [V setBoundsRotation: 30.0];
    CHECK(obs->boundsCount == 3, "repeat setBoundsRotation: 30 posts 1 bounds notif");

    [V rotateByAngle: 0.0];
    CHECK(obs->boundsCount == 3, "rotateByAngle: 0 posts 0 notifications");

    [V rotateByAngle: 15.0];
    CHECK(obs->boundsCount == 4, "rotateByAngle: 15 posts 1 bounds notif");
    CHECK(![V needsDisplay] && ![S needsDisplay], "rotateByAngle keeps needsDisplay NO");

    [V setBoundsRotation: 0.0];
    CHECK(![V isRotatedFromBase] && ![C isRotatedFromBase], "reset to 0 clears isRotatedFromBase");
    CHECK(![V isRotatedOrScaledFromBase] && ![C isRotatedOrScaledFromBase], "reset to 0 clears isRotatedOrScaledFromBase");

    [nc removeObserver: obs];
}

static void testCacheDisplayBoundsRotation90(void) {
    BoundsFillView *S = [[[BoundsFillView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    S->color = [NSColor whiteColor];
    S->fillWholeBounds = YES;

    BoundsFillView *V = [[[BoundsFillView alloc] initWithFrame: NSMakeRect(100, 50, 40, 20)] autorelease];
    V->color = [NSColor redColor];
    V->fillRect = NSMakeRect(0, -10, 5, 10);
    [S addSubview: V];
    [V setBoundsRotation: 90.0];

    NSBitmapImageRep *bm = makeBitmap(200, 200);
    [S cacheDisplayInRect: [S bounds] toBitmapImageRep: bm];
    // Local (0,-10,5,10) under R(90) + (100,50) -> S x 100..110, y 50..55; bitmap y = 200 - y
    CHECK(isRedPixel(bm, 105, 147), "cacheDisplay boundsRotation 90 red patch at S(105,52)");
    CHECK(isWhitePixel(bm, 125, 147), "cacheDisplay boundsRotation 90 unpainted part stays white at S(125,52)");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testZeroOriginRotation();
        testNonZeroOriginAndPostMutation();
        testAnisotropicRotateByAngle();
        testNotificationsNeedsDisplayAndBaseQueries();
        testCacheDisplayBoundsRotation90();
    }
    printf(failures ? "FAIL appkit-view-bounds-rotation\n"
                    : "PASS appkit-view-bounds-rotation\n");
    return failures != 0;
}
