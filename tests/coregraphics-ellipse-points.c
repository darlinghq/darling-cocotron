// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// The points of an ellipse, in the order macOS 26.7.3 has them: from the right end towards increasing y. A program that
// dashes, trims or animates an ellipse depends on where it starts. A context adds nothing for the null rectangle, a path
// adds it.
// Usage: coregraphics-ellipse-points
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

typedef struct {
    int elements, coordinates;
    CGPathElementType type[16];
    double c[64];
} Points;

static void collect(void *info, const CGPathElement *e) {
    static const int points[] = { 1, 1, 2, 3, 0 };
    Points *p = info;
    if (p->elements == 16)
        return;
    p->type[p->elements++] = e->type;
    for (int i = 0; i < points[e->type]; i++) {
        p->c[p->coordinates++] = e->points[i].x;
        p->c[p->coordinates++] = e->points[i].y;
    }
}

static int failures;

static void expect(const char *name, CGPathRef path, const CGAffineTransform *m) {
    // the ellipse in (10, 8, 20, 12); the control points are 0.5522847498 of a radius away
    static const double want[26] = {
        30, 14, 30, 17.3137084988, 25.522847498, 20, 20, 20, 14.477152502, 20, 10, 17.3137084988, 10, 14,
        10, 10.6862915012, 14.477152502, 8, 20, 8, 25.522847498, 8, 30, 10.6862915012, 30, 14,
    };
    const double tolerance = sizeof(CGFloat) == sizeof(float) ? 1e-5 : 1e-8;
    static const CGPathElementType types[6] = { kCGPathElementMoveToPoint, kCGPathElementAddCurveToPoint, kCGPathElementAddCurveToPoint,
        kCGPathElementAddCurveToPoint, kCGPathElementAddCurveToPoint, kCGPathElementCloseSubpath };
    Points got = { 0 };
    CGPathApply(path, &got, collect);
    int ok = got.elements == 6 && got.coordinates == 26;
    for (int i = 0; ok && i < 6; i++)
        ok = got.type[i] == types[i];
    for (int i = 0; ok && i < 26; i += 2) {
        CGPoint p = CGPointMake(want[i], want[i + 1]);
        if (m)
            p = CGPointApplyAffineTransform(p, *m);
        ok = fabs(got.c[i] - p.x) < tolerance && fabs(got.c[i + 1] - p.y) < tolerance;
    }
    printf("%s %s: %d elements, starts at (%g, %g), first control point (%.10g, %.10g)\n", ok ? "ok  " : "FAIL", name, got.elements,
           got.c[0], got.c[1], got.c[2], got.c[3]);
    failures += !ok;
}

static CGContextRef context(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 64, 64, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return c;
}

static void expectNothing(const char *name, CGContextRef c) {
    CGPathRef path = c ? CGContextCopyPath(c) : NULL;
    int ok = c != NULL && (path == NULL || CGPathIsEmpty(path));
    printf("%s %s adds nothing for the null rectangle\n", ok ? "ok  " : "FAIL", name);
    failures += !ok;
    CGPathRelease(path);
    CGContextRelease(c);
}

int main(void) {
    const CGRect rect = { { 10, 8 }, { 20, 12 } };
    const CGAffineTransform moved = { 2, 0, 0, -1, 5, 40 };

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddEllipseInRect(path, NULL, rect);
    expect("CGPathAddEllipseInRect", path, NULL);
    CGPoint at = CGPathGetCurrentPoint(path);
    int ok = at.x == 30 && at.y == 14;
    printf("%s current point (%g, %g)\n", ok ? "ok  " : "FAIL", at.x, at.y);
    failures += !ok;
    CGPathRelease(path);

    path = CGPathCreateMutable();
    CGPathAddEllipseInRect(path, &moved, rect);
    expect("CGPathAddEllipseInRect, transformed", path, &moved);
    CGPathRelease(path);

    CGPathRef made = CGPathCreateWithEllipseInRect(rect, NULL);
    expect("CGPathCreateWithEllipseInRect", made, NULL);
    CGPathRelease(made);

    CGContextRef c = context();
    CGContextAddEllipseInRect(c, rect);
    made = CGContextCopyPath(c);
    expect("CGContextAddEllipseInRect", made, NULL);
    CGPathRelease(made);
    CGContextRelease(c);

    c = context();
    CGContextAddEllipseInRect(c, CGRectNull);
    expectNothing("CGContextAddEllipseInRect", c);
    c = context();
    CGContextAddRect(c, CGRectNull);
    expectNothing("CGContextAddRect", c);

    // a path does add it
    path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectNull);
    CGPathAddEllipseInRect(path, NULL, CGRectNull);
    Points null = { 0 };
    CGPathApply(path, &null, collect);
    CGPathRelease(path);
    ok = null.elements == 11;
    printf("%s CGPathAddRect and CGPathAddEllipseInRect add the null rectangle: %d elements\n", ok ? "ok  " : "FAIL", null.elements);
    failures += !ok;

    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
