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
#import "CGContentHeadroom.h"
#import <Foundation/NSString.h>
#import <Onyx2D/O2Image.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

// Marks images made by CGImageCreateWithImageInRect (see CGImageIsSubimage).
static const char subimageKey;

CGImageRef CGImageCreateWithImageInRect(CGImageRef self, CGRect rect) {
    CGImageRef sub = (CGImageRef)O2ImageCreateWithImageInRect((O2ImageRef)self, rect);

    if (sub != NULL) {
        // alloc/init, not the autoreleased constructor: CG callers may have no pool (O2Image.m:833).
        NSNumber *yes = [[NSNumber alloc] initWithBool: YES];
        objc_setAssociatedObject((id) sub, &subimageKey, yes, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [yes release];
    }
    return sub;
}

// A typical headroom for PQ and HLG content: 1000 nits of peak brightness over
// the 203 nit reference white of ITU-R BT.2408.
float kCGDefaultHDRImageContentHeadroom = 1000.0f / 203.0f;

static bool colorSpaceAllowsContentHeadroom(CGColorSpaceRef space) {
    return space != NULL &&
           (CGColorSpaceUsesExtendedRange(space) ||
            CGColorSpaceUsesITUR_2100TF(space));
}

CGImageRef CGImageCreateCopyWithContentHeadroom(float headroom,
                                                CGImageRef image)
{
    if (image == NULL || !CGContentHeadroomIsAllowed(headroom) ||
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
    if (!CGContentHeadroomIsAllowed(headroom) ||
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

// Private SPI used by SwiftUICore. Darling must define them: otherwise dyld binds them to the macOS cache's CoreGraphics,
// which runs on Darling's image layout. No header declares them; names come from SwiftUICore's imports, everything else
// below is black-box reasoning.

// The state lives in associated objects, so Onyx2D's O2Image layout is unchanged. Creation and mutation of the
// associations is serialized with @synchronized(image); nothing is global except the identifier counter.
static const char identifierKey, propertiesKey;

// GUESS: returns a nonzero 64-bit id, stable for the image's life, distinct per image; 0 for NULL.
uint64_t CGImageGetIdentifier(CGImageRef image) {
    static uint64_t counter;

    if (image == NULL)
        return 0;
    @synchronized((id) image) {
        NSNumber *n = objc_getAssociatedObject((id) image, &identifierKey);
        if (n == nil) {
            n = [[NSNumber alloc] initWithUnsignedLongLong: __atomic_add_fetch(&counter, 1, __ATOMIC_RELAXED)];
            objc_setAssociatedObject((id) image, &identifierKey, n, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [n release];
        }
        return [n unsignedLongLongValue];
    }
}

// GUESS: CGImageRef(CGImageRef), the mask set on the image (not retained). CGImageCreateWithMask exists but only logs
// via O2UnimplementedMethod, so no mask is ever stored and this is NULL in practice.
CGImageRef CGImageGetMask(CGImageRef image) {
    return (CGImageRef)O2ImageGetMask((O2ImageRef)image);
}

// GUESS: const CGFloat *(CGImageRef), the colors given to CGImageCreateWithMaskingColors, or NULL. Darling does not
// implement that creator, so always NULL.
const CGFloat *CGImageGetMaskingColors(CGImageRef image) {
    return NULL;
}

// GUESS: CGImageRef(CGImageRef), a matte image; Darling has no mattes, so NULL.
CGImageRef CGImageGetMatte(CGImageRef image) {
    return NULL;
}

// GUESS: (CGImageRef, CFStringRef key) -> CFTypeRef, not retained, NULL when unset.
CFTypeRef CGImageGetProperty(CGImageRef image, CFStringRef key) {
    if (image == NULL || key == NULL)
        return NULL;
    @synchronized((id) image) {
        NSMutableDictionary *d = objc_getAssociatedObject((id) image, &propertiesKey);
        return (CFTypeRef)[d objectForKey: (id) key];
    }
}

// GUESS: (CGImageRef, CFStringRef key, CFTypeRef value), value retained by the image; NULL value removes the key.
void CGImageSetProperty(CGImageRef image, CFStringRef key, CFTypeRef value) {
    if (image == NULL || key == NULL)
        return;
    @synchronized((id) image) {
        NSMutableDictionary *d = objc_getAssociatedObject((id) image, &propertiesKey);
        if (value == NULL) {
            [d removeObjectForKey: (id) key];
            return;
        }
        if (d == nil) {
            d = [[NSMutableDictionary alloc] init];
            objc_setAssociatedObject((id) image, &propertiesKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [d release];
        }
        [d setObject: (id) value forKey: (id) key];
    }
}

// GUESS: bool(CGImageRef), true for an image made by CGImageCreateWithImageInRect.
bool CGImageIsSubimage(CGImageRef image) {
    return image != NULL && objc_getAssociatedObject((id) image, &subimageKey) != nil;
}

// GUESS (signature and behavior): CGImageRef(CGImageRef image, CGImageRef original), a +1 result per the CF Copy rule.
// Darling keeps no per-image headroom distinct from CGImageGetHeadroom, so the image is returned as-is; NULL for NULL.
CGImageRef CGImageCopyHeadroomFromOriginal(CGImageRef image, CGImageRef original) {
    return CGImageRetain(image);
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

// Private SPI called by RenderBox (RB::cg_image_has_alpha) to check whether an image carries alpha or mask
// coverage. Signature observed via dynamic call from RenderBox; behavior inferred from CGImageIsMask,
// CGImageGetMask, and CGImageGetAlphaInfo (all 8 CGImageAlphaInfo cases + masks pending macOS P30 run).
bool CGImageHasAlpha(CGImageRef self) {
    if (self == NULL)
        return false;

    if (CGImageIsMask(self) || CGImageGetMask(self) != NULL)
        return true;

    switch (CGImageGetAlphaInfo(self)) {
    case kCGImageAlphaPremultipliedLast:
    case kCGImageAlphaPremultipliedFirst:
    case kCGImageAlphaLast:
    case kCGImageAlphaFirst:
    case kCGImageAlphaOnly:
        return true;
    case kCGImageAlphaNone:
    case kCGImageAlphaNoneSkipLast:
    case kCGImageAlphaNoneSkipFirst:
    default:
        return false;
    }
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

// Private image provider SPI: a provider makes the pixels of an image on demand, as blocks of a block set.
// Provenance: the names, signatures and callback structs are the ones declared in the open-source (BSD-2-clause)
// header Source/WebCore/PAL/pal/spi/cg/CoreGraphicsSPI.h of WebKit; the behaviour below is inferred from the names
// and those declarations (inference tier: names and declarations only). Inferred: the provider keeps what it is
// given and calls releaseInfo once when it is released; an image made from it asks for the whole image once and
// takes the pixels from the blocks of the set it gets back, a block's rect placing it in the image and its
// bytes-per-row giving its stride, the y axis pointing down like the bitmap's rows; a block set owns its blocks.
// The pixel layout is the one the aux dictionary's kCGImageProviderBitmapInfo (a CGBitmapInfo number) gives, and
// without it the colour space's components with no alpha (black-box observation on macOS 26.7.3: an 8-bit RGB
// provider without the key gives an image of 24 bits per pixel, alpha info none, bitmap info 0). The block release
// callback gets the block's info and the block, and the string values of the keys are their names (both observed
// on macOS 26.7.3; the keys other than kCGImageProviderBitmapInfo also exist on 10.14.4).
typedef void *CGImageProviderRef;
typedef struct CGImageBlock *CGImageBlockRef;
typedef struct CGImageBlockSet *CGImageBlockSetRef;

typedef struct {
    unsigned version;
    CGImageBlockSetRef (*copyImageBlockSet)(void *info, CGImageProviderRef provider, CGRect sourceRect,
                                            CGSize destinationSize, CFDictionaryRef options);
    void (*releaseInfo)(void *info);
} CGImageProviderCallbacksVersion1;

typedef struct {
    unsigned version;
    CGImageBlockSetRef (*copyImageBlockSet)(void *info, CGImageProviderRef provider, CGRect sourceRect,
                                            CGSize destinationSize, CFDictionaryRef options);
    void *(*copyIOSurface)(void *info, CGImageProviderRef provider, CFDictionaryRef options);
    void (*releaseInfo)(void *info);
} CGImageProviderCallbacksVersion2;

typedef struct {
    unsigned version;
    void (*release)(void *info, CGImageBlockRef block);
} CGImageBlockCallbacks;

typedef struct {
    unsigned version;
    void (*releaseInfo)(void *info);
} CGImageBlockSetCallbacks;

struct CGImageBlock {
    const void *data;
    CGRect rect;
    size_t bytesPerRow;
    void *info;
    void (*release)(void *info, CGImageBlockRef block);
};

struct CGImageBlockSet {
    CGSize size;
    CGRect rect;
    size_t count;
    CGImageBlockRef *blocks;
    void *info;
    void (*releaseInfo)(void *info);
};

const CFStringRef kCGImageProviderBitmapInfo = CFSTR("kCGImageProviderBitmapInfo");
// Declared with the SPI; nothing here acts on them yet.
const CFStringRef kCGImageBlockSingletonRequest = CFSTR("kCGImageBlockSingletonRequest");
const CFStringRef kCGImageBlockMarkAsReadOnlyRequest = CFSTR("kCGImageBlockMarkAsReadOnlyRequest");
const CFStringRef kCGImagePropertyIOSurface = CFSTR("kCGImagePropertyIOSurface");
// Private. The value is Darling's own; nothing posts this notification.
const CFStringRef kCGImageWillDeallocate = CFSTR("kCGImageWillDeallocate");

COREGRAPHICS_EXPORT CGImageBlockRef CGImageBlockCreate(const void *data, CGRect rect, size_t bytesPerRow,
                                                       void *info, const CGImageBlockCallbacks *callbacks) {
    if (data == NULL || bytesPerRow == 0)
        return NULL;
    CGImageBlockRef block = calloc(1, sizeof(*block));
    if (block == NULL)
        return NULL;
    block->data = data;
    block->rect = rect;
    block->bytesPerRow = bytesPerRow;
    block->info = info;
    block->release = callbacks != NULL ? callbacks->release : NULL;
    return block;
}

COREGRAPHICS_EXPORT void CGImageBlockRelease(CGImageBlockRef block) {
    if (block == NULL)
        return;
    if (block->release != NULL)
        block->release(block->info, block);
    free(block);
}

// Takes ownership of the blocks only on success, as the declaration says.
COREGRAPHICS_EXPORT CGImageBlockSetRef CGImageBlockSetCreate(CGImageProviderRef provider, CGSize size, CGRect rect,
                                                             size_t count, const CGImageBlockRef blocks[],
                                                             void *info, const CGImageBlockSetCallbacks *callbacks) {
    (void)provider;
    if (count > 0 && blocks == NULL)
        return NULL;
    for (size_t i = 0; i < count; i++)
        if (blocks[i] == NULL)
            return NULL;
    CGImageBlockSetRef set = calloc(1, sizeof(*set));
    CGImageBlockRef *copy = count > 0 ? calloc(count, sizeof(*copy)) : NULL;
    if (set == NULL || (count > 0 && copy == NULL)) {
        free(set);
        free(copy);
        return NULL;
    }
    for (size_t i = 0; i < count; i++)
        copy[i] = blocks[i];
    set->size = size;
    set->rect = rect;
    set->count = count;
    set->blocks = copy;
    set->info = info;
    set->releaseInfo = callbacks != NULL ? callbacks->releaseInfo : NULL;
    return set;
}

COREGRAPHICS_EXPORT void CGImageBlockSetRelease(CGImageBlockSetRef set) {
    if (set == NULL)
        return;
    for (size_t i = 0; i < set->count; i++)
        CGImageBlockRelease(set->blocks[i]);
    if (set->releaseInfo != NULL)
        set->releaseInfo(set->info);
    free(set->blocks);
    free(set);
}

@interface CGImageProviderObject : NSObject {
@public
    CGSize size;
    uint32_t componentType;
    CGColorSpaceRef colorSpace;
    CFDictionaryRef auxiliaryInfo;
    void *info;
    CGImageBlockSetRef (*copyImageBlockSet)(void *info, CGImageProviderRef provider, CGRect sourceRect,
                                            CGSize destinationSize, CFDictionaryRef options);
    void (*releaseInfo)(void *info);
}
@end

@implementation CGImageProviderObject
- (void) dealloc {
    if (releaseInfo != NULL)
        releaseInfo(info);
    CGColorSpaceRelease(colorSpace);
    if (auxiliaryInfo != NULL)
        CFRelease(auxiliaryInfo);
    [super dealloc];
}
@end

COREGRAPHICS_EXPORT CGImageProviderRef CGImageProviderCreate(CGSize size, uint32_t componentType,
                                                             CGColorSpaceRef colorSpace, void *info,
                                                             const void *callbacks, CFDictionaryRef auxiliaryInfo) {
    // Sizes beyond 2^24 pixels a side are refused, which also rejects infinities.
    if (callbacks == NULL || !(size.width >= 1 && size.width <= 16777216) ||
        !(size.height >= 1 && size.height <= 16777216))
        return NULL;
    CGImageProviderObject *provider = [[CGImageProviderObject alloc] init];
    unsigned version = *(const unsigned *)callbacks;
    if (version == 1) {
        const CGImageProviderCallbacksVersion1 *v1 = callbacks;
        provider->copyImageBlockSet = v1->copyImageBlockSet;
        provider->releaseInfo = v1->releaseInfo;
    } else if (version == 2) {
        const CGImageProviderCallbacksVersion2 *v2 = callbacks;
        provider->copyImageBlockSet = v2->copyImageBlockSet;
        provider->releaseInfo = v2->releaseInfo;
    } else {
        fprintf(stderr, "CGImageProviderCreate: unsupported callbacks version %u\n", version);
        [provider release];
        return NULL;
    }
    provider->size = size;
    provider->componentType = componentType;
    provider->colorSpace = CGColorSpaceRetain(colorSpace);
    provider->auxiliaryInfo = auxiliaryInfo != NULL ? CFRetain(auxiliaryInfo) : NULL;
    provider->info = info;
    return (CGImageProviderRef)provider;
}

COREGRAPHICS_EXPORT CGSize CGImageProviderGetSize(CGImageProviderRef provider) {
    return provider != NULL ? ((CGImageProviderObject *)provider)->size : CGSizeZero;
}

COREGRAPHICS_EXPORT CGImageProviderRef CGImageProviderRetain(CGImageProviderRef provider) {
    return provider != NULL ? (CGImageProviderRef)CFRetain(provider) : NULL;
}

COREGRAPHICS_EXPORT void CGImageProviderRelease(CGImageProviderRef provider) {
    if (provider != NULL)
        CFRelease(provider);
}

// The size of a component in bits for CGImageComponentType: 8 bit integer, 16 bit integer, 32 bit float and
// 16 bit float; 0 for the types an image is not made of here (32 bit integer, 10 bit of 32 bit, unknown).
static size_t componentBitsForType(uint32_t type) {
    switch (type) {
    case 1: return 8;
    case 2: return 16;
    case 4: return 32;
    case 5: return 16;
    }
    return 0;
}

static void freeImageBytes(void *info, const void *data, size_t size) {
    (void)info;
    (void)size;
    free((void *)data);
}

COREGRAPHICS_EXPORT CGImageRef CGImageCreateWithImageProvider(CGImageProviderRef providerRef, const CGFloat *decode,
                                                              bool shouldInterpolate,
                                                              CGColorRenderingIntent intent) {
    CGImageProviderObject *provider = (CGImageProviderObject *)providerRef;
    if (provider == NULL || provider->copyImageBlockSet == NULL || provider->colorSpace == NULL)
        return NULL;

    size_t width = (size_t)provider->size.width, height = (size_t)provider->size.height;
    size_t bits = componentBitsForType(provider->componentType);
    if (bits == 0)
        return NULL;

    size_t components = CGColorSpaceGetNumberOfComponents(provider->colorSpace);
    CGBitmapInfo bitmapInfo = kCGImageAlphaNone;
    CFNumberRef number = provider->auxiliaryInfo != NULL
        ? CFDictionaryGetValue(provider->auxiliaryInfo, kCGImageProviderBitmapInfo) : NULL;
    uint32_t given;
    if (number != NULL && CFGetTypeID(number) == CFNumberGetTypeID() &&
        CFNumberGetValue(number, kCFNumberSInt32Type, &given))
        bitmapInfo = given;
    // The float types are float components whatever the number says.
    if (provider->componentType == 4 || provider->componentType == 5)
        bitmapInfo |= kCGBitmapFloatComponents;
    CGImageAlphaInfo alpha = bitmapInfo & kCGBitmapAlphaInfoMask;
    size_t channels = alpha == kCGImageAlphaOnly ? 1 : components + (alpha != kCGImageAlphaNone ? 1 : 0);
    size_t bitsPerPixel = bits * channels;
    if (bitsPerPixel % 8 != 0)
        return NULL;
    size_t bytesPerPixel = bitsPerPixel / 8, bytesPerRow = width * bytesPerPixel;
    if (width == 0 || height == 0 || bytesPerRow / width != bytesPerPixel || bytesPerRow * height / height != bytesPerRow)
        return NULL;

    CGImageBlockSetRef set = provider->copyImageBlockSet(provider->info, providerRef,
                                                         CGRectMake(0, 0, width, height), provider->size, NULL);
    if (set == NULL)
        return NULL;

    uint8_t *pixels = calloc(height, bytesPerRow);
    if (pixels == NULL) {
        CGImageBlockSetRelease(set);
        return NULL;
    }
    for (size_t i = 0; i < set->count; i++) {
        const struct CGImageBlock *block = set->blocks[i];
        // A rect that is not finite or reaches beyond the image's range by far is skipped, one that is partly
        // outside is clipped. Fractions are cut off.
        CGRect r = block->rect;
        double limit = 16777216.0;
        if (!(fabs(r.origin.x) <= limit && fabs(r.origin.y) <= limit && r.size.width >= 0 && r.size.width <= limit &&
              r.size.height >= 0 && r.size.height <= limit))
            continue;
        long x0 = (long)r.origin.x, y0 = (long)r.origin.y;
        long blockWidth = (long)r.size.width, blockHeight = (long)r.size.height;
        long first = x0 < 0 ? -x0 : 0;
        long last = x0 + blockWidth > (long)width ? (long)width - x0 : blockWidth;
        long firstRow = y0 < 0 ? -y0 : 0;
        long lastRow = y0 + blockHeight > (long)height ? (long)height - y0 : blockHeight;
        if (last <= first)
            continue;
        for (long row = firstRow; row < lastRow; row++)
            memcpy(pixels + (y0 + row) * bytesPerRow + (x0 + first) * bytesPerPixel,
                   (const uint8_t *)block->data + row * block->bytesPerRow + first * bytesPerPixel,
                   (last - first) * bytesPerPixel);
    }
    CGImageBlockSetRelease(set);

    CGDataProviderRef data = CGDataProviderCreateWithData(NULL, pixels, height * bytesPerRow, freeImageBytes);
    if (data == NULL) {
        free(pixels);
        return NULL;
    }
    CGImageRef image = CGImageCreate(width, height, bits, bitsPerPixel, bytesPerRow, provider->colorSpace,
                                     bitmapInfo, data, decode, shouldInterpolate, intent);
    CGDataProviderRelease(data);
    return image;
}
