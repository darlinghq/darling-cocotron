/* Copyright (c) 2007 Christopher J. W. Lloyd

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

#import <Foundation/NSData.h>
#import <Foundation/NSString.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2EXIFDecoder.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2ImageSource_PNG.h>
#import <Onyx2D/O2zlib.h>

#include <elfcalls.h>
#include "O2PNGDecode.h"

static uint32_t O2PNGReadBE32(const unsigned char *p) {
    return ((uint32_t) p[0] << 24) | ((uint32_t) p[1] << 16) |
           ((uint32_t) p[2] << 8) | p[3];
}

/* Apple's iPhone PNGs (Xcode's "pngcrush -iphone") put a CgBI chunk before
   IHDR, store IDAT as raw deflate with no zlib header, and keep the pixels
   as premultiplied BGRA. libpng rejects them. The tool writes this form only
   for 8-bit RGB and RGBA input and always as colour type 6 (RGB gets an opaque
   alpha channel); other layouts stay ordinary PNGs. Returns premultiplied RGBA,
   or NULL if the file is not CgBI or is not that layout. */
static unsigned char *O2PNGLoadCgBI(const unsigned char *buffer, NSUInteger length,
                                    int *outWidth, int *outHeight)
{
    if (length < 16 || memcmp(buffer + 12, "CgBI", 4) != 0)
        return NULL;

    const int channels = 4;
    uint32_t width = 0, height = 0;
    NSMutableData *deflated = [NSMutableData data];
    /* The inflater wants a zlib header; it does not check the trailer. */
    static const unsigned char zlibHeader[2] = {0x78, 0x9c};
    [deflated appendBytes: zlibHeader length: 2];

    NSUInteger offset = 8;
    while (offset <= length && length - offset >= 12) {
        uint32_t chunkLength = O2PNGReadBE32(buffer + offset);
        const unsigned char *type = buffer + offset + 4;
        const unsigned char *data = buffer + offset + 8;
        if (chunkLength > length - offset - 12)
            return NULL;
        if (memcmp(type, "IHDR", 4) == 0 && chunkLength >= 13) {
            width = O2PNGReadBE32(data);
            height = O2PNGReadBE32(data + 4);
            int depth = data[8], colorType = data[9], interlace = data[12];
            if (depth != 8 || colorType != 6 || interlace != 0)
                return NULL;
        } else if (memcmp(type, "IDAT", 4) == 0) {
            [deflated appendBytes: data length: chunkLength];
        } else if (memcmp(type, "IEND", 4) == 0) {
            break;
        }
        offset += 12 + chunkLength;
    }
    if (width == 0 || height == 0 || width > 16384 || height > 16384)
        return NULL;

    if ([deflated length] > INT_MAX)
        return NULL;

    int rawLength;
    unsigned char *raw = stbi_zlib_decode_malloc([deflated bytes], [deflated length], &rawLength);
    size_t stride = (size_t) width * channels;
    if (raw == NULL || (size_t) rawLength < height * (stride + 1)) {
        free(raw);
        return NULL;
    }

    unsigned char *pixels = malloc((size_t) width * height * 4);
    unsigned char *previous = calloc(stride, 1);
    unsigned char *row = malloc(stride);
    if (pixels == NULL || previous == NULL || row == NULL) {
        free(pixels);
        free(previous);
        free(row);
        free(raw);
        return NULL;
    }
    for (uint32_t y = 0; y < height; y++) {
        const unsigned char *src = raw + y * (stride + 1);
        int filter = src[0];
        src++;
        if (filter > 4) {
            free(pixels);
            free(previous);
            free(row);
            free(raw);
            return NULL;
        }
        for (size_t i = 0; i < stride; i++) {
            int left = i >= channels ? row[i - channels] : 0;
            int up = previous[i];
            int upLeft = i >= channels ? previous[i - channels] : 0;
            int predictor;
            switch (filter) {
            case 1: predictor = left; break;
            case 2: predictor = up; break;
            case 3: predictor = (left + up) >> 1; break;
            case 4: {
                int p = left + up - upLeft;
                int pa = abs(p - left), pb = abs(p - up), pc = abs(p - upLeft);
                predictor = (pa <= pb && pa <= pc) ? left : (pb <= pc ? up : upLeft);
                break;
            }
            default: predictor = 0; break; /* 0: None */
            }
            row[i] = src[i] + predictor;
        }
        unsigned char *dest = pixels + (size_t) y * width * 4;
        for (uint32_t x = 0; x < width; x++) {
            const unsigned char *p = row + x * channels;
            dest[x * 4 + 0] = p[2];
            dest[x * 4 + 1] = p[1];
            dest[x * 4 + 2] = p[0];
            dest[x * 4 + 3] = p[3];
        }
        unsigned char *swap = previous;
        previous = row;
        row = swap;
    }
    free(previous);
    free(row);
    free(raw);

    *outWidth = width;
    *outHeight = height;
    return pixels;
}

/* The resolution of the pHYs chunk and the metadata of the eXIf chunk (PNG 1.5,
 * sections 11.3.5.3 and 11.3.3.5), whose resolution wins. */
static NSMutableDictionary *O2PNGMetadata(const unsigned char *bytes, NSUInteger length) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSDictionary *exif = nil;
    double dpiWidth = 0, dpiHeight = 0;
    NSUInteger offset = 8;

    while (offset <= length && length - offset >= 12) {
        uint32_t chunkLength = O2PNGReadBE32(bytes + offset);
        const unsigned char *data = bytes + offset + 8;

        if (chunkLength > length - offset - 12)
            break;
        if (memcmp(bytes + offset + 4, "pHYs", 4) == 0 && chunkLength == 9 && data[8] == 1) {
            dpiWidth = O2PNGReadBE32(data) * 0.0254;
            dpiHeight = O2PNGReadBE32(data + 4) * 0.0254;
        } else if (memcmp(bytes + offset + 4, "eXIf", 4) == 0 && exif == nil) {
            O2EXIFDecoder *decoder =
                    [[[O2EXIFDecoder alloc] initWithTIFFBytes: data length: chunkLength ifdOffset: 0] autorelease];
            exif = [decoder tags];
        } else if (memcmp(bytes + offset + 4, "IEND", 4) == 0) {
            break;
        }
        offset += 12 + chunkLength;
    }

    if (dpiWidth > 0 && dpiHeight > 0) {
        // Whole numbers of dots per inch do not come out whole from pixels per metre
        if (fabs(dpiWidth - floor(dpiWidth + 0.5)) < 0.02)
            dpiWidth = floor(dpiWidth + 0.5);
        if (fabs(dpiHeight - floor(dpiHeight + 0.5)) < 0.02)
            dpiHeight = floor(dpiHeight + 0.5);
        [result setObject: [NSNumber numberWithDouble: dpiWidth] forKey: kO2ImagePropertyDPIWidth];
        [result setObject: [NSNumber numberWithDouble: dpiHeight] forKey: kO2ImagePropertyDPIHeight];
    }
    NSArray *keys = [NSArray arrayWithObjects: @"{TIFF}", @"{Exif}", @"{GPS}", kO2ImagePropertyOrientation,
                                              kO2ImagePropertyDPIWidth, kO2ImagePropertyDPIHeight, nil];
    for (NSUInteger i = 0; i < [keys count]; i++) {
        id value = [exif objectForKey: [keys objectAtIndex: i]];
        if (value != nil)
            [result setObject: value forKey: [keys objectAtIndex: i]];
    }
    return result;
}

@implementation O2ImageSource_PNG

+ (BOOL) isPresentInDataProvider: (O2DataProvider *) provider {
    enum { signatureLength = 8 };
    unsigned char signature[signatureLength] = {137, 80, 78, 71,
                                                13,  10, 26, 10};
    unsigned char check[signatureLength];
    NSInteger i, size = [provider getBytes: check
                                     range: NSMakeRange(0, signatureLength)];

    if (size != signatureLength)
        return NO;

    for (i = 0; i < signatureLength; i++)
        if (signature[i] != check[i])
            return NO;

    return YES;
}

- initWithDataProvider: (O2DataProvider *) provider
               options: (NSDictionary *) options
{
    [super initWithDataProvider: provider options: options];
    _png = (NSData *) O2DataProviderCopyData(provider);
    return self;
}

- (void) dealloc {
    [_png release];
    [super dealloc];
}

- (CFStringRef) type {
    return (CFStringRef) @"public.png";
}

- (NSUInteger) count {
    return 1;
}

// The size in pixels, from the IHDR chunk (the first one, or the second after an iPhone PNG's CgBI); nothing is
// decoded. A file without a readable IHDR has no properties.
- (CFDictionaryRef) copyPropertiesAtIndex: (NSUInteger) index
                                  options: (CFDictionaryRef) options
{
    const unsigned char *bytes = [_png bytes];
    NSUInteger length = [_png length];
    NSUInteger offset = 8;
    for (int chunk = 0; index == 0 && chunk < 2 && offset <= length && length - offset >= 25; chunk++) {
        uint32_t chunkLength = O2PNGReadBE32(bytes + offset);
        if (memcmp(bytes + offset + 4, "IHDR", 4) == 0 && chunkLength == 13 && length - offset >= 25) {
            uint32_t width = O2PNGReadBE32(bytes + offset + 8), height = O2PNGReadBE32(bytes + offset + 12);
            if (width == 0 || height == 0)
                break;
            int depth = bytes[offset + 16], color = bytes[offset + 17];
            BOOL gray = color == PNG_COLOR_TYPE_GRAY || color == PNG_COLOR_TYPE_GRAY_ALPHA;
            BOOL alpha = (color & PNG_COLOR_MASK_ALPHA) != 0;
            size_t chunkOffset = offset + 25;
            while (!alpha && chunkOffset <= length && length - chunkOffset >= 12) {
                uint32_t size = O2PNGReadBE32(bytes + chunkOffset);
                const unsigned char *type = bytes + chunkOffset + 4;
                if (size > length - chunkOffset - 12 || memcmp(type, "IDAT", 4) == 0)
                    break;
                alpha = memcmp(type, "tRNS", 4) == 0;
                chunkOffset += 12 + size;
            }
            NSMutableDictionary *properties = O2PNGMetadata(bytes, length);
            [properties setObject: gray ? @"Gray" : @"RGB" forKey: @"ColorModel"];
            [properties setObject: [NSNumber numberWithInt: depth] forKey: @"Depth"];
            if (alpha)
                [properties setObject: [NSNumber numberWithBool: YES] forKey: @"HasAlpha"];
            [properties setObject: [NSNumber numberWithUnsignedInt: width] forKey: kO2ImagePropertyPixelWidth];
            [properties setObject: [NSNumber numberWithUnsignedInt: height] forKey: kO2ImagePropertyPixelHeight];
            return (CFDictionaryRef)[properties retain];
        }
        if (memcmp(bytes + offset + 4, "CgBI", 4) != 0 || chunkLength > length - offset - 12)
            break;
        offset += 12 + chunkLength;
    }
    return (CFDictionaryRef)[[NSDictionary alloc] init];
}

- (O2Image *) createImageAtIndex: (NSUInteger) index
                         options: (NSDictionary *) options
{
    if (index != 0)
        return nil;

    int width, height;
    O2PNGDecoded decoded;
    memset(&decoded, 0, sizeof(decoded));
    // CgBI stores premultiplied BGRA; ordinary PNG goes through libpng.
    decoded.pixels = O2PNGLoadCgBI([_png bytes], [_png length], &width, &height);
    if (decoded.pixels != NULL) {
        decoded.width = width;
        decoded.height = height;
        decoded.depth = 8;
        decoded.channels = 4;
        decoded.hasAlpha = true;
        decoded.premultiplied = true;
        decoded.legacyRGB = true;
        decoded.rowBytes = (size_t) width * 4;
    } else if (!load_png_image([_png bytes], [_png length], &decoded)) {
        return nil;
    }

    O2ColorSpaceRef colorSpace = nil;
    if (decoded.profile != NULL) {
        CFDataRef profile = CFDataCreate(kCFAllocatorDefault, decoded.profile, decoded.profileLength);
        free(decoded.profile);
        if (profile != NULL) {
            colorSpace = O2ColorSpaceCreateWithICCData(profile);
            CFRelease(profile);
        }
        if (colorSpace != nil && O2ColorSpaceGetModel(colorSpace) !=
                (decoded.gray ? kO2ColorSpaceModelMonochrome : kO2ColorSpaceModelRGB)) {
            O2ColorSpaceRelease(colorSpace);
            colorSpace = nil;
        }
    }
    if (colorSpace == nil) {
        // QUIRK: unprofiled PNG uses sRGB or gray gamma 2.2, with linear gray for gAMA 1.0.
        // Evidence: black-box observation, macOS 27.3. Test: coregraphics-image-source-depths.
        colorSpace = O2ColorSpaceCreateWithName(decoded.gray
                        ? (decoded.linearGray ? kO2ColorSpaceLinearGray : kO2ColorSpaceGenericGrayGamma2_2)
                        : kO2ColorSpaceSRGB);
    }

    O2BitmapInfo info = decoded.depth == 16 ? kO2BitmapByteOrder16Little : kO2BitmapByteOrderDefault;
    if (decoded.legacyRGB)
        info |= kO2BitmapByteOrder32Big;
    if (decoded.hasAlpha)
        info |= decoded.premultiplied ? kO2ImageAlphaPremultipliedLast : kO2ImageAlphaLast;
    else if (decoded.channels == 4)
        info |= kO2ImageAlphaNoneSkipLast;

    NSData *bitmap = [[NSData alloc] initWithBytesNoCopy: decoded.pixels
                                                   length: decoded.rowBytes * decoded.height];
    O2DataProvider *provider = O2DataProviderCreateWithCFData((CFDataRef) bitmap);
    O2Image *image =
            [[O2Image alloc] initWithWidth: decoded.width
                                    height: decoded.height
                          bitsPerComponent: decoded.depth
                              bitsPerPixel: decoded.depth * decoded.channels
                               bytesPerRow: decoded.rowBytes
                                colorSpace: colorSpace
                                bitmapInfo: info
                                   decoder: NULL
                                  provider: provider
                                    decode: NULL
                               interpolate: NO
                           renderingIntent: kO2RenderingIntentDefault];

    [colorSpace release];
    [provider release];
    [bitmap release];

    return image;
}

@end
