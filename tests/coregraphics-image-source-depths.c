/* Copyright (C) 2026 Lubos Dolezel

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

// clang tests/coregraphics-image-source-depths.c -framework ImageIO -framework CoreGraphics -framework CoreFoundation
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CGBitmapContext.h>
#include <CoreGraphics/CGImage.h>
#include <CoreGraphics/CGPDFContext.h>
#include <CoreGraphics/CGPDFDocument.h>
#include <ImageIO/ImageIO.h>

#include <stdio.h>
#include <stdlib.h>
#include "image-depth-fixtures.h"

static unsigned failures;

static void check(int result, const char *name, const char *what) {
    if (!result) {
        printf("FAIL %s: %s\n", name, what);
        failures++;
    }
}

static int draw(CGImageRef image, CGRect rect, uint8_t bytes[20]) {
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(bytes, 5, 1, 8, 20, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (context == NULL)
        return 0;
    memset(bytes, 0, 20);
    CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGContextDrawImage(context, rect, image);
    CGContextRelease(context);
    return 1;
}

static int matches(const uint8_t *a, const uint8_t *b, size_t count, int tolerance) {
    for (size_t i = 0; i < count; i++)
        if (abs((int) a[i] - b[i]) > tolerance)
            return 0;
    return 1;
}

static const DepthFixture *findFixture(const char *name) {
    const size_t count = sizeof(depthFixtures) / sizeof(*depthFixtures);
    for (size_t i = 0; i < count; i++)
        if (!strcmp(depthFixtures[i].name, name))
            return depthFixtures + i;
    return NULL;
}

static CGImageSourceRef makeSource(const DepthFixture *spec, int interlaced) {
    uint8_t file[512];
    size_t length = spec->format == pngFile ? fixturePNG(file, spec, interlaced) : fixtureTIFF(file, spec);
    CFDataRef data = CFDataCreate(NULL, file, length);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CFRelease(data);
    return source;
}

static int getDepth(CFDictionaryRef properties) {
    int depth = -1;
    CFNumberRef value = CFDictionaryGetValue(properties, kCGImagePropertyDepth);
    if (value != NULL)
        CFNumberGetValue(value, kCFNumberIntType, &depth);
    return depth;
}

static void testProperties(CGImageSourceRef source, const DepthFixture *spec, int interlaced) {
    CFDictionaryRef properties = CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    check(properties != NULL, spec->name, "image properties");
    if (properties == NULL)
        return;
    CFStringRef expected = spec->model == 0 ? CFSTR("Gray") : (spec->model == 2 ? CFSTR("CMYK") : CFSTR("RGB"));
    CFStringRef color = CFDictionaryGetValue(properties, kCGImagePropertyColorModel);
    CFBooleanRef alpha = CFDictionaryGetValue(properties, kCGImagePropertyHasAlpha);
    check(color != NULL && CFEqual(color, expected), spec->name, "ColorModel");
    // macOS 27.3 says 8 for gray TIFF of fewer bits; 10.14.4 and 26.7.3 the depth of the file.
    int depth = getDepth(properties);
    check(depth == (int) spec->propertyDepth || (spec->format == tiffFile && spec->sourceDepth < 8 && depth == 8),
          spec->name, "Depth");
    // macOS 26.7.3 and 27.3 give an interlaced palette file an alpha channel; 10.14.4 does not.
    int opaquePalette = interlaced && (spec->flags & paletteChunk) && !spec->hasAlpha;
    int hasAlpha = alpha != NULL && CFBooleanGetValue(alpha);
    check(hasAlpha == (int) spec->hasAlpha || opaquePalette, spec->name, "HasAlpha");
    CFRelease(properties);
}

static void testFixture(const DepthFixture *spec, int interlaced) {
    CGImageSourceRef source = makeSource(spec, interlaced);
    check(source != NULL, spec->name, interlaced ? "Adam7 source" : "source");
    if (source == NULL)
        return;
    testProperties(source, spec, interlaced);
    if (spec->depth == 32 || (spec->model == 2 && spec->depth == 16)) {
        CFRelease(source);
        return;
    }

    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    check(image != NULL, spec->name, interlaced ? "Adam7 image" : "image");
    if (image == NULL)
        return;

    int palette = spec->model == 5;
    int legacy = spec->format == pngFile && spec->sourceDepth == 8 && spec->colors >= 3 &&
                 !(spec->flags & transparencyChunk);
    int isLegacyRGBA = legacy && spec->hasAlpha && CGImageGetBitmapInfo(image) == 0x4001;
    int isLegacyRGBX = legacy && !spec->hasAlpha && CGImageGetBitmapInfo(image) == 0x4005;
    CGColorSpaceRef space = CGImageGetColorSpace(image);
    size_t rowBytes = CGImageGetBytesPerRow(image);
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    check(width == fixtureWidth && height == fixtureHeight, spec->name, "dimensions");
    // macOS 26.7.3 and 27.3 pad 8-bit RGB TIFF to four samples; 10.14.4 does not.
    DepthFixture padded;
    if (spec->format == tiffFile && spec->pixelBits == 24 && CGImageGetBitsPerPixel(image) == 32) {
        padded = *findFixture("rgb8.png");
        padded.name = spec->name;
        spec = &padded;
    }
    // macOS 10.14.4 takes gray PNG with gAMA 1.0 for gamma 2.2.
    CFStringRef linearName = kCGColorSpaceLinearGray;
    const uint8_t *drawing = spec->drawing;
    if (spec->flags & linearChunk) {
        CFStringRef name = CGColorSpaceCopyName(space);
        if (name != NULL && CFEqual(name, kCGColorSpaceGenericGrayGamma2_2)) {
            linearName = kCGColorSpaceGenericGrayGamma2_2;
            drawing = findFixture("g8.png")->drawing;
        }
        if (name != NULL)
            CFRelease(name);
    }
    if (!palette) {
        check(CGImageGetBitsPerComponent(image) == spec->depth && CGImageGetBitsPerPixel(image) == spec->pixelBits,
              spec->name, "bits per component and pixel");
        check(rowBytes == spec->rowBytes, spec->name, "tight rows");
        check(CGImageGetBitmapInfo(image) == spec->bitmap || isLegacyRGBA || isLegacyRGBX,
              spec->name, "bitmap flags");
        check(space != NULL && CGColorSpaceGetModel(space) == (CGColorSpaceModel) spec->model &&
              CGColorSpaceGetNumberOfComponents(space) == (spec->model == 0 ? 1u : (spec->model == 1 ? 3u : 4u)),
              spec->name, "color space model and components");

        CFStringRef expectedName = spec->model == 0
                ? ((spec->flags & linearChunk) ? linearName : kCGColorSpaceGenericGrayGamma2_2)
                : (spec->model == 1 ? kCGColorSpaceSRGB : kCGColorSpaceGenericCMYK);
        CFStringRef name = space != NULL ? CGColorSpaceCopyName(space) : NULL;
        check(name != NULL && CFEqual(name, expectedName), spec->name, "color space name");
        if (name != NULL)
            CFRelease(name);

        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
        size_t expectedLength = spec->rowBytes * fixtureHeight;
        if (data != NULL && rowBytes == spec->rowBytes && (size_t) CFDataGetLength(data) >= expectedLength) {
            uint8_t expected[180];
            memcpy(expected, spec->rows, expectedLength);
            if (spec->whiteZero && CGImageGetDecode(image) == NULL)
                for (size_t i = 0; i < expectedLength; i++)
                    expected[i] ^= 255;
            if (isLegacyRGBA)
                for (size_t i = 0; i < expectedLength; i += 4)
                    for (size_t c = 0; c < 3; c++)
                        expected[i + c] = (expected[i + c] * expected[i + 3] + 127) / 255;
            check(!memcmp(expected, CFDataGetBytePtr(data), expectedLength), spec->name, "sample bytes");
        } else {
            check(0, spec->name, "provider row extent");
        }
        if (data != NULL)
            CFRelease(data);
    }

    if (spec->model != 2) {
        uint8_t pixels[20];
        int tolerance = spec->model == 0 ? 2 : 1;
        check(draw(image, CGRectMake(0, -2, 5, 3), pixels) &&
              matches(pixels, drawing, 20, tolerance), spec->name, "drawn row 0");
        CGImageRef part = CGImageCreateWithImageInRect(image, CGRectMake(0, 0, 5, 1));
        check(part != NULL && draw(part, CGRectMake(0, 0, 5, 1), pixels) &&
              matches(pixels, drawing, 20, tolerance), spec->name, "drawn sub-image");
        if (part != NULL)
            CGImageRelease(part);
    }
    CGImageRelease(image);
}

static CFDataRef encode(CGImageRef image, CFStringRef type) {
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGImageDestinationRef dest = CGImageDestinationCreateWithData(data, type, 1, NULL);
    if (dest != NULL) {
        const void *keys[] = {kCGImageDestinationLossyCompressionQuality};
        double quality = 1;
        CFNumberRef number = CFNumberCreate(NULL, kCFNumberDoubleType, &quality);
        const void *values[] = {number};
        CFDictionaryRef options = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks,
                                                       &kCFTypeDictionaryValueCallBacks);
        CGImageDestinationAddImage(dest, image, options);
        CFRelease(options);
        CFRelease(number);
        int ok = CGImageDestinationFinalize(dest);
        CFRelease(dest);
        if (ok)
            return data;
    }
    CFRelease(data);
    return NULL;
}

static uint32_t word(const uint8_t *bytes, unsigned size, int big) {
    uint32_t value = 0;
    for (unsigned i = 0; i < size; i++)
        value = (value << 8) | bytes[big ? i : size - 1 - i];
    return value;
}

static CGImageRef sourceImage(const DepthFixture *spec) {
    CGImageSourceRef source = makeSource(spec, 0);
    if (source == NULL)
        return NULL;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    return image;
}

static void testEncoders(const DepthFixture *spec) {
    CGImageRef image = sourceImage(spec);
    if (image == NULL) {
        check(0, spec->name, "encoder source image");
        return;
    }
    const CFStringRef formats[] = {CFSTR("public.png"), CFSTR("public.tiff"), CFSTR("public.jpeg"),
                                   CFSTR("com.microsoft.bmp"), CFSTR("com.compuserve.gif")};
    const char *names[] = {"PNG round trip", "TIFF round trip", "JPEG round trip", "BMP round trip", "GIF round trip"};
    for (unsigned i = 0; i < sizeof(formats) / sizeof(*formats); i++) {
        // BMP has no portable alpha representation, and GIF has binary transparency.
        if (spec->hasAlpha && i > 1)
            continue;
        CFDataRef data = encode(image, formats[i]);
        CGImageSourceRef source = data != NULL ? CGImageSourceCreateWithData(data, NULL) : NULL;
        CGImageRef decoded = source != NULL ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
        if (decoded != NULL) {
            size_t depth = CGImageGetBitsPerComponent(decoded);
            CGColorSpaceRef color = CGImageGetColorSpace(decoded);
            check(depth == (i <= 1 ? spec->depth : 8), spec->name, names[i]);
            if (i <= 2 && spec->model == 0)
                check(color != NULL && CGColorSpaceGetModel(color) == kCGColorSpaceModelMonochrome,
                      spec->name, names[i]);
            uint8_t before[20], after[20];
            CGRect rect = CGRectMake(0, -2, 5, 3);
            // JPEG is lossy, and a GIF quantizer is allowed to merge nearby colors.
            int tolerance = i == 2 ? 18 : (i == 4 ? 12 : 2);
            check(draw(image, rect, before) && draw(decoded, rect, after) &&
                  matches(before, after, 20, tolerance), spec->name, names[i]);
            CGImageRelease(decoded);
        } else {
            check(0, spec->name, names[i]);
        }
        if (source != NULL)
            CFRelease(source);
        if (data != NULL)
            CFRelease(data);
    }
    CGImageRelease(image);
}

// What an encoded file says about its samples.
static void testFileLayout(const char *name, unsigned pngColor, unsigned tiffExtra) {
    const DepthFixture *spec = findFixture(name);
    CGImageRef image = sourceImage(spec);
    CFDataRef png = image != NULL ? encode(image, CFSTR("public.png")) : NULL;
    CFDataRef tiff = image != NULL ? encode(image, CFSTR("public.tiff")) : NULL;
    check(png != NULL && CFDataGetLength(png) > 26 && CFDataGetBytePtr(png)[24] == spec->depth &&
          CFDataGetBytePtr(png)[25] == pngColor, name, "PNG depth and color type");
    unsigned extra = 0, photometric = 99;
    if (tiff != NULL && CFDataGetLength(tiff) > 8) {
        const uint8_t *bytes = CFDataGetBytePtr(tiff);
        size_t length = CFDataGetLength(tiff);
        int big = bytes[0] == 'M';
        size_t at = word(bytes + 4, 4, big);
        unsigned entries = at + 2 <= length ? word(bytes + at, 2, big) : 0;
        for (unsigned i = 0; i < entries && at + 2 + (i + 1) * 12 <= length; i++) {
            const uint8_t *entry = bytes + at + 2 + i * 12;
            if (word(entry, 2, big) == 338)
                extra = word(entry + 8, 2, big);
            else if (word(entry, 2, big) == 262)
                photometric = word(entry + 8, 2, big);
        }
    }
    check(photometric == (spec->model == 0 ? 1u : 2u) && extra == tiffExtra, name, "TIFF photometric and extra sample");
    if (png != NULL)
        CFRelease(png);
    if (tiff != NULL)
        CFRelease(tiff);
    if (image != NULL)
        CGImageRelease(image);
}

// A gray JPEG is one tightly packed byte per pixel in the gray gamma 2.2 space.
static void testGrayJPEG(void) {
    CGImageRef gray = sourceImage(findFixture("g16.png"));
    CFDataRef file = gray != NULL ? encode(gray, CFSTR("public.jpeg")) : NULL;
    CGImageSourceRef source = file != NULL ? CGImageSourceCreateWithData(file, NULL) : NULL;
    CGImageRef image = source != NULL ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    CFDictionaryRef properties = source != NULL ? CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) : NULL;
    CFStringRef name = image != NULL ? CGColorSpaceCopyName(CGImageGetColorSpace(image)) : NULL;
    CFStringRef model = properties != NULL ? CFDictionaryGetValue(properties, kCGImagePropertyColorModel) : NULL;
    check(image != NULL && CGImageGetBitsPerComponent(image) == 8 && CGImageGetBitsPerPixel(image) == 8 &&
          CGImageGetBytesPerRow(image) == 5 && CGImageGetBitmapInfo(image) == 0, "gray JPEG", "layout");
    check(name != NULL && CFEqual(name, kCGColorSpaceGenericGrayGamma2_2), "gray JPEG", "color space");
    check(model != NULL && CFEqual(model, CFSTR("Gray")) && getDepth(properties) == 8 &&
          CFDictionaryGetValue(properties, kCGImagePropertyHasAlpha) == NULL, "gray JPEG", "properties");
    if (name != NULL)
        CFRelease(name);
    if (properties != NULL)
        CFRelease(properties);
    if (image != NULL)
        CGImageRelease(image);
    if (source != NULL)
        CFRelease(source);
    if (file != NULL)
        CFRelease(file);
    if (gray != NULL)
        CGImageRelease(gray);
}

// An embedded profile is the image's color space and does not change the layout.
static void testProfile(void) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
    CFDataRef profile = CGColorSpaceCopyICCData(space);
    CGColorSpaceRelease(space);
    size_t length = profile != NULL ? CFDataGetLength(profile) : 0;
    check(length > 128 && length < 60000, "g16.png with a profile", "profile data");
    if (length <= 128 || length >= 60000) {
        if (profile != NULL)
            CFRelease(profile);
        return;
    }
    const uint8_t *bytes = CFDataGetBytePtr(profile);
    uint8_t png[512], *chunk = malloc(length + 32), *file = malloc(length + 1024);
    size_t pngLength = fixturePNG(png, findFixture("g16.png"), 0), header = 33, end;
    // Name, compression method, and one stored DEFLATE block
    static const uint8_t start[] = {'g', 0, 0, 0x78, 0x01, 1};
    memcpy(chunk, start, 6);
    fixtureWord(chunk + 6, length, 2, 0);
    fixtureWord(chunk + 8, 65535 - length, 2, 0);
    memcpy(chunk + 10, bytes, length);
    unsigned a = 1, b = 0;
    for (size_t i = 0; i < length; i++) {
        a = (a + bytes[i]) % 65521;
        b = (b + a) % 65521;
    }
    fixtureWord(chunk + 10 + length, (b << 16) | a, 4, 1);
    memcpy(file, png, header);
    end = header + fixtureChunk(file + header, "iCCP", chunk, length + 14);
    memcpy(file + end, png + header, pngLength - header);
    CFDataRef data = CFDataCreate(NULL, file, end + pngLength - header);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CGImageRef image = source != NULL ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    space = image != NULL ? CGImageGetColorSpace(image) : NULL;
    CFDataRef found = space != NULL ? CGColorSpaceCopyICCData(space) : NULL;
    check(image != NULL && CGImageGetBitsPerPixel(image) == 16 && CGImageGetBytesPerRow(image) == 10 &&
          CGColorSpaceGetModel(space) == kCGColorSpaceModelMonochrome, "g16.png with a profile", "layout");
    check(found != NULL && CFEqual(found, profile), "g16.png with a profile", "color space");
    if (found != NULL)
        CFRelease(found);
    if (image != NULL)
        CGImageRelease(image);
    if (source != NULL)
        CFRelease(source);
    CFRelease(data);
    free(file);
    free(chunk);
    CFRelease(profile);
}

static void testConsumers(void) {
    CGImageSourceRef source = makeSource(findFixture("g16.png"), 0);
    if (source == NULL) {
        check(0, "gray16", "source for consumers");
        return;
    }
    const void *keys[] = {kCGImageSourceCreateThumbnailFromImageAlways};
    const void *values[] = {kCFBooleanTrue};
    CFDictionaryRef options = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks,
                                                  &kCFTypeDictionaryValueCallBacks);
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options);
    check(thumb != NULL && CGImageGetWidth(thumb) == 5, "gray16", "thumbnail");
    if (thumb != NULL)
        CGImageRelease(thumb);
    CFRelease(options);
    CFRelease(source);

    CGImageRef gray = sourceImage(findFixture("g16.png"));
    CGImageRef rgb = sourceImage(findFixture("rgb16.png"));
    if (gray == NULL || rgb == NULL) {
        check(0, "16-bit images", "sources for masks and color-space copy");
        if (gray != NULL)
            CGImageRelease(gray);
        if (rgb != NULL)
            CGImageRelease(rgb);
        return;
    }
    CGColorSpaceRef copySpace = CGColorSpaceCreateDeviceGray();
    CGImageRef copy = CGImageCreateCopyWithColorSpace(gray, copySpace);
    CGColorSpaceRelease(copySpace);
    check(copy != NULL && CGImageGetBitsPerComponent(copy) == 16 &&
          CGImageGetBytesPerRow(copy) == 10, "gray16", "copy with color space");
    if (copy != NULL)
        CGImageRelease(copy);

    uint8_t pixels[20];
    CGRect rect = CGRectMake(0, -2, 5, 3);
    CGImageRef masked = CGImageCreateWithMask(rgb, gray);
    check(masked != NULL && draw(masked, rect, pixels) && pixels[3] == 0 && abs(pixels[7] - 158) <= 2,
          "gray16", "mask coverage");
    if (masked != NULL)
        CGImageRelease(masked);
    CGFloat limits[] = {0, 0, 0x9e37, 0x9e37, 0x3c6e, 0x3c6e};
    masked = CGImageCreateWithMaskingColors(rgb, limits);
    check(masked != NULL && draw(masked, rect, pixels) && pixels[3] == 0 && pixels[7] == 255,
          "rgb16", "masking colors use 16-bit samples");
    if (masked != NULL)
        CGImageRelease(masked);
    CGImageRelease(gray);
    CGImageRelease(rgb);
}

// Four pixels of a row: macOS draws the second pixel of a five pixel wide big-endian image with a straight or skipped
// alpha wrong (10.14.4, 26.7.3 and 27.3; every other width up to 12 is right).
static void testWordOrders(void) {
    enum { columns = 4 };
    const char *names[] = {"g16.png", "ga16_pre.tif", "ga16.png", "rgb16.png", "rgba16_pre.tif", "rgba16.png"};
    for (unsigned i = 0; i < sizeof(names) / sizeof(*names); i++) {
        const DepthFixture *spec = findFixture(names[i]);
        for (int big = 0; big <= 1; big++) {
            for (int skip = 0; skip <= (spec->pixelBits == 48); skip++) {
                uint8_t bytes[40];
                unsigned inputChannels = spec->pixelBits / 16, channels = inputChannels + skip;
                for (unsigned x = 0; x < columns; x++) {
                    for (unsigned c = 0; c < inputChannels; c++) {
                        const uint8_t *sample = spec->rows + (x * inputChannels + c) * 2;
                        fixtureWord(bytes + (x * channels + c) * 2, sample[0] | (sample[1] << 8), 2, big);
                    }
                    if (skip)
                        fixtureWord(bytes + (x * channels + inputChannels) * 2, 0x0123, 2, big);
                }
                CFDataRef data = CFDataCreate(NULL, bytes, columns * channels * 2);
                CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
                CFRelease(data);
                CGColorSpaceRef space = CGColorSpaceCreateWithName(spec->model == 0 ? kCGColorSpaceGenericGrayGamma2_2
                                                                                  : kCGColorSpaceSRGB);
                CGBitmapInfo info = big ? kCGBitmapByteOrder16Big : kCGBitmapByteOrder16Little;
                info |= skip ? kCGImageAlphaNoneSkipLast : spec->bitmap & kCGBitmapAlphaInfoMask;
                CGImageRef image = CGImageCreate(columns, 1, 16, 16 * channels, columns * channels * 2,
                                                 space, info, provider, NULL, false, kCGRenderingIntentDefault);
                CGColorSpaceRelease(space);
                CGDataProviderRelease(provider);
                uint8_t pixels[20];
                check(image != NULL && draw(image, CGRectMake(0, 0, columns, 1), pixels) &&
                      matches(pixels, spec->drawing, columns * 4, spec->model == 0 ? 2 : 1),
                      spec->name, skip ? "16-bit skipped component" : (big ? "big-endian 16-bit spans" : "little-endian 16-bit spans"));
                if (image != NULL)
                    CGImageRelease(image);
            }
        }
    }
}

static int drawOn(CGImageRef image, CGRect rect, CGInterpolationQuality quality, CGFloat background, int bgra, int flip,
                  uint8_t pixels[5 * 4 * 2]) {
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGBitmapInfo info = bgra ? kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst : kCGImageAlphaPremultipliedLast;
    CGContextRef context = CGBitmapContextCreate(pixels, 5, 2, 8, 20, rgb, info);
    CGColorSpaceRelease(rgb);
    if (context == NULL)
        return 0;
    CGContextSetRGBFillColor(context, background, background, background, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 5, 2));
    if (flip) {
        CGContextTranslateCTM(context, 0, 2);
        CGContextScaleCTM(context, 1, -1);
    }
    CGContextSetInterpolationQuality(context, quality);
    CGContextDrawImage(context, rect, image);
    CGContextRelease(context);
    for (int i = 0; bgra && i < 10; i++) {
        uint8_t blue = pixels[i * 4];
        pixels[i * 4] = pixels[i * 4 + 2];
        pixels[i * 4 + 2] = blue;
    }
    return 1;
}

// The pixels do not depend on the channel order of the bitmap drawn into, moved, clipped at its edge or flipped.
static void testDestinationOrders(void) {
    const size_t count = sizeof(depthFixtures) / sizeof(*depthFixtures);
    for (size_t i = 0; i < count; i++) {
        CGImageRef image = sourceImage(depthFixtures + i);
        if (image == NULL)
            continue;
        for (int x = -1; x <= 1; x++) {
            for (int flip = 0; flip <= 1; flip++) {
                uint8_t rgba[40], bgra[40];
                CGRect rect = CGRectMake(x, 1, CGImageGetWidth(image), CGImageGetHeight(image));
                check(drawOn(image, rect, kCGInterpolationNone, 0.5, 0, flip, rgba) &&
                              drawOn(image, rect, kCGInterpolationNone, 0.5, 1, flip, bgra) && matches(rgba, bgra, 40, 1),
                      depthFixtures[i].name, "RGBA and BGRA bitmaps differ");
            }
        }
        CGImageRelease(image);
    }
}

// QUIRK: a premultiplied RGB color above its alpha is kept, and saturates when it is drawn over something; gray is
// limited to the alpha. Evidence: black-box observation, macOS 26.7.3 and 27.3. macOS 10.14.4 does the same with an
// image drawn at its size, but overflows when it scales one, so it fails here and with rgba16_pre.tif above.
static void testColorsAboveAlpha(void) {
    static const uint8_t color[2][4] = {{200, 100, 64, 64}, {200, 64}};
    static const uint8_t overBlack[2][4] = {{200, 100, 64, 255}, {64, 64, 64, 255}};
    static const uint8_t overWhite[4] = {255, 255, 255, 255};
    for (int gray = 0; gray <= 1; gray++) {
        for (int bytes = 1; bytes <= 2; bytes++) {
            int channels = gray ? 2 : 4;
            uint8_t row[16];
            for (int i = 0; i < 2 * channels * bytes; i++)
                row[i] = color[gray][i / bytes % channels];
            CFDataRef data = CFDataCreate(NULL, row, 2 * channels * bytes);
            CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
            CFRelease(data);
            CGColorSpaceRef space = CGColorSpaceCreateWithName(gray ? kCGColorSpaceGenericGrayGamma2_2 : kCGColorSpaceSRGB);
            CGImageRef image = CGImageCreate(2, 1, 8 * bytes, 8 * bytes * channels, 2 * channels * bytes, space,
                                             kCGImageAlphaPremultipliedLast, provider, NULL, true, kCGRenderingIntentDefault);
            CGColorSpaceRelease(space);
            CGDataProviderRelease(provider);
            for (int mode = 0; image != NULL && mode < 8; mode++) {
                uint8_t pixels[40];
                int white = mode & 1, bgra = (mode >> 1) & 1, scaled = mode >> 2;
                CGRect rect = scaled ? CGRectMake(0, 0, 5, 2) : CGRectMake(0, 0, 2, 1);
                check(drawOn(image, rect, scaled ? kCGInterpolationHigh : kCGInterpolationNone, white, bgra, 0, pixels) &&
                              matches(pixels + 20, white ? overWhite : overBlack[gray], 4, 2),
                      gray ? "gray above alpha" : "color above alpha", white ? "over white" : "over black");
            }
            check(image != NULL, "color above alpha", "no image");
            CGImageRelease(image);
        }
    }
}

// QUIRK: a premultiplied color of alpha 0 is not drawn. Evidence: black-box observation, macOS 10.14.4 and 26.7.3.
// macOS 27.3 does the same, but adds the color when it scales with high quality into a BGRA bitmap, so it fails here.
static void testColorsWithoutAlpha(void) {
    static const uint8_t row[8] = {200, 100, 50, 0, 200, 100, 50, 0}, background[4] = {51, 51, 51, 255};
    CFDataRef data = CFDataCreate(NULL, row, sizeof(row));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CFRelease(data);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(2, 1, 8, 32, 8, space, kCGImageAlphaPremultipliedLast, provider, NULL, true,
                                     kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    check(image != NULL, "color of alpha 0", "no image");
    for (int mode = 0; image != NULL && mode < 4; mode++) {
        uint8_t pixels[40];
        int bgra = mode & 1, scaled = mode >> 1;
        CGRect rect = scaled ? CGRectMake(0, 0, 5, 2) : CGRectMake(0, 0, 2, 1);
        check(drawOn(image, rect, scaled ? kCGInterpolationHigh : kCGInterpolationNone, 0.2, bgra, 0, pixels) &&
                      matches(pixels + 20, background, 4, 1) && matches(pixels + 24, background, 4, 1),
              "color of alpha 0", scaled ? "scaled" : "at its size");
    }
    CGImageRelease(image);
}

static void testPDF(void) {
    const DepthFixture *spec = findFixture("rgba16.png");
    CGImageRef image = sourceImage(spec);
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
    CGRect media = CGRectMake(0, 0, 5, 3);
    CGContextRef pdf = CGPDFContextCreate(consumer, &media, NULL);
    if (pdf != NULL && image != NULL) {
        CGPDFContextBeginPage(pdf, NULL);
        CGContextDrawImage(pdf, media, image);
        CGPDFContextEndPage(pdf);
        CGPDFContextClose(pdf);
    }
    if (pdf != NULL)
        CGContextRelease(pdf);
    if (image != NULL)
        CGImageRelease(image);
    CGDataConsumerRelease(consumer);

    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGPDFDocumentRef document = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    CFRelease(data);
    CGPDFPageRef page = document != NULL ? CGPDFDocumentGetPage(document, 1) : NULL;
    uint8_t pixels[20] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(pixels, 5, 1, 8, 20, rgb, kCGImageAlphaPremultipliedLast);
    if (page != NULL && bitmap != NULL) {
        CGContextTranslateCTM(bitmap, 0, -2);
        CGContextDrawPDFPage(bitmap, page);
        check(matches(pixels, spec->drawing, 20, 2), "rgba16", "PDF drawing round trip");
    } else {
        check(0, "rgba16", "PDF round trip");
    }
    if (bitmap != NULL)
        CGContextRelease(bitmap);
    CGColorSpaceRelease(rgb);
    if (document != NULL)
        CGPDFDocumentRelease(document);
}

int main(void) {
    const size_t count = sizeof(depthFixtures) / sizeof(*depthFixtures);
    for (size_t i = 0; i < count; i++) {
        testFixture(depthFixtures + i, 0);
        if (depthFixtures[i].format == pngFile)
            testFixture(depthFixtures + i, 1);
    }
    DepthFixture trns = *findFixture("rgb8.png");
    trns.name = "rgb8 with tRNS";
    trns.flags = transparencyChunk;
    trns.bitmap = 3;
    trns.hasAlpha = 1;
    trns.rows[7] = 0;
    memset(trns.drawing + 4, 0, 4);
    testFixture(&trns, 0);
    testFixture(&trns, 1);
    const char *significant[] = {"g8.png", "rgb8.png", "rgb16.png"};
    for (unsigned i = 0; i < sizeof(significant) / sizeof(*significant); i++) {
        DepthFixture spec = *findFixture(significant[i]);
        spec.flags |= significantBitsChunk;
        testFixture(&spec, 0);
    }
    const char *roundTrips[] = {"g8.png", "g16.png", "ga16.png", "rgb16.png", "rgba16.png"};
    for (unsigned i = 0; i < sizeof(roundTrips) / sizeof(*roundTrips); i++)
        testEncoders(findFixture(roundTrips[i]));
    testFileLayout("g8.png", 0, 0);
    testFileLayout("ga16.png", 4, 2);
    testFileLayout("ga8_pre.tif", 4, 1);
    testFileLayout("rgb16.png", 2, 0);
    testFileLayout("rgba16.png", 6, 2);
    testFileLayout("rgba16_pre.tif", 6, 1);
    testGrayJPEG();
    testProfile();
    testConsumers();
    testDestinationOrders();
    testColorsAboveAlpha();
    testColorsWithoutAlpha();
    testWordOrders();
    testPDF();
    if (failures == 0)
        puts("PASS image source depths, rows, drawing and destinations");
    return failures != 0;
}
