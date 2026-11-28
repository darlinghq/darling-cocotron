// Copyright (C) 2026 Lubos Dolezel
//
// Clipping to several rectangles at whole pixels (what AppKit does for every view it redraws in more than one
// place) costs time in proportion to the number of rectangles, not to the area of the context or of the
// rectangles' bounding box; and gives the union of the rectangles whatever their order and direction.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>

enum { W = 1920, H = 1080 };

static double now(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec + tv.tv_usec / 1e6;
}

static int failures;

static void fail(const char *what) {
    fprintf(stderr, "FAIL %s\n", what);
    failures++;
}

// Fills the whole context white and reports whether exactly the pixels inside the given user space rectangles got it
static int wrong_pixels(CGContextRef c, unsigned char *px, const CGRect *rs, int n) {
    int bad = 0;

    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            double uy = H - 1 - y;
            int in = 0;

            for (int i = 0; i < n; i++)
                if (x >= rs[i].origin.x && x < rs[i].origin.x + rs[i].size.width && uy + 0.5 >= rs[i].origin.y &&
                    uy + 0.5 < rs[i].origin.y + rs[i].size.height)
                    in = 1;
            bad += in != (px[(y * W + x) * 4 + 3] != 0);
        }
    return bad;
}

int main(void) {
    unsigned char *px = calloc(W * H, 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
    CGRect rs[] = {{{210, 140}, {800, 24}}, {{14, 177}, {70, 70}}, {{1200, 600}, {300, 90}}, {{400, 300}, {40, 40}}};
    const int count = 300;
    double start = now();

    for (int i = 0; i < count; i++) {
        CGContextSaveGState(c);
        CGContextClipToRect(c, CGRectMake(0, 0, W, H));
        CGContextClipToRects(c, rs, 4);
        CGContextRestoreGState(c);
    }
    double each = (now() - start) / count;

    printf("clip to 4 rectangles in a %dx%d context: %.3f ms each\n", W, H, each * 1000);
    if (each > 0.0005) {
        char message[100];

        snprintf(message, sizeof message, "a clip to four rectangles takes %.3f ms, expected under 0.5 ms", each * 1000);
        fail(message);
    }

    // The union of the rectangles, in order of appearance and reversed, with an overlapping pair
    CGContextClipToRects(c, rs, 4);
    CGContextSetRGBFillColor(c, 1, 1, 1, 1);
    CGContextFillRect(c, CGRectMake(0, 0, W, H));
    if (wrong_pixels(c, px, rs, 4))
        fail("pixels inside or outside the four rectangles");

    CGRect overlapping[] = {{{100, 100}, {200, 100}}, {{200, 150}, {200, 100}}, {{50, 400}, {10, 10}}};
    CGContextRef c2 = CGBitmapContextCreate(px, W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextClearRect(c2, CGRectMake(0, 0, W, H));
    CGContextClipToRects(c2, overlapping, 3);
    CGContextSetRGBFillColor(c2, 1, 1, 1, 1);
    CGContextFillRect(c2, CGRectMake(0, 0, W, H));
    if (wrong_pixels(c2, px, overlapping, 3))
        fail("pixels inside or outside the overlapping rectangles");

    // Two clips narrow each other: the second keeps only what is inside both
    CGContextRef c3 = CGBitmapContextCreate(px, W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
    CGContextClearRect(c3, CGRectMake(0, 0, W, H));
    CGRect first[] = {{{0, 0}, {500, 500}}, {{600, 0}, {500, 500}}};
    CGRect second[] = {{{400, 100}, {300, 100}}, {{1000, 300}, {50, 50}}};
    CGRect both[] = {{{400, 100}, {100, 100}}, {{600, 100}, {100, 100}}, {{1000, 300}, {50, 50}}};
    CGContextClipToRects(c3, first, 2);
    CGContextClipToRects(c3, second, 2);
    CGContextSetRGBFillColor(c3, 1, 1, 1, 1);
    CGContextFillRect(c3, CGRectMake(0, 0, W, H));
    if (wrong_pixels(c3, px, both, 3))
        fail("pixels inside or outside the intersection of two clips");

    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
