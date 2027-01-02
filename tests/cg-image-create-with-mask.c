// Copyright (C) 2026 Lubos Dolezel
//
// CGImageCreateWithMask: an image drawn through an image mask (CGImageMaskCreate) is painted where a mask sample is 0 and not
// where it is 1; drawn through a grayscale image it is painted with an alpha of S for a sample S; the mask is stretched to
// the image; an image mask cannot be masked again. Reference: Apple's documentation of CGImageCreateWithMask and the Quartz 2D
// Programming Guide, "Masking Images"; the values were checked black-box on Mac OS X 10.14.4.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static CGImageRef redImage(size_t width) {
    unsigned char *pixels = malloc(width * 4);
    for (size_t i = 0; i < width; i++) {
        pixels[i * 4] = 255;
        pixels[i * 4 + 1] = 0;
        pixels[i * 4 + 2] = 0;
        pixels[i * 4 + 3] = 255;
    }
    CFDataRef data = CFDataCreate(NULL, pixels, (CFIndex) (width * 4));
    free(pixels);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(width, 1, 8, 32, width * 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast, provider,
                                     NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return image;
}

static CGDataProviderRef providerOf(const unsigned char *bytes, size_t length) {
    CFDataRef data = CFDataCreate(NULL, bytes, (CFIndex) length);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    return provider;
}

// Draws the image over white in a 4 by 1 bitmap and gives each pixel's green channel (white stays 255, red painted over it
// makes 0).
static void draw(CGImageRef image, unsigned char green[4]) {
    unsigned char pixels[16];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 4, 1, 8, 16, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 1, 1, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 4, 1));
    CGContextDrawImage(context, CGRectMake(0, 0, 4, 1), image);
    CGContextRelease(context);
    for (int i = 0; i < 4; i++)
        green[i] = pixels[i * 4 + 1];
}

static void expectGreen(const char *what, const unsigned char got[4], const int want[4], int slack) {
    for (int i = 0; i < 4; i++)
        if (abs((int) got[i] - want[i]) > slack) {
            failures++;
            printf("FAIL %s: pixel %d has green %d, expected %d\n", what, i, got[i], want[i]);
        }
}

int main(void) {
    CGImageRef red = redImage(4);
    unsigned char green[4];

    // an image mask of 1 bit a sample: 0 1 0 1 (the leftmost sample in the high bit)
    const unsigned char maskBits[1] = { 0x50 };
    CGDataProviderRef maskProvider = providerOf(maskBits, 1);
    CGImageRef mask = CGImageMaskCreate(4, 1, 1, 1, 1, maskProvider, NULL, false);
    CGDataProviderRelease(maskProvider);
    CGImageRef masked = CGImageCreateWithMask(red, mask);
    if (masked == NULL) {
        failures++;
        printf("FAIL no image through an image mask\n");
    } else {
        draw(masked, green);
        expectGreen("image mask", green, (const int[4]) { 0, 255, 0, 255 }, 0);
        if (CGImageGetWidth(masked) != 4 || CGImageGetHeight(masked) != 1) {
            failures++;
            printf("FAIL the masked image has another size\n");
        }
    }

    // an image mask cannot be masked
    if (CGImageCreateWithMask(mask, mask) != NULL) {
        failures++;
        printf("FAIL an image mask was masked\n");
    }

    // the sample of a grayscale image is the alpha: 0 does not paint, 255 does, 128 about half and 64 about a quarter
    const unsigned char graySamples[4] = { 0, 255, 128, 64 };
    CGDataProviderRef grayProvider = providerOf(graySamples, 4);
    CGColorSpaceRef graySpace = CGColorSpaceCreateDeviceGray();
    CGImageRef grayMask = CGImageCreate(4, 1, 8, 8, 4, graySpace, (CGBitmapInfo) kCGImageAlphaNone, grayProvider, NULL, false,
                                        kCGRenderingIntentDefault);
    CGColorSpaceRelease(graySpace);
    CGDataProviderRelease(grayProvider);
    CGImageRef grayMasked = CGImageCreateWithMask(red, grayMask);
    if (grayMasked == NULL) {
        failures++;
        printf("FAIL no image through a grayscale mask\n");
    } else {
        draw(grayMasked, green);
        expectGreen("grayscale mask", green, (const int[4]) { 255, 0, 127, 191 }, 3);
    }

    // a mask of another size is stretched to the image: 0 1 over 4 pixels
    const unsigned char halfBits[1] = { 0x40 };
    CGDataProviderRef halfProvider = providerOf(halfBits, 1);
    CGImageRef half = CGImageMaskCreate(2, 1, 1, 1, 1, halfProvider, NULL, false);
    CGDataProviderRelease(halfProvider);
    CGImageRef stretched = CGImageCreateWithMask(red, half);
    if (stretched == NULL) {
        failures++;
        printf("FAIL no image through a stretched mask\n");
    } else {
        draw(stretched, green);
        expectGreen("stretched mask", green, (const int[4]) { 0, 0, 255, 255 }, 0);
    }

    // NULL inputs and an already-masked image are rejected
    if (CGImageCreateWithMask(NULL, mask) != NULL) {
        failures++;
        printf("FAIL NULL image was masked\n");
    }
    if (CGImageCreateWithMask(red, NULL) != NULL) {
        failures++;
        printf("FAIL image was masked with NULL\n");
    }
    if (masked != NULL && CGImageCreateWithMask(masked, mask) != NULL) {
        failures++;
        printf("FAIL already-masked image was masked again\n");
    }
    CGImageRef maskedGray = CGImageCreateWithMask(grayMask, mask);
    if (maskedGray != NULL) {
        if (CGImageCreateWithMask(red, maskedGray) != NULL) {
            failures++;
            printf("FAIL already-masked grayscale image was accepted as a mask\n");
        }
        CGImageRelease(maskedGray);
    }

    // an RGB non-mask image (with or without alpha) cannot be used as a mask
    if (CGImageCreateWithMask(red, red) != NULL) {
        failures++;
        printf("FAIL RGBA image was accepted as a mask\n");
    }
    const unsigned char rgbBytes[12] = { 255, 0, 0, 255, 0, 0, 255, 0, 0, 255, 0, 0 };
    CGDataProviderRef rgbProvider = providerOf(rgbBytes, 12);
    CGColorSpaceRef rgbSpace = CGColorSpaceCreateDeviceRGB();
    CGImageRef rgbOpaque = CGImageCreate(4, 1, 8, 24, 12, rgbSpace, (CGBitmapInfo) kCGImageAlphaNone, rgbProvider, NULL, false,
                                         kCGRenderingIntentDefault);
    CGColorSpaceRelease(rgbSpace);
    CGDataProviderRelease(rgbProvider);
    if (rgbOpaque == NULL) {
        failures++;
        printf("FAIL could not create opaque RGB image\n");
    } else {
        if (CGImageCreateWithMask(red, rgbOpaque) != NULL) {
            failures++;
            printf("FAIL opaque RGB image was accepted as a mask\n");
        }
        CGImageRelease(rgbOpaque);
    }

    // a grayscale image with an alpha channel cannot be used as a mask
    const unsigned char grayAlphaBytes[8] = { 255, 255, 128, 255, 64, 128, 0, 0 };
    CGDataProviderRef grayAlphaProvider = providerOf(grayAlphaBytes, 8);
    CGColorSpaceRef grayAlphaSpace = CGColorSpaceCreateDeviceGray();
    CGImageRef grayAlphaMask = CGImageCreate(4, 1, 8, 16, 8, grayAlphaSpace, (CGBitmapInfo) kCGImageAlphaPremultipliedLast,
                                             grayAlphaProvider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(grayAlphaSpace);
    CGDataProviderRelease(grayAlphaProvider);
    if (grayAlphaMask == NULL) {
        failures++;
        printf("FAIL could not create grayscale+alpha image\n");
    } else {
        if (CGImageCreateWithMask(red, grayAlphaMask) != NULL) {
            failures++;
            printf("FAIL grayscale+alpha image was accepted as a mask\n");
        }
        CGImageRelease(grayAlphaMask);
    }

    if (failures)
        return 1;
    printf("PASS cg-image-create-with-mask\n");
    return 0;
}
