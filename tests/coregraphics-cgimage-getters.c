/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * CGImage metadata getters: CGImageGetByteOrderInfo, CGImageGetPixelFormatInfo,
 * CGImageGetUTType, and CGImageGetContentAverageLightLevel.
 */
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("FAIL line %d: %s\n", __LINE__, #cond);                     \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static CGImageRef makeImage(size_t bpc, size_t bpp, CGBitmapInfo bitmapInfo,
                            CFStringRef colorSpaceName)
{
    enum { width = 2, height = 2 };
    size_t bpr = width * (bpp / 8);
    uint8_t *buf = calloc(height, bpr);
    if (buf == NULL)
        return NULL;
    for (size_t i = 0; i < height * bpr; i++)
        buf[i] = 0x80;

    CFDataRef data = CFDataCreate(NULL, buf, (CFIndex)(height * bpr));
    free(buf);
    if (data == NULL)
        return NULL;

    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(colorSpaceName);
    CGImageRef image = CGImageCreate(width, height, bpc, bpp, bpr, space, bitmapInfo,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return image;
}

int main(void) {
    // NULL image handling matches public CoreGraphics defaults.
    CHECK(CGImageGetByteOrderInfo(NULL) == kCGImageByteOrderDefault);
    CHECK(CGImageGetPixelFormatInfo(NULL) == kCGImagePixelFormatPacked);
    CHECK(CGImageGetUTType(NULL) == NULL);
    CHECK(CGImageGetContentAverageLightLevel(NULL) == 0.0f);

    // Byte order extraction across all CGImageByteOrderInfo enum values.
    const CGImageByteOrderInfo orders[] = {
        kCGImageByteOrderDefault,
        kCGImageByteOrder16Little,
        kCGImageByteOrder32Little,
        kCGImageByteOrder16Big,
        kCGImageByteOrder32Big,
    };
    for (size_t i = 0; i < sizeof(orders) / sizeof(orders[0]); i++) {
        CGBitmapInfo info = (CGBitmapInfo)kCGImageAlphaPremultipliedLast | (CGBitmapInfo)orders[i];
        CGImageRef img = makeImage(8, 32, info, kCGColorSpaceSRGB);
        CHECK(img != NULL);
        if (img != NULL) {
            CHECK(CGImageGetByteOrderInfo(img) == orders[i]);
            CHECK(CGImageGetPixelFormatInfo(img) == kCGImagePixelFormatPacked);
            CHECK(CGImageGetUTType(img) == NULL);
            CHECK(CGImageGetContentAverageLightLevel(img) == 0.0f);

            CGImageRef copy = CGImageCreateCopy(img);
            CHECK(copy != NULL);
            if (copy != NULL) {
                CHECK(CGImageGetByteOrderInfo(copy) == orders[i]);
                CHECK(CGImageGetPixelFormatInfo(copy) == kCGImagePixelFormatPacked);
                CGImageRelease(copy);
            }

            CGImageRef cropped = CGImageCreateWithImageInRect(img, CGRectMake(0, 0, 1, 1));
            CHECK(cropped != NULL);
            if (cropped != NULL) {
                CHECK(CGImageGetByteOrderInfo(cropped) == orders[i]);
                CHECK(CGImageGetPixelFormatInfo(cropped) == kCGImagePixelFormatPacked);
                CGImageRelease(cropped);
            }

            CGColorSpaceRef altSpace = CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
            CGImageRef recolored = CGImageCreateCopyWithColorSpace(img, altSpace);
            CGColorSpaceRelease(altSpace);
            CHECK(recolored != NULL);
            if (recolored != NULL) {
                CHECK(CGImageGetByteOrderInfo(recolored) == orders[i]);
                CHECK(CGImageGetPixelFormatInfo(recolored) == kCGImagePixelFormatPacked);
                CGImageRelease(recolored);
            }

            CGImageRelease(img);
        }
    }

    // Host byte-order macros match the platform endianness constants.
#ifdef __BIG_ENDIAN__
    CHECK(kCGImageByteOrder16Host == kCGImageByteOrder16Big);
    CHECK(kCGImageByteOrder32Host == kCGImageByteOrder32Big);
#else
    CHECK(kCGImageByteOrder16Host == kCGImageByteOrder16Little);
    CHECK(kCGImageByteOrder32Host == kCGImageByteOrder32Little);
#endif

    // Float components bit (0x100) does not bleed into byte order or pixel format.
    const CGImageByteOrderInfo floatOrders[] = {
        kCGImageByteOrder32Little,
        kCGImageByteOrder32Big,
    };
    for (size_t i = 0; i < sizeof(floatOrders) / sizeof(floatOrders[0]); i++) {
        CGBitmapInfo info = (CGBitmapInfo)kCGImageAlphaPremultipliedLast |
                            (CGBitmapInfo)kCGBitmapFloatComponents |
                            (CGBitmapInfo)floatOrders[i];
        CGImageRef fimg = makeImage(32, 128, info, kCGColorSpaceExtendedSRGB);
        CHECK(fimg != NULL);
        if (fimg != NULL) {
            CHECK(CGImageGetByteOrderInfo(fimg) == floatOrders[i]);
            CHECK(CGImageGetPixelFormatInfo(fimg) == kCGImagePixelFormatPacked);
            CHECK(CGImageGetUTType(fimg) == NULL);
            CHECK(CGImageGetContentAverageLightLevel(fimg) == 0.0f);
            CGImageRelease(fimg);
        }
    }

    // Pixel format extraction isolated from alpha and byte order bits.
    const CGImagePixelFormatInfo formats[] = {
        kCGImagePixelFormatPacked,
        kCGImagePixelFormatRGB555,
        kCGImagePixelFormatRGB565,
        kCGImagePixelFormatRGB101010,
        kCGImagePixelFormatRGBCIF10,
    };
    int nonPackedChecked = 0;
    for (size_t i = 0; i < sizeof(formats) / sizeof(formats[0]); i++) {
        CGBitmapInfo info = (CGBitmapInfo)kCGImageAlphaPremultipliedLast |
                            (CGBitmapInfo)kCGImageByteOrder32Little |
                            (CGBitmapInfo)formats[i];
        CGImageRef img = makeImage(8, 32, info, kCGColorSpaceSRGB);
        if (formats[i] == kCGImagePixelFormatPacked)
            CHECK(img != NULL);
        if (img != NULL) {
            if (formats[i] != kCGImagePixelFormatPacked)
                nonPackedChecked++;
            CHECK(CGImageGetPixelFormatInfo(img) == formats[i]);
            CHECK(CGImageGetByteOrderInfo(img) == kCGImageByteOrder32Little);
            CGImageRelease(img);
        }
    }
    CHECK(nonPackedChecked > 0);

    // HDR headroom does not alter byte order, pixel format, UTType, or light level.
    CGImageRef extImg = makeImage(8, 32,
                                  (CGBitmapInfo)kCGImageAlphaPremultipliedLast |
                                  (CGBitmapInfo)kCGImageByteOrder32Big,
                                  kCGColorSpaceExtendedSRGB);
    CHECK(extImg != NULL);
    if (extImg != NULL) {
        CGImageRef hdrCopy = CGImageCreateCopyWithContentHeadroom(2.0f, extImg);
        CHECK(hdrCopy != NULL);
        if (hdrCopy != NULL) {
            CHECK(CGImageGetContentHeadroom(hdrCopy) == 2.0f);
            CHECK(CGImageGetContentAverageLightLevel(hdrCopy) == 0.0f);
            CHECK(CGImageGetByteOrderInfo(hdrCopy) == kCGImageByteOrder32Big);
            CHECK(CGImageGetPixelFormatInfo(hdrCopy) == kCGImagePixelFormatPacked);
            CHECK(CGImageGetUTType(hdrCopy) == NULL);
            CGImageRelease(hdrCopy);
        }
        CGImageRelease(extImg);
    }

    CGImageRef pqImg = makeImage(8, 32,
                                 (CGBitmapInfo)kCGImageAlphaPremultipliedLast |
                                 (CGBitmapInfo)kCGImageByteOrder32Little,
                                 kCGColorSpaceITUR_2100_PQ);
    CHECK(pqImg != NULL);
    if (pqImg != NULL) {
        CHECK(CGImageGetContentHeadroom(pqImg) > 1.0f);
        CHECK(CGImageGetContentAverageLightLevel(pqImg) == 0.0f);
        CGImageRelease(pqImg);
    }

    // CGBitmapContextCreateImage preserves byte order and pixel format.
    CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, 4, 4, 8, 16, srgb,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedFirst |
                                             (CGBitmapInfo)kCGImageByteOrder32Little);
    CGColorSpaceRelease(srgb);
    CHECK(ctx != NULL);
    if (ctx != NULL) {
        CGImageRef ctxImg = CGBitmapContextCreateImage(ctx);
        CHECK(ctxImg != NULL);
        if (ctxImg != NULL) {
            CHECK(CGImageGetByteOrderInfo(ctxImg) == kCGImageByteOrder32Little);
            CHECK(CGImageGetPixelFormatInfo(ctxImg) == kCGImagePixelFormatPacked);
            CHECK(CGImageGetUTType(ctxImg) == NULL);
            CHECK(CGImageGetContentAverageLightLevel(ctxImg) == 0.0f);
            CGImageRelease(ctxImg);
        }
        CGContextRelease(ctx);
    }

    // Image masks report default byte order, packed format, NULL UTType, 0.0f light level.
    static const uint8_t maskBytes[4] = { 0xff, 0x00, 0xff, 0x00 };
    CFDataRef maskData = CFDataCreate(NULL, maskBytes, sizeof(maskBytes));
    CGDataProviderRef maskProvider = CGDataProviderCreateWithCFData(maskData);
    CFRelease(maskData);
    CGImageRef mask = CGImageMaskCreate(2, 2, 8, 8, 2, maskProvider, NULL, false);
    CGDataProviderRelease(maskProvider);
    CHECK(mask != NULL);
    if (mask != NULL) {
        CHECK(CGImageGetByteOrderInfo(mask) == kCGImageByteOrderDefault);
        CHECK(CGImageGetPixelFormatInfo(mask) == kCGImagePixelFormatPacked);
        CHECK(CGImageGetUTType(mask) == NULL);
        CHECK(CGImageGetContentAverageLightLevel(mask) == 0.0f);
        CGImageRelease(mask);
    }

    if (failures == 0)
        printf("PASS: CGImage metadata getters\n");
    return failures != 0;
}
