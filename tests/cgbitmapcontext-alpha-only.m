/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An alpha-only bitmap context: CGBitmapContextCreate accepts a NULL color space with kCGImageAlphaOnly and
// 8 bits per component, one byte per pixel, as documented in the table of supported pixel formats of
// CGBitmapContextCreate. Drawing accumulates coverage in the alpha channel: the context gets alpha, drawn
// shapes add their alpha, and clearing leaves 0. Also: the context reports 8 bits per pixel, no color space
// and the alpha-only bitmap info; selecting a font, setting the text drawing mode and measuring text
// (CGContextShowTextAtPoint with an invisible drawing mode, which draws nothing) work on it.
// Results as on macOS 26.7.3. Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static void expect(int ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

int main(void) {
    enum { W = 32, H = 16 };
    unsigned char *data = calloc(W, H);
    CGContextRef bitmap = CGBitmapContextCreate(data, W, H, 8, W, NULL, kCGImageAlphaOnly);
    expect(bitmap != NULL, "CGBitmapContextCreate accepts a NULL color space with kCGImageAlphaOnly");
    if (!bitmap) {
        free(data);
        return 1;
    }
    expect(CGBitmapContextGetBitsPerPixel(bitmap) == 8, "8 bits per pixel");
    expect(CGBitmapContextGetBitsPerComponent(bitmap) == 8, "8 bits per component");
    expect(CGBitmapContextGetBytesPerRow(bitmap) == W, "bytes per row");
    expect(CGBitmapContextGetAlphaInfo(bitmap) == kCGImageAlphaOnly, "alpha info is alpha only");
    expect(CGBitmapContextGetColorSpace(bitmap) == NULL, "no color space");
    expect(CGBitmapContextGetData(bitmap) == data, "data is the caller's buffer");

    // Filling a rectangle writes its alpha to the pixels, and nothing outside it
    CGContextSetGrayFillColor(bitmap, 0.0, 1.0);
    CGContextFillRect(bitmap, CGRectMake(0, 0, 8, 8));
    int inside = 1, outside = 1;
    for (int y = 0; y < H; ++y)
        for (int x = 0; x < W; ++x) {
            // the origin of a bitmap context is at the bottom left, the first row of data is the top
            int inRect = x < 8 && y >= H - 8;
            if (inRect && data[y * W + x] != 255) inside = 0;
            if (!inRect && data[y * W + x] != 0) outside = 0;
        }
    expect(inside, "fill covers the rectangle with alpha 255");
    expect(outside, "fill leaves the rest at 0");

    // Global alpha scales what is drawn: a half transparent fill over zeros gives about 128
    CGContextClearRect(bitmap, CGRectMake(0, 0, W, H));
    CGContextSetAlpha(bitmap, 0.5);
    CGContextFillRect(bitmap, CGRectMake(16, 0, 8, 8));
    int v = data[(H - 1) * W + 16];
    expect(v >= 126 && v <= 130, "alpha 0.5 fill gives about 128");
    CGContextClearRect(bitmap, CGRectMake(0, 0, W, H));
    expect(data[(H - 1) * W + 16] == 0, "clearing gives 0");

    // Text on an alpha-only context: measuring with the invisible mode advances the text position
    CGContextSetShouldSubpixelQuantizeFonts(bitmap, false);
    CGContextSelectFont(bitmap, "Helvetica", 10.0, kCGEncodingMacRoman);
    CGContextSetTextDrawingMode(bitmap, kCGTextInvisible);
    CGContextShowTextAtPoint(bitmap, 2, 2, "Q", 1);
    CGPoint end = CGContextGetTextPosition(bitmap);
    expect(end.x > 2.0, "invisible text advances the text position");
    int touched = 0;
    for (int i = 0; i < W * H; ++i)
        touched += data[i] != 0;
    expect(touched == 0, "invisible text draws nothing");

    // Filled text draws coverage, and advances by the same amount
    CGContextSetTextDrawingMode(bitmap, kCGTextFill);
    CGContextShowTextAtPoint(bitmap, 2, 2, "Q", 1);
    touched = 0;
    for (int i = 0; i < W * H; ++i)
        touched += data[i] != 0;
    expect(touched > 5, "filled text draws coverage");
    expect(CGContextGetTextPosition(bitmap).x == end.x, "filled text advances like invisible text");
    CGContextRelease(bitmap);
    free(data);
    return failures ? 1 : 0;
}
