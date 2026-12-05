// QUIRK test. Not documented, observed on macOS 10.14.4 and 26.7.3 (the same on
// both): filling a path that has a coordinate that is infinite or not a number
// paints nothing, whatever the fill rule and whether antialiasing is on or off.
// The fill must not turn such a coordinate into a huge shape: the bounds it works
// out from the edges depend on the order of the edges when a coordinate is NaN
// (NaN compares false), and a fill that did not guard against it painted the
// pixels to the right of the finite edges.
// Prints BENCH lines (informational), then PASS or FAIL; exits non-zero on failure.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static double ink(CGContextRef ctx) {
    const unsigned char *data = CGBitmapContextGetData(ctx);
    size_t row = CGBitmapContextGetBytesPerRow(ctx);
    size_t w = CGBitmapContextGetWidth(ctx), h = CGBitmapContextGetHeight(ctx), x, y;
    double sum = 0;

    for (y = 0; y < h; y++)
        for (x = 0; x < w; x++)
            sum += data[y * row + x * 4 + 3] / 255.0;
    return sum;
}

int main(void) {
    const double values[3] = { INFINITY, -INFINITY, NAN };
    const char *names[3] = { "+inf", "-inf", "nan" };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    int failures = 0, v, axis, evenOdd, antialias;

    for (v = 0; v < 3; v++)
        for (axis = 0; axis < 2; axis++)
            for (evenOdd = 0; evenOdd < 2; evenOdd++)
                for (antialias = 0; antialias < 2; antialias++) {
                    CGContextRef ctx = CGBitmapContextCreate(
                            NULL, 96, 96, 8, 96 * 4, space,
                            kCGImageAlphaPremultipliedLast);
                    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
                    CGContextSetShouldAntialias(ctx, antialias);
                    // a triangle whose second vertex has the bad coordinate
                    CGContextMoveToPoint(ctx, 10, 10);
                    CGContextAddLineToPoint(ctx, axis == 0 ? values[v] : 20,
                                            axis == 1 ? values[v] : 20);
                    CGContextAddLineToPoint(ctx, 50, 50);
                    CGContextClosePath(ctx);
                    if (evenOdd)
                        CGContextEOFillPath(ctx);
                    else
                        CGContextFillPath(ctx);

                    double painted = ink(ctx);
                    CGContextRelease(ctx);
                    printf("BENCH %s %s%s, antialias %d: %.1f pixels painted\n",
                           axis == 0 ? "x" : "y", names[v],
                           evenOdd ? ", even-odd" : "", antialias, painted);
                    if (painted != 0) {
                        failures++;
                        printf("FAIL: a fill with %s %s painted %.1f pixels instead of none\n",
                               axis == 0 ? "x" : "y", names[v], painted);
                    }
                }
    CGColorSpaceRelease(space);
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures ? 1 : 0;
}
