// Copyright (C) 2026 Lubos Dolezel
//
// CGGradientCreateWithColors with a NULL colour space, and with grey colours in an RGB gradient.
// macOS 10.14 makes a gradient in each of these cases.
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

// The first and last pixel of the gradient drawn over four pixels.
static void draw(CGGradientRef gradient, CGColorSpaceRef rgb, unsigned char first[4], unsigned char last[4])
{
    unsigned char pixels[16] = { 0 };
    CGContextRef context = CGBitmapContextCreate(pixels, 4, 1, 8, 16, rgb, kCGImageAlphaPremultipliedLast);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0), CGPointMake(4, 0),
        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGContextRelease(context);
    for (int i = 0; i < 4; i++) {
        first[i] = pixels[i];
        last[i] = pixels[12 + i];
    }
}

static void checkGreyToRed(CGColorSpaceRef space, CGColorSpaceRef rgb, CFArrayRef colors)
{
    CGGradientRef gradient = CGGradientCreateWithColors(space, colors, NULL);
    CHECK(gradient != NULL);
    if (gradient == NULL)
        return;
    unsigned char first[4], last[4];
    draw(gradient, rgb, first, last);
    CHECK(abs(first[0] - first[1]) < 60 && abs(first[1] - first[2]) < 10); // mostly grey
    CHECK(last[0] > 200 && last[1] < 80 && last[2] < 80);                  // mostly red
    CGGradientRelease(gradient);
}

int main(void)
{
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    const CGFloat grayComponents[] = { 0.5, 1 };
    const CGFloat redComponents[] = { 1, 0, 0, 1 };
    CGColorRef grayColor = CGColorCreate(gray, grayComponents);
    CGColorRef redColor = CGColorCreate(rgb, redComponents);

    const void *mixed[] = { grayColor, redColor };
    CFArrayRef mixedColors = CFArrayCreate(NULL, mixed, 2, &kCFTypeArrayCallBacks);
    checkGreyToRed(NULL, rgb, mixedColors);
    checkGreyToRed(rgb, rgb, mixedColors);

    const void *grays[] = { grayColor, grayColor };
    CFArrayRef grayColors = CFArrayCreate(NULL, grays, 2, &kCFTypeArrayCallBacks);
    CGGradientRef gradient = CGGradientCreateWithColors(NULL, grayColors, NULL);
    CHECK(gradient != NULL);
    CGGradientRelease(gradient);

    CFArrayRef empty = CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
    CHECK(CGGradientCreateWithColors(NULL, empty, NULL) == NULL);

    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
