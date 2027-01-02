// Stand-ins for what -[O2Image encodeReferenceWithContext:] touches, with the
// method itself, for onyx2d-image-pdf-encode.m. encode.inc is the method as
// onyx2d-image-pdf-encode.sh extracts it from Onyx2D/O2Image+PDF.m.

#include <stddef.h>
#include <stdbool.h>
#include <limits.h>
#include "../Onyx2D/O2PixelSamples.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <zlib.h>

#define ZLIB_PRESENT 1
#define nil ((id) 0)
#define YES ((BOOL) 1)
#define NO ((BOOL) 0)
#define MIN(a,b) ((a)<(b)?(a):(b))

typedef signed char BOOL;
typedef unsigned long NSUInteger;
typedef struct objc_class *Class;
typedef struct objc_object {
    Class isa;
} *id;
extern id class_createInstance(Class cls, size_t extra);

typedef unsigned O2BitmapInfo;
enum {
    kO2ImageAlphaNone = 0,
    kO2ImageAlphaPremultipliedLast = 1,
    kO2ImageAlphaPremultipliedFirst = 2,
    kO2ImageAlphaLast = 3,
    kO2ImageAlphaFirst = 4,
    kO2ImageAlphaNoneSkipLast = 5,
    kO2ImageAlphaNoneSkipFirst = 6,
    kO2ImageAlphaOnly = 7,
    kO2BitmapFloatComponents = 0x100,
    kO2BitmapAlphaInfoMask = 0x1F,
    kO2BitmapByteOrderMask = 0x7000,
    kO2BitmapByteOrder16Little = 0x1000,
    kO2BitmapByteOrder32Little = 0x2000,
};
enum { O2ImageCompressionNone, O2ImageCompressionJPEG };

// The one PDF stream an image writes, and the one its mask writes.
typedef struct {
    uint8_t bytes[1 << 20];
    size_t length;
} Buffer;
static Buffer streams[3];
static int streamCount;

@interface NSData {
    Class isa;
}
+ (Class) class;
@end
@implementation NSData
+ (Class) class {
    return self;
}
@end

@interface NSMutableData : NSData {
  @public
    Buffer *buffer;
}
- (void) appendBytes: (const void *) bytes length: (NSUInteger) length;
- (void) appendData: (NSData *) data;
@end
@implementation NSMutableData
+ (Class) class {
    return self;
}
- (void) appendBytes: (const void *) bytes length: (NSUInteger) length {
    if (length > sizeof(buffer->bytes) - buffer->length)
        abort();
    memcpy(buffer->bytes + buffer->length, bytes, length);
    buffer->length += length;
}
- (void) appendData: (NSData *) data {
    abort();
}
@end

@interface O2PDFObject {
    Class isa;
}
+ (Class) class;
@end
@implementation O2PDFObject
+ (Class) class {
    return self;
}
@end

@interface O2PDFDictionary : O2PDFObject
- (void) setNameForKey: (const char *) key value: (const char *) value;
- (void) setIntegerForKey: (const char *) key value: (long) value;
- (void) setBooleanForKey: (const char *) key value: (BOOL) value;
- (void) setObjectForKey: (const char *) key value: (id) value;
@end
@implementation O2PDFDictionary
+ (Class) class {
    return self;
}
- (void) setNameForKey: (const char *) key value: (const char *) value {
}
- (void) setIntegerForKey: (const char *) key value: (long) value {
}
- (void) setBooleanForKey: (const char *) key value: (BOOL) value {
}
- (void) setObjectForKey: (const char *) key value: (id) value {
}
@end

@interface O2PDFStream : O2PDFObject {
    NSMutableData *data;
}
+ (O2PDFStream *) pdfStream;
- (O2PDFDictionary *) dictionary;
- (NSMutableData *) mutableData;
@end
@implementation O2PDFStream
+ (Class) class {
    return self;
}
+ (O2PDFStream *) pdfStream {
    O2PDFStream *stream = (O2PDFStream *) class_createInstance(self, 0);
    stream->data = (NSMutableData *) class_createInstance([NSMutableData class], 0);
    stream->data->buffer = &streams[streamCount++];
    return stream;
}
- (O2PDFDictionary *) dictionary {
    return (O2PDFDictionary *) class_createInstance([O2PDFDictionary class], 0);
}
- (NSMutableData *) mutableData {
    return data;
}
@end

@interface O2PDFArray : O2PDFObject
+ (id) pdfArrayWithNumbers: (const float *) numbers count: (NSUInteger) count;
@end
@implementation O2PDFArray
+ (Class) class {
    return self;
}
+ (id) pdfArrayWithNumbers: (const float *) numbers count: (NSUInteger) count {
    return nil;
}
@end

@interface O2PDFContext : O2PDFObject
- (O2PDFObject *) encodeIndirectPDFObject: (O2PDFObject *) object;
@end
@implementation O2PDFContext
+ (Class) class {
    return self;
}
- (O2PDFObject *) encodeIndirectPDFObject: (O2PDFObject *) object {
    return object;
}
@end

@interface O2ColorSpace : O2PDFObject {
  @public
    int components;
}
- (id) encodeReferenceWithContext: (O2PDFContext *) context;
@end
@implementation O2ColorSpace
+ (Class) class {
    return self;
}
- (id) encodeReferenceWithContext: (O2PDFContext *) context {
    return nil;
}
@end
typedef O2ColorSpace *O2ColorSpaceRef;
typedef enum { kO2ColorSpaceModelMonochrome, kO2ColorSpaceModelRGB, kO2ColorSpaceModelCMYK,
               kO2ColorSpaceModelIndexed } O2ColorSpaceModel;
static O2ColorSpaceModel O2ColorSpaceGetModel(O2ColorSpace *space) {
    switch (space->components) {
    case -1:
        return kO2ColorSpaceModelIndexed;
    case 1:
        return kO2ColorSpaceModelMonochrome;
    case 4:
        return kO2ColorSpaceModelCMYK;
    default:
        return kO2ColorSpaceModelRGB;
    }
}
static int O2ColorSpaceGetNumberOfComponents(O2ColorSpace *space) {
    return space->components;
}

// Nothing here is a JPEG image.
typedef void *O2DataProviderRef;
typedef const void *CFDataRef;
static int O2ImageDecoderGetCompressionType(void *decoder) {
    return O2ImageCompressionNone;
}
static O2DataProviderRef O2ImageDecoderGetDataProvider(void *decoder) {
    return NULL;
}
static CFDataRef O2DataProviderCopyData(O2DataProviderRef provider) {
    return NULL;
}
static void CFRelease(CFDataRef data) {
}
static const char *O2ImageNameWithIntent(int intent) {
    return "Perceptual";
}

typedef struct { uint8_t r,g,b,a; } O2argb8u;
typedef double O2Float;
typedef struct { O2Float x, y; } O2AffineTransform;
static O2AffineTransform O2AffineTransformMakeScale(O2Float x, O2Float y) {
    O2AffineTransform scale = {x, y};
    return scale;
}
@interface O2Image {
  @public
    Class isa;
    size_t _width;
    size_t _height;
    size_t _bitsPerComponent;
    size_t _bitsPerPixel;
    size_t _bytesPerRow;
    O2ColorSpace *_colorSpace;
    O2BitmapInfo _bitmapInfo;
    void *_decoder;
    float *_decode;
    BOOL _interpolate;
    BOOL _isMask;
    int _renderingIntent;
    O2Image *_mask;
    const unsigned char *_directBytes;
    NSUInteger _directLength;
    void *_read_argb8u;
}
+ (Class) class;
- (const void *) directBytes;
- (id) directData;
- (NSUInteger) length;
- (O2PDFObject *) encodeReferenceWithContext: (O2PDFContext *) context;
@end

typedef O2Image *O2ImageRef;
static size_t O2ImageGetWidth(O2ImageRef image) { return image->_width; }
static size_t O2ImageGetHeight(O2ImageRef image) { return image->_height; }
static size_t O2ImageGetBitsPerComponent(O2ImageRef image) { return image->_bitsPerComponent; }
static size_t O2ImageGetBitsPerPixel(O2ImageRef image) { return image->_bitsPerPixel; }
static size_t O2ImageGetBytesPerRow(O2ImageRef image) { return image->_bytesPerRow; }
static O2ColorSpaceRef O2ImageGetColorSpace(O2ImageRef image) { return image->_colorSpace; }
static O2BitmapInfo O2ImageGetBitmapInfo(O2ImageRef image) { return image->_bitmapInfo; }
static unsigned O2ImageGetAlphaInfo(O2ImageRef image) { return image->_bitmapInfo & kO2BitmapAlphaInfoMask; }
static BOOL O2ImageGetShouldInterpolate(O2ImageRef image) { return image->_interpolate; }
static BOOL O2ImageIsMask(O2ImageRef image) { return image->_isMask; }
static unsigned O2Image_8u_mul_8u_div_255(unsigned a, unsigned b) { return O2Premultiply8(a,b); }
static void *NSZoneMalloc(void *zone, size_t size) { return malloc(size); }
static void NSZoneFree(void *zone, void *memory) { free(memory); }

// Direct gray/RGB layouts go through the real encoder's packed path. The other
// layouts come here: one color for the rows the data holds, a blank span for
// the others.
#define ONYX2D_STATIC_INLINE static inline
static const void *directBytes(O2ImageRef image) { return image->_directBytes; }
#include "rows.inc"
static O2argb8u *O2Image_read_argb8u(O2ImageRef image, int x, int y, O2argb8u *span, int count) {
    bool there = O2ImageGetRow(image, y) != NULL;
    for (int i = 0; i < count; i++)
        span[i] = there ? (O2argb8u) {200, 200, 200, 255} : (O2argb8u) {0, 0, 0, 0};
    return NULL;
}
static void O2ImageBilinear_largb8u_PRE(O2ImageRef image, int x, int y, O2argb8u *span, int count, O2AffineTransform map) {
    O2Image_read_argb8u(image, x, y, span, count);
}
#define O2ImagePointSampling_largb8u_PRE O2ImageBilinear_largb8u_PRE
typedef struct {
    uint8_t *bytes;
    size_t rowBytes;
    unsigned depth, colors;
    bool hasAlpha, premultiplied;
} O2EncoderSamples;

#include "pixels.inc"

@implementation O2Image
+ (Class) class {
    return self;
}
- (const void *) directBytes {
    return _directBytes;
}
- (id) directData {
    return self;
}
- (NSUInteger) length {
    return _directLength;
}
#include "encode.inc"
@end
