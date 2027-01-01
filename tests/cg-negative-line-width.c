// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: a negative line width strokes like a width of 1 (a width of 0 strokes
// nothing). The behaviour is not documented; it was observed on macOS 26.7.3 with
// widths -2, -1 and -0.5, which gave the same pixels as a width of 1, for an open
// line and for a closed path.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define W 60
#define H 60

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); putchar('\n'); } } while (0)

// Strokes the path with the width, returns the coverage (sum of alpha) and the pixels in out.
static long stroke(CGFloat width, int closed, unsigned char *out) {
    memset(out, 0, W * H * 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(out, W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextMoveToPoint(ctx, 10, 30);
    CGContextAddLineToPoint(ctx, 50, 30);
    if (closed) {
        CGContextAddLineToPoint(ctx, 30, 50);
        CGContextClosePath(ctx);
    }
    CGContextSetRGBStrokeColor(ctx, 1, 0, 0, 1);
    CGContextSetLineWidth(ctx, width);
    CGContextStrokePath(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    long sum = 0;
    for (int i = 0; i < W * H; i++)
        sum += out[i * 4 + 3];
    return sum;
}

int main(void) {
    unsigned char *a = malloc(W * H * 4), *b = malloc(W * H * 4);
    for (int closed = 0; closed < 2; closed++) {
        long one = stroke(1, closed, a);
        CHECK(one > 0, "width 1 strokes (closed=%d)", closed);
        CHECK(stroke(0, closed, b) == 0, "width 0 strokes nothing (closed=%d)", closed);
        static const CGFloat negatives[] = {-0.5, -1, -2};
        for (int i = 0; i < 3; i++) {
            long n = stroke(negatives[i], closed, b);
            CHECK(n == one && memcmp(a, b, W * H * 4) == 0,
                  "width %g strokes like width 1 (closed=%d): coverage %ld, expected %ld", negatives[i], closed, n, one);
        }
        CHECK(stroke(2, closed, b) > one, "width 2 is wider than width 1 (closed=%d)", closed);
    }
    free(a);
    free(b);
    if (failures == 0)
        puts("PASS: a negative line width strokes like a width of 1");
    return failures != 0;
}
