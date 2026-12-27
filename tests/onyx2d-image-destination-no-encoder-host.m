// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* An image destination of a type Onyx2D has no encoder for (JPEG 2000, an unknown type, JPEG without libjpeg)
 * writes nothing, so Finalize must return false and -representationUsingType:properties: nil. A second Finalize
 * must return false too and touch no encoder. As on macOS 26.7.3 a type we do not know gives no destination, and one
 * without an image fails. The .sh extracts the real code. */
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef signed char BOOL;
#define YES ((BOOL) 1)
#define NO ((BOOL) 0)
#define TRUE 1
#define nil ((id) 0)
id class_createInstance(Class cls, size_t extraBytes);
#define NSAllocateObject(cls, extra, zone) class_createInstance(cls, extra)
#define O2UnimplementedFunction()

__attribute__((objc_root_class))
@interface NSString { @public Class isa; const char *c; unsigned length; }
+ (Class) class;
- (BOOL) isEqualToString: (NSString *) other;
@end
@implementation NSString
+ (Class) class { return self; }
- (BOOL) isEqualToString: (NSString *) other { return strcmp(c, other->c) == 0; }
@end

__attribute__((objc_root_class))
@interface NSData { @public Class isa; size_t length; }
@end
@implementation NSData
@end
@interface NSMutableData : NSData
+ (instancetype) data;
@end
@implementation NSMutableData
+ (instancetype) data { return class_createInstance(self, 0); }
@end
__attribute__((objc_root_class))
@interface NSDictionary
+ (id) dictionary;
- (unsigned) count;
- (id) valueForKey: (id) key;
- (void) setValue: (id) value forKey: (id) key;
@end
@implementation NSDictionary
+ (id) dictionary { return nil; }
- (unsigned) count { return 0; }
- (id) valueForKey: (id) key { return nil; }
- (void) setValue: (id) value forKey: (id) key {}
@end
@interface NSMutableDictionary : NSDictionary
@end
@implementation NSMutableDictionary
@end
__attribute__((objc_root_class))
@interface NSNumber
+ (id) numberWithInt: (int) value;
@end
@implementation NSNumber
+ (id) numberWithInt: (int) value { return nil; }
@end

__attribute__((objc_root_class))
@interface Consumer { @public Class isa; NSData *data; int references; }
+ (Class) class;
- (void) release;
@end
@implementation Consumer
+ (Class) class { return self; }
- (void) release { references--; }
@end

typedef NSString *CFStringRef;
typedef void *CFArrayRef, *CFURLRef, *O2ImageRef, *O2ImageSourceRef, *CGImageRef;
typedef id CFDictionaryRef;
typedef NSMutableData *CFMutableDataRef;
typedef unsigned long CFTypeID;
typedef Consumer *O2DataConsumerRef;

@interface O2ImageDestination : NSString {
  @public
    O2DataConsumerRef _consumer;
    int _type;
    size_t _imageCount;
    BOOL _hasImage;
    CFDictionaryRef _options;
    void *_encoder;
}
@end
@implementation O2ImageDestination
@end
typedef O2ImageDestination *O2ImageDestinationRef, *CGImageDestinationRef;

#define CFSTR(string) ((CFStringRef) @string)
// Only the list of types asks for an array; nothing here reads it.
#define CFArrayCreate(allocator, values, count, callbacks) ((CFArrayRef) NULL)

static Consumer *lastConsumer;

static O2DataConsumerRef O2DataConsumerCreateWithCFData(CFMutableDataRef data) {
    lastConsumer = class_createInstance([Consumer class], 0);
    lastConsumer->data = data;
    lastConsumer->references = 1;
    return lastConsumer;
}
static O2DataConsumerRef O2DataConsumerCreateWithURL(CFURLRef url) { return O2DataConsumerCreateWithCFData(nil); }
static O2DataConsumerRef O2DataConsumerRetain(O2DataConsumerRef consumer) { consumer->references++; return consumer; }
static void O2DataConsumerRelease(O2DataConsumerRef consumer) { [consumer release]; }
static id CFRetain(id object) { return object; }
static void CFRelease(id object) {}
static O2ImageRef O2ImageSourceCreateImageAtIndex(O2ImageSourceRef source, size_t index, id options) { return NULL; }
static void O2ImageRelease(O2ImageRef image) {}

// An encoder is its consumer, and writing an image puts 8 bytes into the data. The PNG one is a struct, as in
// O2Encoder_PNG.h: Finalize may read its _failed (darlinghq/darling-cocotron#2114).
typedef struct O2PNGEncoder {
    O2DataConsumerRef _consumer;
    bool _failed;
} *O2PNGEncoderRef;

static int liveEncoders;
static void *encoderCreate(O2DataConsumerRef consumer) { liveEncoders++; return consumer; }
static void *pngEncoderCreate(O2DataConsumerRef consumer) {
    O2PNGEncoderRef encoder = calloc(1, sizeof(*encoder));
    encoder->_consumer = consumer;
    liveEncoders++;
    return encoder;
}
static void writeImage(void *encoder) { ((Consumer *) encoder)->data->length += 8; }
static int failures;
static char pixels; // an image: only its address is used

// The real ones read the encoder, so NULL would crash them.
static void encoderUse(void *encoder) {
    if (encoder == NULL) {
        printf("FAIL: an encoder that is NULL was ended or freed\n");
        failures++;
    }
}
static void encoderDealloc(void *encoder) {
    encoderUse(encoder);
    liveEncoders--;
}
static void pngEncoderDealloc(void *encoder) {
    encoderDealloc(encoder);
    free(encoder);
}
#define O2TIFFEncoderCreate encoderCreate
#define O2BMPEncoderCreate encoderCreate
#define O2GIFEncoderCreate encoderCreate
#define O2JPGEncoderCreate encoderCreate
#define O2PNGEncoderCreate pngEncoderCreate
#define O2TIFFEncoderBegin(encoder) ((void) 0)
#define O2TIFFEncoderEnd encoderUse
#define O2TIFFEncoderDealloc encoderDealloc
#define O2BMPEncoderDealloc encoderDealloc
#define O2GIFEncoderDealloc encoderDealloc
#define O2JPGEncoderDealloc encoderDealloc
#define O2PNGEncoderDealloc pngEncoderDealloc
#define O2TIFFEncoderWriteImage(encoder, image, properties, last) writeImage(encoder)
#define O2BMPEncoderWriteImage(encoder, image, properties) writeImage(encoder)
#define O2GIFEncoderWriteImage(encoder, image, properties) writeImage(encoder)
#define O2JPGEncoderWriteImage(encoder, image, properties) writeImage(encoder)
#define O2PNGEncoderWriteImage(encoder, image, properties) writeImage(((O2PNGEncoderRef) (encoder))->_consumer)

// Declared by O2ImageDestination.h, and called above its definition.
O2ImageDestinationRef O2ImageDestinationCreateWithDataConsumer(O2DataConsumerRef consumer, CFStringRef type,
                                                               size_t imageCount, CFDictionaryRef options);
#include "destination.inc"

#define CGImageDestinationCreateWithData O2ImageDestinationCreateWithData
#define CGImageDestinationAddImage O2ImageDestinationAddImage
#define CGImageDestinationFinalize O2ImageDestinationFinalize
typedef enum {
    NSTIFFFileType, NSBMPFileType, NSGIFFileType, NSJPEGFileType, NSPNGFileType, NSJPEG2000FileType,
} NSBitmapImageFileType;
static NSString *NSImageCompressionFactor, *kCGImageDestinationLossyCompressionQuality, *kO2ImageDestinationDPI;

__attribute__((objc_root_class))
@interface NSBitmapImageRep { @public Class isa; struct { double width; } _size; int _pixelsWide; }
+ (Class) class;
- (CGImageRef) CGImage;
- (NSData *) representationUsingType: (NSBitmapImageFileType) type properties: (NSDictionary *) properties;
@end
@implementation NSBitmapImageRep
+ (Class) class { return self; }
- (CGImageRef) CGImage { return &pixels; }
#include "representation.inc"
@end

#ifdef LIBJPEG_PRESENT
#define JPEG_WRITTEN true
#else
#define JPEG_WRITTEN false
#endif

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    const struct { NSString *uti; int representation; bool written; } types[] = {
        {@"public.tiff", NSTIFFFileType, true},
        {@"com.microsoft.bmp", NSBMPFileType, true},
        {@"com.compuserve.gif", NSGIFFileType, true},
        {@"public.jpeg", NSJPEGFileType, JPEG_WRITTEN},
        {@"public.png", NSPNGFileType, true},
        {@"public.jpeg-2000", NSJPEG2000FileType, false},
    };
    NSBitmapImageRep *rep = class_createInstance([NSBitmapImageRep class], 0);

    for (int i = 0; i < (int) (sizeof(types) / sizeof(types[0])); i++) {
        NSMutableData *data = [NSMutableData data];
        O2ImageDestinationRef destination = O2ImageDestinationCreateWithData(data, types[i].uti, 1, nil);
        O2ImageDestinationAddImage(destination, &pixels, nil);
        bool written = O2ImageDestinationFinalize(destination);
        if (written != types[i].written || (data->length != 0) != types[i].written) {
            printf("FAIL: %s: Finalize returned %d with %zu bytes\n", types[i].uti->c, written, data->length);
            failures++;
        }
        if (O2ImageDestinationFinalize(destination)) {
            printf("FAIL: %s: a second Finalize returned true\n", types[i].uti->c);
            failures++;
        }
        if (lastConsumer->references != 0) {
            printf("FAIL: %s: the consumer keeps %d references\n", types[i].uti->c, lastConsumer->references);
            failures++;
        }
        printf("%s: Finalize %d, %zu bytes\n", types[i].uti->c, written, data->length);
        NSData *representation = [rep representationUsingType: (NSBitmapImageFileType) types[i].representation
                                                   properties: nil];
        if ((representation != nil) != types[i].written) {
            printf("FAIL: %s: the representation is %s\n", types[i].uti->c,
                   representation ? "data, though nothing was written" : "nil");
            failures++;
        }
    }
    // no image added, or a NULL one
    for (int round = 0; round < 2; round++)
    for (int i = 0; i < (int) (sizeof(types) / sizeof(types[0])); i++) {
        O2ImageDestinationRef destination = O2ImageDestinationCreateWithData([NSMutableData data], types[i].uti, 1, nil);
        if (i % 2 == round)
            O2ImageDestinationAddImage(destination, NULL, nil);
        if (O2ImageDestinationFinalize(destination) || lastConsumer->references != 0) {
            printf("FAIL: %s: Finalize without an image returned true or keeps %d references\n", types[i].uti->c,
                   lastConsumer->references);
            failures++;
        }
    }

    // an unknown type: no destination, and the calls that follow without a check do nothing
    O2ImageDestinationRef unknown = O2ImageDestinationCreateWithData([NSMutableData data], @"public.heic", 1, nil);
    if (unknown != nil || lastConsumer->references != 0) {
        printf("FAIL: an unknown type gave a destination or keeps %d references\n", lastConsumer->references);
        failures++;
    }
    O2ImageDestinationAddImage(nil, &pixels, nil);
    if (O2ImageDestinationFinalize(nil)) {
        printf("FAIL: Finalize of no destination returned true\n");
        failures++;
    }
    if (liveEncoders != 0) {
        printf("FAIL: %d encoders were not freed\n", liveEncoders);
        failures++;
    }
    printf("%s: %d failures (JPEG %s)\n", failures ? "FAIL" : "PASS", failures, JPEG_WRITTEN ? "on" : "off");
    return failures != 0;
}
