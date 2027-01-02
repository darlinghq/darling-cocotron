// NSView frameCenterRotation, setFrameCenterRotation:, isRotatedFromBase, and
// isRotatedOrScaledFromBase (macOS 26.1, P26 Blocks 3, 5, 10).
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

static BOOL near(CGFloat a, CGFloat b, CGFloat tol) {
    return fabs(a - b) <= tol;
}

@interface FlippedC3View : NSView
@end
@implementation FlippedC3View
- (BOOL) isFlipped { return YES; }
@end

@interface C3Observer : NSObject {
@public
    int frameCount;
    int boundsCount;
}
@end
@implementation C3Observer
- (void) onFrame: (NSNotification *) n { frameCount++; }
- (void) onBounds: (NSNotification *) n { boundsCount++; }
@end

static void testFrameCenterRotation(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(100, 100, 40, 20)] autorelease];
    [S addSubview: V];

    CHECK(near([V frameCenterRotation], 0.0, 1e-6), "initial frameCenterRotation is 0");

    // 0 -> 90: center (120, 110) stays fixed, origin moves to (130, 90)
    [V setFrameCenterRotation: 90.0];
    CHECK(near([V frameRotation], 90.0, 1e-6) && near([V frameCenterRotation], 90.0, 1e-6),
          "90 deg updates both frameRotation and frameCenterRotation");
    CHECK(near([V frame].origin.x, 130.0, 1e-3) && near([V frame].origin.y, 90.0, 1e-3) &&
          near([V frame].size.width, 40.0, 1e-3) && near([V frame].size.height, 20.0, 1e-3),
          "90 deg frame origin == (130, 90)");
    NSPoint c90 = [V convertPoint: NSMakePoint(20, 10) toView: S];
    CHECK(near(c90.x, 120.0, 1e-3) && near(c90.y, 110.0, 1e-3), "visual center preserved at 90 deg");

    // 90 -> 30: origin moves to (107.6795, 91.3397)
    [V setFrameCenterRotation: 30.0];
    CHECK(near([V frame].origin.x, 107.6795, 1e-3) && near([V frame].origin.y, 91.3397, 1e-3),
          "30 deg frame origin == (107.6795, 91.3397)");
    NSPoint c30 = [V convertPoint: NSMakePoint(20, 10) toView: S];
    CHECK(near(c30.x, 120.0, 1e-3) && near(c30.y, 110.0, 1e-3), "visual center preserved at 30 deg");

    // Resize to (60, 40), then rotate to -90 around new center (123.6603, 123.6603)
    [V setFrameSize: NSMakeSize(60, 40)];
    CHECK(near([V frame].origin.x, 107.6795, 1e-3) && near([V frame].origin.y, 91.3397, 1e-3) &&
          near([V frameCenterRotation], 30.0, 1e-6), "setFrameSize keeps origin and rotation");
    [V setFrameCenterRotation: -90.0];
    CHECK(near([V frame].origin.x, 103.6603, 1e-3) && near([V frame].origin.y, 153.6603, 1e-3),
          "-90 deg after resize origin == (103.6603, 153.6603)");
    NSPoint cNeg90 = [V convertPoint: NSMakePoint(30, 20) toView: S];
    CHECK(near(cNeg90.x, 123.6603, 1e-3) && near(cNeg90.y, 123.6603, 1e-3),
          "visual center preserved after resize + -90 deg");

    // setFrameRotation: is reflected in frameCenterRotation getter
    [V setFrameRotation: 45.0];
    CHECK(near([V frameCenterRotation], 45.0, 1e-6), "frameCenterRotation reflects setFrameRotation:");

    // Reset non-zero -> 360 (0) preserves center and resets rotation
    NSPoint centerBeforeReset = [V convertPoint: NSMakePoint(30, 20) toView: S];
    [V setFrameCenterRotation: 360.0];
    CHECK(near([V frameRotation], 0.0, 1e-6) && near([V frameCenterRotation], 0.0, 1e-6),
          "360 deg resets rotation to 0");
    NSPoint centerAfterReset = [V convertPoint: NSMakePoint(30, 20) toView: S];
    CHECK(near(centerAfterReset.x, centerBeforeReset.x, 1e-3) &&
          near(centerAfterReset.y, centerBeforeReset.y, 1e-3),
          "360 deg reset preserves visual center");

    // Flipped superview + flipped view uses the same pivot formula
    FlippedC3View *FS = [[[FlippedC3View alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
    FlippedC3View *FV = [[[FlippedC3View alloc] initWithFrame: NSMakeRect(100, 100, 40, 20)] autorelease];
    [FS addSubview: FV];
    [FV setFrameCenterRotation: 90.0];
    CHECK(near([FV frame].origin.x, 130.0, 1e-3) && near([FV frame].origin.y, 90.0, 1e-3),
          "flipped superview+view 90 deg origin == (130, 90)");
}

static void testNotificationsAndNeedsDisplay(void) {
    NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(50, 50, 40, 20)] autorelease];
    [S addSubview: V];
    [S setNeedsDisplay: NO];
    [V setNeedsDisplay: NO];

    C3Observer *obs = [[[C3Observer alloc] init] autorelease];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver: obs selector: @selector(onFrame:) name: NSViewFrameDidChangeNotification object: V];
    [nc addObserver: obs selector: @selector(onBounds:) name: NSViewBoundsDidChangeNotification object: V];

    // 0 -> 0 posts 0
    [V setFrameCenterRotation: 0.0];
    CHECK(obs->frameCount == 0 && obs->boundsCount == 0, "0 -> 0 posts 0 notifications");

    // 0 -> 30 posts 2 frame (origin + rotation), 0 bounds
    [V setFrameCenterRotation: 30.0];
    CHECK(obs->frameCount == 2 && obs->boundsCount == 0, "0 -> 30 posts 2 frame notifications");

    // 30 -> 30 posts 1 frame (rotation only), 0 bounds, does not move origin or mark needsDisplay
    [S setNeedsDisplay: NO];
    [V setNeedsDisplay: NO];
    NSPoint originAt30 = [V frame].origin;
    obs->frameCount = 0;
    [V setFrameCenterRotation: 30.0];
    CHECK(obs->frameCount == 1 && obs->boundsCount == 0, "30 -> 30 posts 1 frame notification");
    CHECK(NSEqualPoints([V frame].origin, originAt30), "30 -> 30 does not drift origin");
    CHECK(![V needsDisplay] && ![S needsDisplay], "30 -> 30 does not mark needsDisplay");

    [nc removeObserver: obs];
}

static void testIsRotatedFromBase(void) {
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)] autorelease];
    FlippedC3View *mid = [[[FlippedC3View alloc] initWithFrame: NSMakeRect(10, 10, 100, 100)] autorelease];
    NSView *leaf = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 40, 20)] autorelease];
    [root addSubview: mid];
    [mid addSubview: leaf];

    // Flipped-only is neither rotated nor scaled
    CHECK(![root isRotatedFromBase] && ![mid isRotatedFromBase] && ![leaf isRotatedFromBase],
          "never rotated is NO");
    CHECK(![root isRotatedOrScaledFromBase] && ![mid isRotatedOrScaledFromBase] && ![leaf isRotatedOrScaledFromBase],
          "flipped-only is not rotated or scaled");

    // Rotate mid: mid & leaf YES, root NO
    [mid setFrameRotation: 30.0];
    CHECK(![root isRotatedFromBase] && [mid isRotatedFromBase] && [leaf isRotatedFromBase],
          "rotation inherited by descendants only");
    CHECK(![root isRotatedOrScaledFromBase] && [mid isRotatedOrScaledFromBase] && [leaf isRotatedOrScaledFromBase],
          "isRotatedOrScaledFromBase YES when rotated");

    // Later-added child inherits; removed child resets
    NSView *late = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [mid addSubview: late];
    CHECK([late isRotatedFromBase], "later-added child inherits rotation");
    [late removeFromSuperview];
    CHECK(![late isRotatedFromBase], "removed child is no longer rotated");

    // Reset via 360 -> 0 is live (not sticky)
    [mid setFrameRotation: 360.0];
    CHECK(![mid isRotatedFromBase] && ![leaf isRotatedFromBase], "360 -> 0 resets isRotatedFromBase");

    // Scaled bounds only: isRotatedFromBase NO, isRotatedOrScaledFromBase YES
    [mid setBoundsSize: NSMakeSize(50, 50)];
    CHECK(![mid isRotatedFromBase] && ![leaf isRotatedFromBase], "scaled-only isRotatedFromBase NO");
    CHECK(![root isRotatedOrScaledFromBase] && [mid isRotatedOrScaledFromBase] && [leaf isRotatedOrScaledFromBase],
          "scaled-only isRotatedOrScaledFromBase YES for self and descendants");
    [mid setBoundsSize: NSMakeSize(100, 100)];
    CHECK(![mid isRotatedOrScaledFromBase] && ![leaf isRotatedOrScaledFromBase],
          "resetting bounds scale clears isRotatedOrScaledFromBase");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testFrameCenterRotation();
        testNotificationsAndNeedsDisplay();
        testIsRotatedFromBase();
    }
    printf(failures ? "FAIL appkit-view-rotation-center-and-base\n"
                    : "PASS appkit-view-rotation-center-and-base\n");
    return failures != 0;
}
