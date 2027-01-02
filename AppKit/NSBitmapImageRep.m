/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/NSBitmapImageRep-Private.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSView.h>
#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2ImageDestination.h>
#import <Onyx2D/O2ImageSource.h>
#import <QuartzCore/CIImage.h>
#include <limits.h>
#include <stdint.h>
#include <string.h>

NSBitmapImageRepPropertyKey NSImageCompressionFactor =
        @"NSImageCompressionFactor";
NSBitmapImageRepPropertyKey NSImageCompressionMethod =
        @"NSImageCompressionMethod";
NSBitmapImageRepPropertyKey NSImageDitherTransparency =
        @"NSImageDitherTransparency";
NSBitmapImageRepPropertyKey NSImageInterlaced = @"NSImageInterlaced";
NSBitmapImageRepPropertyKey NSImageRGBColorTable = @"NSImageRGBColorTable";
NSBitmapImageRepPropertyKey NSImageFrameCount = @"NSImageFrameCount";
NSBitmapImageRepPropertyKey NSImageColorSyncProfileData =
        @"NSImageColorSyncProfileData";
NSBitmapImageRepPropertyKey NSImageFallbackBackgroundColor =
        @"NSImageFallbackBackgroundColor";
NSBitmapImageRepPropertyKey NSImageEXIFData = @"NSImageEXIFData";
NSBitmapImageRepPropertyKey NSImageProgressive = @"NSImageProgressive";
NSBitmapImageRepPropertyKey NSImageGamma = @"NSImageGamma";
NSBitmapImageRepPropertyKey NSImageLoopCount = @"NSImageLoopCount";
NSBitmapImageRepPropertyKey NSImageCurrentFrameDuration =
        @"NSImageCurrentFrameDuration";
NSBitmapImageRepPropertyKey NSImageCurrentFrame = @"NSImageCurrentFrame";

// The bytes that a row of `width` items of `bits` bits takes.
static int64_t bytesForRow(int64_t bits, int64_t width) {
    return (bits * width + 7) / 8;
}

// Whether a byte order of an image only says which byte of a 16 or 32-bit sample comes first. Any other order
// also exchanges samples (16-bit samples in 32-bit words, for example).
static BOOL isSampleByteOrder(size_t bitsPerSample, CGBitmapInfo byteOrder) {
    if (byteOrder == kCGBitmapByteOrderDefault)
        return YES;
    if (bitsPerSample == 16)
        return byteOrder == kCGBitmapByteOrder16Little || byteOrder == kCGBitmapByteOrder16Big;
    return bitsPerSample == 32 && (byteOrder == kCGBitmapByteOrder32Little || byteOrder == kCGBitmapByteOrder32Big);
}

// Whether the samples of an image have the other byte order than the host. The default order is big endian.
static BOOL samplesNeedSwap(size_t bitsPerSample, CGBitmapInfo byteOrder) {
    if ((bitsPerSample != 16 && bitsPerSample != 32) || !isSampleByteOrder(bitsPerSample, byteOrder))
        return NO;

    BOOL little = byteOrder == kCGBitmapByteOrder16Little || byteOrder == kCGBitmapByteOrder32Little;
#ifdef __BIG_ENDIAN__
    return little;
#else
    return !little;
#endif
}

// Reverses the bytes of each sample, row by row, as a row need not be a whole number of samples long.
static void swapSamples(unsigned char *bytes, size_t length, size_t bytesPerRow, size_t sampleBytes) {
    size_t row, i;

    if (bytesPerRow == 0)
        return;
    for (row = 0; row < length; row += bytesPerRow) {
        size_t rowLength = length - row < bytesPerRow ? length - row : bytesPerRow;
        unsigned char *p = bytes + row;

        for (i = 0; i + sampleBytes <= rowLength; i += sampleBytes, p += sampleBytes) {
            unsigned char first = p[0];

            p[0] = p[sampleBytes - 1];
            p[sampleBytes - 1] = first;
            if (sampleBytes == 4) {
                first = p[1];
                p[1] = p[2];
                p[2] = first;
            }
        }
    }
}

@interface NSBitmapImageRep (AnimatedPrivate)
- (id) _initWithAnimatedImageSource: (CGImageSourceRef) imageSource;
@end

@implementation NSBitmapImageRep

+ (BOOL) supportsSecureCoding {
    return YES;
}

+ (NSArray *) imageUnfilteredFileTypes {
    return [NSArray arrayWithObjects:
                            // Try to order them so the most used ones are at
                            // the top of the list
                            @"png", @"tiff", @"tif", @"jpg", @"jpeg", @"icns",
                            @"gif", @"bmp", @"PNG", @"TIFF", @"TIF", @"JPG",
                            @"JPEG", @"ICNS", @"jpe", @"JPE", @"GIF", @"BMP",
                            nil];
}

+ (NSArray *) imageRepsWithContentsOfFile: (NSString *) path {
    NSData *data = [NSData dataWithContentsOfFile: path];

    if (data == nil)
        return nil;

    if ([self canInitWithData: data])
        return [self imageRepsWithData: data];

    return nil;
}

+ (void) getTIFFCompressionTypes: (const NSTIFFCompression **) types
                           count: (NSInteger *) count
{
    NSUnimplementedMethod();
}

+ (NSString *) localizedNameForTIFFCompressionType: (NSTIFFCompression) type {
    NSUnimplementedMethod();
    return nil;
}

+ (NSData *) TIFFRepresentationOfImageRepsInArray: (NSArray *) array {
    return [self TIFFRepresentationOfImageRepsInArray: array
                                     usingCompression: NSTIFFCompressionNone
                                               factor: 0.0];
}

+ (NSData *) TIFFRepresentationOfImageRepsInArray: (NSArray *) array
                                 usingCompression:
                                         (NSTIFFCompression) compression
                                           factor: (float) factor
{
    NSMutableData *result = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData(
            (CFMutableDataRef) result, (CFStringRef) @"public.tiff",
            [array count], NULL);

    for (NSBitmapImageRep *bitmap in array) {
        // The resolution carries the size in points, so reading the data back gives the same size
        NSSize size = [bitmap size];
        NSDictionary *properties = nil;
        if (size.width > 0 && size.height > 0)
            properties = [NSDictionary dictionaryWithObjectsAndKeys:
                    [NSNumber numberWithDouble: 72.0 * [bitmap pixelsWide] / size.width], (id) kCGImagePropertyDPIWidth,
                    [NSNumber numberWithDouble: 72.0 * [bitmap pixelsHigh] / size.height], (id) kCGImagePropertyDPIHeight, nil];
        CGImageDestinationAddImage(dest, [bitmap CGImage], (CFDictionaryRef) properties);
    }

    BOOL written = CGImageDestinationFinalize(dest);
    CFRelease(dest);

    // A failed write leaves no data or part of it in the buffer.
    return written ? result : nil;
}

+ (NSData *) representationOfImageRepsInArray: (NSArray *) array
                                    usingType: (NSBitmapImageFileType) type
                                   properties: (NSDictionary *) properties
{
    NSUnimplementedMethod();
    return nil;
}

+ (NSArray *) imageUnfilteredPasteboardTypes {
    return [NSArray arrayWithObjects: NSTIFFPboardType, nil];
}

+ (BOOL) canInitWithData: (NSData *) data {
    CGImageSourceRef imageSource =
            CGImageSourceCreateWithData((CFDataRef) data, nil);
    if (imageSource == NULL)
        return NO;
    CFRelease(imageSource);
    return YES;
}

static BOOL isAnimatedGIFSource(CGImageSourceRef imageSource) {
    if (imageSource == NULL || CGImageSourceGetCount(imageSource) <= 1)
        return NO;
    CFStringRef type = CGImageSourceGetType(imageSource);
    return type != NULL && [(NSString *) type isEqualToString: @"com.compuserve.gif"];
}

static NSTimeInterval frameDurationFromProperties(CFDictionaryRef properties) {
    if (properties != NULL) {
        NSDictionary *gif = (NSDictionary *) CFDictionaryGetValue(properties, @"{GIF}");
        NSNumber *delay = [gif objectForKey: @"DelayTime"];
        if (delay != nil)
            return [delay doubleValue];
    }
    return 0.1;
}

static NSNumber *loopCountFromSource(CGImageSourceRef imageSource) {
    if ([(id) imageSource respondsToSelector: @selector(copyProperties:)]) {
        CFDictionaryRef props = [(O2ImageSource *) imageSource copyProperties: NULL];
        if (props != NULL) {
            NSDictionary *gif = (NSDictionary *) CFDictionaryGetValue(props, @"{GIF}");
            NSNumber *loopCount = [[gif objectForKey: @"LoopCount"] copy];
            CFRelease(props);
            if (loopCount != nil)
                return [loopCount autorelease];
        }
    }
    return [NSNumber numberWithInteger: 1];
}

+ (NSArray *) imageRepsWithData: (NSData *) data {
    NSMutableArray *result = [NSMutableArray array];
    CGImageSourceRef imageSource =
            CGImageSourceCreateWithData((CFDataRef) data, nil);

    if (imageSource == nil)
        return nil;

    if (isAnimatedGIFSource(imageSource)) {
        NSBitmapImageRep *imageRep = [[self alloc] _initWithAnimatedImageSource: imageSource];
        if (imageRep != nil) {
            [result addObject: imageRep];
            [imageRep release];
        }
        CFRelease(imageSource);
        return result;
    }

    size_t i, count = CGImageSourceGetCount(imageSource);

    for (i = 0; i < count; i++) {
        CGImageRef cgImage =
                CGImageSourceCreateImageAtIndex(imageSource, i, nil);

        // A page that cannot be decoded does not hide the ones after it.
        if (cgImage == nil)
            continue;

        CFDictionaryRef properties =
                CGImageSourceCopyPropertiesAtIndex(imageSource, i, nil);
        NSNumber *xres = properties ? [[(id) CFDictionaryGetValue(
                properties, kCGImagePropertyDPIWidth) copy] autorelease] : nil;
        NSNumber *yres = properties ? [[(id) CFDictionaryGetValue(
                properties, kCGImagePropertyDPIHeight) copy] autorelease] : nil;

        if (properties)
            CFRelease(properties);

        NSBitmapImageRep *imageRep = [[self alloc] initWithCGImage: cgImage];
        NSSize size = {CGImageGetWidth(cgImage), CGImageGetHeight(cgImage)};

        CGImageRelease(cgImage);

        if (xres != nil && [xres doubleValue] > 0)
            size.width *= 72.0 / [xres doubleValue];

        if (yres != nil && [yres doubleValue] > 0)
            size.height *= 72.0 / [yres doubleValue];

        [imageRep setSize: size];

        if (imageRep != nil)
            [result addObject: imageRep];

        [imageRep release];
    }

    CFRelease(imageSource);

    return result;
}

+ imageRepWithData: (NSData *) data {
    return [[[self alloc] initWithData: data] autorelease];
}

- initWithBitmapDataPlanes: (unsigned char **) planes
                pixelsWide: (NSInteger) width
                pixelsHigh: (NSInteger) height
             bitsPerSample: (NSInteger) bitsPerSample
           samplesPerPixel: (NSInteger) samplesPerPixel
                  hasAlpha: (BOOL) hasAlpha
                  isPlanar: (BOOL) isPlanar
            colorSpaceName: (NSString *) colorSpaceName
              bitmapFormat: (NSBitmapFormat) bitmapFormat
               bytesPerRow: (NSInteger) bytesPerRow
              bitsPerPixel: (NSInteger) bitsPerPixel
{
    int i, numberOfPlanes = isPlanar ? samplesPerPixel : 1;

    // The documented failure result is nil; negative geometry and sizes
    // that do not fit the int ivars cannot describe a bitmap.
    if (width < 0 || height < 0 || bitsPerSample < 0 || samplesPerPixel < 0 ||
        bytesPerRow < 0 || bitsPerPixel < 0 || width > INT_MAX || height > INT_MAX ||
        bitsPerSample > INT_MAX || samplesPerPixel > INT_MAX || bytesPerRow > INT_MAX ||
        bitsPerPixel > INT_MAX)
    {
        [self release];
        return nil;
    }

    _size = NSMakeSize(width, height);
    _colorSpaceName = [colorSpaceName copy];
    _bitsPerSample = bitsPerSample;
    _pixelsWide = width;
    _pixelsHigh = height;
    _hasAlpha = hasAlpha;

    _samplesPerPixel = samplesPerPixel;
    NS_EXTRA(NSBitmapImageRep, self)->_isPlanar = isPlanar;
    _bitmapFormat = bitmapFormat;

    int64_t pixelBits = (bitsPerPixel != 0)
                                ? bitsPerPixel
                                : (int64_t) bitsPerSample * samplesPerPixel;
    if (pixelBits > INT_MAX) {
        [self release];
        return nil;
    }
    _bitsPerPixel = (int) pixelBits;

    // A row of a planar image holds one sample per pixel: bytesPerRow is
    // the length of a scan line within one plane.
    int64_t minimumRowBytes =
            bytesForRow(NS_EXTRA(NSBitmapImageRep, self)->_isPlanar ? _bitsPerSample : _bitsPerPixel, _pixelsWide);

    if (bytesPerRow != 0) {
        if (bytesPerRow < minimumRowBytes) {
            [self release];
            return nil;
        }
        _bytesPerRow = bytesPerRow;
    } else {
        // QUIRK: with bytesPerRow 0, rows are padded to a multiple of 32
        // bytes (16 pixels of 1-bit planar data or 1 RGBA8 pixel give 32,
        // 17 RGBA8 pixels give 96). The documentation only says rows may be
        // padded. Evidence: black-box observation on macOS 27.0.1, arm64
        // and x86_64 (tier 2).
        // Test: appkit_image_decoding_malformed, "bytesPerRow 0" checks.
        int64_t rowBytes = (minimumRowBytes + 31) & ~(int64_t) 31;

        if (rowBytes > INT_MAX) {
            [self release];
            return nil;
        }
        _bytesPerRow = (int) rowBytes;
    }

    NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone = NO;
    if (planes == NULL)
        NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone = YES;
    else {
        int i;

        for (i = 0; i < numberOfPlanes; i++)
            if (planes[i] != NULL)
                break;

        if (i == numberOfPlanes)
            NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone = YES;
    }

    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes = NSZoneCalloc(NULL, numberOfPlanes, sizeof(unsigned char *));
    if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes == NULL && numberOfPlanes > 0) {
        [self release];
        return nil;
    }
    if (!NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone) {
        for (i = 0; i < numberOfPlanes; i++)
            NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] = planes[i];
    } else {
        // A request too large to allocate still creates the rep; using its
        // pixels raises NSMallocException (see -_allocateOwnedPlanes).
        @try {
            [self _allocateOwnedPlanes];
        } @catch (NSException *exception) {
            if (![[exception name] isEqualToString: NSMallocException])
                @throw;
        }
    }

    return self;
}

- initWithBitmapDataPlanes: (unsigned char **) planes
                pixelsWide: (NSInteger) width
                pixelsHigh: (NSInteger) height
             bitsPerSample: (NSInteger) bitsPerSample
           samplesPerPixel: (NSInteger) samplesPerPixel
                  hasAlpha: (BOOL) hasAlpha
                  isPlanar: (BOOL) isPlanar
            colorSpaceName: (NSString *) colorSpaceName
               bytesPerRow: (NSInteger) bytesPerRow
              bitsPerPixel: (NSInteger) bitsPerPixel
{
    return [self initWithBitmapDataPlanes: planes
                               pixelsWide: width
                               pixelsHigh: height
                            bitsPerSample: bitsPerSample
                          samplesPerPixel: samplesPerPixel
                                 hasAlpha: hasAlpha
                                 isPlanar: isPlanar
                           colorSpaceName: colorSpaceName
                             bitmapFormat: 0
                              bytesPerRow: bytesPerRow
                             bitsPerPixel: bitsPerPixel];
}

- initForIncrementalLoad {
    NSUnimplementedMethod();
    return nil;
}

- initWithFocusedViewRect: (NSRect) rect {
    CGContextRef graphicsPort = NSCurrentGraphicsPort();

    if (graphicsPort == NULL) {
        [self dealloc];
        return nil;
    }

    // Only bitmap-backed contexts hold readable pixels; anything else is a documented failure.
    if (![(id) graphicsPort isKindOfClass: [O2BitmapContext class]]) {
        [self dealloc];
        return nil;
    }

    CGImageRef contextImage = CGBitmapContextCreateImage(graphicsPort);
    // The rect is in the focused view's coordinates; the device transform maps it to pixel rows from the top.
    // The focus clip keeps the rect inside the focused area.
    CGRect clipped = CGRectIntersection(rect, CGContextGetClipBoundingBox(graphicsPort));
    CGRect pixels = CGRectIntegral(
            CGRectApplyAffineTransform(clipped, CGContextGetUserSpaceToDeviceSpaceTransform(graphicsPort)));
    pixels = CGRectIntersection(pixels, CGRectMake(0, 0, CGImageGetWidth(contextImage), CGImageGetHeight(contextImage)));
    CGImageRef cropped = CGRectIsEmpty(pixels) ? NULL : CGImageCreateWithImageInRect(contextImage, pixels);
    CGImageRelease(contextImage);

    if (cropped == NULL) {
        [self dealloc];
        return nil;
    }

    self = [self initWithCGImage: cropped];
    CGImageRelease(cropped);

    return self;
}

- (id) _initWithAnimatedImageSource: (CGImageSourceRef) imageSource {
    CGImageRef cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, NULL);
    if (cgImage == NULL) {
        [self release];
        return nil;
    }

    CFDictionaryRef properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, NULL);
    NSNumber *xres = properties ? [[(id) CFDictionaryGetValue(properties, kCGImagePropertyDPIWidth) copy] autorelease] : nil;
    NSNumber *yres = properties ? [[(id) CFDictionaryGetValue(properties, kCGImagePropertyDPIHeight) copy] autorelease] : nil;
    NSTimeInterval duration = frameDurationFromProperties(properties);
    if (properties != NULL)
        CFRelease(properties);

    self = [self initWithCGImage: cgImage];
    CGImageRelease(cgImage);
    if (self == nil)
        return nil;

    if (xres != nil && [xres doubleValue] > 0)
        _size.width *= 72.0 / [xres doubleValue];
    if (yres != nil && [yres doubleValue] > 0)
        _size.height *= 72.0 / [yres doubleValue];

    size_t count = CGImageSourceGetCount(imageSource);
    NS_EXTRA(NSBitmapImageRep, self)->_imageSource = (CGImageSourceRef) CFRetain(imageSource);
    NS_EXTRA(NSBitmapImageRep, self)->_frameCount = count;
    NS_EXTRA(NSBitmapImageRep, self)->_currentFrame = 0;
    NS_EXTRA(NSBitmapImageRep, self)->_properties = [[NSMutableDictionary alloc] initWithObjectsAndKeys:
        [NSNumber numberWithUnsignedInteger: count], NSImageFrameCount,
        [NSNumber numberWithUnsignedInteger: 0], NSImageCurrentFrame,
        [NSNumber numberWithDouble: duration], NSImageCurrentFrameDuration,
        loopCountFromSource(imageSource), NSImageLoopCount,
        nil];
    return self;
}

- initWithData: (NSData *) data {
    CGImageSourceRef imageSource =
            CGImageSourceCreateWithData((CFDataRef) data, nil);

    if (imageSource == nil) {
        [self dealloc];
        return nil;
    }

    if (isAnimatedGIFSource(imageSource)) {
        self = [self _initWithAnimatedImageSource: imageSource];
        CFRelease(imageSource);
        return self;
    }

    CGImageRef cgImage = CGImageSourceCreateImageAtIndex(imageSource, 0, nil);

    if (cgImage == nil) {
        CFRelease(imageSource);
        [self dealloc];
        return nil;
    }

    CFDictionaryRef properties =
            CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil);
    NSNumber *xres = properties ?
            [[(id) CFDictionaryGetValue(properties, kCGImagePropertyDPIWidth)
                    copy] autorelease] : nil;
    NSNumber *yres = properties ?
            [[(id) CFDictionaryGetValue(properties, kCGImagePropertyDPIHeight)
                    copy] autorelease] : nil;

    if (properties)
        CFRelease(properties);
    CFRelease(imageSource);

    if (cgImage == nil) {
        [self dealloc];
        return nil;
    }

    self = [self initWithCGImage: cgImage];
    CGImageRelease(cgImage);
    if (self == nil)
        return nil;

    if (xres != nil && [xres doubleValue] > 0)
        _size.width *= 72.0 / [xres doubleValue];

    if (yres != nil && [yres doubleValue] > 0)
        _size.height *= 72.0 / [yres doubleValue];

    return self;
}

- initWithContentsOfFile: (NSString *) path {
    NSData *data = [NSData dataWithContentsOfFile: path];

    if (data == nil) {
        [self dealloc];
        return nil;
    }

    return [self initWithData: data];
}

- (instancetype) initWithCoder:(NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
        return nil;
    } else {
        NSInteger version = [coder versionForClassName: @"NSImageRep"];

        if (version >= 17) {
            NSData *data = [coder decodeDataObject];
            return [self initWithData: data];
        } else {
            [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
            return nil;
        }
    }
}

// Allocates the zero-filled planes of a rep that owns its pixel data.
// When the planes cannot be allocated this raises NSMallocException, as the
// pixel accessors do on macOS for a rep too large to back.
- (void) _allocateOwnedPlanes {
    if (!NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone || NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes == NULL)
        return;

    int i, numberOfPlanes = [self numberOfPlanes];
    size_t planeLength = 0;
    BOOL overflow = _pixelsHigh != 0 &&
                    (size_t) _bytesPerRow > SIZE_MAX / (size_t) _pixelsHigh;

    if (!overflow)
        planeLength = (size_t) _bytesPerRow * (size_t) _pixelsHigh;
    if (planeLength == 0 && !overflow)
        return;

    for (i = 0; i < numberOfPlanes; i++) {
        if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] != NULL)
            continue;
        if (!overflow)
            NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] = NSZoneCalloc(NULL, planeLength, 1);
        if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] == NULL) {
            unsigned long long total =
                    overflow ? ULLONG_MAX
                             : (unsigned long long) planeLength * numberOfPlanes;
            [NSException raise: NSMallocException
                        format: @"NSBitmapImageRep: cannot allocate %llu bytes "
                                @"of pixel data",
                                total];
        }
    }
}

- (void) createBitmapIfNeeded {
    // A rep made from a CGImage gets its pixels on first use.
    BOOL fromImage = NS_EXTRA(NSBitmapImageRep, self)->_cgImage != NULL &&
                     (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes == NULL ||
                      NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0] == NULL);

    if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes == NULL) {
        NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone = YES;
        NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes = NSZoneCalloc(NULL, 1, sizeof(unsigned char *));
    }
    // Computes the plane length in size_t and raises NSMallocException for one that cannot be allocated.
    [self _allocateOwnedPlanes];

    if (fromImage && NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0] != NULL) {
        CGBitmapInfo bitmapInfo = CGImageGetBitmapInfo(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
        CGDataProviderRef provider = CGImageGetDataProvider(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
        // FIXME: inefficient but there is no API to get mutable bytes out
        // of an image or image source
        CFDataRef bitmapData = CGDataProviderCopyData(provider);
        const unsigned char *bytes = bitmapData != NULL ? CFDataGetBytePtr(bitmapData) : NULL;
        size_t available = bitmapData != NULL ? (size_t) CFDataGetLength(bitmapData) : 0;
        size_t i, length = (size_t) _bytesPerRow * (size_t) _pixelsHigh;

        // What the provider cannot supply stays zero in the plane.
        if (length > available)
            length = available;

        // The planes use component order, with alpha first when
        // _bitmapFormat says so (see -CGBitmapInfo).
        BOOL alphaFirst = (_bitmapFormat & NSAlphaFirstBitmapFormat) != 0;

        CGBitmapInfo byteOrder = bitmapInfo & kCGBitmapByteOrderMask;
        size_t imageBitsPerPixel = CGImageGetBitsPerPixel(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
        size_t imageBitsPerComponent = CGImageGetBitsPerComponent(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);

        // Only 32-bit pixels of 8-bit samples in a little-endian order need reordering (Onyx2D draws
        // 16-bit little-endian ones like 32-bit ones). In the other orders the bytes are in component
        // order whatever the alpha info. Samples of 16 and 32 bits go to the byte order of the host, which
        // is what -getPixel:atX:y: reads.
        if (imageBitsPerPixel != 32 || imageBitsPerComponent != 8 ||
            (byteOrder != kCGBitmapByteOrder32Little && byteOrder != kCGBitmapByteOrder16Little)) {
            unsigned char *plane = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0];

            if (length > 0)
                memcpy(plane, bytes, length);
            if (samplesNeedSwap(imageBitsPerComponent, byteOrder))
                swapSamples(plane, length, _bytesPerRow, imageBitsPerComponent / 8);
        } else {
            for (i = 0; i + 4 <= length; i += 4) {
                unsigned char b = bytes[i + 0];
                unsigned char g = bytes[i + 1];
                unsigned char r = bytes[i + 2];
                unsigned char a = bytes[i + 3];

                if (alphaFirst) {
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 0] = a;
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 1] = r;
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 2] = g;
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 3] = b;
                } else {
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 0] = r;
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 1] = g;
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 2] = b;
                    NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0][i + 3] = a;
                }
            }
        }
        if (bitmapData != NULL)
            CFRelease(bitmapData);
    }
}

// The NSColorSpaceName a bitmap gets for a CoreGraphics space: the device spaces keep their device names, other RGB
// and gray spaces are the calibrated families.
+ (NSString *) _colorSpaceNameForCGColorSpace: (CGColorSpaceRef) space {
    BOOL isDevice = NO;
    CGColorSpaceRef device = NULL;

    switch (CGColorSpaceGetModel(space)) {
    case kCGColorSpaceModelMonochrome:
        device = CGColorSpaceCreateDeviceGray();
        isDevice = CFEqual(space, device);
        CGColorSpaceRelease(device);
        return isDevice ? NSDeviceWhiteColorSpace : NSCalibratedWhiteColorSpace;
    case kCGColorSpaceModelCMYK:
        return NSDeviceCMYKColorSpace;
    case kCGColorSpaceModelRGB:
        device = CGColorSpaceCreateDeviceRGB();
        isDevice = CFEqual(space, device);
        CGColorSpaceRelease(device);
        return isDevice ? NSDeviceRGBColorSpace : NSCalibratedRGBColorSpace;
    default:
        return CGColorSpaceGetNumberOfComponents(space) == 1 ? NSDeviceWhiteColorSpace : NSDeviceRGBColorSpace;
    }
}

// The space a colour space name stands for, when it names one. The black variants are inverted gray, and the
// named custom space has no CoreGraphics counterpart, so they have none.
+ (NSColorSpace *) _colorSpaceForName: (NSString *) name {
    if ([name isEqualToString: NSDeviceRGBColorSpace])
        return [NSColorSpace deviceRGBColorSpace];
    if ([name isEqualToString: NSCalibratedRGBColorSpace])
        return [NSColorSpace genericRGBColorSpace];
    if ([name isEqualToString: NSDeviceWhiteColorSpace])
        return [NSColorSpace deviceGrayColorSpace];
    if ([name isEqualToString: NSCalibratedWhiteColorSpace])
        return [NSColorSpace genericGrayColorSpace];
    if ([name isEqualToString: NSDeviceCMYKColorSpace])
        return [NSColorSpace deviceCMYKColorSpace];
    return nil;
}

// Raises NSInternalInconsistencyException for nil and for an image whose extent is not finite (the null extent
// of +emptyImage included), as macOS 10.14.4 and 26.7.3 do (black-box observation). An image with a finite
// extent and no CGImage gives nil (Darling's own limit).
// Test: tests/appkit-bitmapimagerep-init-ciimage.m
- (instancetype) initWithCIImage: (CIImage *) ciImage {
    NSParameterAssert(ciImage != nil);
    CGRect extent = [ciImage extent];
    NSParameterAssert(!CGRectIsNull(extent) && !CGRectIsInfinite(extent));

    CGImageRef image = [ciImage CGImage];

    if (image == NULL) {
        [self release];
        return nil;
    }
    return [self initWithCGImage: image];
}

- initWithCGImage: (CGImageRef) cgImage {
    size_t width = CGImageGetWidth(cgImage), rowBytes = CGImageGetBytesPerRow(cgImage),
           pixelBits = CGImageGetBitsPerPixel(cgImage);

    // The geometry is kept in int ivars, and a row has to hold its pixels, or the plane is too short for the width.
    if (width > INT_MAX || CGImageGetHeight(cgImage) > INT_MAX || rowBytes > INT_MAX || pixelBits > INT_MAX ||
        (int64_t) rowBytes < bytesForRow(pixelBits, width)) {
        [self release];
        return nil;
    }

    NS_EXTRA(NSBitmapImageRep, self)->_cgImage = CGImageRetain(cgImage);
    _size.width = CGImageGetWidth(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
    _size.height = CGImageGetHeight(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);

    CGColorSpaceRef colorSpace = CGImageGetColorSpace(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);

    _colorSpaceName = [NSBitmapImageRep _colorSpaceNameForCGColorSpace: colorSpace];
    _bitsPerSample = CGImageGetBitsPerComponent(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
    _pixelsWide = CGImageGetWidth(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
    _pixelsHigh = CGImageGetHeight(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);

    switch (CGImageGetAlphaInfo(NS_EXTRA(NSBitmapImageRep, self)->_cgImage)) {
    case kCGImageAlphaPremultipliedLast:
    case kCGImageAlphaPremultipliedFirst:
    case kCGImageAlphaLast:
    case kCGImageAlphaFirst:
        _hasAlpha = YES;
        break;
    default:
        _hasAlpha = NO;
        break;
    }

    _samplesPerPixel = CGColorSpaceGetNumberOfComponents(colorSpace);
    if (_hasAlpha)
        _samplesPerPixel++;
    NS_EXTRA(NSBitmapImageRep, self)->_isPlanar = NO;
    _bitmapFormat = 0;
    if (CGImageGetBitmapInfo(NS_EXTRA(NSBitmapImageRep, self)->_cgImage) & kCGBitmapFloatComponents) {
        _bitmapFormat |= NSFloatingPointSamplesBitmapFormat;
    }
    switch (CGImageGetAlphaInfo(NS_EXTRA(NSBitmapImageRep, self)->_cgImage)) {
    case kCGImageAlphaNone:
        break;
    case kCGImageAlphaPremultipliedLast:
        break;
    case kCGImageAlphaPremultipliedFirst:
        _bitmapFormat |= NSAlphaFirstBitmapFormat;
        break;
    case kCGImageAlphaLast:
        _bitmapFormat |= NSAlphaNonpremultipliedBitmapFormat;
        break;
    case kCGImageAlphaFirst:
        _bitmapFormat |= NSAlphaFirstBitmapFormat;
        _bitmapFormat |= NSAlphaNonpremultipliedBitmapFormat;
        break;
    case kCGImageAlphaNoneSkipLast:
    case kCGImageAlphaNoneSkipFirst:
        break;
    case kCGImageAlphaOnly:
        break;
    }

    _bitsPerPixel = CGImageGetBitsPerPixel(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
    _bytesPerRow = CGImageGetBytesPerRow(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
    NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone = NO;

    //   [self createBitmapIfNeeded];

    return self;
}

// A copy is an independent object (NSCopying): -dealloc releases the CGImage and the colour space and frees the planes
// it owns, so the copy takes its own reference to the first two and its own copy of the pixel data. -[NSImageRep
// copyWithZone:] is NSCopyObject, which would leave both reps pointing at the same objects and buffers.
- copyWithZone: (NSZone *) zone {
    NSBitmapImageRep *result = [super copyWithZone: zone];

    NS_EXTRA_COPY(NSBitmapImageRep, result, self);
    CGImageRetain(NS_EXTRA(NSBitmapImageRep, result)->_cgImage);
    [NS_EXTRA(NSBitmapImageRep, result)->_colorSpace retain];
    NS_EXTRA(NSBitmapImageRep, result)->_properties = [NS_EXTRA(NSBitmapImageRep, self)->_properties mutableCopy];
    if (NS_EXTRA(NSBitmapImageRep, result)->_imageSource != NULL)
        CFRetain(NS_EXTRA(NSBitmapImageRep, result)->_imageSource);

    unsigned char **planes = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes;

    // The pixels are copied even when the original only borrows them (freeWhenDone NO): the caller may free them.
    NS_EXTRA(NSBitmapImageRep, result)->_bitmapPlanes = NULL;
    NS_EXTRA(NSBitmapImageRep, result)->_freeWhenDone = YES;
    if (planes != NULL) {
        int i, numberOfPlanes = [self numberOfPlanes];
        BOOL overflow = _pixelsHigh != 0 && (size_t) _bytesPerRow > SIZE_MAX / (size_t) _pixelsHigh;
        size_t planeLength = overflow ? 0 : (size_t) _bytesPerRow * (size_t) _pixelsHigh;
        BOOL failed;

        NS_EXTRA(NSBitmapImageRep, result)->_bitmapPlanes = NSZoneCalloc(NULL, numberOfPlanes, sizeof(unsigned char *));
        failed = NS_EXTRA(NSBitmapImageRep, result)->_bitmapPlanes == NULL && numberOfPlanes > 0;
        for (i = 0; !failed && i < numberOfPlanes; i++) {
            // A plane that is not allocated yet stays so; the copy allocates it on first use, like the original.
            if (planes[i] == NULL || (planeLength == 0 && !overflow))
                continue;
            unsigned char *copied = overflow ? NULL : NSZoneMalloc(NULL, planeLength);
            if (copied == NULL) {
                failed = YES;
                break;
            }
            memcpy(copied, planes[i], planeLength);
            NS_EXTRA(NSBitmapImageRep, result)->_bitmapPlanes[i] = copied;
        }
        if (failed) {
            // Raised as -_allocateOwnedPlanes does; -copy callers do not expect nil.
            [result release];
            [NSException raise: NSMallocException
                        format: @"NSBitmapImageRep: cannot allocate %llu bytes of pixel data for a copy",
                                overflow ? ULLONG_MAX : (unsigned long long) planeLength * numberOfPlanes];
        }
    }
    return result;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSBitmapImageRep, self)) {
        if (NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone) {
            if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes != NULL) {
                int i, numberOfPlanes = [self numberOfPlanes];

                for (i = 0; i < numberOfPlanes; i++)
                    if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] != NULL)
                        NSZoneFree(NULL, NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i]);
            }
        }
        if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes != NULL) {
            NSZoneFree(NULL, NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes);
        }
        CGImageRelease(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
        [NS_EXTRA(NSBitmapImageRep, self)->_colorSpace release];
        [NS_EXTRA(NSBitmapImageRep, self)->_properties release];
        if (NS_EXTRA(NSBitmapImageRep, self)->_imageSource != NULL)
            CFRelease(NS_EXTRA(NSBitmapImageRep, self)->_imageSource);
    }
    NS_EXTRA_FREE(NSBitmapImageRep, self);
    [super dealloc];
}

- (NSInteger) incrementalLoadFromData: (NSData *) data complete: (BOOL) complete {
    NSUnimplementedMethod();
    return 0;
}

- (NSInteger) bitsPerPixel {
    return _bitsPerPixel;
}

- (NSInteger) samplesPerPixel {
    return _samplesPerPixel;
}

- (NSInteger) bytesPerRow {
    return _bytesPerRow;
}

- (BOOL) isPlanar {
    return NS_EXTRA(NSBitmapImageRep, self)->_isPlanar;
}

- (NSInteger) numberOfPlanes {
    return NS_EXTRA(NSBitmapImageRep, self)->_isPlanar ? _samplesPerPixel : 1;
}

- (NSInteger) bytesPerPlane {
    return [self bytesPerRow] * [self pixelsHigh];
}

- (NSBitmapFormat) bitmapFormat {
    return _bitmapFormat;
}

- (unsigned char *) bitmapData {
    [self createBitmapIfNeeded];

    return NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0];
}

- (void) getBitmapDataPlanes: (unsigned char **) planes {
    [self createBitmapIfNeeded];

    int i, numberOfPlanes = [self numberOfPlanes];

    for (i = 0; i < numberOfPlanes; i++)
        planes[i] = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i];

    for (; i < 5; i++)
        planes[i] = NULL;
}

// Reads or writes the integer samples of one pixel. The pixel array holds one value per sample, in
// plane order for planar data. Samples narrower than a byte are packed most significant bit first;
// 16 and 32 bit samples use the byte order of the host. The value of a 32-bit floating point sample is its bits.
- (void) _accessPixel: (NSUInteger[]) pixel atX: (NSInteger) x y: (NSInteger) y store: (BOOL) store {
    NSAssert(x >= 0 && x < [self pixelsWide], @"x out of bounds");
    NSAssert(y >= 0 && y < [self pixelsHigh], @"y out of bounds");

    [self createBitmapIfNeeded];

    int bitsPerSample = [self bitsPerSample];

    if (((_bitmapFormat & NSFloatingPointSamplesBitmapFormat) && bitsPerSample != 32) ||
        !(bitsPerSample == 1 || bitsPerSample == 2 || bitsPerSample == 4 || bitsPerSample == 8 ||
          bitsPerSample == 16 || bitsPerSample == 32)) {
        NSUnimplementedMethod();
        return;
    }

    int i;

    for (i = 0; i < _samplesPerPixel; i++) {
        unsigned char *row;
        NSUInteger bitOffset;

        if (NS_EXTRA(NSBitmapImageRep, self)->_isPlanar) {
            row = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] + _bytesPerRow * y;
            bitOffset = (NSUInteger) x * bitsPerSample;
        } else {
            row = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0] + _bytesPerRow * y;
            bitOffset = (NSUInteger) x * _bitsPerPixel + (NSUInteger) i * bitsPerSample;
        }

        unsigned char *bits = row + bitOffset / 8;

        if (bitsPerSample < 8) {
            int shift = 8 - bitsPerSample - (int) (bitOffset % 8);
            unsigned char mask = ((1 << bitsPerSample) - 1) << shift;

            if (store)
                *bits = (*bits & ~mask) | ((pixel[i] << shift) & mask);
            else
                pixel[i] = (*bits & mask) >> shift;
        } else if (bitsPerSample == 8) {
            if (store)
                *bits = pixel[i];
            else
                pixel[i] = *bits;
        } else if (bitsPerSample == 16) {
            uint16_t value;

            if (store) {
                value = pixel[i];
                memcpy(bits, &value, sizeof(value));
            } else {
                memcpy(&value, bits, sizeof(value));
                pixel[i] = value;
            }
        } else {
            uint32_t value;

            if (store) {
                value = pixel[i];
                memcpy(bits, &value, sizeof(value));
            } else {
                memcpy(&value, bits, sizeof(value));
                pixel[i] = value;
            }
        }
    }
}

- (void) getPixel: (NSUInteger[]) pixel atX: (NSInteger) x y: (NSInteger) y {
    [self _accessPixel: pixel atX: x y: y store: NO];
}

- (void) setPixel: (NSUInteger[]) pixel atX: (NSInteger) x y: (NSInteger) y {
    [self _accessPixel: pixel atX: x y: y store: YES];
}

// The color of a pixel: gray, RGB or CMYK samples, with an optional
// alpha sample before or after them; premultiplied color samples are divided by the alpha.
- (NSColor *) colorAtX: (NSInteger) x y: (NSInteger) y {
    if (x < 0 || y < 0 || x >= _pixelsWide || y >= _pixelsHigh)
        [NSException raise: NSRangeException
                    format: @"-[NSBitmapImageRep colorAtX:y:]: (%ld, %ld) is outside the %ld x %ld image", (long) x, (long) y,
                            (long) _pixelsWide, (long) _pixelsHigh];

    int samples = _samplesPerPixel;
    if (samples < 1 || samples > 8 || _bitsPerSample < 1 || _bitsPerSample > 32 ||
        ((_bitmapFormat & NSFloatingPointSamplesBitmapFormat) != 0 && _bitsPerSample != 32))
        return nil;

    NSUInteger pixel[8];
    double sample[8];
    [self getPixel: pixel atX: x y: y];

    BOOL alphaFirst = [self hasAlpha] && (_bitmapFormat & NSAlphaFirstBitmapFormat) != 0;
    int colorCount = [self hasAlpha] ? samples - 1 : samples;
    int offset = alphaFirst ? 1 : 0;
    double maximum = _bitsPerSample >= 32 ? 4294967295.0 : (double) ((1ULL << _bitsPerSample) - 1);

    for (int i = 0; i < samples; i++) {
        if ((_bitmapFormat & NSFloatingPointSamplesBitmapFormat) != 0) {
            uint32_t bits = (uint32_t) pixel[i];
            float value;

            memcpy(&value, &bits, sizeof(value));
            sample[i] = value;
        } else {
            sample[i] = pixel[i] / maximum;
        }
    }

    CGFloat alpha = 1.0;
    if ([self hasAlpha])
        alpha = sample[alphaFirst ? 0 : samples - 1];

    CGFloat c[4] = { 0, 0, 0, 0 };
    if (colorCount < 1 || colorCount > 4)
        return nil;
    for (int i = 0; i < colorCount; i++) {
        c[i] = sample[offset + i];
        if ([self hasAlpha] && (_bitmapFormat & NSAlphaNonpremultipliedBitmapFormat) == 0 && alpha > 0.0)
            c[i] = MIN(1.0, c[i] / alpha);
    }

    switch (colorCount) {
    case 1:
        return [NSColor colorWithCalibratedWhite: c[0] alpha: alpha];
    case 3:
        return [NSColor colorWithCalibratedRed: c[0] green: c[1] blue: c[2] alpha: alpha];
    case 4:
        return [NSColor colorWithDeviceCyan: c[0] magenta: c[1] yellow: c[2] black: c[3] alpha: alpha];
    default:
        return nil;
    }
}

- (void) setColor: (NSColor *) color atX: (NSInteger) x y: (NSInteger) y {
    // Convert the color to a compatible format
    color = [color colorUsingColorSpaceName: [self colorSpaceName]];

    NSInteger i, numberOfComponents = [color numberOfComponents];
    CGFloat components[numberOfComponents];
    NSUInteger pixels[numberOfComponents];

    // Extract the RGBA components
    [color getComponents: components];

    if (!_hasAlpha) {
        // No alpha - then drop the component count
        numberOfComponents--;
    } else {
        // Deal with the alpha component
        if ((_bitmapFormat & NSAlphaNonpremultipliedBitmapFormat) ==
            NO) { // premultiplied
            CGFloat alpha = components[numberOfComponents - 1];

            // Multiply through the alpha
            for (i = 0; i < numberOfComponents - 1; i++) {
                components[i] *= alpha;
            }
        }

        if (_bitmapFormat & NSAlphaFirstBitmapFormat) {
            // Swap the location of the alpha component
            CGFloat alpha = components[numberOfComponents - 1];

            for (i = numberOfComponents; --i >= 1;) {
                components[i] = components[i - 1];
            }
            components[0] = alpha;
        }
    }

    if (_bitmapFormat & NSFloatingPointSamplesBitmapFormat) {
        for (i = 0; i < numberOfComponents; i++) {
            float value = MAX(0.0f, MIN(1.0f, components[i])); // clamp just in case
            uint32_t bits;

            memcpy(&bits, &value, sizeof(bits));
            pixels[i] = bits;
        }
    } else {
        int maxValue = (1 << [self bitsPerSample]) - 1;

        // -setPixel: takes samples in their order in the bitmap, on any host;
        // reversing them on little endian hosts stored ABGR where -colorAtX:y: reads RGBA.
        for (i = 0; i < numberOfComponents; i++) {
            pixels[i] = MAX(
                    0, MIN(maxValue, (int) (components[i] *
                                            maxValue))); // clamp just in case
        }
    }

    [self setPixel: pixels atX: x y: y];
}

- (void) _releaseCachedBitmapPlanes {
    if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes != NULL) {
        if (NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone) {
            int i, numberOfPlanes = [self numberOfPlanes];
            for (i = 0; i < numberOfPlanes; i++)
                if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i] != NULL)
                    NSZoneFree(NULL, NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[i]);
        }
        NSZoneFree(NULL, NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes);
        NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes = NULL;
    }
    NS_EXTRA(NSBitmapImageRep, self)->_freeWhenDone = NO;
}

- (void) _updateAlphaMetadataFromCGImage: (CGImageRef) cgImage {
    CGImageAlphaInfo alphaInfo = CGImageGetAlphaInfo(cgImage);
    switch (alphaInfo) {
    case kCGImageAlphaPremultipliedLast:
    case kCGImageAlphaPremultipliedFirst:
    case kCGImageAlphaLast:
    case kCGImageAlphaFirst:
        _hasAlpha = YES;
        break;
    default:
        _hasAlpha = NO;
        break;
    }
    CGColorSpaceRef colorSpace = CGImageGetColorSpace(cgImage);
    _samplesPerPixel = (int) CGColorSpaceGetNumberOfComponents(colorSpace) + (_hasAlpha ? 1 : 0);
    _bitmapFormat = 0;
    if (CGImageGetBitmapInfo(cgImage) & kCGBitmapFloatComponents)
        _bitmapFormat |= NSFloatingPointSamplesBitmapFormat;
    if (alphaInfo == kCGImageAlphaPremultipliedFirst || alphaInfo == kCGImageAlphaFirst)
        _bitmapFormat |= NSAlphaFirstBitmapFormat;
    if (alphaInfo == kCGImageAlphaLast || alphaInfo == kCGImageAlphaFirst)
        _bitmapFormat |= NSAlphaNonpremultipliedBitmapFormat;
    _bitsPerPixel = (int) CGImageGetBitsPerPixel(cgImage);
    _bytesPerRow = (int) CGImageGetBytesPerRow(cgImage);
}

- valueForProperty: (NSString *) property {
    return [NS_EXTRA(NSBitmapImageRep, self)->_properties objectForKey: property];
}

- (void) setProperty: (NSString *) property withValue: value {
    if (property == nil)
        return;

    if (value == nil) {
        [NS_EXTRA(NSBitmapImageRep, self)->_properties removeObjectForKey: property];
        return;
    }

    if (NS_EXTRA(NSBitmapImageRep, self)->_properties == nil)
        NS_EXTRA(NSBitmapImageRep, self)->_properties = [[NSMutableDictionary alloc] init];

    if ([property isEqualToString: NSImageCurrentFrame] &&
        NS_EXTRA(NSBitmapImageRep, self)->_imageSource != NULL &&
        NS_EXTRA(NSBitmapImageRep, self)->_frameCount > 1) {
        NSInteger requested = [value integerValue];
        NSUInteger frameCount = NS_EXTRA(NSBitmapImageRep, self)->_frameCount;
        NSUInteger clamped = 0;
        if (requested > 0)
            clamped = (NSUInteger) requested >= frameCount ? frameCount - 1 : (NSUInteger) requested;

        if (clamped != NS_EXTRA(NSBitmapImageRep, self)->_currentFrame) {
            CGImageRef newImage = CGImageSourceCreateImageAtIndex(
                    NS_EXTRA(NSBitmapImageRep, self)->_imageSource, clamped, NULL);
            if (newImage != NULL) {
                CGImageRelease(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);
                NS_EXTRA(NSBitmapImageRep, self)->_cgImage = newImage;
                [self _releaseCachedBitmapPlanes];
                [self _updateAlphaMetadataFromCGImage: newImage];
                NS_EXTRA(NSBitmapImageRep, self)->_currentFrame = clamped;

                NSTimeInterval duration = [self _durationForFrame: clamped];
                [NS_EXTRA(NSBitmapImageRep, self)->_properties
                        setObject: [NSNumber numberWithDouble: duration]
                           forKey: NSImageCurrentFrameDuration];
            }
        }
        [NS_EXTRA(NSBitmapImageRep, self)->_properties
                setObject: [NSNumber numberWithUnsignedInteger: NS_EXTRA(NSBitmapImageRep, self)->_currentFrame]
                   forKey: NSImageCurrentFrame];
        return;
    }

    [NS_EXTRA(NSBitmapImageRep, self)->_properties setObject: value forKey: property];
}

- (CGImageRef) _copyCGImageForFrame: (NSUInteger) frameIndex {
    CGImageSourceRef source = NS_EXTRA(NSBitmapImageRep, self)->_imageSource;
    NSUInteger count = NS_EXTRA(NSBitmapImageRep, self)->_frameCount;
    if (source == NULL || count == 0)
        return NULL;
    if (frameIndex >= count)
        frameIndex = count - 1;
    return CGImageSourceCreateImageAtIndex(source, frameIndex, NULL);
}

- (NSTimeInterval) _durationForFrame: (NSUInteger) frameIndex {
    CGImageSourceRef source = NS_EXTRA(NSBitmapImageRep, self)->_imageSource;
    NSUInteger count = NS_EXTRA(NSBitmapImageRep, self)->_frameCount;
    if (source == NULL || count == 0)
        return 0.1;
    if (frameIndex >= count)
        frameIndex = count - 1;
    CFDictionaryRef props = CGImageSourceCopyPropertiesAtIndex(source, frameIndex, NULL);
    NSTimeInterval duration = frameDurationFromProperties(props);
    if (props != NULL)
        CFRelease(props);
    return duration;
}

- (CGImageRef) _swapCGImage: (CGImageRef) newImage {
    CGImageRef previous = NS_EXTRA(NSBitmapImageRep, self)->_cgImage;
    NS_EXTRA(NSBitmapImageRep, self)->_cgImage = newImage != NULL ? CGImageRetain(newImage) : NULL;
    return previous;
}

- (void) colorizeByMappingGray: (CGFloat) gray
                       toColor: (NSColor *) color
                  blackMapping: (NSColor *) blackMapping
                  whiteMapping: (NSColor *) whiteMapping
{
    NSUnimplementedMethod();
}

- (void) getCompression: (NSTIFFCompression *) compression
                 factor: (float *) factor
{
    NSUnimplementedMethod();
}

- (void) setCompression: (NSTIFFCompression) compression
                 factor: (float) factor
{
    NSUnimplementedMethod();
}

- (BOOL) canBeCompressedUsing: (NSTIFFCompression) compression {
    NSUnimplementedMethod();
    return NO;
}

- (NSData *) representationUsingType: (NSBitmapImageFileType) type
                          properties: (NSDictionary *) properties
{
    CFStringRef uti;

    switch (type) {

    case NSTIFFFileType:
        uti = (CFStringRef) @"public.tiff";
        break;

    case NSBMPFileType:
        uti = (CFStringRef) @"com.microsoft.bmp";
        break;

    case NSGIFFileType:
        uti = (CFStringRef) @"com.compuserve.gif";
        break;

    case NSJPEGFileType:
        uti = (CFStringRef) @"public.jpeg";
        break;

    case NSPNGFileType:
        uti = (CFStringRef) @"public.png";
        break;

    case NSJPEG2000FileType:
        uti = (CFStringRef) @"public.jpeg-2000";
        break;

    default:
        return nil;
    }

    int dpi = 72;
    if (_size.width > 0) {
        dpi = ceilf(72 * _pixelsWide / _size.width);
    }
    NSMutableData *result = [NSMutableData data];
    // Convert the NS options to CG options - just NSImageCompressionFactor for
    // now
    NSDictionary *CGProperties = [NSMutableDictionary dictionary];

    [CGProperties setValue: [NSNumber numberWithInt: dpi]
                    forKey: (id) kO2ImageDestinationDPI];

    if ([properties count]) {
        id compressionFactor =
                [properties valueForKey: NSImageCompressionFactor];
        if (compressionFactor) {
            [CGProperties
                    setValue: compressionFactor
                      forKey: (id) kCGImageDestinationLossyCompressionQuality];
        }
    }
    CGImageDestinationRef dest = CGImageDestinationCreateWithData(
            (CFMutableDataRef) result, uti, 1, (CFDictionaryRef) CGProperties);

    CGImageDestinationAddImage(dest, [self CGImage],
                               (CFDictionaryRef) CGProperties);

    BOOL written = CGImageDestinationFinalize(dest);
    CFRelease(dest);

    // A failed write leaves no data or part of it in the buffer.
    return written ? result : nil;
}

- (NSData *) TIFFRepresentation {
    return [self TIFFRepresentationUsingCompression: NSTIFFCompressionNone
                                             factor: 0.0];
}

- (NSData *) TIFFRepresentationUsingCompression: (NSTIFFCompression) compression
                                         factor: (float) factor
{
    return [[self class]
            TIFFRepresentationOfImageRepsInArray: [NSArray
                                                          arrayWithObject: self]
                                usingCompression: compression
                                          factor: factor];
}

// Converts a planar 1-bit gray image with a 1-bit alpha plane (the layout
// of classic cursor and icon masks) to premultiplied 32-bit RGBA. Returns
// NULL when the planes are missing, the row length cannot hold a row, or
// the converted image cannot be allocated.
- (CGImageRef) _createCGImageFromOneBitPlanes {
    if (_pixelsWide <= 0 || _pixelsHigh <= 0)
        return NULL;
    // A caller can supply some planes and leave others NULL. macOS 27.0.1
    // then returns an image that faults when drawn; we return no image
    // instead, since reading a missing plane is never safe.
    if (NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes == NULL || NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0] == NULL ||
        NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[1] == NULL)
        return NULL;

    const size_t width = (size_t) _pixelsWide;
    const size_t height = (size_t) _pixelsHigh;
    const size_t rowBytes = (size_t) _bytesPerRow;

    if (rowBytes < (width + 7) / 8)
        return NULL;
    if (width > SIZE_MAX / sizeof(uint32_t) / height)
        return NULL;

    const size_t length = width * height * sizeof(uint32_t);
    uint32_t *rgba = (uint32_t *) NSZoneMalloc(NULL, length);
    if (rgba == NULL)
        return NULL;

    const BOOL alphaFirst = (_bitmapFormat & NSAlphaFirstBitmapFormat) != 0;
    const uint8_t *grayPlane = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[alphaFirst ? 1 : 0];
    const uint8_t *alphaPlane = NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[alphaFirst ? 0 : 1];

    // A set gray sample is white in the white color spaces and black in
    // the black ones. A set alpha sample is opaque.
    const BOOL blackSpace =
            [_colorSpaceName isEqualToString: NSDeviceBlackColorSpace] ||
            [_colorSpaceName isEqualToString: NSCalibratedBlackColorSpace];

    for (size_t y = 0; y < height; y++) {
        const uint8_t *grayRow = grayPlane + y * rowBytes;
        const uint8_t *alphaRow = alphaPlane + y * rowBytes;

        for (size_t x = 0; x < width; x++) {
            unsigned shift = 7 - (unsigned) (x % 8);
            BOOL graySet = (grayRow[x / 8] >> shift) & 1;
            BOOL opaque = (alphaRow[x / 8] >> shift) & 1;
            uint32_t value = (opaque && graySet != blackSpace) ? 0xFF : 0x00;

            rgba[y * width + x] = (opaque ? 0xFF000000u : 0) | (value << 16) |
                                  (value << 8) | value;
        }
    }

    NSData *data = [[NSData alloc] initWithBytesNoCopy: rgba
                                                length: length
                                          freeWhenDone: YES];
    CGDataProviderRef provider =
            CGDataProviderCreateWithCFData((CFDataRef) data);
    [data release];

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(
            width, height, 8, 32, width * sizeof(uint32_t), colorSpace,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host,
            provider, NULL, NO, kCGRenderingIntentDefault);

    CGColorSpaceRelease(colorSpace);
    CGDataProviderRelease(provider);
    return image;
}

- (CGImageRef) createCGImageIfNeeded {
    if (NS_EXTRA(NSBitmapImageRep, self)->_cgImage != NULL)
        return CGImageRetain(NS_EXTRA(NSBitmapImageRep, self)->_cgImage);

    [self _allocateOwnedPlanes];

    if (NS_EXTRA(NSBitmapImageRep, self)->_isPlanar) {
        if (_bitsPerSample == 1 && _samplesPerPixel == 2 && _hasAlpha)
            return [self _createCGImageFromOneBitPlanes];
        NSUnimplementedMethod();
        return NULL;
    }

    CGDataProviderRef provider = CGDataProviderCreateWithData(
            NULL, NS_EXTRA(NSBitmapImageRep, self)->_bitmapPlanes[0], (size_t) _bytesPerRow * (size_t) _pixelsHigh, NULL);

    size_t bpc = _bitsPerSample ? _bitsPerSample : (_bitsPerPixel / _samplesPerPixel);

    CGImageRef image = CGImageCreate(
            _pixelsWide, _pixelsHigh, bpc,
            _bitsPerPixel, _bytesPerRow, [self CGColorSpace],
            [self CGBitmapInfo], provider, NULL, NO, kCGRenderingIntentDefault);

    CGDataProviderRelease(provider);

    return image;
}

- (CGImageRef) CGImage {
    // Another frame of an animated image replaces the image, which the caller may still use then.
    if (NS_EXTRA(NSBitmapImageRep, self)->_imageSource != NULL)
        return (CGImageRef)[(id) CGImageRetain(NS_EXTRA(NSBitmapImageRep, self)->_cgImage) autorelease];
    if (NS_EXTRA(NSBitmapImageRep, self)->_cgImage != NULL)
        return NS_EXTRA(NSBitmapImageRep, self)->_cgImage;

    return (CGImageRef)[(id)[self createCGImageIfNeeded] autorelease];
}

- (CGImageRef) CGImageForProposedRect: (NSRect *) proposedDestRect
                              context: (NSGraphicsContext *) context
                                hints: (NSDictionary<NSString *, id> *) hints
{
    return [self CGImage];
}

- (BOOL) draw {
    CGContextRef context = NSCurrentGraphicsPort();
    if (context == NULL)
        return NO;
    NSSize size = [self size];
    CGImageRef image = [self createCGImageIfNeeded];
    if (image == NULL)
        return NO;

    CGContextDrawImage(context, NSMakeRect(0, 0, size.width, size.height),
                       image);

    CGImageRelease(image);

    return YES;
}

// The space of the pixels: an explicit one from conversion or retagging, the one of the image the rep was created
// from, or the one the colour space name stands for.
- (NSColorSpace *) colorSpace {
    if (NS_EXTRA(NSBitmapImageRep, self)->_colorSpace == nil) {
        CGImageRef image = NS_EXTRA(NSBitmapImageRep, self)->_cgImage;
        CGColorSpaceRef space = image != NULL ? CGImageGetColorSpace(image) : NULL;

        if (space != NULL)
            NS_EXTRA(NSBitmapImageRep, self)->_colorSpace = [[NSColorSpace alloc] initWithCGColorSpace: space];
        else
            NS_EXTRA(NSBitmapImageRep, self)->_colorSpace = [[NSBitmapImageRep _colorSpaceForName: _colorSpaceName] retain];
    }
    return NS_EXTRA(NSBitmapImageRep, self)->_colorSpace;
}

- (CGColorSpaceRef) CGColorSpace {
    return [[self colorSpace] CGColorSpace];
}

- (CGBitmapInfo) CGBitmapInfo {
    // The bitmap planes store samples in component order (RGBA, ARGB with NSAlphaFirstBitmapFormat), which is what
    // the default byte order means for 8-bit samples; createBitmapIfNeeded copies CGImage data in that layout. As on
    // macOS, no byte order is reported for the image of such a rep.
    CGBitmapInfo result = kCGBitmapByteOrderDefault;

    if (![self hasAlpha]) {
        // A fourth sample that is not counted is the unused one of RGBX and XRGB.
        if (_samplesPerPixel == 3 && _bitsPerPixel == 4 * (_bitsPerSample ? _bitsPerSample : 8)) {
            result |= (_bitmapFormat & NSAlphaFirstBitmapFormat) ? kCGImageAlphaNoneSkipFirst : kCGImageAlphaNoneSkipLast;
        } else {
            result |= kCGImageAlphaNone;
        }
    } else {
        if (_bitmapFormat & NSAlphaFirstBitmapFormat) {
            if (_bitmapFormat & NSAlphaNonpremultipliedBitmapFormat)
                result |= kCGImageAlphaFirst;
            else
                result |= kCGImageAlphaPremultipliedFirst;
        } else {
            if (_bitmapFormat & NSAlphaNonpremultipliedBitmapFormat)
                result |= kCGImageAlphaLast;
            else
                result |= kCGImageAlphaPremultipliedLast;
        }
    }
    if (_bitmapFormat & NSFloatingPointSamplesBitmapFormat)
        result |= kCGBitmapFloatComponents;

    // Samples of 16 and 32 bits are stored (and read by -getPixel:atX:y:) in host byte order, which the default byte
    // order of an image does not say. -createBitmapIfNeeded brings the samples of an image to that order, except the
    // orders that also exchange samples, which stay as they are.
    size_t bitsPerSample = _bitsPerSample ? _bitsPerSample : (_samplesPerPixel ? _bitsPerPixel / _samplesPerPixel : 0);
    if (bitsPerSample == 16 || bitsPerSample == 32) {
        CGImageRef source = NS_EXTRA(NSBitmapImageRep, self)->_cgImage;

        if (source != NULL && !isSampleByteOrder(bitsPerSample, CGImageGetBitmapInfo(source) & kCGBitmapByteOrderMask))
            result |= CGImageGetBitmapInfo(source) & kCGBitmapByteOrderMask;
        else
            result |= bitsPerSample == 16 ? kCGBitmapByteOrder16Host : kCGBitmapByteOrder32Host;
    }

    return result;
}

// A new rep of the given layout that owns zeroed planes; the caller fills them.
- (NSBitmapImageRep *) _newBitmapLike: (NSBitmapImageRep *) source
                         samplesPerPixel: (int) samples
                                hasAlpha: (BOOL) alpha
                            bitsPerPixel: (int) bpp
                             bytesPerRow: (int) bytesPerRow
                          colorSpaceName: (NSString *) name
                                   space: (NSColorSpace *) space {
    NSBitmapFormat format = alpha ? ([source bitmapFormat] & NSAlphaFirstBitmapFormat) : 0;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                    pixelsWide: [source pixelsWide]
                                                                    pixelsHigh: [source pixelsHigh]
                                                                 bitsPerSample: 8
                                                               samplesPerPixel: samples
                                                                      hasAlpha: alpha
                                                                      isPlanar: NO
                                                                colorSpaceName: name
                                                                  bitmapFormat: format
                                                                   bytesPerRow: bytesPerRow
                                                                  bitsPerPixel: bpp];
    if (rep != nil) {
        [rep setSize: [source size]];
        NS_EXTRA(NSBitmapImageRep, rep)->_colorSpace = [space retain];
    }
    return rep;
}

// Converts the pixels to targetSpace by drawing the image into a bitmap in that space, so the conversion is done by
// CoreGraphics. The result has 8-bit samples. RGB results keep the alpha channel (premultiplied) of the source;
// gray and CMYK results have none, as bitmap contexts of those models have none, and are drawn over black.
- (NSBitmapImageRep *) bitmapImageRepByConvertingToColorSpace: (NSColorSpace *) targetSpace
                                              renderingIntent: (NSColorRenderingIntent) renderingIntent {
    if (targetSpace == nil || [targetSpace CGColorSpace] == NULL)
        return nil;

    NSColorSpace *current = [self colorSpace];
    // Converting to the space the rep already has returns the rep itself.
    if (current != nil && [current isEqual: targetSpace])
        return self;

    NSBitmapImageRep *result = nil;
    NSInteger components = [targetSpace numberOfColorComponents];
    int width = [self pixelsWide], height = [self pixelsHigh];
    BOOL alpha = NO;
    CGBitmapInfo info;
    NSString *name;

    switch ([targetSpace colorSpaceModel]) {
    case NSColorSpaceModelRGB:
        alpha = [self hasAlpha];
        info = alpha ? ((([self bitmapFormat] & NSAlphaFirstBitmapFormat) != 0) ? kCGImageAlphaPremultipliedFirst
                                                                              : kCGImageAlphaPremultipliedLast)
                     : kCGImageAlphaNoneSkipLast;
        break;
    case NSColorSpaceModelGray:
    case NSColorSpaceModelCMYK:
        info = kCGImageAlphaNone;
        break;
    default:
        return nil;
    }
    name = [NSBitmapImageRep _colorSpaceNameForCGColorSpace: [targetSpace CGColorSpace]];

    int samples = (int) components + (alpha ? 1 : 0);
    int bpp = (components == 3 ? 4 : (int) components) * 8;
    if (components == 3 && !alpha)
        samples = 3;
    result = [[self _newBitmapLike: self
                   samplesPerPixel: samples
                          hasAlpha: alpha
                      bitsPerPixel: bpp
                       bytesPerRow: (int) (((int64_t) width * bpp + 7) / 8)
                    colorSpaceName: name
                             space: targetSpace] autorelease];
    if (result == nil)
        return nil;

    CGImageRef image = [self CGImage];
    if (image == NULL)
        return nil;

    CGContextRef context = CGBitmapContextCreate([result bitmapData], width, height, 8, [result bytesPerRow],
                                                 [targetSpace CGColorSpace], info);
    if (context == NULL)
        return nil;
    CGContextSetRenderingIntent(context, (CGColorRenderingIntent) renderingIntent);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    CGContextRelease(context);
    return result;
}

// Returns a copy of the pixel data tagged with newSpace, without changing any sample. A space with a different
// number of components cannot describe the data, which gives nil.
- (NSBitmapImageRep *) bitmapImageRepByRetaggingWithColorSpace: (NSColorSpace *) newSpace {
    if (newSpace == nil || [newSpace CGColorSpace] == NULL)
        return nil;

    NSColorSpace *current = [self colorSpace];
    int colorSamples = [self samplesPerPixel] - ([self hasAlpha] ? 1 : 0);
    if (current != nil ? [current numberOfColorComponents] != [newSpace numberOfColorComponents]
                       : colorSamples != [newSpace numberOfColorComponents])
        return nil;

    BOOL planar = [self isPlanar];
    int planes = [self numberOfPlanes];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL
                          pixelsWide: [self pixelsWide]
                          pixelsHigh: [self pixelsHigh]
                       bitsPerSample: [self bitsPerSample]
                     samplesPerPixel: [self samplesPerPixel]
                            hasAlpha: [self hasAlpha]
                            isPlanar: planar
                      colorSpaceName: [NSBitmapImageRep _colorSpaceNameForCGColorSpace: [newSpace CGColorSpace]]
                        bitmapFormat: [self bitmapFormat]
                         bytesPerRow: [self bytesPerRow]
                        bitsPerPixel: [self bitsPerPixel]] autorelease];
    if (rep == nil)
        return nil;

    [rep setSize: [self size]];
    // -getBitmapDataPlanes: always fills five entries.
    unsigned char *sourcePlanes[5];
    unsigned char *destinationPlanes[5];
    [self getBitmapDataPlanes: sourcePlanes];
    [rep getBitmapDataPlanes: destinationPlanes];
    size_t length = (size_t) [self bytesPerRow] * (size_t) [self pixelsHigh];
    for (int i = 0; i < planes; i++)
        if (sourcePlanes[i] != NULL && destinationPlanes[i] != NULL)
            memcpy(destinationPlanes[i], sourcePlanes[i], length);

    NS_EXTRA(NSBitmapImageRep, rep)->_colorSpace = [newSpace retain];
    return rep;
}

@end

// _NSCreateImageRef: a private AppKit function that applications built for Mac OS X 10.4 and 10.5 import. Its
// argument list is what such an application passes, after the call site in its own code: the parameters of a
// bitmap image rep (the data planes, pixelsWide, pixelsHigh, bitsPerSample, samplesPerPixel, bitsPerPixel,
// bytesPerRow, isPlanar, hasAlpha and colorSpaceName, from that rep's accessors), a word that is 0 there, and the
// rep itself. It returns a Quartz image of those pixels, which the caller owns (the Create rule). The image has its
// own copy of the pixels, so it stays valid when the rep or its data goes away. The reserved word and the rep are
// not used.
CGImageRef _NSCreateImageRef(unsigned char **planes, NSInteger pixelsWide, NSInteger pixelsHigh,
                             NSInteger bitsPerSample, NSInteger samplesPerPixel, NSInteger bitsPerPixel,
                             NSInteger bytesPerRow, BOOL isPlanar, BOOL hasAlpha, NSString *colorSpaceName,
                             void *reserved, id rep)
{
    CGImageRef result = NULL;

    if (planes == NULL || pixelsWide <= 0 || pixelsHigh <= 0)
        return NULL;

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: planes
                                                                       pixelsWide: pixelsWide
                                                                       pixelsHigh: pixelsHigh
                                                                    bitsPerSample: bitsPerSample
                                                                  samplesPerPixel: samplesPerPixel
                                                                         hasAlpha: hasAlpha
                                                                         isPlanar: isPlanar
                                                                   colorSpaceName: colorSpaceName
                                                                      bytesPerRow: bytesPerRow
                                                                     bitsPerPixel: bitsPerPixel];
    // the image of the rep reads the caller's planes: draw it into a bitmap of its own
    CGImageRef source = [pixels CGImage];
    if (source != NULL) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, pixelsWide, pixelsHigh, 8, 0, space,
                                                     kCGImageAlphaPremultipliedLast);
        if (context != NULL) {
            CGContextDrawImage(context, CGRectMake(0, 0, pixelsWide, pixelsHigh), source);
            result = CGBitmapContextCreateImage(context);
            CGContextRelease(context);
        }
        CGColorSpaceRelease(space);
    }
    [pixels release];
    [pool release];
    return result;
}
