// Contract: the time to fill a path grows with the number of its edges plus the
// pixels it covers, not with their product.
// - Cost: filling a circle of radius 250 made of 1024 lines takes at most a few
//   times as long as filling a square of the same area. The built-in context
//   wrote the winding of every edge that ends within a row to each pixel right
//   of it, up to the end of the path, so the same circle took about 25 times as
//   long as the square.
// - Coverage stays exact: such circles, in the surface or cut by its sides,
//   cover their area to within a fraction of a percent, filled with the nonzero
//   or the even-odd rule; a small square filled after a path of 5000 edges on
//   the same context covers exactly its own pixels.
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
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    return ctx;
}

static void addPolygon(CGContextRef ctx, double cx, double cy, double r, int n) {
    int i;
    for (i = 0; i <= n; i++) {
        double a = 2 * M_PI * i / n;
        if (i == 0)
            CGContextMoveToPoint(ctx, cx + r * cos(a), cy + r * sin(a));
        else
            CGContextAddLineToPoint(ctx, cx + r * cos(a), cy + r * sin(a));
    }
    CGContextClosePath(ctx);
}

// The area of a regular polygon with n sides inscribed in a circle of radius r.
static double polygonArea(double r, int n) {
    return 0.5 * n * r * r * sin(2 * M_PI / n);
}

// The fewest microseconds filling took, with sides 0 for the square.
static double microsPerFill(int sides, double r) {
    CGContextRef ctx = makeContext(800, 600);
    double best = INFINITY, side = sqrt(polygonArea(r, 1024));
    int i;
    for (i = 0; i < 40; i++) {
        double t = nowMicros();
        if (sides == 0)
            CGContextFillRect(ctx, CGRectMake(400.3 - side / 2, 300.3 - side / 2, side, side));
        else
            addPolygon(ctx, 400.3, 300.3, r, sides);
        CGContextFillPath(ctx);
        t = nowMicros() - t;
        if (t < best)
            best = t;
    }
    CGContextRelease(ctx);
    return best;
}

static double coverage(CGContextRef ctx) {
    const uint8_t *data = CGBitmapContextGetData(ctx);
    size_t row = CGBitmapContextGetBytesPerRow(ctx);
    size_t w = CGBitmapContextGetWidth(ctx), h = CGBitmapContextGetHeight(ctx), x, y;
    double sum = 0;
    for (y = 0; y < h; y++)
        for (x = 0; x < w; x++)
            sum += data[y * row + x * 4 + 3] / 255.0;
    return sum;
}

// Fills a circle of 1024 sides with its centre at (cx, cy) on a 300x200 context
// and fails when it covers other than the given part of its area.
static int checkCoverage(const char *what, double cx, double cy, double part, int evenOdd) {
    CGContextRef ctx = makeContext(300, 200);
    addPolygon(ctx, cx, cy, 70, 1024);
    if (evenOdd)
        CGContextEOFillPath(ctx);
    else
        CGContextFillPath(ctx);
    double expected = part * polygonArea(70, 1024), got = coverage(ctx);
    CGContextRelease(ctx);
    printf("BENCH %s: covers %.1f pixels, %.1f expected\n", what, got, expected);
    if (fabs(got - expected) > 0.003 * expected) {
        printf("FAIL: %s covers %.1f pixels instead of %.1f\n", what, got, expected);
        return 1;
    }
    return 0;
}

int main(void) {
    int failures = 0;

    double square = microsPerFill(0, 250), circle = microsPerFill(1024, 250);
    printf("BENCH fill, radius 250: square %.1f us, 1024 lines %.1f us (ratio %.1f)\n",
           square, circle, circle / square);
    if (!(circle < square * 8)) {
        failures++;
        printf("FAIL: the circle of 1024 lines takes %.1f times as long as the square "
               "(limit 8)\n", circle / square);
    }

    failures += checkCoverage("circle inside", 150.3, 100.3, 1, 0);
    failures += checkCoverage("circle inside, even-odd", 150.3, 100.3, 1, 1);
    failures += checkCoverage("circle cut by the left side", 0, 100.3, 0.5, 0);
    failures += checkCoverage("circle cut by the right side", 300, 100.3, 0.5, 0);
    failures += checkCoverage("circle cut by the bottom", 150.3, 0, 0.5, 0);

    // The edges of a path stay allocated for the next ones: they must not fill.
    CGContextRef ctx = makeContext(300, 200);
    addPolygon(ctx, 150, 100, 400, 5000); // covers no pixel: around the surface
    addPolygon(ctx, 150, 100, 390, 5000); // the even-odd ring is out of it too
    CGContextEOFillPath(ctx);
    CGContextFillRect(ctx, CGRectMake(10, 10, 20, 30));
    double got = coverage(ctx);
    CGContextRelease(ctx);
    printf("BENCH square after 10000 edges: covers %.1f pixels, 600 expected\n", got);
    if (fabs(got - 600) > 0.01) {
        failures++;
        printf("FAIL: a 20x30 square filled after a path of 10000 edges covers %.1f "
               "pixels\n", got);
    }

    printf(failures ? "FAIL\n" : "PASS\n");
    return failures ? 1 : 0;
}
