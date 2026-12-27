// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// A context keeps the path where it was drawn, and a program that asks for it gets it in the user space of that
// moment: the copy, the current point, the bounding box and the point test. Observed on macOS 26.7.3.
// Usage: coregraphics-context-path-space
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(int ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static int near(double a, double b) { return fabs(a - b) < 1e-4; }

static int isPoint(CGPoint p, double x, double y) { return near(p.x, x) && near(p.y, y); }

static int isRect(CGRect r, double x, double y, double w, double h) {
    return isPoint(r.origin, x, y) && near(r.size.width, w) && near(r.size.height, h);
}

typedef struct {
    int points, elements;
    CGPoint first, last;
} Ends;

static void ends(void *info, const CGPathElement *e) {
    static const int counts[] = { 1, 1, 2, 3, 0 };
    Ends *s = info;
    s->elements++;
    for (int i = 0; i < counts[e->type]; i++) {
        if (s->points++ == 0)
            s->first = e->points[i];
        s->last = e->points[i];
    }
}

static int copyRuns(CGContextRef c, int elements, double x0, double y0, double x1, double y1) {
    CGPathRef path = CGContextCopyPath(c);
    Ends s = { 0 };
    if (path)
        CGPathApply(path, &s, ends);
    CGPathRelease(path);
    return s.elements == elements && isPoint(s.first, x0, y0) && isPoint(s.last, x1, y1);
}

static CGContextRef context(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 64, 64, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return c;
}

int main(void) {
    CGContextRef c = context();
    if (c == NULL)
        return 2;
    expect(CGContextCopyPath(c) == NULL, "no path: the copy is NULL");
    expect(CGRectIsNull(CGContextGetPathBoundingBox(c)), "no path: the box is the null rectangle");
    expect(isPoint(CGContextGetPathCurrentPoint(c), 0, 0), "no path: the current point is zero");

    CGContextScaleCTM(c, 2, 3);
    CGContextAddRect(c, CGRectMake(1, 2, 4, 5));
    expect(copyRuns(c, 5, 1, 2, 1, 7), "scaled: copy");
    expect(isPoint(CGContextGetPathCurrentPoint(c), 1, 2), "scaled: the current point of a closed path is its start");
    expect(isRect(CGContextGetPathBoundingBox(c), 1, 2, 4, 5), "scaled: box");
    expect(CGContextPathContainsPoint(c, CGPointMake(4, 6), kCGPathFill), "scaled: a point inside");
    expect(!CGContextPathContainsPoint(c, CGPointMake(6, 6), kCGPathFill), "scaled: a point that is inside only without the scale");

    CGContextTranslateCTM(c, 10, 20);
    expect(copyRuns(c, 5, -9, -18, -9, -13), "moved after drawing: copy");
    expect(isPoint(CGContextGetPathCurrentPoint(c), -9, -18), "moved after drawing: current point");
    expect(isRect(CGContextGetPathBoundingBox(c), -9, -18, 4, 5), "moved after drawing: box");
    expect(CGContextPathContainsPoint(c, CGPointMake(-7, -16), kCGPathFill), "moved after drawing: a point inside");
    expect(!CGContextPathContainsPoint(c, CGPointMake(3, 4), kCGPathFill), "moved after drawing: a point where the path was");

    CGContextSaveGState(c);
    CGContextRotateCTM(c, M_PI_2);
    expect(isRect(CGContextGetPathBoundingBox(c), -18, 5, 5, 4), "turned after drawing: box");
    CGContextRestoreGState(c);
    expect(isRect(CGContextGetPathBoundingBox(c), -9, -18, 4, 5), "restored: box");
    CGContextRelease(c);

    c = context();
    CGContextTranslateCTM(c, 30, 10);
    CGContextRotateCTM(c, M_PI_4);
    CGContextAddRect(c, CGRectMake(0, 0, 10, 10));
    expect(isRect(CGContextGetPathBoundingBox(c), -5, -5, 20, 20), "drawn turned by 45 degrees: the box around the box where it was drawn");
    CGContextRelease(c);

    c = context();
    CGContextAddRect(c, CGRectMake(0, 0, 20, 20));
    CGContextAddRect(c, CGRectMake(5, 5, 10, 10));
    expect(CGContextPathContainsPoint(c, CGPointMake(10, 10), kCGPathFill), "a rectangle in a rectangle: filled");
    expect(!CGContextPathContainsPoint(c, CGPointMake(10, 10), kCGPathEOFill), "a rectangle in a rectangle: a hole with the even-odd rule");
    expect(!CGContextPathContainsPoint(c, CGPointMake(10, 10), kCGPathEOFillStroke), "the same with a stroke");
    expect(isPoint(CGContextGetPathCurrentPoint(c), 5, 5), "the current point is the start of the last closed part");
    CGContextRelease(c);

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(20, 20, 20, 20));
    const CGAffineTransform twice = { 2, 0, 0, 2, 0, 0 };
    expect(CGPathContainsPoint(path, &twice, CGPointMake(15, 15), false), "CGPathContainsPoint transforms the point: inside");
    expect(!CGPathContainsPoint(path, &twice, CGPointMake(30, 30), false), "CGPathContainsPoint transforms the point: outside");
    expect(isPoint(CGPathGetCurrentPoint(path), 20, 20), "CGPathGetCurrentPoint of a closed path is its start");
    CGPathAddLineToPoint(path, NULL, 50, 60);
    expect(isPoint(CGPathGetCurrentPoint(path), 50, 60), "CGPathGetCurrentPoint after another line");
    CGPathRelease(path);

    // an arc after a closed part begins at the start of that part
    path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 0, 0);
    CGPathAddLineToPoint(path, NULL, 10, 0);
    CGPathAddLineToPoint(path, NULL, 10, 10);
    CGPathCloseSubpath(path);
    CGPathAddArcToPoint(path, NULL, 30, 0, 30, 20, 5);
    Ends s = { 0 };
    CGPathApply(path, &s, ends);
    expect(s.elements == 6 && isPoint(s.last, 30, 5), "an arc after a closed part");
    CGPathRelease(path);

    // the three points are on one line only if the transform of the start is forgotten
    const CGAffineTransform up = { 1, 0, 0, 1, 0, 20 };
    path = CGPathCreateMutable();
    CGPathMoveToPoint(path, &up, 0, 0);
    CGPathAddArcToPoint(path, &up, 10, 20, 20, 20, 5);
    s = (Ends){ 0 };
    CGPathApply(path, &s, ends);
    expect(s.elements == 3 && near(s.last.y, 40) && s.last.x > 10, "an arc with a transform");
    CGPathRelease(path);

    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
