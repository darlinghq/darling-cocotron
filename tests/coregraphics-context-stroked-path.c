// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// CGContextPathContainsPoint looks at the stroke in the modes that stroke, and CGContextReplacePathWithStrokedPath
// replaces the path with the outline of its stroke. Observed on macOS 26.7.3.
// Usage: coregraphics-context-stroked-path
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(int ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static CGContextRef context(CGFloat width) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 100, 100, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetLineWidth(c, width);
    return c;
}

static void line(CGContextRef c, double x, double y, double toX, double toY) {
    CGContextMoveToPoint(c, x, y);
    CGContextAddLineToPoint(c, toX, toY);
}

// the answers for fill, even-odd fill, stroke, fill and stroke, even-odd fill and stroke
static void modes(CGContextRef c, double x, double y, const char *want, const char *what) {
    char got[6] = { 0 };
    for (int m = kCGPathFill; m <= kCGPathEOFillStroke; m++)
        got[m] = '0' + CGContextPathContainsPoint(c, CGPointMake(x, y), (CGPathDrawingMode)m);
    printf("%s ", got);
    expect(strcmp(got, want) == 0, what);
}

static void box(CGContextRef c, double x, double y, double w, double h, const char *what) {
    CGRect r = CGContextGetPathBoundingBox(c);
    printf("%g %g %g %g ", r.origin.x, r.origin.y, r.size.width, r.size.height);
    expect(fabs(r.origin.x - x) < 0.01 && fabs(r.origin.y - y) < 0.01 && fabs(r.size.width - w) < 0.01 &&
           fabs(r.size.height - h) < 0.01, what);
}

int main(void) {
    CGContextRef c = context(4);
    CGContextAddRect(c, CGRectMake(20, 20, 40, 40));
    modes(c, 40, 40, "11011", "the middle of a rectangle");
    modes(c, 21, 40, "11111", "the inner half of its stroke");
    modes(c, 19, 40, "00111", "the outer half of its stroke");
    modes(c, 17.8, 40, "00000", "outside its stroke");
    modes(c, 18.5, 18.5, "00111", "a mitered corner");
    CGContextSetLineJoin(c, kCGLineJoinRound);
    modes(c, 18.5, 18.5, "00000", "a round corner");
    CGContextSetLineJoin(c, kCGLineJoinMiter);
    CGContextReplacePathWithStrokedPath(c);
    box(c, 18, 18, 44, 44, "the outline of a rectangle");
    expect(!CGContextPathContainsPoint(c, CGPointMake(40, 40), kCGPathFill) &&
           CGContextPathContainsPoint(c, CGPointMake(19, 40), kCGPathFill), "it has a hole");
    CGContextRelease(c);

    c = context(4);
    line(c, 20, 20, 60, 20);
    modes(c, 40, 21.5, "00111", "beside an open line");
    modes(c, 61, 20, "00000", "beyond its end");
    CGContextSetLineCap(c, kCGLineCapSquare);
    modes(c, 61, 20, "00111", "in a square cap");
    CGContextRelease(c);

    const CGFloat dash[2] = { 10, 10 };
    c = context(4);
    line(c, 20, 20, 65, 20);
    CGContextSetLineDash(c, 0, dash, 2);
    modes(c, 25, 21, "00111", "in a dash");
    modes(c, 35, 21, "00000", "in a gap");
    CGContextSetLineDash(c, 10, dash, 2);
    modes(c, 25, 21, "00000", "the phase moves the gap");
    CGContextRelease(c);

    // the width is scaled like the path: 4 wide in user space, 8 pixels here
    c = context(4);
    CGContextScaleCTM(c, 2, 1);
    line(c, 10, 10, 10, 50);
    modes(c, 11.5, 30, "00111", "in a scaled stroke");
    modes(c, 12.5, 30, "00000", "beside a scaled stroke");
    CGContextReplacePathWithStrokedPath(c);
    box(c, 8, 10, 4, 40, "the outline of a scaled line");
    CGContextFillPath(c);
    const unsigned char *row = (const unsigned char *)CGBitmapContextGetData(c) + 70 * CGBitmapContextGetBytesPerRow(c);
    int filled = 0;
    for (int x = 0; x < 100; x++)
        filled += row[x * 4 + 3] > 127;
    printf("%d ", filled);
    expect(filled == 8, "pixels across the filled outline");
    CGContextRelease(c);

    c = context(4);
    line(c, 20, 20, 65, 20);
    CGContextSetLineDash(c, 0, dash, 2);
    CGContextReplacePathWithStrokedPath(c);
    box(c, 20, 18, 45, 4, "the outline of a dashed line");
    expect(CGContextPathContainsPoint(c, CGPointMake(25, 21), kCGPathFill) &&
           !CGContextPathContainsPoint(c, CGPointMake(35, 21), kCGPathFill), "it has a gap");
    CGContextRelease(c);

    c = context(4);
    CGContextReplacePathWithStrokedPath(c);
    expect(CGContextIsPathEmpty(c), "no path stays no path");
    CGContextRelease(c);

    // rounding leaves a piece without length at the end of this line
    c = context(4);
    CGContextScaleCTM(c, 1.1, 1.1);
    line(c, 10, 20, 50, 20);
    CGContextSetLineDash(c, 0, dash, 2);
    modes(c, 15, 21, "00111", "in a dash, scaled by 1.1");
    CGContextReplacePathWithStrokedPath(c);
    box(c, 10, 18, 30, 4, "its outline");
    CGContextRelease(c);

    const CGFloat odd[1] = { 5 }, endless[2] = { INFINITY, 5 }, one[2] = { 1, 1 };
    c = context(4);
    line(c, 0, 20, 65, 20);
    CGContextSetLineDash(c, 0, odd, 1);
    modes(c, 7, 21, "00000", "in the gap of a pattern of one length");
    modes(c, 12, 21, "00111", "in its next dash");
    CGContextSetLineDash(c, 0, endless, 2);
    modes(c, 7, 21, "00111", "a pattern with an infinite length is solid");
    CGContextRelease(c);

    // a line too short for the stroker to have a direction
    const char *caps[3] = { "00000", "00111", "00111" }, *corners[3] = { "00000", "00000", "00111" };
    for (int cap = 0; cap < 3; cap++) {
        c = context(4);
        line(c, 20, 20, 20 + 1e-6, 20);
        CGContextSetLineCap(c, (CGLineCap)cap);
        printf("cap %d ", cap);
        modes(c, 21, 20.5, caps[cap], "in the cap of a tiny line");
        modes(c, 21.9, 21.9, corners[cap], "in the corner of its cap");
        CGContextRelease(c);
    }

    // 20000 dashes
    c = context(0.2);
    for (int i = 0; i < 400; i++)
        line(c, 0, i, 100, i);
    CGContextSetLineDash(c, 0, one, 2);
    modes(c, 50.5, 300.05, "00111", "in one of many dashes");
    modes(c, 51.5, 300.05, "00000", "in one of many gaps");
    CGContextRelease(c);

    c = context(4);
    line(c, 10, 10, 50, 10);
    CGContextAddLineToPoint(c, 50, 50);
    CGContextSetMiterLimit(c, 100000);
    CGContextSetLineCap(c, kCGLineCapButt);
    modes(c, 51.5, 8.5, "00111", "a corner with a huge miter limit");
    CGContextRelease(c);

    c = context(4);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    CGContextAddEllipseInRect(c, CGRectMake(49, 49, 2, 2));
    expect(CGContextPathContainsPoint(c, CGPointMake(52, 50), kCGPathStroke), "outside a circle smaller than the line");
    CGContextRelease(c);

    c = context(0);
    line(c, 20, 20, 60, 20);
    modes(c, 40, 20.3, "00000", "a width of 0 paints nothing");
    CGContextRelease(c);

    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
