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

#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Decoder_TIFF.h>
#import <Onyx2D/O2EXIFDecoder.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2ImageSource_TIFF.h>
#import <Onyx2D/O2TIFFImageDirectory.h>

/* The offset of the image file directory number index (TIFF 6.0, section 2),
 * 0 when the file has no such directory. */
static size_t directoryOffset(CFDataRef data, NSUInteger index) {
    if (data == NULL || CFDataGetLength(data) < 8)
        return 0;
    const uint8_t *bytes = CFDataGetBytePtr(data);
    size_t length = CFDataGetLength(data);
    BOOL big = bytes[0] == 'M';
    size_t at = 4, offset = 0;

    for (NSUInteger i = 0; i <= index; i++) {
        if (length < 4 || at > length - 4)
            return 0;
        uint32_t value = 0;
        for (int b = 0; b < 4; b++)
            value = value << 8 | bytes[at + (big ? b : 3 - b)];
        offset = value;
        if (offset == 0 || offset > length - 2)
            return 0;
        size_t entries = big ? bytes[offset] << 8 | bytes[offset + 1] : bytes[offset + 1] << 8 | bytes[offset];
        at = offset + 2 + entries * 12;
    }
    return offset;
}

@implementation O2ImageSource_TIFF

+ (BOOL) isPresentInDataProvider: (O2DataProvider *) provider {
    enum { signatureLength = 4 };
    unsigned char signature[2][signatureLength] = {{'M', 'M', 00, 42},
                                                   {'I', 'I', 42, 00}};
    unsigned char check[signatureLength];
    NSInteger i, size = [provider getBytes: check
                                     range: NSMakeRange(0, signatureLength)];

    if (size != signatureLength)
        return NO;

    int s;
    for (s = 0; s < 2; s++) {
        for (i = 0; i < signatureLength; i++)
            if (signature[s][i] != check[i])
                break;

        if (i == signatureLength)
            return YES;
    }
    return NO;
}

- initWithDataProvider: (O2DataProvider *) provider
               options: (NSDictionary *) options
{
    [super initWithDataProvider: provider options: options];

    NSData *data = (NSData *) O2DataProviderCopyData(provider);
    _reader = [[O2Decoder_TIFF alloc] initWithData: data];
    [data release];

    if (_reader == nil) {
        [self dealloc];
        return nil;
    }
    return self;
}

- (void) dealloc {
    [_reader release];
    [super dealloc];
}

- (CFStringRef) type {
    return (CFStringRef) @"public.tiff";
}

- (NSUInteger) count {
    return [[_reader imageFileDirectory] count];
}

- (CFDictionaryRef) copyPropertiesAtIndex: (NSUInteger) index
                                  options: (CFDictionaryRef) options
{
    NSArray *entries = [_reader imageFileDirectory];

    if ([entries count] <= index)
        return (CFDictionaryRef)[[NSDictionary alloc] init];

    O2TIFFImageDirectory *directory = [entries objectAtIndex: index];

    NSMutableDictionary *properties = [NSMutableDictionary dictionaryWithDictionary: [directory properties]];

    // The {TIFF}, {Exif} and {GPS} dictionaries of this image's directory
    CFDataRef data = O2DataProviderCopyData(_provider);
    size_t offset = directoryOffset(data, index);
    if (offset != 0) {
        O2EXIFDecoder *exif = [[O2EXIFDecoder alloc] initWithTIFFBytes: CFDataGetBytePtr(data)
                                                                length: CFDataGetLength(data)
                                                             ifdOffset: offset];
        NSArray *keys = [NSArray arrayWithObjects: @"{TIFF}", @"{Exif}", @"{GPS}", nil];
        for (NSUInteger i = 0; i < [keys count]; i++) {
            id value = [[exif tags] objectForKey: [keys objectAtIndex: i]];
            if (value != nil)
                [properties setObject: value forKey: [keys objectAtIndex: i]];
        }
        [exif release];
    }
    if (data != NULL)
        CFRelease(data);

    return (CFDictionaryRef)[properties copy];
}

- (O2ImageRef) createImageAtIndex: (NSUInteger) index
                          options: (CFDictionaryRef) options
{
    NSArray *entries = [_reader imageFileDirectory];

    if ([entries count] <= index)
        return nil;

    O2TIFFImageDirectory *directory = [entries objectAtIndex: index];

    int imageWidth = [directory imageWidth];
    int imageLength = [directory imageLength];

    if (imageWidth <= 0 || imageLength <= 0 || (size_t) imageWidth > SIZE_MAX / 4 / (size_t) imageLength) {
        NSLog(@"Unusable TIFF dimensions %dx%d for provider %@", imageWidth, imageLength, _provider);
        return nil;
    }

    size_t width = imageWidth;
    size_t height = imageLength;
    size_t bitsPerPixel = 32;
    size_t bytesPerRow = width * 4;

    unsigned char *bytes;
    NSData *bitmap;

    bytes = NSZoneMalloc([self zone], bytesPerRow * height);
    if (bytes == NULL) {
        NSLog(@"Can't allocate %zu bytes for %zux%zu bitmap for provider %@",
              bytesPerRow * height, width, height, _provider);
        return nil;
    }

    if (![directory getRGBAImageBytes: bytes data: [_reader data]]) {
        NSZoneFree([self zone], bytes);
        return nil;
    }

    unsigned opaqueSamples = [directory opaqueSamplesPerPixel];

    if (opaqueSamples != 0) {
        // An image stored without an alpha channel (3 samples RGB or 1 sample gray) is
        // returned in that shape, like ImageIO does: 24 or 8 bits per pixel, no alpha.
        size_t bytesPerPixel = opaqueSamples, opaqueRow = bytesPerPixel * width;
        unsigned char *opaqueBytes = NSZoneMalloc([self zone], opaqueRow * height);

        if (opaqueBytes != NULL) {
            size_t x, y;

            for (y = 0; y < height; y++)
                for (x = 0; x < width; x++)
                    memcpy(opaqueBytes + y * opaqueRow + x * bytesPerPixel,
                           bytes + y * bytesPerRow + x * 4, bytesPerPixel);
            NSZoneFree([self zone], bytes);
            bytes = opaqueBytes;
            bytesPerRow = opaqueRow;
            bitsPerPixel = bytesPerPixel * 8;
        } else {
            opaqueSamples = 0;
        }
    }

    if (opaqueSamples == 0) {
        // clamp premultiplied data, this should probably be moved into the O2Image
        // init
        size_t i;
        for (i = 0; i < bytesPerRow * height; i += 4) {
            bytes[i] = MIN(bytes[i], bytes[i + 3]);
            bytes[i + 1] = MIN(bytes[i + 1], bytes[i + 3]);
            bytes[i + 2] = MIN(bytes[i + 2], bytes[i + 3]);
        }
    }

    bitmap = [[NSData alloc] initWithBytesNoCopy: bytes
                                          length: bytesPerRow * height];

    O2DataProvider *provider =
            O2DataProviderCreateWithCFData((CFDataRef) bitmap);
    O2ColorSpaceRef colorSpace = opaqueSamples == 1 ? O2ColorSpaceCreateDeviceGray() : O2ColorSpaceCreateDeviceRGB();
    O2Image *image =
            [[O2Image alloc] initWithWidth: width
                                    height: height
                          bitsPerComponent: 8
                              bitsPerPixel: bitsPerPixel
                               bytesPerRow: bytesPerRow
                                colorSpace: colorSpace
                                bitmapInfo: opaqueSamples != 0
                                                    ? kO2ImageAlphaNone
                                                    : (kO2BitmapByteOrder32Big | kO2ImageAlphaPremultipliedLast)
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
