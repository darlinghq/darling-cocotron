// Copyright (C) 2026 Lubos Dolezel
//
// Bitmap contexts with 16-bit integer components: RGB with premultiplied or skipped last component (64 bits a pixel)
// and gray without alpha (16 bits), big-endian unless the byte order says little. The other combinations are refused.
// Values observed on macOS 26.7.3.
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d (gray %d alpha %u order %d): %s\n", __LINE__, gray, alpha, order, #c); failures++; } } while (0)

int main(void)
{
    for (int gray = 0; gray <= 1; gray++) {
        CGColorSpaceRef space = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
        for (uint32_t alpha = 0; alpha <= 7; alpha++)
        for (int order = 0; order < 3; order++) {
            uint32_t info = alpha | (order == 1 ? kCGBitmapByteOrder16Little : order == 2 ? kCGBitmapByteOrder16Big : 0);
            CGContextRef context = CGBitmapContextCreate(NULL, 3, 2, 16, 0, space, info);
            bool supported = gray ? alpha == kCGImageAlphaNone
                                  : alpha == kCGImageAlphaPremultipliedLast || alpha == kCGImageAlphaNoneSkipLast;
            CHECK((context != NULL) == supported);
            if (context == NULL || !supported)
                continue;
            CHECK(CGBitmapContextGetBitsPerPixel(context) == (gray ? 16 : 64));

            if (gray)
                CGContextSetGrayFillColor(context, 0.25, 1);
            else
                CGContextSetRGBFillColor(context, 1, 0.5, 0.25, 1);
            CGContextFillRect(context, CGRectMake(0, 0, 1, 2));
            if (gray)
                CGContextSetGrayFillColor(context, 1, 0.5);
            else
                CGContextSetRGBFillColor(context, 0, 1, 0, 0.5);
            CGContextFillRect(context, CGRectMake(1, 0, 1, 2));

            const uint8_t *bytes = CGBitmapContextGetData(context);
            const uint16_t rgb[12] = {0xffff, 0x8000, 0x4000, 0xffff, 0, 0x8000, 0, 0x8000, 0, 0, 0, 0};
            const uint16_t grays[3] = {0x4000, 0x8000, 0};
            const uint16_t *expected = gray ? grays : rgb;
            for (int i = 0; i < (gray ? 3 : 12); i++) {
                unsigned value = order == 1 ? bytes[2 * i] | bytes[2 * i + 1] << 8 : bytes[2 * i] << 8 | bytes[2 * i + 1];
                // what a skipped component holds is not specified
                if (alpha != kCGImageAlphaNoneSkipLast || i % 4 != 3)
                    CHECK(value == expected[i]);
            }
            CGImageRef image = CGBitmapContextCreateImage(context);
            CHECK(image != NULL && CGImageGetBitsPerComponent(image) == 16);
            CGImageRelease(image);
            CGContextRelease(context);
        }
        CGColorSpaceRelease(space);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
