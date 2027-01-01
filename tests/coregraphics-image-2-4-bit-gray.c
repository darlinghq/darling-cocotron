// CFLAGS: -framework CoreGraphics
// DeviceGray images and image masks of 2 and 4 bits a pixel, the first pixel in the high bits of a byte. The samples
// are spread over black to white in an image, and over opaque to transparent in a mask.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

enum { W = 19, H = 2 };

static int failures;

static int sample(int bits, int x, int y) {
    return (x * 7 + y * 3) & ((1 << bits) - 1);
}

static void draw(CGImageRef image, unsigned char out[H][W][4]) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(out, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextDrawImage(context, CGRectMake(0, 0, W, H), image);
    CGContextRelease(context);
    CGColorSpaceRelease(rgb);
}

static void check(int bits, int isMask) {
    size_t bytesPerRow = (W * bits + 7) / 8;
    unsigned char data[H * W] = {0}, out[H][W][4] = {{{0}}};
    int bad = 0;

    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            data[y * bytesPerRow + x * bits / 8] |= sample(bits, x, y) << (8 - bits - x * bits % 8);
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, data, H * bytesPerRow, NULL);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGImageRef image = isMask ? CGImageMaskCreate(W, H, bits, bits, bytesPerRow, provider, NULL, false)
                              : CGImageCreate(W, H, bits, bits, bytesPerRow, gray, kCGImageAlphaNone, provider, NULL,
                                              false, kCGRenderingIntentDefault);
    if (image != NULL)
        draw(image, out);
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            int level = sample(bits, x, y) * 255 / ((1 << bits) - 1);
            const unsigned char *p = out[y][x];
            int ok = isMask ? abs(p[0] - (255 - level)) <= 1 && p[1] == 0 && p[2] == 0 && abs(p[3] - (255 - level)) <= 1
                            : abs(p[0] - level) <= 1 && p[1] == p[0] && p[2] == p[0] && p[3] == 255;
            if (!ok && bad++ < 4)
                printf("  pixel (%d,%d) of level %d is %d,%d,%d,%d\n", x, y, level, p[0], p[1], p[2], p[3]);
        }
    printf("%s %d-bit %s%s\n", image != NULL && bad == 0 ? "PASS" : "FAIL", bits, isMask ? "mask" : "image",
           image == NULL ? ": not created" : "");
    failures += image == NULL || bad != 0;
    CGImageRelease(image);
    CGColorSpaceRelease(gray);
    CGDataProviderRelease(provider);
}

int main(void) {
    for (int bits = 1; bits <= 4; bits *= 2) {
        check(bits, 0);
        check(bits, 1);
    }
    return failures != 0;
}
