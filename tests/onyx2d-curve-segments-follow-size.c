// Contract: a curve is approximated with as many lines as its size on the surface
// needs, no more and no fewer.
// - Cost: filling and stroking a small rounded rectangle (four quarter circles)
//   takes at most about as long as the same outline made of 16 lines per corner,
//   which already stays within a hundredth of a pixel of the curves. The built-in
//   context cut every Bezier curve into 256 lines, however small it was.
// - Accuracy: the outline of a circle filled from its curves lies within a
//   twentieth of a pixel, on average, of the same circle made of 1024 lines,
//   also when its size on the surface comes from the transform (a circle of
//   radius 0.8 scaled 50 times, evenly or not).
// Thick strokes of curves made of fewer lines stay whole: see
// onyx2d-stroke-curves-covered.c.
// Prints BENCH lines (informational), then PASS or FAIL; exits non-zero on failure.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>

static double nowMicros(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec * 1e6 + tv.tv_usec;
}

static CGContextRef makeContext(int w, int h) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return ctx;
}

// A rectangle whose corners are quarter circles of the given radius, from arcs,
// or else from linesPerCorner lines per corner.
static CGPathRef createRoundedRect(CGRect r, CGFloat radius, int linesPerCorner) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGFloat minX = CGRectGetMinX(r), maxX = CGRectGetMaxX(r);
    CGFloat minY = CGRectGetMinY(r), maxY = CGRectGetMaxY(r);

    if (linesPerCorner == 0) {
        CGPathMoveToPoint(path, NULL, minX + radius, minY);
        CGPathAddArcToPoint(path, NULL, maxX, minY, maxX, maxY, radius);
        CGPathAddArcToPoint(path, NULL, maxX, maxY, minX, maxY, radius);
        CGPathAddArcToPoint(path, NULL, minX, maxY, minX, minY, radius);
        CGPathAddArcToPoint(path, NULL, minX, minY, maxX, minY, radius);
    } else {
        // corner centres, counterclockwise from the bottom right
        CGPoint centres[4] = {{maxX - radius, minY + radius}, {maxX - radius, maxY - radius},
                              {minX + radius, maxY - radius}, {minX + radius, minY + radius}};
        int corner, i;
        for (corner = 0; corner < 4; corner++)
            for (i = 0; i <= linesPerCorner; i++) {
                double a = M_PI / 2 * (corner - 1) + M_PI / 2 * i / linesPerCorner;
                CGFloat x = centres[corner].x + radius * cos(a);
                CGFloat y = centres[corner].y + radius * sin(a);
                if (corner == 0 && i == 0)
                    CGPathMoveToPoint(path, NULL, x, y);
                else
                    CGPathAddLineToPoint(path, NULL, x, y);
            }
    }
    CGPathCloseSubpath(path);
    return path;
}

// The fewest microseconds filling and stroking the path took, over many draws.
static double microsPerDraw(CGPathRef path) {
    CGContextRef ctx = makeContext(400, 300);
    CGContextSetRGBFillColor(ctx, 0.2, 0.4, 0.9, 1);
    CGContextSetRGBStrokeColor(ctx, 0.1, 0.1, 0.1, 1);
    CGContextSetLineWidth(ctx, 1);
    double best = INFINITY;
    int i;
    for (i = 0; i < 300; i++) {
        double t = nowMicros();
        CGContextAddPath(ctx, path);
        CGContextDrawPath(ctx, kCGPathFillStroke);
        t = nowMicros() - t;
        if (t < best)
            best = t;
    }
    CGContextRelease(ctx);
    return best;
}

// The alpha channel of a 128x128 context after filling an ellipse with radii
// 40 x 40 * yScale around (64.3, 63.6), off the pixel grid so that no tangent
// lies on a column or row of samples: from the curves of a circle of radius 0.8
// scaled by (50, 50 * yScale) when fromLines is 0, or else from 1024 lines.
static uint8_t *fillEllipse(int fromLines, double yScale) {
    const int size = 128;
    CGContextRef ctx = makeContext(size, size);
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    if (fromLines) {
        int i, n = 1024;
        for (i = 0; i <= n; i++) {
            double a = 2 * M_PI * i / n;
            double x = 64.3 + 40 * cos(a), y = 63.6 + 40 * yScale * sin(a);
            if (i == 0)
                CGContextMoveToPoint(ctx, x, y);
            else
                CGContextAddLineToPoint(ctx, x, y);
        }
        CGContextClosePath(ctx);
    } else {
        CGContextTranslateCTM(ctx, 64.3, 63.6);
        CGContextScaleCTM(ctx, 50, 50 * yScale);
        CGContextAddEllipseInRect(ctx, CGRectMake(-0.8, -0.8, 1.6, 1.6));
    }
    CGContextFillPath(ctx);

    uint8_t *alpha = malloc(size * size);
    const uint8_t *data = CGBitmapContextGetData(ctx);
    size_t row = CGBitmapContextGetBytesPerRow(ctx);
    int x, y;
    for (y = 0; y < size; y++)
        for (x = 0; x < size; x++)
            alpha[y * size + x] = data[y * row + x * 4 + 3];
    CGContextRelease(ctx);
    return alpha;
}

// Fails when the outline of the ellipse filled from curves lies, on average, more
// than a twentieth of a pixel from the one made of lines (the sum of the coverage
// differences divided by the perimeter), or when a pixel differs by more than a
// fifth of full coverage. Up to 8 of the 64 samples of a pixel lie on one line,
// so an outline along it that moves by a hundredth of a pixel can change a pixel
// by an eighth.
static int compareEllipses(const char *what, double yScale) {
    uint8_t *curves = fillEllipse(0, yScale), *lines = fillEllipse(1, yScale);
    int i, worst = 0;
    double difference = 0;
    for (i = 0; i < 128 * 128; i++) {
        int d = abs(curves[i] - lines[i]);
        if (d > worst)
            worst = d;
        difference += d / 255.0;
    }
    free(curves);
    free(lines);
    double a = 40, b = 40 * yScale; // Ramanujan's approximation of the perimeter
    double perimeter = M_PI * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)));
    double shift = difference / perimeter;
    printf("BENCH %s: outline %.4f pixels from 1024 lines on average, at most %d "
           "levels on a pixel\n", what, shift, worst);
    if (!(shift <= 1.0 / 20) || worst > 255 / 5) {
        printf("FAIL: the outline of the %s filled from curves lies %.4f pixels from "
               "the one made of lines on average (limit %.4f), %d levels on a pixel "
               "(limit %d)\n", what, shift, 1.0 / 20, worst, 255 / 5);
        return 1;
    }
    return 0;
}

int main(void) {
    int failures = 0;

    CGRect box = CGRectMake(100.5, 100.5, 120, 40);
    CGPathRef curves = createRoundedRect(box, 6, 0);
    CGPathRef lines = createRoundedRect(box, 6, 16);
    double a = microsPerDraw(curves), b = microsPerDraw(lines);
    printf("BENCH fill+stroke 120x40, corners of radius 6: from arcs %.1f us, from 16 "
           "lines per corner %.1f us (ratio %.2f)\n", a, b, a / b);
    if (!(a < b * 2)) {
        failures++;
        printf("FAIL: the rounded rectangle made of arcs takes %.1f times as long as "
               "the one made of 16 lines per corner (limit 2)\n", a / b);
    }
    CGPathRelease(curves);
    CGPathRelease(lines);

    failures += compareEllipses("circle", 1);
    failures += compareEllipses("ellipse", 0.5);

    printf(failures ? "FAIL\n" : "PASS\n");
    return failures ? 1 : 0;
}
