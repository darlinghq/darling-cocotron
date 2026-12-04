/* Copyright (c) 2006 Christopher J. W. Lloyd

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

#import <CoreGraphics/CGImage.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/NSString.h>
#import <Onyx2D/O2Image.h>

CGImageRef CGImageRetain(CGImageRef image) {
    return (CGImageRef)O2ImageRetain((O2ImageRef)image);
}

void CGImageRelease(CGImageRef image) {
    O2ImageRelease((O2ImageRef)image);
}

CGImageRef CGImageCreate(size_t width, size_t height, size_t bitsPerComponent,
                         size_t bitsPerPixel, size_t bytesPerRow,
                         CGColorSpaceRef colorSpace, CGBitmapInfo bitmapInfo,
                         CGDataProviderRef dataProvider, const CGFloat *decode,
                         bool interpolate,
                         CGColorRenderingIntent renderingIntent)
{
    return (CGImageRef)O2ImageCreate(width, height, bitsPerComponent, bitsPerPixel,
                         bytesPerRow, (O2ColorSpaceRef)colorSpace, bitmapInfo, (O2DataProviderRef)dataProvider,
                         decode, interpolate, (O2ColorRenderingIntent)renderingIntent);
}

CGImageRef CGImageMaskCreate(size_t width, size_t height,
                             size_t bitsPerComponent, size_t bitsPerPixel,
                             size_t bytesPerRow, CGDataProviderRef dataProvider,
                             const CGFloat *decode, bool interpolate)
{
    return (CGImageRef)O2ImageMaskCreate(width, height, bitsPerComponent, bitsPerPixel,
                             bytesPerRow, (O2DataProviderRef)dataProvider, decode, interpolate);
}

CGImageRef CGImageCreateCopy(CGImageRef self) {
    return (CGImageRef)O2ImageCreateCopy((O2ImageRef)self);
}

CGImageRef CGImageCreateCopyWithColorSpace(CGImageRef self,
                                           CGColorSpaceRef colorSpace)
{
    return (CGImageRef)O2ImageCreateCopyWithColorSpace((O2ImageRef)self, (O2ColorSpaceRef)colorSpace);
}

CGImageRef CGImageCreateWithImageInRect(CGImageRef self, CGRect rect) {
    return (CGImageRef)O2ImageCreateWithImageInRect((O2ImageRef)self, rect);
}

// A typical headroom for PQ and HLG content: 1000 nits of peak brightness over
// the 203 nit reference white of ITU-R BT.2408.
float kCGDefaultHDRImageContentHeadroom = 1000.0f / 203.0f;

static bool contentHeadroomIsAllowed(float headroom) {
    // Zero means unknown; anything else must be at least one (this also
    // rejects NaN).
    return headroom == 0 || headroom >= 1;
}

static bool colorSpaceAllowsContentHeadroom(CGColorSpaceRef space) {
    return space != NULL &&
           (CGColorSpaceUsesExtendedRange(space) ||
            CGColorSpaceUsesITUR_2100TF(space));
}

CGImageRef CGImageCreateCopyWithContentHeadroom(float headroom,
                                                CGImageRef image)
{
    if (image == NULL || !contentHeadroomIsAllowed(headroom) ||
        !colorSpaceAllowsContentHeadroom(CGImageGetColorSpace(image)))
        return NULL;

    return (CGImageRef)O2ImageCreateCopyWithContentHeadroom((O2ImageRef)image,
                                                            headroom);
}

CGImageRef CGImageCreateWithContentHeadroom(
        float headroom, size_t width, size_t height, size_t bitsPerComponent,
        size_t bitsPerPixel, size_t bytesPerRow, CGColorSpaceRef colorSpace,
        CGBitmapInfo bitmapInfo, CGDataProviderRef dataProvider,
        const CGFloat *decode, bool interpolate,
        CGColorRenderingIntent renderingIntent)
{
    if (!contentHeadroomIsAllowed(headroom) ||
        !colorSpaceAllowsContentHeadroom(colorSpace))
        return NULL;

    CGImageRef image = CGImageCreate(width, height, bitsPerComponent,
                                     bitsPerPixel, bytesPerRow, colorSpace,
                                     bitmapInfo, dataProvider, decode,
                                     interpolate, renderingIntent);
    if (image == NULL)
        return NULL;

    CGImageRef result = CGImageCreateCopyWithContentHeadroom(headroom, image);
    CGImageRelease(image);
    return result;
}

float CGImageGetContentHeadroom(CGImageRef image) {
    if (image == NULL)
        return 0;

    CGColorSpaceRef space = CGImageGetColorSpace(image);
    float headroom = O2ImageGetContentHeadroom((O2ImageRef)image);

    if (headroom > 0)
        return headroom;
    // Unknown headroom: PQ and HLG content gets the typical value, an
    // extended range image stays unknown and any other image is SDR.
    if (CGColorSpaceUsesITUR_2100TF(space))
        return kCGDefaultHDRImageContentHeadroom;
    if (space != NULL && CGColorSpaceUsesExtendedRange(space))
        return 0;
    return 1;
}

// The headroom is not derived from pixel values: only a headroom the image
// carries (or the default of its colour space) is reported, 0 if unknown.
float CGImageCalculateContentHeadroom(CGImageRef image) {
    return CGImageGetContentHeadroom(image);
}

// The same headroom CGImageGetContentHeadroom reports, 1.0 for an SDR image; false and 0 when it is not known (NULL
// image, extended range image without a headroom).
// QUIRK: private function with this signature; macOS 26.7.3 returns true and 1.0 for an 8-bit RGBA bitmap image
// and false and 0 for NULL. Not documented. Evidence: black-box observation (tier 2).
// Test: tests/coregraphics-image-headroom-dataprovider-url.m
bool CGImageGetHeadroom(CGImageRef image, float *headroom) {
    float value = CGImageGetContentHeadroom(image);

    if (headroom != NULL)
        *headroom = value;
    return value > 0.0f;
}

CGImageRef
CGImageCreateWithJPEGDataProvider(CGDataProviderRef jpegProvider,
                                  const CGFloat *decode, bool interpolate,
                                  CGColorRenderingIntent renderingIntent)
{
    return (CGImageRef)O2ImageCreateWithJPEGDataProvider((O2DataProviderRef)jpegProvider, decode, interpolate,
                                             (O2ColorRenderingIntent)renderingIntent);
}

CGImageRef
CGImageCreateWithPNGDataProvider(CGDataProviderRef pngProvider,
                                 const CGFloat *decode, bool interpolate,
                                 CGColorRenderingIntent renderingIntent)
{
    return (CGImageRef)O2ImageCreateWithPNGDataProvider((O2DataProviderRef)pngProvider, decode, interpolate,
                                            (O2ColorRenderingIntent)renderingIntent);
}

CGImageRef CGImageCreateWithMask(CGImageRef self, CGImageRef mask) {
    return (CGImageRef)O2ImageCreateWithMask((O2ImageRef)self, (O2ImageRef)mask);
}

CGImageRef CGImageCreateWithMaskingColors(CGImageRef self,
                                          const CGFloat *components)
{
    return (CGImageRef)O2ImageCreateWithMaskingColors((O2ImageRef)self, components);
}

// CGImageRef is an O2Image; give it CGImage's type ID for CFGetTypeID.
@implementation O2Image (CGImageTypeID)

- (CFTypeID) _cfTypeID {
    return CGImageGetTypeID();
}

@end

CFTypeID CGImageGetTypeID(void) {
    return (CFTypeID) [O2Image self];
}

size_t CGImageGetWidth(CGImageRef self) {
    return O2ImageGetWidth((O2ImageRef)self);
}

size_t CGImageGetHeight(CGImageRef self) {
    return O2ImageGetHeight((O2ImageRef)self);
}

size_t CGImageGetBitsPerComponent(CGImageRef self) {
    return O2ImageGetBitsPerComponent((O2ImageRef)self);
}

size_t CGImageGetBitsPerPixel(CGImageRef self) {
    return O2ImageGetBitsPerPixel((O2ImageRef)self);
}

size_t CGImageGetBytesPerRow(CGImageRef self) {
    return O2ImageGetBytesPerRow((O2ImageRef)self);
}

CGColorSpaceRef CGImageGetColorSpace(CGImageRef self) {
    return (CGColorSpaceRef)O2ImageGetColorSpace((O2ImageRef)self);
}

CGBitmapInfo CGImageGetBitmapInfo(CGImageRef self) {
    return O2ImageGetBitmapInfo((O2ImageRef)self);
}

CGDataProviderRef CGImageGetDataProvider(CGImageRef self) {
    return (CGDataProviderRef)O2ImageGetDataProvider((O2ImageRef)self);
}

const CGFloat *CGImageGetDecode(CGImageRef self) {
    return O2ImageGetDecode((O2ImageRef)self);
}

bool CGImageGetShouldInterpolate(CGImageRef self) {
    return O2ImageGetShouldInterpolate((O2ImageRef)self);
}

CGColorRenderingIntent CGImageGetRenderingIntent(CGImageRef self) {
    return (CGColorRenderingIntent)O2ImageGetRenderingIntent((O2ImageRef)self);
}

bool CGImageIsMask(CGImageRef self) {
    return O2ImageIsMask((O2ImageRef)self);
}

CGImageAlphaInfo CGImageGetAlphaInfo(CGImageRef self) {
    return (CGImageAlphaInfo)O2ImageGetAlphaInfo((O2ImageRef)self);
}

CGImageByteOrderInfo CGImageGetByteOrderInfo(CGImageRef self) {
    if (self == NULL)
        return kCGImageByteOrderDefault;

    return (CGImageByteOrderInfo)(O2ImageGetBitmapInfo((O2ImageRef)self) &
                                  kCGImageByteOrderMask);
}

CGImagePixelFormatInfo CGImageGetPixelFormatInfo(CGImageRef self) {
    if (self == NULL)
        return kCGImagePixelFormatPacked;

    return (CGImagePixelFormatInfo)(O2ImageGetBitmapInfo((O2ImageRef)self) &
                                    kCGImagePixelFormatMask);
}

// O2Image does not track a source UTI (neither its decoders nor ImageIO attach
// one, and in-memory bitmap images have none), so this returns NULL.
CFStringRef CGImageGetUTType(CGImageRef self) {
    (void)self;
    return NULL;
}

// O2Image does not store HDR content average light level metadata; 0.0f means
// unknown (including standard SDR images).
float CGImageGetContentAverageLightLevel(CGImageRef self) {
    (void)self;
    return 0.0f;
}

void CGImageSetCachingFlags(CGImageRef image, CGImageCachingFlags flags) {
    O2ImageSetCachingFlags((O2ImageRef)image, flags);
}

CGImageCachingFlags CGImageGetCachingFlags(CGImageRef image) {
    return O2ImageGetCachingFlags((O2ImageRef)image);
}
