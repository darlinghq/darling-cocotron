// Copyright (C) 2027 Darling contributors
//
// Regression test for +[NSBitmapImageRep representationOfImageRepsInArray:usingType:properties:]:
// single-image PNG/JPEG/BMP/GIF/TIFF encoding, multi-image TIFF encoding,
// non-TIFF multi-rep handling, NULL CGImage skipping without corrupting TIFF IFDs,
// DPI and compression factor forwarding, nil/empty/invalid inputs, and skipping
// non-bitmap NSImageRep entries.
// Build: clang -fno-objc-arc -framework Foundation -framework AppKit appkit-bitmapimagerep-array-encoding.m
#import <AppKit/AppKit.h>
#include <math.h>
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

static NSBitmapImageRep *makePatternRep(NSInteger w, NSInteger h, NSSize size,
                                        unsigned char baseR, unsigned char baseG,
                                        unsigned char baseB)
{
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: w
                          pixelsHigh: h
                       bitsPerSample: 8
                     samplesPerPixel: 4
                            hasAlpha: YES
                            isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace
                         bytesPerRow: w * 4
                        bitsPerPixel: 32] autorelease];
    unsigned char *data = [rep bitmapData];
    for (NSInteger y = 0; y < h; y++) {
        for (NSInteger x = 0; x < w; x++) {
            unsigned char *p = data + y * w * 4 + x * 4;
            p[0] = (unsigned char) ((baseR + x * 41 + y * 13) % 256);
            p[1] = (unsigned char) ((baseG + y * 53 + x * 7) % 256);
            p[2] = (unsigned char) ((baseB + x * 19 + y * 37) % 256);
            p[3] = 255;
        }
    }
    [rep setSize: size];
    return rep;
}

static BOOL hasPrefix(NSData *data, const void *bytes, NSUInteger length) {
    return [data length] >= length && memcmp([data bytes], bytes, length) == 0;
}

static BOOL jfifDensity(NSData *data, int *units, int *xd, int *yd) {
    const unsigned char *b = [data bytes];
    NSUInteger n = [data length], i = 2;
    while (i + 4 <= n && b[i] == 0xFF) {
        unsigned marker = b[i + 1];
        NSUInteger len = (b[i + 2] << 8) | b[i + 3];
        if (marker == 0xE0 && len >= 16 && i + 4 + 14 <= n &&
            memcmp(b + i + 4, "JFIF\0", 5) == 0) {
            *units = b[i + 11];
            *xd = (b[i + 12] << 8) | b[i + 13];
            *yd = (b[i + 14] << 8) | b[i + 15];
            return YES;
        }
        if (marker == 0xDA)
            break;
        i += 2 + len;
    }
    return NO;
}

@interface NullImageBitmapRep : NSBitmapImageRep
@end

@implementation NullImageBitmapRep
- (CGImageRef) CGImage {
    return NULL;
}
@end

int main(void) {
    @autoreleasepool {
        NSDictionary *emptyProps = [NSDictionary dictionary];
        NSBitmapImageRep *first = makePatternRep(6, 4, NSMakeSize(6, 4), 10, 20, 30);
        NSBitmapImageRep *second = makePatternRep(8, 5, NSMakeSize(8, 5), 40, 80, 120);
        NSBitmapImageRep *retina = makePatternRep(8, 6, NSMakeSize(4, 3), 25, 55, 95);
        NSImageRep *nonBitmap = [[[NSImageRep alloc] init] autorelease];
        NullImageBitmapRep *nullRep = [[[NullImageBitmapRep alloc]
                initWithBitmapDataPlanes: NULL
                              pixelsWide: 4
                              pixelsHigh: 4
                           bitsPerSample: 8
                         samplesPerPixel: 4
                                hasAlpha: YES
                                isPlanar: NO
                          colorSpaceName: NSDeviceRGBColorSpace
                             bytesPerRow: 16
                            bitsPerPixel: 32] autorelease];

        // nil, empty, unknown type, non-bitmap-only, and NULL-CGImage-only return nil.
        CHECK([NSBitmapImageRep representationOfImageRepsInArray: nil
                                                       usingType: NSPNGFileType
                                                      properties: nil] == nil,
              "nil array returned data");
        CHECK([NSBitmapImageRep representationOfImageRepsInArray: [NSArray array]
                                                       usingType: NSPNGFileType
                                                      properties: nil] == nil,
              "empty array returned data");
        CHECK([NSBitmapImageRep representationOfImageRepsInArray: [NSArray arrayWithObject: first]
                                                       usingType: (NSBitmapImageFileType) 99
                                                      properties: nil] == nil,
              "unknown file type returned data");
        CHECK([NSBitmapImageRep representationOfImageRepsInArray: [NSArray arrayWithObject: nonBitmap]
                                                       usingType: NSPNGFileType
                                                      properties: nil] == nil,
              "non-bitmap-only array returned data");
        CHECK([NSBitmapImageRep representationOfImageRepsInArray: [NSArray arrayWithObject: nullRep]
                                                       usingType: NSTIFFFileType
                                                      properties: nil] == nil,
              "NULL-CGImage-only array returned data");

        // Single-rep encoding for PNG, BMP, GIF, TIFF, JPEG (including empty properties dict).
        static const unsigned char pngMagic[8] = {0x89, 'P', 'N', 'G', 13, 10, 26, 10};
        NSData *png = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: first]
                                       usingType: NSPNGFileType
                                      properties: emptyProps];
        CHECK(png != nil && hasPrefix(png, pngMagic, 8), "PNG signature");
        NSBitmapImageRep *pngBack = [NSBitmapImageRep imageRepWithData: png];
        CHECK(pngBack != nil && [pngBack pixelsWide] == 6 && [pngBack pixelsHigh] == 4,
              "PNG round-trip dimensions");

        NSData *bmp = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: first]
                                       usingType: NSBMPFileType
                                      properties: nil];
        CHECK(bmp != nil && hasPrefix(bmp, "BM", 2), "BMP signature");

        NSData *gif = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: first]
                                       usingType: NSGIFFileType
                                      properties: nil];
        CHECK(gif != nil && (hasPrefix(gif, "GIF87a", 6) || hasPrefix(gif, "GIF89a", 6)),
              "GIF signature");

        NSDictionary *highQ = [NSDictionary
                dictionaryWithObject: [NSNumber numberWithFloat: 1.0f]
                              forKey: NSImageCompressionFactor];
        NSDictionary *lowQ = [NSDictionary
                dictionaryWithObject: [NSNumber numberWithFloat: 0.1f]
                              forKey: NSImageCompressionFactor];
        NSData *jpgHigh = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: second]
                                       usingType: NSJPEGFileType
                                      properties: highQ];
        NSData *jpgLow = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: second]
                                       usingType: NSJPEGFileType
                                      properties: lowQ];
        CHECK(jpgHigh != nil && hasPrefix(jpgHigh, "\xFF\xD8\xFF", 3), "JPEG high signature");
        CHECK(jpgLow != nil && hasPrefix(jpgLow, "\xFF\xD8\xFF", 3), "JPEG low signature");
        CHECK([jpgHigh length] > [jpgLow length],
              "JPEG q1.0 (%lu) not larger than q0.1 (%lu)",
              (unsigned long) [jpgHigh length], (unsigned long) [jpgLow length]);

        // DPI forwarding at 144 dpi (size is half pixel size).
        NSData *jpgRetina = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: retina]
                                       usingType: NSJPEGFileType
                                      properties: nil];
        int units = -1, xd = -1, yd = -1;
        CHECK(jpgRetina != nil && jfifDensity(jpgRetina, &units, &xd, &yd) &&
              (units == 0 || units == 1) && xd == 144 && yd == 144,
              "JPEG 144 dpi check failed (units=%d xd=%d yd=%d)", units, xd, yd);

        NSData *tiffRetina = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: retina]
                                       usingType: NSTIFFFileType
                                      properties: nil];
        NSBitmapImageRep *tiffRetinaBack = [NSBitmapImageRep imageRepWithData: tiffRetina];
        CHECK(tiffRetinaBack != nil &&
              fabs([tiffRetinaBack size].width - 4.0) < 0.05 &&
              fabs([tiffRetinaBack size].height - 3.0) < 0.05,
              "TIFF retina size %.2fx%.2f, expected 4x3",
              [tiffRetinaBack size].width, [tiffRetinaBack size].height);

        NSData *pngRetina = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: retina]
                                       usingType: NSPNGFileType
                                      properties: nil];
        NSBitmapImageRep *pngRetinaBack = [NSBitmapImageRep imageRepWithData: pngRetina];
        CHECK(pngRetinaBack != nil &&
              fabs([pngRetinaBack size].width - 4.0) < 0.05 &&
              fabs([pngRetinaBack size].height - 3.0) < 0.05,
              "PNG retina size %.2fx%.2f, expected 4x3",
              [pngRetinaBack size].width, [pngRetinaBack size].height);

        // Multi-rep TIFF preserves both pages and skips non-bitmap & NULL-CGImage reps.
        NSArray *mixed = [NSArray arrayWithObjects: nonBitmap, first, nullRep, second, nil];
        NSData *tiff = [NSBitmapImageRep
                representationOfImageRepsInArray: mixed
                                       usingType: NSTIFFFileType
                                      properties: nil];
        CHECK(tiff != nil && [tiff length] > 4 &&
              (hasPrefix(tiff, "II*\0", 4) || hasPrefix(tiff, "MM\0*", 4)),
              "multi-rep TIFF signature");
        NSArray *pages = [NSBitmapImageRep imageRepsWithData: tiff];
        CHECK([pages count] == 2,
              "multi-rep TIFF decoded %lu pages, expected 2",
              (unsigned long) [pages count]);
        if ([pages count] == 2) {
            NSBitmapImageRep *p0 = [pages objectAtIndex: 0];
            NSBitmapImageRep *p1 = [pages objectAtIndex: 1];
            CHECK([p0 pixelsWide] == 6 && [p0 pixelsHigh] == 4,
                  "TIFF page 0 size %ldx%ld, expected 6x4",
                  (long) [p0 pixelsWide], (long) [p0 pixelsHigh]);
            CHECK([p1 pixelsWide] == 8 && [p1 pixelsHigh] == 5,
                  "TIFF page 1 size %ldx%ld, expected 8x5",
                  (long) [p1 pixelsWide], (long) [p1 pixelsHigh]);
        }

        // [validRep, nullRep] TIFF yields exactly 1 valid page (no dangling nextIFD).
        NSData *singleWithNull = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObjects: first, nullRep, nil]
                                       usingType: NSTIFFFileType
                                      properties: nil];
        NSArray *singlePages = [NSBitmapImageRep imageRepsWithData: singleWithNull];
        CHECK([singlePages count] == 1,
              "TIFF with trailing NULL CGImage decoded %lu pages, expected 1",
              (unsigned long) [singlePages count]);

        // Multi-rep non-TIFF emits only the first valid bitmap rep (no concatenation).
        NSArray *twoReps = [NSArray arrayWithObjects: nonBitmap, first, second, nil];
        NSBitmapImageFileType singleTypes[] = {NSPNGFileType, NSJPEGFileType, NSBMPFileType, NSGIFFileType};
        const char *singleNames[] = {"PNG", "JPEG", "BMP", "GIF"};
        for (size_t i = 0; i < sizeof(singleTypes) / sizeof(singleTypes[0]); i++) {
            NSData *data = [NSBitmapImageRep
                    representationOfImageRepsInArray: twoReps
                                           usingType: singleTypes[i]
                                          properties: nil];
            NSArray *decoded = [NSBitmapImageRep imageRepsWithData: data];
            CHECK([decoded count] == 1,
                  "multi-rep %s decoded %lu reps, expected 1",
                  singleNames[i], (unsigned long) [decoded count]);
            if ([decoded count] == 1) {
                NSBitmapImageRep *rep = [decoded objectAtIndex: 0];
                CHECK([rep pixelsWide] == 6 && [rep pixelsHigh] == 4,
                      "multi-rep %s size %ldx%ld, expected 6x4",
                      singleNames[i], (long) [rep pixelsWide], (long) [rep pixelsHigh]);
            }
            NSData *singleOnly = [NSBitmapImageRep
                    representationOfImageRepsInArray: [NSArray arrayWithObject: first]
                                           usingType: singleTypes[i]
                                          properties: nil];
            CHECK(data != nil && [data isEqualToData: singleOnly],
                  "multi-rep %s bytes differ from single-rep output", singleNames[i]);
        }

        // Unimplemented JPEG 2000 encoder returns nil cleanly.
        NSData *jp2 = [NSBitmapImageRep
                representationOfImageRepsInArray: [NSArray arrayWithObject: first]
                                       usingType: NSJPEG2000FileType
                                      properties: nil];
        CHECK(jp2 == nil, "JPEG2000 without encoder returned data");
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS");
    return 0;
}
