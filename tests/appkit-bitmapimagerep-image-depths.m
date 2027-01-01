// Copyright (C) 2026 Lubos Dolezel
//
// An NSBitmapImageRep made from an image with gray or wide samples: its description, the pixels of
// -getPixel:atX:y: and -bitmapData (16 and 32-bit samples in the byte order of the host, whatever
// the image has), the color of a pixel, and the layout of the image, TIFF and PNG data it gives.
// The expected values are those of macOS 10.14.4 and 27.3.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

struct layout {
    const char *name;
    int bits, samples, pixelBits;
    CGBitmapInfo info;
    BOOL gray;
    // of the rep
    int repSamples;
    BOOL alpha;
    NSBitmapFormat format;
    NSUInteger pixel[4];
    double opacity;
    int colorType;
};

static const struct layout layouts[] = {
    {"gray 8", 8, 1, 8, kCGImageAlphaNone, YES, 1, NO, 0, {0x9E}, 1, 0},
    {"gray and alpha 8", 8, 2, 16, kCGImageAlphaLast, YES, 2, YES, NSAlphaNonpremultipliedBitmapFormat,
     {0x3C, 0xDA}, 0xDA / 255.0, 4},
    {"gray 16, default order", 16, 1, 16, kCGImageAlphaNone, YES, 1, NO, 0, {0x9E37}, 1, 0},
    {"gray 16, big endian", 16, 1, 16, kCGImageAlphaNone | kCGBitmapByteOrder16Big, YES, 1, NO, 0, {0x9E37}, 1, 0},
    {"gray 16, little endian", 16, 1, 16, kCGImageAlphaNone | kCGBitmapByteOrder16Little, YES, 1, NO, 0, {0x379E}, 1, 0},
    {"gray and alpha 16", 16, 2, 32, kCGImageAlphaLast | kCGBitmapByteOrder16Big, YES, 2, YES,
     NSAlphaNonpremultipliedBitmapFormat, {0x3C6E, 0xDAA6}, 0xDAA6 / 65535.0, 4},
    {"RGB 16", 16, 3, 48, kCGImageAlphaNone | kCGBitmapByteOrder16Big, NO, 3, NO, 0, {0xDAA6, 0x78DD, 0x1715}, 1, 2},
    {"RGBX 16", 16, 4, 64, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder16Big, NO, 3, NO, 0,
     {0x78DD, 0x1715, 0xB54C}, 1, 2},
    {"RGBA 16", 16, 4, 64, kCGImageAlphaLast | kCGBitmapByteOrder16Big, NO, 4, YES,
     NSAlphaNonpremultipliedBitmapFormat, {0x78DD, 0x1715, 0xB54C, 0x5384}, 0x5384 / 65535.0, 6},
};

static const uint8_t bytes16[] = {0x00, 0x00, 0x9E, 0x37, 0x3C, 0x6E, 0xDA, 0xA6, 0x78, 0xDD, 0x17, 0x15,
                                  0xB5, 0x4C, 0x53, 0x84, 0xF1, 0xBB, 0x8F, 0xF3, 0x2E, 0x2A, 0xCC, 0x62};
static const uint8_t bytes8[] = {0x00, 0x9E, 0x3C, 0xDA, 0x78, 0x17, 0xB5, 0x53};

static void checkLayout(const struct layout *l) {
    const uint8_t *bytes = l->bits == 16 ? bytes16 : bytes8;
    size_t rowBytes = 2 * l->pixelBits / 8;
    CFDataRef data = CFDataCreate(NULL, bytes, rowBytes);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(l->gray ? kCGColorSpaceGenericGrayGamma2_2 : kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(2, 1, l->bits, l->pixelBits, rowBytes, space, l->info, provider, NULL, false,
                                     kCGRenderingIntentDefault);

    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    CFRelease(data);
    CHECK(image != NULL, "%s: no image", l->name);
    if (image == NULL)
        return;

    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    CGImageRelease(image);
    CHECK([rep bitsPerSample] == l->bits && [rep samplesPerPixel] == l->repSamples &&
                  [rep bitsPerPixel] == l->pixelBits && [rep bytesPerRow] == (NSInteger) rowBytes,
          "%s: %d bits, %d samples, %d bits a pixel, %d bytes a row", l->name, (int) [rep bitsPerSample],
          (int) [rep samplesPerPixel], (int) [rep bitsPerPixel], (int) [rep bytesPerRow]);
    CHECK([rep hasAlpha] == l->alpha && [rep bitmapFormat] == l->format, "%s: alpha %d, format %x", l->name,
          [rep hasAlpha], (unsigned) [rep bitmapFormat]);
    CHECK([[rep colorSpaceName] isEqualToString: l->gray ? NSCalibratedWhiteColorSpace : NSCalibratedRGBColorSpace],
          "%s: color space %s", l->name, [[rep colorSpaceName] UTF8String]);

    NSUInteger pixel[5] = {0, 0, 0, 0, 0};
    [rep getPixel: pixel atX: 1 y: 0];
    for (int i = 0; i < l->repSamples; i++)
        CHECK(pixel[i] == l->pixel[i], "%s: sample %d is %lx, expected %lx", l->name, i, (long) pixel[i],
              (long) l->pixel[i]);
    if (l->bits == 16) {
        uint16_t value;
        memcpy(&value, [rep bitmapData] + l->pixelBits / 8, sizeof(value));
        CHECK(value == l->pixel[0], "%s: the plane has %x, expected %lx", l->name, value, (long) l->pixel[0]);
    }

    NSColor *color = [rep colorAtX: 1 y: 0];
    CHECK(color != nil && fabs([color alphaComponent] - l->opacity) < 0.002, "%s: alpha of the color %f", l->name,
          color != nil ? (double) [color alphaComponent] : -1.0);

    // The pixels of the image the rep gives are the same after they have been read through the planes.
    NSData *tiff = [rep TIFFRepresentation];
    NSBitmapImageRep *again = [NSBitmapImageRep imageRepWithData: tiff];
    NSUInteger second[5] = {0, 0, 0, 0, 0};
    CHECK([again bitsPerSample] == l->bits && [again samplesPerPixel] == l->repSamples, "%s: TIFF of %d bits, %d samples",
          l->name, (int) [again bitsPerSample], (int) [again samplesPerPixel]);
    if (again != nil)
        [again getPixel: second atX: 1 y: 0];
    for (int i = 0; i < l->repSamples; i++)
        CHECK(second[i] == l->pixel[i], "%s: TIFF sample %d is %lx, expected %lx", l->name, i, (long) second[i],
              (long) l->pixel[i]);

    NSData *png = [rep representationUsingType: NSPNGFileType properties: [NSDictionary dictionary]];
    const uint8_t *header = [png bytes];
    CHECK([png length] > 26 && header[24] == l->bits && header[25] == l->colorType, "%s: PNG of %d bits, type %d", l->name,
          [png length] > 26 ? header[24] : -1, [png length] > 26 ? header[25] : -1);
}

// A rep whose planes are filled in by the caller has a fourth, unused sample when a pixel has room for it.
static void checkOwnPlanes(void) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 2 pixelsHigh: 1
            bitsPerSample: 16 samplesPerPixel: 3 hasAlpha: NO isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 16 bitsPerPixel: 64] autorelease];
    NSUInteger pixel[3] = {0xFFFF, 0, 0};
    uint8_t out[8] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(out, 2, 1, 8, 8, space, kCGImageAlphaPremultipliedLast);

    CGColorSpaceRelease(space);
    [rep setPixel: pixel atX: 1 y: 0];
    CHECK([rep CGImage] != NULL && CGImageGetAlphaInfo([rep CGImage]) == kCGImageAlphaNoneSkipLast,
          "RGBX 16: alpha info %d", [rep CGImage] != NULL ? (int) CGImageGetAlphaInfo([rep CGImage]) : -1);
    CGContextDrawImage(context, CGRectMake(0, 0, 2, 1), [rep CGImage]);
    CGContextRelease(context);
    CHECK(out[3] == 255 && out[4] >= 253 && out[5] <= 2 && out[6] <= 2 && out[7] == 255,
          "RGBX 16: drawn as %d,%d,%d,%d", out[4], out[5], out[6], out[7]);
}

// The value of a floating point sample is its bits; its color is the number.
static void checkFloat(void) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 2 pixelsHigh: 1
            bitsPerSample: 32 samplesPerPixel: 1 hasAlpha: NO isPlanar: NO colorSpaceName: NSCalibratedWhiteColorSpace
            bitmapFormat: NSFloatingPointSamplesBitmapFormat bytesPerRow: 8 bitsPerPixel: 32] autorelease];
    float value = 0.5f;
    NSUInteger pixel[1] = {0};

    memcpy([rep bitmapData] + 4, &value, sizeof(value));
    [rep getPixel: pixel atX: 1 y: 0];
    CHECK(pixel[0] == 0x3F000000, "float: sample %lx", (long) pixel[0]);
    CHECK([rep colorAtX: 1 y: 0] != nil, "float: no color");
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    for (size_t i = 0; i < sizeof(layouts) / sizeof(layouts[0]); i++)
        checkLayout(&layouts[i]);
    checkOwnPlanes();
    checkFloat();
    [pool release];
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
