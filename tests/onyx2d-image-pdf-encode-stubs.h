// Stand-ins for what -[O2Image encodeReferenceWithContext:] touches, with the
// method itself, for onyx2d-image-pdf-encode.m. encode.inc is the method as
// onyx2d-image-pdf-encode.sh extracts it from Onyx2D/O2Image+PDF.m.

#include <stddef.h>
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
    kO2ImageAlphaNoneSkipFirst = 6,
    kO2ImageAlphaOnly = 7,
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
static Buffer streams[2];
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
}
+ (Class) class;
- (const void *) directBytes;
- (O2PDFObject *) encodeReferenceWithContext: (O2PDFContext *) context;
@end

@implementation O2Image
+ (Class) class {
    return self;
}
- (const void *) directBytes {
    return _directBytes;
}
#include "encode.inc"
@end
