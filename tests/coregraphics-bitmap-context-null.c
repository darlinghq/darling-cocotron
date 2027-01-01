// Copyright (C) 2026 Darling contributors
//
// CGBitmapContextCreate returns NULL when it cannot make a bitmap. A program that does not look at the result goes on with
// NULL, and on macOS none of these calls crashes then: they return 0 or NULL and draw nothing. Also which sizes have no
// bitmap (see the QUIRK comment in O2BitmapContext.m). All of it was observed on macOS 26.7.3.
// "coregraphics-bitmap-context-null small" leaves out the row of 2 GB, which macOS refuses. A system that makes such a
// bitmap reserves the memory, but nothing writes to it here.
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>

extern void CGContextSetAllowsFontSmoothing(CGContextRef, bool);
extern bool CGContextGetAllowsFontSmoothing(CGContextRef);
extern void CGContextSetAllowsFontSubpixelQuantization(CGContextRef, bool);
extern void CGContextSetShouldSubpixelQuantizeFonts(CGContextRef, bool);
extern void CGContextSetAllowsFontSubpixelPositioning(CGContextRef, bool);
extern void CGContextSetShouldSubpixelPositionFonts(CGContextRef, bool);

static int failures;

static void expect(int ok, const char *what) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", what);
    failures += !ok;
}

static int hasBitmap(void *data, size_t width, size_t height, size_t bytesPerRow) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(data, width, height, 8, bytesPerRow, space, kCGImageAlphaPremultipliedFirst);
    int made = context != NULL;
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return made;
}

int main(int argc, char **argv) {
    static uint32_t pixels[16];

    setvbuf(stdout, NULL, _IONBF, 0);
    expect(hasBitmap(NULL, 4, 4, 0), "4x4 has a bitmap");
    expect(!hasBitmap(NULL, 0, 0, 0) && !hasBitmap(NULL, 0, 4, 0) && !hasBitmap(NULL, 4, 0, 0), "an empty size has none");
    expect(!hasBitmap(pixels, 0, 0, 16) && !hasBitmap(pixels, 0, 4, 16) && !hasBitmap(pixels, 4, 0, 16),
           "nor has one with the caller's data");
    expect(!hasBitmap(NULL, SIZE_MAX, 1, 0), "a width of SIZE_MAX has none");
    if (argc < 2)
        expect(!hasBitmap(NULL, (size_t) 1 << 29, 1, 0), "a row of 2 GB has none");

    CGContextRef none = NULL;
    expect(CGBitmapContextGetData(none) == NULL, "data");
    expect(CGBitmapContextGetWidth(none) == 0 && CGBitmapContextGetHeight(none) == 0, "width and height");
    expect(CGBitmapContextGetBitsPerComponent(none) == 0 && CGBitmapContextGetBitsPerPixel(none) == 0, "bits");
    expect(CGBitmapContextGetBytesPerRow(none) == 0, "bytes per row");
    expect(CGBitmapContextGetColorSpace(none) == NULL, "color space");
    expect(CGBitmapContextGetAlphaInfo(none) == kCGImageAlphaNone && CGBitmapContextGetBitmapInfo(none) == 0, "bitmap info");
    expect(CGBitmapContextCreateImage(none) == NULL, "image");
    CGContextSetAllowsFontSmoothing(none, false);
    expect(CGContextGetAllowsFontSmoothing(none), "font smoothing is allowed");
    CGContextSetAllowsFontSubpixelQuantization(none, true);
    CGContextSetShouldSubpixelQuantizeFonts(none, true);
    CGContextSetAllowsFontSubpixelPositioning(none, true);
    CGContextSetShouldSubpixelPositionFonts(none, true);
    expect(1, "the font switches return");
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}
