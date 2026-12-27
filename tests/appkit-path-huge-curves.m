// CFLAGS: -framework AppKit -framework Foundation
// The point test and -bezierPathByFlatteningPath cut curves into lines. That has to end for huge curves and for points
// that are not finite, too. The answers are those of macOS 26.7.3.
// Usage: appkit-path-huge-curves
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static BOOL inside(double cx, double cy, double ex, double x, double y) {
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, 0, 0);
    CGPathAddCurveToPoint(p, NULL, cx, cy, ex, cy, ex, 0);
    CGPathCloseSubpath(p);
    BOOL winding = CGPathContainsPoint(p, NULL, CGPointMake(x, y), false);
    BOOL evenOdd = CGPathContainsPoint(p, NULL, CGPointMake(x, y), true);
    CGPathRelease(p);
    expect(winding == evenOdd, "both rules agree");
    return winding;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(30); // a failure hangs
    @autoreleasepool {
        expect(!inside(NAN, 10, 10, 1, 1), "control points with an x that is not a number");
        expect(!inside(0, NAN, 10, 1, 1), "control points with a y that is not a number");
        expect(!inside(0, INFINITY, 10, 1, 1), "control points at infinity");

        const double sizes[] = { 10, 1e6, 1e9, 1e15, 1e30 };
        for (int i = 0; i < 5; i++) {
            double m = sizes[i];
            printf("size %g\n", m);
            // the curve is 0.75 * m high
            expect(inside(0, m, m, m / 2, m * 0.74) && !inside(0, m, m, m / 2, m * 0.76), "CGPathContainsPoint");
            NSBezierPath *b = [NSBezierPath bezierPath];
            [b moveToPoint:NSMakePoint(0, 0)];
            [b curveToPoint:NSMakePoint(m, 0) controlPoint1:NSMakePoint(0, m) controlPoint2:NSMakePoint(m, m)];
            expect([b containsPoint:NSMakePoint(m / 2, m * 0.7)] && ![b containsPoint:NSMakePoint(m / 2, m * 0.8)], "-containsPoint:");
            NSBezierPath *flat = b.bezierPathByFlatteningPath;
            NSRect box = flat.controlPointBounds;
            printf("     %ld elements\n", (long)flat.elementCount);
            expect(flat.elementCount > 3 && flat.elementCount <= 131073 && fabs(box.size.height / m - 0.75) < 0.02 &&
                       fabs(box.size.width / m - 1) < 1e-6, "-bezierPathByFlatteningPath");
        }
    }
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
