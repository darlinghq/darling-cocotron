#ifndef CGIMAGE_H
#define CGIMAGE_H

/* Copyright(c) 2006 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files(the "Software"), to deal in the
Software without restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the
Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <CoreGraphics/CGColorSpace.h>
#import <CoreGraphics/CGDataProvider.h>
#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CoreGraphicsExport.h>

typedef CF_ENUM(uint32_t, CGImageAlphaInfo) {
    kCGImageAlphaNone,
    kCGImageAlphaPremultipliedLast,
    kCGImageAlphaPremultipliedFirst,
    kCGImageAlphaLast,
    kCGImageAlphaFirst,
    kCGImageAlphaNoneSkipLast,
    kCGImageAlphaNoneSkipFirst,
    // Prefix stripping alone would name this case .only; Apple's Swift spelling is .alphaOnly.
    kCGImageAlphaOnly CF_SWIFT_NAME(alphaOnly),
};

// the byte order and pixel format parts of a CGBitmapInfo (macOS 10.12, 10.14)
typedef CF_ENUM(uint32_t, CGImageByteOrderInfo) {
    kCGImageByteOrderMask = 0x7000,
    kCGImageByteOrderDefault = (0 << 12),
    kCGImageByteOrder16Little = (1 << 12),
    kCGImageByteOrder32Little = (2 << 12),
    kCGImageByteOrder16Big = (3 << 12),
    kCGImageByteOrder32Big = (4 << 12),
};

#ifdef __BIG_ENDIAN__
#define kCGImageByteOrder16Host kCGImageByteOrder16Big
#define kCGImageByteOrder32Host kCGImageByteOrder32Big
#else
#define kCGImageByteOrder16Host kCGImageByteOrder16Little
#define kCGImageByteOrder32Host kCGImageByteOrder32Little
#endif

// The bitmap layout of an image: the alpha, floating-point and byte-order parts of its pixel format. Imported
// into Swift as the CGBitmapInfo option set.
typedef CF_OPTIONS(uint32_t, CGBitmapInfo) {
    kCGBitmapAlphaInfoMask = 0x1F,
    kCGBitmapFloatInfoMask = 0xF00,
    kCGBitmapFloatComponents = (1 << 8),
    kCGBitmapByteOrderMask = kCGImageByteOrderMask,
    kCGBitmapByteOrderDefault = kCGImageByteOrderDefault,
    kCGBitmapByteOrder16Little = kCGImageByteOrder16Little,
    kCGBitmapByteOrder32Little = kCGImageByteOrder32Little,
    kCGBitmapByteOrder16Big = kCGImageByteOrder16Big,
    kCGBitmapByteOrder32Big = kCGImageByteOrder32Big,
};

#ifdef __BIG_ENDIAN__
#define kCGBitmapByteOrder16Host kCGBitmapByteOrder16Big
#define kCGBitmapByteOrder32Host kCGBitmapByteOrder32Big
#else
#define kCGBitmapByteOrder16Host kCGBitmapByteOrder16Little
#define kCGBitmapByteOrder32Host kCGBitmapByteOrder32Little
#endif


typedef CF_ENUM(uint32_t, CGImagePixelFormatInfo) {
    kCGImagePixelFormatMask = 0xF0000,
    kCGImagePixelFormatPacked = (0 << 16),
    kCGImagePixelFormatRGB555 = (1 << 16),
    kCGImagePixelFormatRGB565 = (2 << 16),
    kCGImagePixelFormatRGB101010 = (3 << 16),
    kCGImagePixelFormatRGBCIF10 = (4 << 16),
};

// DARLING: SDK consumers get the struct tag macOS's SDK has, which code that
// forward-declares the type relies on; Darling's own build keeps its own.
#ifdef DARLING
typedef struct CF_BRIDGED_TYPE(id) O2Image *CGImageRef;
#else
typedef struct CF_BRIDGED_TYPE(id) CGImage *CGImageRef;
#endif

CF_IMPLICIT_BRIDGING_ENABLED

COREGRAPHICS_EXPORT CGImageRef CGImageRetain(CGImageRef image);
COREGRAPHICS_EXPORT void CGImageRelease(CGImageRef image);

COREGRAPHICS_EXPORT CGImageRef
CGImageCreate(size_t width, size_t height, size_t bitsPerComponent,
              size_t bitsPerPixel, size_t bytesPerRow,
              CGColorSpaceRef colorSpace, CGBitmapInfo bitmapInfo,
              CGDataProviderRef dataProvider, const CGFloat *decode,
              bool interpolate, CGColorRenderingIntent renderingIntent);
COREGRAPHICS_EXPORT CGImageRef CGImageMaskCreate(
        size_t width, size_t height, size_t bitsPerComponent,
        size_t bitsPerPixel, size_t bytesPerRow, CGDataProviderRef dataProvider,
        const CGFloat *decode, bool interpolate);

COREGRAPHICS_EXPORT CGImageRef CGImageCreateCopy(CGImageRef self);
COREGRAPHICS_EXPORT CGImageRef
CGImageCreateCopyWithColorSpace(CGImageRef self, CGColorSpaceRef colorSpace);

COREGRAPHICS_EXPORT CGImageRef CGImageCreateWithImageInRect(CGImageRef self,
                                                            CGRect rect);

// Content headroom is the peak brightness of the image content as a multiple
// of SDR white. It must be zero (unknown) or at least one, and can only be
// set on images in an extended range, PQ or HLG colour space.
COREGRAPHICS_EXPORT float kCGDefaultHDRImageContentHeadroom;
COREGRAPHICS_EXPORT CGImageRef CGImageCreateWithContentHeadroom(
        float headroom, size_t width, size_t height, size_t bitsPerComponent,
        size_t bitsPerPixel, size_t bytesPerRow, CGColorSpaceRef colorSpace,
        CGBitmapInfo bitmapInfo, CGDataProviderRef dataProvider,
        const CGFloat *decode, bool interpolate,
        CGColorRenderingIntent renderingIntent);
COREGRAPHICS_EXPORT CGImageRef
CGImageCreateCopyWithContentHeadroom(float headroom, CGImageRef image);
COREGRAPHICS_EXPORT float CGImageGetContentHeadroom(CGImageRef image);
COREGRAPHICS_EXPORT float CGImageCalculateContentHeadroom(CGImageRef image);

COREGRAPHICS_EXPORT CGImageRef CGImageCreateWithJPEGDataProvider(
        CGDataProviderRef jpegProvider, const CGFloat *decode, bool interpolate,
        CGColorRenderingIntent renderingIntent);
COREGRAPHICS_EXPORT CGImageRef CGImageCreateWithPNGDataProvider(
        CGDataProviderRef pngProvider, const CGFloat *decode, bool interpolate,
        CGColorRenderingIntent renderingIntent);

COREGRAPHICS_EXPORT CGImageRef CGImageCreateWithMask(CGImageRef self,
                                                     CGImageRef mask);
COREGRAPHICS_EXPORT CGImageRef
CGImageCreateWithMaskingColors(CGImageRef self, const CGFloat *components);

COREGRAPHICS_EXPORT CFTypeID CGImageGetTypeID(void);
COREGRAPHICS_EXPORT size_t CGImageGetWidth(CGImageRef self);
COREGRAPHICS_EXPORT size_t CGImageGetHeight(CGImageRef self);
COREGRAPHICS_EXPORT size_t CGImageGetBitsPerComponent(CGImageRef self);
COREGRAPHICS_EXPORT size_t CGImageGetBitsPerPixel(CGImageRef self);
COREGRAPHICS_EXPORT size_t CGImageGetBytesPerRow(CGImageRef self);
COREGRAPHICS_EXPORT CGColorSpaceRef CGImageGetColorSpace(CGImageRef self);
COREGRAPHICS_EXPORT CGBitmapInfo CGImageGetBitmapInfo(CGImageRef self);
COREGRAPHICS_EXPORT CGDataProviderRef CGImageGetDataProvider(CGImageRef self);
COREGRAPHICS_EXPORT const CGFloat *CGImageGetDecode(CGImageRef self);
COREGRAPHICS_EXPORT bool CGImageGetShouldInterpolate(CGImageRef self);
COREGRAPHICS_EXPORT CGColorRenderingIntent
CGImageGetRenderingIntent(CGImageRef self);

COREGRAPHICS_EXPORT bool CGImageIsMask(CGImageRef self);
COREGRAPHICS_EXPORT CGImageAlphaInfo CGImageGetAlphaInfo(CGImageRef self);
COREGRAPHICS_EXPORT CGImageByteOrderInfo CGImageGetByteOrderInfo(CGImageRef self);
COREGRAPHICS_EXPORT CGImagePixelFormatInfo CGImageGetPixelFormatInfo(CGImageRef self);
COREGRAPHICS_EXPORT CFStringRef CGImageGetUTType(CGImageRef self);
COREGRAPHICS_EXPORT float CGImageGetContentAverageLightLevel(CGImageRef self);

CF_IMPLICIT_BRIDGING_DISABLED

#endif /* CGIMAGE_H */
