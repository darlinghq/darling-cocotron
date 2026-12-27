// CFLAGS: -framework AppKit -framework Foundation
// -[NSBezierPath bounds] and CGPathGetPathBoundingBox give the box of what is drawn, without the control points of the
// curves; -controlPointBounds and CGPathGetBoundingBox include them. The numbers are those of macOS 26.7.3.
// Usage: appkit-path-exact-box
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expectBox(CGRect r, double x, double y, double w, double h, const char *what) {
    BOOL ok = fabs(r.origin.x - x) < 1e-4 && fabs(r.origin.y - y) < 1e-4 && fabs(r.size.width - w) < 1e-4 &&
              fabs(r.size.height - h) < 1e-4;
    printf("%s %s (%g, %g, %g, %g)\n", ok ? "ok  " : "FAIL", what, r.origin.x, r.origin.y, r.size.width, r.size.height);
    failures += !ok;
}

int main(void) {
    @autoreleasepool {
        NSBezierPath *b = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(10, 8, 20, 12)];
        expectBox(b.bounds, 10, 8, 20, 12, "oval");
        b = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(30, 20, -20, -12)];
        expectBox(b.bounds, 10, 8, 20, 12, "oval of negative size");
        BOOL empty = [NSBezierPath bezierPathWithOvalInRect:CGRectNull].elementCount == 0;
        printf("%s oval of the null rectangle\n", empty ? "ok  " : "FAIL");
        failures += !empty;

        b = [NSBezierPath bezierPath];
        [b moveToPoint:NSMakePoint(0, 0)];
        [b curveToPoint:NSMakePoint(10, 0) controlPoint1:NSMakePoint(0, 40) controlPoint2:NSMakePoint(10, 40)];
        expectBox(b.bounds, 0, 0, 10, 30, "arch");
        expectBox(b.controlPointBounds, 0, 0, 10, 40, "arch with control points");
        [b moveToPoint:NSMakePoint(100, 100)];
        expectBox(b.bounds, 0, 0, 100, 100, "arch, then a move");

        b = [NSBezierPath bezierPath];
        [b moveToPoint:NSMakePoint(0, 0)];
        [b curveToPoint:NSMakePoint(10, 5) controlPoint1:NSMakePoint(30, -20) controlPoint2:NSMakePoint(-20, 25)];
        expectBox(b.bounds, 0, -5.25217091183, 10, 15.5043418237, "a curve with two turns");

        b = [NSBezierPath bezierPath];
        [b moveToPoint:NSMakePoint(3, 4)];
        expectBox(b.bounds, 3, 4, 0, 0, "only a move");

        // rounding must not add a pixel to the ovals of whole numbers (macOS: to 41 of these)
        int larger = 0;
        for (int o = 0; o < 60; o++)
            for (int s = 1; s < 60; s++) {
                NSRect r = NSMakeRect(o, o, s, s);
                larger += !NSEqualRects(NSIntegralRect([NSBezierPath bezierPathWithOvalInRect:r].bounds), r);
            }
        // the number is for a 64-bit CGFloat: float rounding pushes many more boxes out
        BOOL tooMany = sizeof(CGFloat) == sizeof(double) && larger > 41;
        printf("%s ovals that need another pixel: %d\n", tooMany ? "FAIL" : "ok  ", larger);
        failures += tooMany;

        CGMutablePathRef p = CGPathCreateMutable();
        CGPathAddRect(p, NULL, CGRectNull);
        BOOL nullRect = CGRectIsNull(CGPathGetPathBoundingBox(p));
        printf("%s CGPath: null rectangle\n", nullRect ? "ok  " : "FAIL");
        failures += !nullRect;
        CGPathRelease(p);

        // a path that begins at the origin
        p = CGPathCreateMutable();
        CGPathMoveToPoint(p, NULL, 0, 0);
        CGPathAddLineToPoint(p, NULL, 10, 0);
        CGPathAddLineToPoint(p, NULL, 10, 10);
        CGPathCloseSubpath(p);
        b = [NSBezierPath bezierPathWithCGPath:p];
        expectBox(b.bounds, 0, 0, 10, 10, "a triangle from a CGPath");
        BOOL inside = [b elementAtIndex:0] == NSBezierPathElementMoveTo && [b containsPoint:NSMakePoint(8, 2)];
        printf("%s it begins with a move and has an inside\n", inside ? "ok  " : "FAIL");
        failures += !inside;
        CGPathRelease(p);

        p = CGPathCreateMutable();
        BOOL null = CGRectIsNull(CGPathGetPathBoundingBox(p)) && CGRectIsNull(CGPathGetPathBoundingBox(NULL));
        printf("%s CGPath: empty and NULL\n", null ? "ok  " : "FAIL");
        failures += !null;
        CGPathMoveToPoint(p, NULL, 3, 4);
        CGPathAddCurveToPoint(p, NULL, 3, 44, 13, 44, 13, 4);
        expectBox(CGPathGetPathBoundingBox(p), 3, 4, 10, 30, "CGPath: arch");
        expectBox(CGPathGetBoundingBox(p), 3, 4, 10, 40, "CGPath: arch with control points");
        CGPathRelease(p);

        p = CGPathCreateMutable();
        CGPathMoveToPoint(p, NULL, 0, 0);
        CGPathAddQuadCurveToPoint(p, NULL, 5, 20, 10, 0);
        expectBox(CGPathGetPathBoundingBox(p), 0, 0, 10, 10, "CGPath: one control point");
        CGPathRelease(p);

        // the curve after the close begins at (0, 0), not at (20, 0)
        p = CGPathCreateMutable();
        CGPathMoveToPoint(p, NULL, 0, 0);
        CGPathAddLineToPoint(p, NULL, 20, 0);
        CGPathCloseSubpath(p);
        CGPathAddCurveToPoint(p, NULL, 0, 40, 10, 40, 10, 0);
        expectBox(CGPathGetPathBoundingBox(p), 0, 0, 20, 30, "CGPath: a curve after a close");
        CGPathRelease(p);
    }
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
