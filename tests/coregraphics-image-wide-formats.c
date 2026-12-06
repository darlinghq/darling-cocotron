// CGImageCreate accepts the pixel formats the public documentation lists for 16-bit, half-float and 32-bit float
// components (gray, RGB, CMYK; alpha none, skipped, first or last, straight or premultiplied; either byte order),
// the 5-bit RGB format, and CMYK with 8-bit components. Each image is built from known pixels, drawn into an
// 8-bit RGBA bitmap context and read back, and crops of it are drawn the same way. Formats the contract does not
// allow (a pixel size that does not fit the components, rows too short for the pixels) answer NULL, and so does
// the crop of that NULL.
// CMYK is expected through the naive (1 - c) * (1 - k) conversion Onyx2D uses for device CMYK colours; a platform
// that converts through a profile would show other values. Exits non-zero on failure.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { Width = 2, Height = 2 };
enum { Gray, RGB, CMYK };
enum { Int, Float, Half };

typedef struct {
    const char *name;
    int space;
    size_t bpc, bpp;
    CGBitmapInfo info;
    int mode;
    int fiveBit;
} Format;

#define B16L kCGBitmapByteOrder16Little
#define B32L kCGBitmapByteOrder32Little
#define FLT kCGBitmapFloatComponents

static const Format formats[] = {
    {"gray 16/16 none", Gray, 16, 16, kCGImageAlphaNone, Int, 0},
    {"gray 16/16 none 16Little", Gray, 16, 16, kCGImageAlphaNone | B16L, Int, 0},
    {"gray 32f/32 none", Gray, 32, 32, kCGImageAlphaNone | FLT, Float, 0},
    {"gray 16f/16 none", Gray, 16, 16, kCGImageAlphaNone | FLT | B16L, Half, 0},
    {"gray 16/32 alpha last", Gray, 16, 32, kCGImageAlphaLast, Int, 0},
    {"rgb 16/64 premultiplied last", RGB, 16, 64, kCGImageAlphaPremultipliedLast, Int, 0},
    {"rgb 16/64 noneskiplast", RGB, 16, 64, kCGImageAlphaNoneSkipLast, Int, 0},
    {"rgb 16/64 premultiplied first 16Little", RGB, 16, 64, kCGImageAlphaPremultipliedFirst | B16L, Int, 0},
    {"rgb 16/64 alpha last", RGB, 16, 64, kCGImageAlphaLast, Int, 0},
    {"rgb 16/48 none", RGB, 16, 48, kCGImageAlphaNone, Int, 0},
    {"rgb 16f/64 premultiplied last", RGB, 16, 64, kCGImageAlphaPremultipliedLast | FLT | B16L, Half, 0},
    {"rgb 16f/64 noneskiplast", RGB, 16, 64, kCGImageAlphaNoneSkipLast | FLT | B16L, Half, 0},
    {"rgb 32f/128 premultiplied last", RGB, 32, 128, kCGImageAlphaPremultipliedLast | FLT, Float, 0},
    {"rgb 32f/128 noneskiplast", RGB, 32, 128, kCGImageAlphaNoneSkipLast | FLT, Float, 0},
    {"rgb 32f/128 premultiplied last 32Little", RGB, 32, 128, kCGImageAlphaPremultipliedLast | FLT | B32L, Float, 0},
    {"rgb 5/16 noneskipfirst", RGB, 5, 16, kCGImageAlphaNoneSkipFirst, Int, 1},
    {"rgb 5/16 noneskipfirst 16Little", RGB, 5, 16, kCGImageAlphaNoneSkipFirst | B16L, Int, 1},
    {"cmyk 8/32 none", CMYK, 8, 32, kCGImageAlphaNone, Int, 0},
    {"cmyk 16/64 none", CMYK, 16, 64, kCGImageAlphaNone, Int, 0},
    {"cmyk 32f/128 none", CMYK, 32, 128, kCGImageAlphaNone | FLT, Float, 0},
};

// The pixels as straight floats: RGBA for gray and RGB (gray repeats its value), CMYK for CMYK.
static const float rgbaPixels[Width * Height][4] = {
    {1, 0, 0, 1},
    {0, 0.75f, 1, 1},
    {1, 0.5f, 0, 0.5f},
    {0.5f, 0.5f, 0.5f, 1},
};
static const float grayPixels[Width * Height][4] = {
    {0, 0, 0, 1},
    {0.5f, 0.5f, 0.5f, 1},
    {1, 1, 1, 0.5f},
    {1, 1, 1, 1},
};
static const float cmykPixels[Width * Height][4] = {
    {0, 1, 0, 0},
    {0, 0, 1, 0.25f},
    {1, 0, 0, 0},
    {0, 0, 0, 0.5f},
};

static uint16_t halfFromFloat(float v) {
    int exponent;
    float mantissa;

    if (v == 0)
        return 0;
    mantissa = frexpf(v, &exponent);
    return (uint16_t) (((exponent - 1 + 15) << 10) | (int) lroundf((mantissa * 2 - 1) * 1024));
}

static void putComponent(uint8_t *out, const Format *f, int littleEndian, float v) {
    uint32_t bits;
    size_t bytes = f->bpc / 8;

    if (f->mode == Float) {
        memcpy(&bits, &v, 4);
    } else if (f->mode == Half) {
        bits = halfFromFloat(v);
    } else {
        bits = (uint32_t) lroundf(v * (f->bpc == 8 ? 255.0f : 65535.0f));
    }
    for (size_t i = 0; i < bytes; i++)
        out[littleEndian ? i : bytes - 1 - i] = (uint8_t) (bits >> (8 * i));
}

// Fills the pixel bytes of the format and the straight RGBA each pixel must draw as.
static void encode(const Format *f, uint8_t *bytes, float expected[Width * Height][4]) {
    const float(*source)[4] = f->space == Gray ? grayPixels : f->space == CMYK ? cmykPixels : rgbaPixels;
    CGBitmapInfo alpha = f->info & kCGBitmapAlphaInfoMask;
    CGBitmapInfo order = f->info & kCGBitmapByteOrderMask;
    int little = order == kCGBitmapByteOrder16Little || order == kCGBitmapByteOrder32Little;
    int hasSlot = alpha != kCGImageAlphaNone;
    int alphaFirst = alpha == kCGImageAlphaFirst || alpha == kCGImageAlphaPremultipliedFirst ||
                     alpha == kCGImageAlphaNoneSkipFirst;
    int usesAlpha = alpha == kCGImageAlphaFirst || alpha == kCGImageAlphaLast ||
                    alpha == kCGImageAlphaPremultipliedFirst || alpha == kCGImageAlphaPremultipliedLast;
    int premultiplied = alpha == kCGImageAlphaPremultipliedFirst || alpha == kCGImageAlphaPremultipliedLast;
    size_t components = f->space == Gray ? 1 : f->space == RGB ? 3 : 4;
    size_t pixelBytes = f->bpp / 8;

    for (int p = 0; p < Width * Height; p++) {
        float c[4], a;

        memcpy(c, source[p], sizeof(c));
        a = (usesAlpha && f->space != CMYK) ? c[3] : 1;
        if (f->fiveBit) {
            for (int i = 0; i < 3; i++)
                c[i] = (float) lroundf(c[i] * 31) / 31;
        }

        if (f->space == CMYK) {
            for (int i = 0; i < 3; i++)
                expected[p][i] = (1 - c[i]) * (1 - c[3]);
        } else {
            for (int i = 0; i < 3; i++)
                expected[p][i] = c[f->space == Gray ? 0 : i];
        }
        expected[p][3] = a;

        if (f->fiveBit) {
            // x RRRRR GGGGG BBBBB in one 16-bit word
            unsigned word = ((unsigned) lroundf(c[0] * 31) << 10) | ((unsigned) lroundf(c[1] * 31) << 5) |
                            (unsigned) lroundf(c[2] * 31);
            bytes[p * 2 + (little ? 0 : 1)] = (uint8_t) word;
            bytes[p * 2 + (little ? 1 : 0)] = (uint8_t) (word >> 8);
            continue;
        }

        // A skipped alpha slot holds a value that would show if it were read as alpha.
        float slot = usesAlpha ? a : 0;
        float stored[5];
        size_t count = 0;
        if (hasSlot && alphaFirst)
            stored[count++] = slot;
        for (size_t i = 0; i < components; i++)
            stored[count++] = (premultiplied && f->space != CMYK) ? c[i] * a : c[i];
        if (hasSlot && !alphaFirst)
            stored[count++] = slot;
        for (size_t i = 0; i < count; i++)
            putComponent(bytes + p * pixelBytes + i * (f->bpc / 8), f, little, stored[i]);
    }
}

static CGImageRef makeImage(const Format *f, const uint8_t *bytes, size_t bytesPerRow, size_t bpp, size_t length) {
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, bytes, length, NULL);
    CGColorSpaceRef space = f->space == Gray ? CGColorSpaceCreateDeviceGray()
                            : f->space == CMYK ? CGColorSpaceCreateDeviceCMYK()
                                               : CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(Width, Height, f->bpc, bpp, bytesPerRow, space, f->info, provider, NULL, false,
                                     kCGRenderingIntentDefault);

    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    return image;
}

static int byteOf(float v) {
    return (int) lroundf(v * 255);
}

// Draws the image 1:1 into an 8-bit premultiplied RGBA bitmap and checks the pixels starting at (x0, y0) of the
// logical image against it.
static int checkDrawn(const Format *f, const char *what, CGImageRef image, const float expected[Width * Height][4],
                      int x0, int y0)
{
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    uint8_t *pixels = calloc(w * h, 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, w, h, 8, w * 4, rgb, kCGImageAlphaPremultipliedLast);
    int failures = 0;

    CGColorSpaceRelease(rgb);
    CGContextDrawImage(context, CGRectMake(0, 0, w, h), image);
    CGContextRelease(context);
    // Row 0 of the image and of the bitmap are both the top row.
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            const float *e = expected[(y0 + y) * Width + x0 + x];
            const uint8_t *got = pixels + (y * w + x) * 4;
            int want[4] = {byteOf(e[0] * e[3]), byteOf(e[1] * e[3]), byteOf(e[2] * e[3]), byteOf(e[3])};

            for (int i = 0; i < 4; i++) {
                if (abs(got[i] - want[i]) > 2) {
                    printf("FAIL: %s, %s: pixel (%zu,%zu) is %u %u %u %u, expected %d %d %d %d\n", f->name, what,
                           x0 + x, y0 + y, got[0], got[1], got[2], got[3], want[0], want[1], want[2], want[3]);
                    failures++;
                    break;
                }
            }
        }
    }
    free(pixels);
    return failures;
}

// Drawn one pixel to the left, the image shows its second column: spans that start inside a row are read right.
static int checkShifted(const Format *f, CGImageRef image, const float expected[Width * Height][4]) {
    uint8_t pixels[Height * 4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 1, Height, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    int failures = 0;

    CGColorSpaceRelease(rgb);
    CGContextDrawImage(context, CGRectMake(-1, 0, Width, Height), image);
    CGContextRelease(context);
    for (int y = 0; y < Height; y++) {
        const float *e = expected[y * Width + 1];
        int want[4] = {byteOf(e[0] * e[3]), byteOf(e[1] * e[3]), byteOf(e[2] * e[3]), byteOf(e[3])};

        for (int i = 0; i < 4; i++) {
            if (abs(pixels[y * 4 + i] - want[i]) > 2) {
                printf("FAIL: %s, shifted draw: row %d is %u %u %u %u, expected %d %d %d %d\n", f->name, y,
                       pixels[y * 4], pixels[y * 4 + 1], pixels[y * 4 + 2], pixels[y * 4 + 3], want[0], want[1],
                       want[2], want[3]);
                failures++;
                break;
            }
        }
    }
    return failures;
}

// A row of more pixels than one chunk of the reader holds: the marked pixel is read after the first chunk.
static int testLongRow(void) {
    enum { Long = 150, Marked = 130 };
    static uint16_t samples[Long * 4];
    static uint8_t pixels[Long * 4];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    int failures = 0;

    for (int i = 0; i < Long; i++) {
        samples[i * 4 + 0] = i == Marked ? 0xFFFF : 0;
        samples[i * 4 + 1] = i == Marked ? 0 : 0x8080;
        samples[i * 4 + 2] = 0;
        samples[i * 4 + 3] = 0xFFFF;
    }
    // little-endian samples so that the bytes do not depend on the host
    for (int i = 0; i < Long * 4; i++) {
        uint16_t v = samples[i];
        ((uint8_t *) &samples[i])[0] = (uint8_t) v;
        ((uint8_t *) &samples[i])[1] = (uint8_t) (v >> 8);
    }
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, samples, sizeof(samples), NULL);
    CGImageRef image = CGImageCreate(Long, 1, 16, 64, Long * 8, rgb, kCGImageAlphaPremultipliedLast | B16L,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGContextRef context = CGBitmapContextCreate(pixels, Long, 1, 8, Long * 4, rgb, kCGImageAlphaPremultipliedLast);

    CGDataProviderRelease(provider);
    CGColorSpaceRelease(rgb);
    if (image == NULL) {
        CGContextRelease(context);
        printf("FAIL: a 150 pixel wide 16-bit image is NULL\n");
        return 1;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, Long, 1), image);
    CGContextRelease(context);
    CGImageRelease(image);
    for (int i = 0; i < Long; i++) {
        const uint8_t *got = pixels + i * 4;
        int r = i == Marked ? 255 : 0, g = i == Marked ? 0 : 128;

        if (abs(got[0] - r) > 2 || abs(got[1] - g) > 2 || got[2] != 0 || got[3] != 255) {
            printf("FAIL: long row, pixel %d is %u %u %u %u, expected %d %d 0 255\n", i, got[0], got[1], got[2], got[3],
                   r, g);
            failures++;
            break;
        }
    }
    return failures;
}

static int testFormat(const Format *f) {
    uint8_t bytes[Width * Height * 16];
    float expected[Width * Height][4];
    size_t bytesPerRow = Width * f->bpp / 8;
    int failures = 0;

    memset(bytes, 0, sizeof(bytes));
    encode(f, bytes, expected);
    CGImageRef image = makeImage(f, bytes, bytesPerRow, f->bpp, Height * bytesPerRow);
    if (image == NULL) {
        printf("FAIL: %s: CGImageCreate returned NULL\n", f->name);
        return 1;
    }
    failures += checkDrawn(f, "whole image", image, expected, 0, 0);

    failures += checkShifted(f, image, expected);

    static const CGRect crops[] = {{{1, 0}, {1, 2}}, {{0, 1}, {2, 1}}, {{1, 1}, {1, 1}}};
    for (size_t i = 0; i < sizeof(crops) / sizeof(crops[0]); i++) {
        char what[64];

        snprintf(what, sizeof(what), "crop %g,%g %gx%g", crops[i].origin.x, crops[i].origin.y, crops[i].size.width,
                 crops[i].size.height);
        CGImageRef crop = CGImageCreateWithImageInRect(image, crops[i]);
        if (crop == NULL) {
            printf("FAIL: %s, %s: the crop is NULL\n", f->name, what);
            failures++;
            continue;
        }
        failures += checkDrawn(f, what, crop, expected, (int) crops[i].origin.x, (int) crops[i].origin.y);
        CGImageRelease(crop);
    }
    CGImageRelease(image);
    return failures;
}

// Combinations the contract does not allow answer NULL, and cropping the NULL answers NULL.
static int testRejected(void) {
    static const Format rgb16 = {"rgb 16", RGB, 16, 64, kCGImageAlphaPremultipliedLast, Int, 0};
    uint8_t bytes[64] = {0};
    int failures = 0;

    // 48 bits per pixel do not hold four 16-bit components
    CGImageRef image = makeImage(&rgb16, bytes, Width * 6, 48, sizeof(bytes));
    if (image != NULL) {
        printf("FAIL: 16-bit RGB with alpha at 48 bits per pixel was accepted\n");
        CGImageRelease(image);
        failures++;
    }
    CGImageRef crop = CGImageCreateWithImageInRect(image, CGRectMake(0, 0, 1, 1));
    if (crop != NULL) {
        printf("FAIL: the crop of a NULL image is not NULL\n");
        CGImageRelease(crop);
        failures++;
    }
    // 8-bit components are integers
    static const Format cmykFloat8 = {"cmyk 8f", CMYK, 8, 32, kCGImageAlphaNone | FLT, Int, 0};
    image = makeImage(&cmykFloat8, bytes, Width * 4, 32, sizeof(bytes));
    if (image != NULL) {
        printf("FAIL: 8-bit CMYK with kCGBitmapFloatComponents was accepted\n");
        CGImageRelease(image);
        failures++;
    }
    // rows shorter than the pixels they must hold
    image = makeImage(&rgb16, bytes, Width * 8 - 1, 64, sizeof(bytes));
    if (image != NULL) {
        printf("FAIL: an image whose rows are shorter than its pixels was accepted\n");
        CGImageRelease(image);
        failures++;
    }
    return failures;
}

int main(void) {
    int failures = testRejected() + testLongRow();

    for (size_t i = 0; i < sizeof(formats) / sizeof(formats[0]); i++)
        failures += testFormat(&formats[i]);
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
