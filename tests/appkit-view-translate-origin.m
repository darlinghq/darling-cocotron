// NSView -translateOriginToPoint: shifts the view's coordinate system so that
// the given point in the old coordinates becomes the new (0, 0).
// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

static BOOL near(CGFloat a, CGFloat b, CGFloat tol) { return fabs(a - b) <= tol; }

@interface BoundsNoteSpy : NSObject { @public int count; }
@end
@implementation BoundsNoteSpy
- (void) onBounds: (NSNotification *) n { count++; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSView *S = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)] autorelease];
        NSView *V = [[[NSView alloc] initWithFrame: NSMakeRect(100, 50, 100, 80)] autorelease];
        [S addSubview: V];
        [V setPostsBoundsChangedNotifications: YES];

        BoundsNoteSpy *spy = [[[BoundsNoteSpy alloc] init] autorelease];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver: spy selector: @selector(onBounds:) name: NSViewBoundsDidChangeNotification object: V];

        // Zero translation is a no-op (no notification)
        [V translateOriginToPoint: NSZeroPoint];
        CHECK(NSEqualRects([V bounds], NSMakeRect(0, 0, 100, 80)) && spy->count == 0,
              "translateOriginToPoint: NSZeroPoint is a no-op");

        // Shift (20, 30) to become new (0, 0)
        NSPoint beforeInS = [V convertPoint: NSMakePoint(20, 30) toView: S];
        [V translateOriginToPoint: NSMakePoint(20, 30)];
        CHECK(near([V bounds].origin.x, -20.0, 1e-6) && near([V bounds].origin.y, -30.0, 1e-6) &&
              near([V bounds].size.width, 100.0, 1e-6) && near([V bounds].size.height, 80.0, 1e-6),
              "bounds.origin shifted by (-20, -30)");
        CHECK(NSEqualRects([V frame], NSMakeRect(100, 50, 100, 80)), "frame unchanged");
        NSPoint newOriginInS = [V convertPoint: NSZeroPoint toView: S];
        CHECK(near(newOriginInS.x, beforeInS.x, 1e-6) && near(newOriginInS.y, beforeInS.y, 1e-6),
              "new (0,0) maps to old (20,30) in superview");
        CHECK(spy->count == 1, "posts 1 boundsDidChange notification");

        // Cumulative second translation
        [V translateOriginToPoint: NSMakePoint(-5, 10)];
        CHECK(near([V bounds].origin.x, -15.0, 1e-6) && near([V bounds].origin.y, -40.0, 1e-6),
              "second translation accumulates");
        CHECK(spy->count == 2, "posts second boundsDidChange notification");

        // Scaled bounds: old (10, 10) becomes new (0, 0) in superview coordinates
        NSView *SV = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 100, 100)] autorelease];
        [S addSubview: SV];
        [SV setBoundsSize: NSMakeSize(50, 50)]; // 2x scale
        NSPoint scaledBefore = [SV convertPoint: NSMakePoint(10, 10) toView: S];
        [SV translateOriginToPoint: NSMakePoint(10, 10)];
        NSPoint scaledAfter = [SV convertPoint: NSZeroPoint toView: S];
        CHECK(near(scaledAfter.x, scaledBefore.x, 1e-6) && near(scaledAfter.y, scaledBefore.y, 1e-6),
              "scaled view new (0,0) maps to old (10,10) in superview");

        [nc removeObserver: spy];
    }
    printf(failures ? "FAIL appkit-view-translate-origin\n" : "PASS appkit-view-translate-origin\n");
    return failures != 0;
}
