/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * CGContextSetShadowWithColor (CoreGraphics reference): while a shadow is set, what is painted (a path fill, an image, a
 * shading) also casts it, offset by the given size in the base space of the context (a positive height is upwards in a
 * bitmap context whose first row is its top) and drawn in the given colour under the object; a shadow with a NULL colour
 * turns the shadow off; a transparency layer is shadowed as a whole.
 */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } else printf("PASS %s\n", #cond); } while (0)

static CGContextRef bitmap(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 24, 24, 8, 96, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    return context;
}

// Pixel at x, y counted from the lower left (the bitmap's first row is the top).
static const unsigned char *at(CGContextRef context, int x, int y) {
    return (const unsigned char *) CGBitmapContextGetData(context) + (23 - y) * 96 + x * 4;
}

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat blackComponents[4] = {0, 0, 0, 1};
    CGColorRef black = CGColorCreate(space, blackComponents);

    // a filled rectangle with a hard shadow 5 to the right and 5 below
    CGContextRef c = bitmap();
    CGContextSetRGBFillColor(c, 0.5, 0.5, 0.5, 1);   // an opaque backdrop is not part of what casts the shadow
    CGContextFillRect(c, CGRectMake(0, 0, 24, 24));
    CGContextSetShadowWithColor(c, CGSizeMake(5, -5), 0, black);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(4, 12, 8, 8));
    const unsigned char *p = at(c, 7, 15);
    CHECK(p[0] > 240 && p[1] < 10 && p[3] > 240);   // the rectangle itself, red
    p = at(c, 14, 9);
    CHECK(p[0] < 10 && p[1] < 10 && p[2] < 10 && p[3] > 240);  // its shadow: black, below and right of it
    p = at(c, 14, 15);
    CHECK(p[0] > 120 && p[0] < 135 && p[3] > 240);   // to the right of the rectangle, above the shadow: the backdrop
    p = at(c, 2, 2);
    CHECK(p[0] > 120 && p[0] < 135 && p[3] > 240);
    CGContextRelease(c);

    // a shadow turned off again casts none
    c = bitmap();
    CGContextSetShadowWithColor(c, CGSizeMake(5, -5), 0, black);
    CGContextSetShadowWithColor(c, CGSizeZero, 0, NULL);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(4, 12, 8, 8));
    CHECK(at(c, 14, 9)[3] == 0);
    CGContextRelease(c);

    // a transparency layer is shadowed as a whole, once: where the two rectangles overlap there is one shadow
    c = bitmap();
    CGFloat halfComponents[4] = {0, 0, 0, 0.5};
    CGColorRef half = CGColorCreate(space, halfComponents);
    CGContextSetShadowWithColor(c, CGSizeMake(0, -10), 0, half);
    CGContextBeginTransparencyLayer(c, NULL);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(4, 12, 8, 8));
    CGContextFillRect(c, CGRectMake(4, 14, 8, 8));
    CGContextEndTransparencyLayer(c);
    p = at(c, 7, 7);
    CHECK(p[3] > 120 && p[3] < 136);                // half opaque black from a single shadow
    CGContextRelease(c);

    // The blur radius is twice the standard deviation of the Gaussian blur. Observed on macOS 26.7.3 (a 40x20 white
    // rectangle, black shadow moved 20 down, blur 2, bitmap context 80x80): the alpha down the shadow's lower edge (at
    // y = 20) is 241 at y = 21, 179 at y = 20, 76 at y = 19, 14 at y = 18.
    {
        CGContextRef b = CGBitmapContextCreate(NULL, 80, 80, 8, 320, space, kCGImageAlphaPremultipliedLast);
        CGContextSetShadowWithColor(b, CGSizeMake(0, -20), 2, black);
        CGContextSetRGBFillColor(b, 1, 1, 1, 1);
        CGContextFillRect(b, CGRectMake(20, 40, 40, 20));
        const unsigned char *bp = CGBitmapContextGetData(b);
        int expected[] = {241, 179, 76, 14}, ok = 1;
        for (int i = 0; i < 4; i++) {
            int a = bp[(79 - (21 - i)) * 320 + 40 * 4 + 3];
            if (a < expected[i] - 14 || a > expected[i] + 14) {
                ok = 0;
                printf("alpha at y=%d is %d, expected about %d\n", 21 - i, a, expected[i]);
            }
        }
        CHECK(ok);
        CGContextRelease(b);
    }

    CGColorRelease(half);
    CGColorRelease(black);
    CGColorSpaceRelease(space);
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
