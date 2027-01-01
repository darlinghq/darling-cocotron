/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CGStyleCreateShadow, which Calendar and Contacts import: where a light at an altitude and an azimuth casts the shadow
 * of a square, and how dark it is. The expected values were measured on macOS 26.7.3, where the test passes too.
 * Build: clang coregraphics-style-create-shadow.c -framework CoreGraphics
 */
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { kSize = 120, kLeft = 50, kSide = 20 };

// The declarations of CGStylePrivate.h, so that the test also builds with Apple's SDK.
#if __has_include(<CoreGraphics/CGStylePrivate.h>)
#include <CoreGraphics/CGStylePrivate.h>
typedef CGShadowStyle Shadow;
#else
typedef struct { unsigned int a; CGFloat b, azimuth, c, height, radius, d; } Shadow;
extern struct CGStyle *CGStyleCreateShadow(const Shadow *shadow);
extern const void *CGStyleGetData(struct CGStyle *style);
extern int CGStyleGetType(struct CGStyle *style);
extern CGColorRef CGStyleGetColor(struct CGStyle *style);
extern bool CGStyleEqualToStyle(struct CGStyle *a, struct CGStyle *b);
extern void CGStyleRelease(struct CGStyle *style);
extern void CGContextSetStyle(CGContextRef context, struct CGStyle *style);
#endif

// x and y are the lower left corner of the shadow outside of the square; alpha 0 means that none is seen.
static const struct { const char *name; Shadow shadow; int x, y, alpha; } cases[] = {
    {"azimuth 0", {0, 45, 0, 0, 30, 0, 1}, 20, 50, 255},
    {"azimuth 45", {0, 45, 45, 0, 30, 0, 1}, 29, 29, 255},
    {"azimuth 90", {0, 45, 90, 0, 30, 0, 1}, 50, 20, 255},
    {"azimuth 180", {0, 45, 180, 0, 30, 0, 1}, 80, 50, 255},
    {"azimuth 270", {0, 45, 270, 0, 30, 0, 1}, 50, 80, 255},
    {"altitude -30", {0, -30, 180, 0, 30, 0, 1}, 0, 0, 0},
    {"altitude 0", {0, 0, 180, 0, 30, 0, 1}, 0, 0, 0},
    {"altitude 20", {0, 20, 180, 0, 10, 0, 1}, 77, 50, 255},
    {"altitude 30", {0, 30, 180, 0, 15, 0, 1}, 76, 50, 255},
    {"altitude 90", {0, 90, 180, 0, 30, 0, 1}, 0, 0, 0},
    {"altitude 100", {0, 100, 180, 0, 30, 0, 1}, 0, 0, 0},
    {"ambient 0.25", {0, 45, 180, 0.25, 30, 0, 1}, 80, 50, 191},
    {"ambient 1", {0, 45, 180, 1, 30, 0, 1}, 0, 0, 0},
    {"opacity 0", {0, 45, 180, 0, 30, 0, 0}, 0, 0, 0},
    {"opacity 0.5", {0, 45, 180, 0, 30, 0, 0.5}, 80, 50, 127},
    {"opacity 2", {0, 45, 180, 0, 30, 0, 2}, 80, 50, 255},
    {"both", {0, 45, 180, 0.5, 30, 0, 0.25}, 80, 50, 31},
    {"height -5", {0, 45, 180, 0, -5, 0, 1}, 0, 0, 0},
    {"height 24", {0, 45, 180, 0, 24, 0, 1}, 74, 50, 255},
};

int main(void) {
    static unsigned char pixels[kSize * kSize * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    int failures = 0;

    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        memset(pixels, 0, sizeof(pixels));
        CGContextRef context = CGBitmapContextCreate(pixels, kSize, kSize, 8, kSize * 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        struct CGStyle *style = CGStyleCreateShadow(&cases[i].shadow);
        CGContextSetStyle(context, style);
        CGContextSetRGBFillColor(context, 1, 0, 0, 1);
        CGContextFillRect(context, CGRectMake(kLeft, kLeft, kSide, kSide));
        CGContextRelease(context);
        CGStyleRelease(style);

        // Faint edges of a position between pixels do not count.
        int x0 = kSize, y0 = kSize, alpha = 0, color = 0;
        for (int y = 0; y < kSize; y++)
            for (int x = 0; x < kSize; x++) {
                const unsigned char *pixel = pixels + ((kSize - 1 - y) * kSize + x) * 4;
                int inSquare = x >= kLeft && x < kLeft + kSide && y >= kLeft && y < kLeft + kSide;
                if (inSquare || pixel[3] <= cases[i].alpha / 2)
                    continue;
                if (x < x0)
                    x0 = x;
                if (y < y0)
                    y0 = y;
                if (pixel[3] > alpha)
                    alpha = pixel[3];
                color |= pixel[0] | pixel[1] | pixel[2];
            }
        int seen = cases[i].alpha != 0;
        if (abs(alpha - cases[i].alpha) > 2 || color != 0 || (seen && (abs(x0 - cases[i].x) > 1 || abs(y0 - cases[i].y) > 1))) {
            printf("FAIL %s: at %d,%d alpha %d color %d\n", cases[i].name, x0, y0, alpha, color);
            failures++;
        }
    }

    // The blur reaches past the edge of the shadow, which is at 100.
    memset(pixels, 0, sizeof(pixels));
    const Shadow blurred = {0, 45, 180, 0, 30, 6, 1};
    CGContextRef context = CGBitmapContextCreate(pixels, kSize, kSize, 8, kSize * 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    struct CGStyle *style = CGStyleCreateShadow(&blurred);
    CGContextSetStyle(context, style);
    CGContextFillRect(context, CGRectMake(kLeft, kLeft, kSide, kSide));
    CGContextRelease(context);
    CGStyleRelease(style);
    CGColorSpaceRelease(space);
    int inside = pixels[(60 * kSize + 90) * 4 + 3], outside = pixels[(60 * kSize + 101) * 4 + 3];
    if (inside < 200 || outside == 0 || outside > 200) {
        printf("FAIL blur: alpha %d inside, %d outside\n", inside, outside);
        failures++;
    }

    // An ordinary description comes back as it was, other fields are limited.
    const Shadow plain = {0, 30, 90, 0.25, 4, 3, 0.5};
    style = CGStyleCreateShadow(&plain);
    const Shadow *data = CGStyleGetData(style);
    if (data->a != 0 || data->b != 30 || data->azimuth != 90 || data->c != 0.25 || data->height != 4 || data->radius != 3 || data->d != 0.5) {
        printf("FAIL the description changed\n");
        failures++;
    }
    // The colour has the ambient light in it, but not the opacity.
    if (fabs(CGColorGetAlpha(CGStyleGetColor(style)) - 0.75) > 0.001) {
        printf("FAIL the colour has the alpha %g\n", (double) CGColorGetAlpha(CGStyleGetColor(style)));
        failures++;
    }
    CGStyleRelease(style);
    const Shadow wild = {7, 400, 500, 2, -5, -6, -1};
    struct CGStyle *same = CGStyleCreateShadow(&wild);
    style = CGStyleCreateShadow(&wild);
    data = CGStyleGetData(style);
    if (CGStyleGetType(style) != 1 || !CGStyleEqualToStyle(style, same) || data->a != 0 || data->b != 400 || data->azimuth != 500 ||
        data->c != 1 || data->height != 0 || data->radius != 0 || data->d != 0) {
        printf("FAIL data %d: %u %g %g %g %g %g %g\n", CGStyleGetType(style), data->a, (double) data->b, (double) data->azimuth,
               (double) data->c, (double) data->height, (double) data->radius, (double) data->d);
        failures++;
    }
    CGStyleRelease(style);
    CGStyleRelease(same);
    if (CGStyleCreateShadow(NULL) != NULL) {
        printf("FAIL a style without a description\n");
        failures++;
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
