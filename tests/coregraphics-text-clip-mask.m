// Copyright (C) 2026 Lubos Dolezel
//
// Text stays inside the clip of a context, also where the clip is several rectangles or a path and not one rectangle.
//
// Build: clang -fobjc-arc -framework Foundation -framework ApplicationServices coregraphics-text-clip-mask.m
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <string.h>

enum { W = 200, H = 90 };
static int failures;

// The pixels of rows from...to (counted from the top of the bitmap) that are no longer white.
static int inked(const unsigned char *pixels, int from, int to) {
    int count = 0;
    for (int y = from; y < to; y++)
        for (int x = 0; x < W; x++)
            if (pixels[(y * W + x) * 4] != 0xFF)
                count++;
    return count;
}

// Three lines of text, one in each third of the bitmap.
static void drawLines(CGContextRef context) {
    CGContextSetGrayFillColor(context, 0, 1);
    CGContextSelectFont(context, "Helvetica", 20, kCGEncodingMacRoman);
    for (int i = 0; i < 3; i++)
        CGContextShowTextAtPoint(context, 10, 8 + 30 * i, "MMMMMMMM", 8);
}

static void checkClip(const char *name, void (^clip)(CGContextRef)) {
    static unsigned char pixels[W * H * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    memset(pixels, 0xFF, sizeof(pixels));
    CGContextSaveGState(context);
    clip(context);
    drawLines(context);
    CGContextRestoreGState(context);

    int top = inked(pixels, 0, 30), middle = inked(pixels, 30, 60), bottom = inked(pixels, 60, 90);
    printf("%s: inked pixels %d / %d / %d\n", name, top, middle, bottom);
    if (top == 0 || middle != 0 || bottom == 0) {
        printf("FAIL %s\n", name);
        failures++;
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);
}

int main(void) {
    checkClip("two rectangles", ^(CGContextRef context) {
        CGRect rects[2] = { CGRectMake(0, 0, W, 30), CGRectMake(0, 60, W, 30) };
        CGContextClipToRects(context, rects, 2);
    });
    checkClip("path", ^(CGContextRef context) {
        // rectangles off whole pixels go through the path rasterizer
        CGContextBeginPath(context);
        CGContextAddRect(context, CGRectMake(0.5, 0, W - 1, 30));
        CGContextAddRect(context, CGRectMake(0.5, 60, W - 1, 30));
        CGContextClip(context);
    });
    printf("%s (%d failures)\n", failures ? "FAILED" : "PASS", failures);
    return failures ? 1 : 0;
}
