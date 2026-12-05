// Contract: a stroked curve covers the whole band its line width gives it. A
// circle of radius 30 stroked 3, 8 or 20 pixels wide covers every pixel whose
// centre lies more than a pixel inside its ring, and covers the area of the ring
// to within one percent, also through a transform that flips, rotates and scales
// it. The straight pieces a stroke is made of were not joined where the tangent
// turned by less than 5 degrees, so a wedge was left uncovered on the outer side
// of the curve between each two of them: such a circle stroked 20 pixels wide
// missed about 8 percent of its ring.
// Prints BENCH lines (informational), then PASS or FAIL; exits non-zero on failure.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>

// Strokes the circle around (80.3, 79.6), off the pixel grid, on a 160x160
// context, through a transform that rotates it by angle and scales it by
// (scale, flip * scale), and fails when the ring has holes.
static int checkStroke(double width, double scale, double flip, double angle) {
    const int size = 160;
    const double cx = 80.3, cy = 79.6, radius = 30;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, size, size, 8, size * 4, space,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    CGContextTranslateCTM(ctx, cx, cy);
    CGContextRotateCTM(ctx, angle);
    CGContextScaleCTM(ctx, scale, flip * scale);
    CGContextSetLineWidth(ctx, width / scale);
    double r = radius / scale;
    CGContextAddEllipseInRect(ctx, CGRectMake(-r, -r, 2 * r, 2 * r));
    CGContextStrokePath(ctx);

    const uint8_t *data = CGBitmapContextGetData(ctx);
    size_t row = CGBitmapContextGetBytesPerRow(ctx);
    int x, y, holes = 0, lowest = 255;
    double covered = 0;
    for (y = 0; y < size; y++)
        for (x = 0; x < size; x++) {
            int alpha = data[y * row + x * 4 + 3];
            covered += alpha / 255.0;
            // bitmap rows go down, user space y goes up
            double d = hypot(x + 0.5 - cx, size - y - 0.5 - cy);
            if (d < radius - width / 2 + 1 || d > radius + width / 2 - 1)
                continue;
            if (alpha < 255) {
                holes++;
                if (alpha < lowest)
                    lowest = alpha;
            }
        }
    CGContextRelease(ctx);

    double outer = radius + width / 2, inner = radius - width / 2;
    double ring = M_PI * (outer * outer - inner * inner);
    char what[96];
    snprintf(what, sizeof what, "circle stroked %g wide, scale %g, flip %g, angle %g",
             width, scale, flip, angle);
    printf("BENCH %s: %d holes (the least %d), covers %.1f of %.1f pixels\n", what,
           holes, lowest, covered, ring);
    if (holes > 0 || fabs(covered - ring) > ring / 100) {
        printf("FAIL: the %s has %d pixels inside its ring not fully covered (the "
               "least at %d of 255) and covers %.1f pixels instead of %.1f\n",
               what, holes, lowest, covered, ring);
        return 1;
    }
    return 0;
}

int main(void) {
    const double widths[] = {3, 8, 20};
    int failures = 0, i;

    for (i = 0; i < 3; i++) {
        failures += checkStroke(widths[i], 1, 1, 0);
        failures += checkStroke(widths[i], 4, -1, 0.7);
    }

    printf(failures ? "FAIL\n" : "PASS\n");
    return failures ? 1 : 0;
}
