// Copyright (C) 2026 Marco Rolappe
//
// Saving the graphics state, clipping to a rectangle and restoring under a clip that is not one rectangle (an ellipse,
// or the list of rectangles a view is redrawn in) costs time in proportion to what is drawn, not to the area of the
// context; and the restored clip is the earlier one, whatever was clipped in between.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

enum { RECTANGLES = 62 };
enum Outer { ELLIPSE, ROWS };

static int failures;

static double now(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec + tv.tv_usec / 1e6;
}

static void clipOuter(CGContextRef c, enum Outer outer, size_t w, size_t h) {
    if (outer == ELLIPSE) {
        CGContextAddEllipseInRect(c, CGRectMake(0, 0, w, h));
        CGContextClip(c);
    } else {
        CGRect rows[RECTANGLES];
        size_t pitch = h / RECTANGLES;

        for (int i = 0; i < RECTANGLES; i++)
            rows[i] = CGRectMake(0, i * pitch, w - i, pitch - 1);
        CGContextClipToRects(c, rows, RECTANGLES);
    }
}

static CGContextRef makeContext(size_t w, size_t h) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast);

    CGColorSpaceRelease(space);
    CGContextClearRect(c, CGRectMake(0, 0, w, h));
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    return c;
}

// Seconds for one save / clip / fill / restore, the best of several batches so that a busy host does not count
static double cycle(enum Outer outer, size_t w, size_t h) {
    CGContextRef c = makeContext(w, h);
    double best = 1e9;
    const int n = 40;

    clipOuter(c, outer, w, h);
    for (int batch = 0; batch < 5; batch++) {
        double start = now();

        for (int i = 0; i < n; i++) {
            CGContextSaveGState(c);
            CGContextClipToRect(c, CGRectMake(w / 2, h / 2, 8, 16));
            CGContextFillRect(c, CGRectMake(w / 2, h / 2, 8, 16));
            CGContextRestoreGState(c);
        }
        double each = (now() - start) / n;

        if (each < best)
            best = each;
    }
    CGContextRelease(c);
    return best;
}

static void clipCircle(CGContextRef c) {
    CGContextAddEllipseInRect(c, CGRectMake(60, 40, 90, 90));
    CGContextClip(c);
}

static void clipImage(CGContextRef c) {
    static unsigned char half = 128;
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGDataProviderRef data = CGDataProviderCreateWithData(NULL, &half, 1, NULL);
    CGImageRef image = CGImageCreate(1, 1, 8, 8, 1, gray, kCGImageAlphaNone, data, NULL, false,
                                     kCGRenderingIntentDefault);

    CGContextClipToMask(c, CGRectMake(20, 20, 200, 100), image);
    CGImageRelease(image);
    CGDataProviderRelease(data);
    CGColorSpaceRelease(gray);
}

// The pixels filled after clipping more inside a saved state and restoring are those of the outer clip alone
static void checkRestored(enum Outer outer, void (*inner)(CGContextRef), const char *what) {
    enum { W = 320, H = 200 };
    CGContextRef expected = makeContext(W, H), c = makeContext(W, H);

    clipOuter(expected, outer, W, H);
    CGContextFillRect(expected, CGRectMake(0, 0, W, H));

    clipOuter(c, outer, W, H);
    CGContextSaveGState(c);
    inner(c);
    CGContextSaveGState(c);
    inner(c);
    CGContextRestoreGState(c);
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(0, 0, W, H));

    if (memcmp(CGBitmapContextGetData(expected), CGBitmapContextGetData(c), W * H * 4) != 0) {
        fprintf(stderr, "FAIL %s clip is not restored after %s\n", outer == ELLIPSE ? "elliptical" : "row", what);
        failures++;
    }
    CGContextRelease(expected);
    CGContextRelease(c);
}

static int filled(CGContextRef c, int x, int y) {
    const unsigned char *data = CGBitmapContextGetData(c);
    return data[((CGBitmapContextGetHeight(c) - 1 - y) * CGBitmapContextGetWidth(c) + x) * 4 + 3] == 255;
}

static void check(int ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL %s\n", what);
        failures++;
    }
}

// A clip added in a saved state intersects the outer one, and a reset clip leaves nothing of the earlier ones
static void checkNestedAndReset(void) {
    enum { W = 320, H = 200 };
    CGContextRef c = makeContext(W, H);

    clipOuter(c, ELLIPSE, W, H);
    CGContextSaveGState(c);
    clipCircle(c);
    CGContextFillRect(c, CGRectMake(0, 0, W, H));
    check(filled(c, 105, 85), "a pixel inside both clips");
    check(!filled(c, 250, 100), "a pixel outside the inner clip");
    CGContextRestoreGState(c);
    CGContextFillRect(c, CGRectMake(0, 0, W, H));
    check(filled(c, 250, 100), "a pixel of the outer clip after the restore");
    check(!filled(c, 2, 2), "a pixel outside the outer clip after the restore");
    CGContextRelease(c);

    CGContextRef expected = makeContext(W, H);
    clipCircle(expected);
    CGContextFillRect(expected, CGRectMake(0, 0, W, H));

    c = makeContext(W, H);
    clipOuter(c, ROWS, W, H);
    CGContextResetClip(c);
    clipCircle(c);
    CGContextFillRect(c, CGRectMake(0, 0, W, H));
    check(memcmp(CGBitmapContextGetData(expected), CGBitmapContextGetData(c), W * H * 4) == 0,
          "the clip after a reset is the new one alone");
    CGContextRelease(expected);
    CGContextRelease(c);
}

int main(void) {
    checkNestedAndReset();

    for (enum Outer outer = ELLIPSE; outer <= ROWS; outer++) {
        const char *name = outer == ELLIPSE ? "elliptical" : "62 row";
        double small = cycle(outer, 320, 248), large = cycle(outer, 1920, 1116);

        printf("under an %s clip: %.4f ms in 320x248, %.4f ms in 1920x1116\n", name, small * 1000, large * 1000);
        // 27 times the area
        if (large > 4 * small + 0.00005) {
            fprintf(stderr, "FAIL the cost under a %s clip grows with the context\n", name);
            failures++;
        }
        checkRestored(outer, clipCircle, "a path clip");
        checkRestored(outer, clipImage, "a mask clip");
    }

    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
