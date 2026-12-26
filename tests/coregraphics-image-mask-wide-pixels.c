// Copyright (C) 2026 Lubos Dolezel
//
// An 8-bit image mask made from 16 or 32 bit pixels takes the first byte of each pixel and becomes a packed 8-bit mask
// (the results are those of macOS 26.7.3, black-box observation). Prints PASS, or the failures with a non-zero status.
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (%zu bpp)\n", label, bpp); failures++; } } while (0)

static void run(size_t bpp) {
    static unsigned char pixels[8];
    size_t bytes = bpp / 8;

    for (size_t p = 0; p < 2; p++)
        for (size_t i = 0; i < bytes; i++)
            pixels[p * bytes + i] = (unsigned char)(40 * (i + 1) + p * 7);
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, 2 * bytes, NULL);
    CGImageRef mask = CGImageMaskCreate(2, 1, 8, bpp, 2 * bytes, provider, NULL, false);
    CGDataProviderRelease(provider);
    CHECK(mask != NULL, "the mask is made");
    if (mask == NULL)
        return;
    CHECK(CGImageIsMask(mask) && CGImageGetBitsPerPixel(mask) == 8 && CGImageGetBytesPerRow(mask) == 2, "packed");

    unsigned char out[8] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(out, 2, 1, 8, 8, space, kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextDrawImage(context, CGRectMake(0, 0, 2, 1), mask);
    CHECK(out[3] >= 214 && out[3] <= 216 && out[7] >= 207 && out[7] <= 209, "the first byte of each pixel masks");
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CGImageRelease(mask);
}

int main(void) {
    run(8);
    run(16);
    run(32);
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
