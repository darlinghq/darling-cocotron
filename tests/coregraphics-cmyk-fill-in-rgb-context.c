/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A device CMYK fill colour (CGContextSetCMYKFillColor, the PDF k operator) painted into an RGB bitmap context is
 * converted to RGB: no ink is white, full black ink is black, and cyan, magenta and yellow keep their hues. (The exact
 * values are the device's choice: macOS 26.7.3 gives 255,255,254 for no ink, 26,25,25 for full black, 0,163,218 for
 * cyan and 216,35,42 for magenta with yellow, so the ranges below are wide.)
 */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } else printf("PASS %s\n", #cond); } while (0)

static void fill(double c, double m, double y, double k, unsigned char *pixel) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 4, 8, 16, space, kCGImageAlphaPremultipliedLast);
    CGContextSetCMYKFillColor(context, c, m, y, k, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 4, 4));
    const unsigned char *p = CGBitmapContextGetData(context);
    pixel[0] = p[0]; pixel[1] = p[1]; pixel[2] = p[2]; pixel[3] = p[3];
    CGContextRelease(context);
    CGColorSpaceRelease(space);
}

int main(void) {
    unsigned char p[4];
    fill(0, 0, 0, 0, p);
    CHECK(p[0] > 245 && p[1] > 245 && p[2] > 245 && p[3] == 255);   // no ink: white
    fill(0, 0, 0, 1, p);
    CHECK(p[0] < 40 && p[1] < 40 && p[2] < 40 && p[3] == 255);      // full black
    fill(1, 0, 0, 0, p);
    CHECK(p[0] < 40 && p[2] > 180);                                 // cyan
    fill(0, 1, 1, 0, p);
    CHECK(p[0] > 200 && p[1] < 60 && p[2] < 60);                    // magenta and yellow: red
    fill(0, 0, 0, 0.5, p);
    CHECK(p[0] > 100 && p[0] < 170 && p[1] > 100 && p[1] < 170);    // half black: mid grey
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
