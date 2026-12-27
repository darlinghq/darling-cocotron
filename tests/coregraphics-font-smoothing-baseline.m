// Copyright (C) 2026 Lubos Dolezel
//
// Font smoothing makes glyphs heavier without moving them down: the row under the baseline stays empty.
//
// Build: clang -framework Foundation -framework ApplicationServices coregraphics-font-smoothing-baseline.m
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>

enum { W = 200, H = 60, BASELINE = 40 };  // the first row under the baseline, counted from the top
static int failures;

// The coverage of each row, and of all of them.
static long draw(int smooth, long *rows) {
    static unsigned char pixels[W * H * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    memset(pixels, 0xFF, sizeof(pixels));
    CGContextSetGrayFillColor(context, 0, 1);
    CGContextSetShouldSmoothFonts(context, smooth);
    CGContextSelectFont(context, "Helvetica", 32, kCGEncodingMacRoman);
    CGContextShowTextAtPoint(context, 10, H - BASELINE, "HIHI", 4);
    long total = 0;
    for (int y = 0; y < H; y++) {
        rows[y] = 0;
        for (int x = 0; x < W; x++)
            rows[y] += 255 - pixels[(y * W + x) * 4 + 1];
        total += rows[y];
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return total;
}

#define CHECK(condition, what) do { if (!(condition)) { printf("FAIL %s\n", what); failures++; } } while (0)

int main(void) {
    long plain[H], smoothed[H];
    long plainTotal = draw(0, plain), smoothedTotal = draw(1, smoothed);
    CHECK(plain[BASELINE - 1] > 0 && plain[BASELINE] == 0, "plain glyphs stand on the baseline");
    CHECK(smoothedTotal > plainTotal, "smoothing makes the glyphs heavier");
    // QUIRK: smoothing adds nothing below the baseline, as on macOS 26.7.3 (black-box observation).
    CHECK(smoothed[BASELINE] == 0, "nothing under the baseline with smoothing");
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
