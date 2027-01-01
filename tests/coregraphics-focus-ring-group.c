// Copyright (C) 2026 Lubos Dolezel
//
// A focus ring style that is set when a transparency layer begins gives one ring around everything that is drawn into
// the layer, below it, above it or in place of it. The expected pixels are those of HIThemeBeginFocus, which draws such
// rings, on macOS 10.14.4 and 26.7.3 (black-box observation).
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 60, H = 40 };
static unsigned char pixels[W * H * 4];
static int failures;

static void check(const char *what, int x, int y, int r, int g, int b, int a) {
    unsigned char *p = pixels + (y * W + x) * 4;

    if (abs(p[0] - r) > 3 || abs(p[1] - g) > 3 || abs(p[2] - b) > 3 || abs(p[3] - a) > 3) {
        fprintf(stderr, "FAIL %s (%d, %d): %d %d %d %d instead of %d %d %d %d\n", what, x, y, p[0], p[1], p[2], p[3], r, g,
                b, a);
        failures++;
    }
}

static CGContextRef begin(CGFocusRingOrdering ordering, CGImageAlphaInfo alphaInfo, CGFloat scale) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat blue[4] = {60 / 255.0, 154 / 255.0, 252 / 255.0, 1};
    CGColorRef color = CGColorCreate(space, blue);
    CGFocusRingStyle ring;

    memset(pixels, alphaInfo == kCGImageAlphaNoneSkipLast ? 255 : 0, sizeof(pixels));
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space, alphaInfo);
    memset(&ring, 0, sizeof(ring));
    ring.ordering = ordering;
    ring.alpha = 0.5;
    ring.radius = 2;
    CGStyleRef style = CGStyleCreateFocusRingWithColor(&ring, color);
    CGContextScaleCTM(context, scale, scale);
    CGContextSaveGState(context);
    CGContextSetStyle(context, style);
    CGContextBeginTransparencyLayer(context, NULL);
    CGStyleRelease(style);
    CGColorRelease(color);
    CGColorSpaceRelease(space);
    return context;
}

static void end(CGContextRef context) {
    CGContextEndTransparencyLayer(context);
    CGContextRestoreGState(context);
    CGContextRelease(context);
}

// QUIRK test: see O2SurfaceFocusRing.
static void test_quirk_focus_ring_of_group(void) {
    CGContextRef c = begin(kCGFocusRingOrderingNone, kCGImageAlphaPremultipliedLast, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(12, 12, 36, 16));
    CGContextSetRGBFillColor(c, 0, 1, 0, 1);
    CGContextFillRect(c, CGRectMake(20, 16, 10, 8));
    end(c);
    check("ring only, far", 9, 20, 0, 0, 0, 0);
    check("ring only, second", 10, 20, 0x1d, 0x4b, 0x7b, 0x7c);
    check("ring only, first", 11, 20, 0x1e, 0x4d, 0x7e, 0x80);
    check("ring only, edge", 12, 20, 0x1e, 0x4d, 0x7e, 0x80);
    check("ring only, inside", 13, 20, 0, 0, 0, 0);
    check("ring only, inner shape", 20, 20, 0, 0, 0, 0);
    check("ring only, corner", 10, 10, 0x03, 0x09, 0x0e, 0x0f);
    check("ring only, by the corner", 11, 10, 0x16, 0x39, 0x5d, 0x5f);

    c = begin(kCGFocusRingOrderingNone, kCGImageAlphaPremultipliedLast, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 0.5);
    CGContextFillRect(c, CGRectMake(12, 12, 36, 16));
    end(c);
    check("half opaque, second", 10, 20, 0x0e, 0x24, 0x3c, 0x3d);
    check("half opaque, edge", 12, 20, 0x0f, 0x26, 0x3f, 0x40);
    check("half opaque, inside", 14, 20, 0, 0, 0, 0);

    c = begin(kCGFocusRingOrderingNone, kCGImageAlphaPremultipliedLast, 2);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(7, 7, 18, 8));
    end(c);
    check("scaled, far", 11, 20, 0, 0, 0, 0);
    check("scaled, second", 12, 20, 0x1d, 0x4b, 0x7b, 0x7c);
    check("scaled, edge", 14, 20, 0x1e, 0x4d, 0x7e, 0x80);
    check("scaled, inside", 15, 20, 0, 0, 0, 0);
}

static void test_ordering(void) {
    CGContextRef c = begin(kCGFocusRingOrderingAbove, kCGImageAlphaPremultipliedLast, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(12, 12, 36, 16));
    end(c);
    check("above, first", 11, 20, 0x1e, 0x4d, 0x7e, 0x80);
    check("above, edge", 12, 20, 0x9d, 0x4d, 0x7e, 0xff);
    check("above, inside", 13, 20, 0xff, 0, 0, 0xff);

    c = begin(kCGFocusRingOrderingBelow, kCGImageAlphaPremultipliedLast, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(12, 12, 36, 16));
    end(c);
    check("below, first", 11, 20, 0x1e, 0x4d, 0x7e, 0x80);
    check("below, edge", 12, 20, 0xff, 0, 0, 0xff);
}

// The context's own pixels have no alpha, as those of a window.
static void test_opaque_context(void) {
    CGContextRef c = begin(kCGFocusRingOrderingNone, kCGImageAlphaNoneSkipLast, 1);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(12, 12, 36, 16));
    end(c);
    for (int i = 3; i < W * H * 4; i += 4)
        pixels[i] = 255;
    check("opaque, far", 5, 20, 255, 255, 255, 255);
    check("opaque, first", 11, 20, 0x9d, 0xcc, 0xfd, 255);
    check("opaque, inside", 20, 20, 255, 255, 255, 255);
}

int main(void) {
    test_quirk_focus_ring_of_group();
    test_ordering();
    test_opaque_context();
    if (failures == 0)
        printf("PASS coregraphics-focus-ring-group\n");
    return failures != 0;
}
