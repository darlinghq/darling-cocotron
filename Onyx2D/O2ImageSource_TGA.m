/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <Foundation/NSData.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2ImageSource_TGA.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// The layout is the one of the Truevision TGA File Format Specification 2.0:
// an 18 byte header, the image identification field, the color map and the
// pixels, rows from the bottom unless bit 5 of the image descriptor is set.
// Which alpha the picture has and how 16 bit pixels are read follows black-box
// observation of macOS 26.7.3 (tests/coregraphics-targa-image-source.m).

enum {
    TGAColorMapped = 1,
    TGATrueColor = 2,
    TGAGray = 3,
    TGARunLength = 8, // added to the types above
    TGAHeaderLength = 18,
};

// Images beyond this are refused (a 32 bit process cannot hold them).
#define TGA_MAX_PIXELS (1u << 26)

typedef struct {
    uint32_t idLength, colorMapType, imageType;
    uint32_t mapFirst, mapLength, mapBits;
    uint32_t width, height, bits, descriptor;
} TGAHeader;

// The format has no magic number, so a header is taken only when every field
// holds a value the specification allows.
static BOOL readHeader(const uint8_t *p, size_t length, TGAHeader *h) {
    if (length < TGAHeaderLength)
        return NO;
    h->idLength = p[0];
    h->colorMapType = p[1];
    h->imageType = p[2];
    h->mapFirst = p[3] | (p[4] << 8);
    h->mapLength = p[5] | (p[6] << 8);
    h->mapBits = p[7];
    h->width = p[12] | (p[13] << 8);
    h->height = p[14] | (p[15] << 8);
    h->bits = p[16];
    h->descriptor = p[17];

    if (h->colorMapType > 1 || h->width == 0 || h->height == 0 ||
        (uint64_t) h->width * h->height > TGA_MAX_PIXELS ||
        (h->descriptor & 0xC0) != 0 || (h->descriptor & 0x0F) > 8)
        return NO;
    if (h->colorMapType == 1) {
        if (h->mapBits != 15 && h->mapBits != 16 && h->mapBits != 24 &&
            h->mapBits != 32)
            return NO;
    } else if (h->mapFirst != 0 || h->mapLength != 0) {
        // the entry size of an absent map is not used: files hold 24 there
        return NO;
    }
    switch (h->imageType & ~TGARunLength) {
        case TGAColorMapped:
            return h->colorMapType == 1 && h->bits == 8 && h->mapLength > 0;
        case TGATrueColor:
            return h->bits == 15 || h->bits == 16 || h->bits == 24 ||
                   h->bits == 32;
        case TGAGray:
            return h->bits == 8;
        default:
            return NO;
    }
}

// One stored color of 15, 16, 24 or 32 bits (blue first) as RGBA.
static void readColor(const uint8_t *p, uint32_t bits, uint8_t *rgba) {
    if (bits == 15 || bits == 16) {
        uint32_t v = p[0] | (p[1] << 8);
        uint32_t r = (v >> 10) & 31, g = (v >> 5) & 31, b = v & 31;

        rgba[0] = (r << 3) | (r >> 2);
        rgba[1] = (g << 3) | (g >> 2);
        rgba[2] = (b << 3) | (b >> 2);
        rgba[3] = 255;
    } else {
        rgba[0] = p[2];
        rgba[1] = p[1];
        rgba[2] = p[0];
        rgba[3] = bits == 32 ? p[3] : 255;
    }
}

// Fills `out` with `count` stored pixels of `size` bytes, expanding the run
// length packets. A packet may cross a row (files of version 1 do).
static BOOL readPixels(const uint8_t *src, size_t length, BOOL runLength,
                       size_t count, size_t size, uint8_t *out)
{
    size_t in = 0, done = 0;

    if (!runLength) {
        if (length / size < count)
            return NO;
        memcpy(out, src, count * size);
        return YES;
    }
    while (done < count) {
        if (in >= length)
            return NO;

        uint8_t packet = src[in++];
        size_t run = (packet & 0x7F) + 1;

        if (run > count - done)
            return NO;
        if (packet & 0x80) {
            if (length - in < size)
                return NO;
            for (size_t i = 0; i < run; i++)
                memcpy(out + (done + i) * size, src + in, size);
            in += size;
        } else {
            if ((length - in) / size < run)
                return NO;
            memcpy(out + done * size, src + in, run * size);
            in += run * size;
        }
        done += run;
    }
    return YES;
}

@implementation O2ImageSource_TGA

+ (BOOL) isPresentInDataProvider: (O2DataProvider *) provider {
    uint8_t bytes[TGAHeaderLength];
    TGAHeader header;
    NSInteger size = [provider getBytes: bytes
                                  range: NSMakeRange(0, TGAHeaderLength)];

    return size == TGAHeaderLength && readHeader(bytes, size, &header);
}

- initWithDataProvider: (O2DataProvider *) provider
               options: (NSDictionary *) options
{
    [super initWithDataProvider: provider options: options];
    _data = (NSData *) O2DataProviderCopyData(provider);
    return self;
}

- (void) dealloc {
    [_data release];
    [_image release];
    [super dealloc];
}

- (O2Image *) decode {
    const uint8_t *bytes = [_data bytes];
    size_t length = [_data length];
    TGAHeader h;

    if (!readHeader(bytes, length, &h))
        return nil;

    size_t mapBytes = (size_t) h.mapLength * ((h.mapBits + 7) / 8);
    size_t start = TGAHeaderLength + h.idLength + mapBytes;

    if (start > length)
        return nil;

    const uint8_t *map = bytes + TGAHeaderLength + h.idLength;
    uint32_t type = h.imageType & ~TGARunLength;
    size_t pixels = (size_t) h.width * h.height;
    size_t size = (h.bits + 7) / 8;
    uint8_t *stored = malloc(pixels * size);

    if (stored == NULL)
        return nil;
    if (!readPixels(bytes + start, length - start,
                    (h.imageType & TGARunLength) != 0, pixels, size, stored)) {
        free(stored);
        return nil;
    }

    BOOL gray = type == TGAGray;
    BOOL hasAlpha = (type == TGATrueColor && h.bits == 32) ||
                    (type == TGAColorMapped && h.mapBits == 32);
    size_t outSize = gray ? 1 : 4;
    uint8_t *out = calloc(pixels, outSize);

    if (out == NULL) {
        free(stored);
        return nil;
    }
    for (size_t i = 0; i < pixels; i++) {
        size_t x = i % h.width, y = i / h.width;

        if (h.descriptor & 0x10) // right to left
            x = h.width - 1 - x;
        if (!(h.descriptor & 0x20)) // bottom to top
            y = h.height - 1 - y;

        uint8_t *pixel = out + (y * h.width + x) * outSize;

        if (gray) {
            pixel[0] = stored[i];
        } else if (type == TGAColorMapped) {
            uint32_t entry = stored[i];

            // an index outside the map leaves the pixel black
            if (entry >= h.mapFirst && entry - h.mapFirst < h.mapLength)
                readColor(map + (entry - h.mapFirst) * ((h.mapBits + 7) / 8),
                          h.mapBits, pixel);
        } else {
            readColor(stored + i * size, h.bits, pixel);
        }
    }
    free(stored);

    size_t bytesPerRow = (size_t) h.width * outSize;
    NSData *bitmap = [[NSData alloc] initWithBytesNoCopy: out
                                                  length: bytesPerRow * h.height
                                            freeWhenDone: YES];
    O2DataProviderRef provider = O2DataProviderCreateWithCFData((CFDataRef) bitmap);
    O2ColorSpaceRef colorSpace = gray ? O2ColorSpaceCreateDeviceGray()
                                      : O2ColorSpaceCreateDeviceRGB();
    O2BitmapInfo info = gray ? kO2ImageAlphaNone
                             : kO2BitmapByteOrder32Big |
                                   (hasAlpha ? kO2ImageAlphaLast
                                             : kO2ImageAlphaNoneSkipLast);
    O2Image *result = [[O2Image alloc] initWithWidth: h.width
                                              height: h.height
                                    bitsPerComponent: 8
                                        bitsPerPixel: outSize * 8
                                         bytesPerRow: bytesPerRow
                                          colorSpace: colorSpace
                                          bitmapInfo: info
                                             decoder: NULL
                                            provider: provider
                                              decode: NULL
                                         interpolate: NO
                                     renderingIntent: kO2RenderingIntentDefault];

    O2ColorSpaceRelease(colorSpace);
    O2DataProviderRelease(provider);
    [bitmap release];
    return result;
}

- (void) parseIfNeeded {
    if (!_parsed) {
        _parsed = YES;
        _image = [self decode];
    }
}

- (CFStringRef) type {
    return (CFStringRef) @"com.truevision.tga-image";
}

- (NSUInteger) count {
    [self parseIfNeeded];
    return _image != nil ? 1 : 0;
}

- (O2Image *) createImageAtIndex: (NSUInteger) index
                         options: (NSDictionary *) options
{
    [self parseIfNeeded];
    if (index != 0 || _image == nil)
        return nil;
    return [_image retain];
}

@end
