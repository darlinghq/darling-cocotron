// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* An image destination of a type Onyx2D has no encoder for (JPEG 2000, an unknown type, JPEG without libjpeg)
 * writes nothing, so Finalize must return false and -representationUsingType:properties: nil. A second Finalize
 * must return false too and touch no encoder. As on macOS 26.7.3 a type we do not know gives no destination, and one
 * without an image fails. The .sh extracts the real code. */
#include <limits.h>
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef signed char BOOL;
typedef unsigned long NSUInteger;
typedef long NSInteger;
typedef struct { double width, height; } NSSize;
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
- (void) dealloc;
@end
@implementation NSString
+ (Class) class { return self; }
- (BOOL) isEqualToString: (NSString *) other { return strcmp(c, other->c) == 0; }
- (void) dealloc {}
@end

__attribute__((objc_root_class))
@interface NSData { @public Class isa; size_t length; }
- (size_t) length;
- (const void *) bytes;
- (void) release;
@end
static int liveFiles; // made by a source and not released
@implementation NSData
- (size_t) length { return length; }
- (const void *) bytes { return NULL; }
- (void) release { liveFiles--; }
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
- (id) objectForKey: (id) key;
- (id) valueForKey: (id) key;
- (void) setValue: (id) value forKey: (id) key;
@end
@implementation NSDictionary
+ (id) dictionary { return nil; }
- (unsigned) count { return 0; }
- (id) objectForKey: (id) key { return nil; }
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
+ (id) numberWithDouble: (double) value;
@end
@implementation NSNumber
+ (id) numberWithInt: (int) value { return nil; }
+ (id) numberWithDouble: (double) value { return nil; }
@end
__attribute__((objc_root_class))
@interface NSValue { @public Class isa; void *pointer; }
+ (id) valueWithPointer: (const void *) pointer;
- (void *) pointerValue;
@end
@implementation NSValue
+ (id) valueWithPointer: (const void *) pointer {
    NSValue *value = class_createInstance(self, 0);
    value->pointer = (void *) pointer;
    return value;
}
- (void *) pointerValue { return pointer; }
@end
__attribute__((objc_root_class))
@interface NSArray { @public Class isa; id items[8]; NSUInteger count; }
+ (id) arrayWithObject: (id) object;
- (NSUInteger) count;
- (id) objectAtIndex: (NSUInteger) index;
@end
@implementation NSArray
+ (id) arrayWithObject: (id) object {
    NSArray *array = class_createInstance(self, 0);
    array->items[0] = object;
    array->count = 1;
    return array;
}
- (NSUInteger) count { return count; }
- (id) objectAtIndex: (NSUInteger) index { return items[index]; }
@end
@interface NSMutableArray : NSArray
+ (id) arrayWithCapacity: (NSUInteger) capacity;
- (void) addObject: (id) object;
@end
@implementation NSMutableArray
+ (id) arrayWithCapacity: (NSUInteger) capacity { return class_createInstance(self, 0); }
- (void) addObject: (id) object { items[count++] = object; }
@end

__attribute__((objc_root_class))
@interface Consumer { @public Class isa; NSData *data; int references; BOOL refuses, _failed; }
+ (Class) class;
- (void) release;
@end
@implementation Consumer
+ (Class) class { return self; }
- (void) release { references--; }
@end

// An image source: its type and the length of its file.
__attribute__((objc_root_class))
@interface Source { @public Class isa; NSString *type; size_t length; }
+ (Class) class;
- (NSString *) type;
- (NSData *) copyEncodedData;
@end
@implementation Source
+ (Class) class { return self; }
- (NSString *) type { return type; }
- (NSData *) copyEncodedData {
    NSMutableData *file = [NSMutableData data];
    file->length = length;
    liveFiles++;
    return file;
}
@end

typedef NSString *CFStringRef;
typedef void *CFArrayRef, *CFURLRef, *O2ImageRef, *CGImageRef;
typedef Source *O2ImageSourceRef;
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
static size_t O2DataConsumerPutBytes(O2DataConsumerRef consumer, const void *bytes, size_t count) {
    size_t written = consumer->refuses ? 0 : count;
    consumer->data->length += written;
    return written;
}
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
typedef Consumer *O2TIFFEncoderRef;
#define O2TIFFEncoderCreate encoderCreate
#define O2BMPEncoderCreate encoderCreate
#define O2GIFEncoderCreate encoderCreate
#define O2JPGEncoderCreate encoderCreate
#define O2PNGEncoderCreate pngEncoderCreate
#define O2TIFFEncoderBegin(encoder) (((Consumer *) (encoder))->data->length += 4)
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
@implementation O2ImageDestination
#include "destination.inc"
@end

#define CGImageDestinationCreateWithData O2ImageDestinationCreateWithData
#define CGImageDestinationAddImage O2ImageDestinationAddImage
#define CGImageDestinationFinalize O2ImageDestinationFinalize
typedef enum {
    NSTIFFFileType, NSBMPFileType, NSGIFFileType, NSJPEGFileType, NSPNGFileType, NSJPEG2000FileType,
} NSBitmapImageFileType;
static NSString *NSImageCompressionFactor, *kCGImageDestinationLossyCompressionQuality, *kO2ImageDestinationDPI;
static NSString *kCGImagePropertyDPIWidth, *kCGImagePropertyDPIHeight;

__attribute__((objc_root_class))
@interface NSBitmapImageRep { @public Class isa; NSSize _size; int _pixelsWide, _pixelsHigh; }
+ (Class) class;
- (Class) class;
- (BOOL) isKindOfClass: (Class) cls;
- (NSSize) size;
- (NSInteger) pixelsWide;
- (NSInteger) pixelsHigh;
- (CGImageRef) CGImage;
- (NSData *) representationUsingType: (NSBitmapImageFileType) type properties: (NSDictionary *) properties;
@end
@implementation NSBitmapImageRep
+ (Class) class { return self; }
- (Class) class { return isa; }
- (BOOL) isKindOfClass: (Class) cls { return cls == [NSBitmapImageRep class]; }
- (NSSize) size { return _size; }
- (NSInteger) pixelsWide { return _pixelsWide; }
- (NSInteger) pixelsHigh { return _pixelsHigh; }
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
        // 8 bytes an image, after the header of a TIFF file
        size_t header = i == 0 ? 4 : 0;
        if (written != types[i].written || data->length != (written ? header + 8 : 0)) {
            printf("FAIL: %s: Finalize returned %d with %zu bytes\n", types[i].uti->c, written, data->length);
            failures++;
        }
        O2ImageDestinationAddImage(destination, &pixels, nil);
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

    // a file copied as it is: only to its own type, and only when nothing was added before
    Source *source = class_createInstance([Source class], 0);
    for (int i = 0; i < (int) (sizeof(types) / sizeof(types[0])); i++)
    for (int part = 0; part < 5; part++) {
        NSMutableData *data = [NSMutableData data];
        O2ImageDestinationRef destination = O2ImageDestinationCreateWithData(data, types[i].uti, 1, nil);
        source->type = part == 1 ? types[(i + 1) % 6].uti : types[i].uti;
        source->length = part == 2 ? 0 : 5;
        lastConsumer->refuses = part == 3;
        if (part == 4)
            O2ImageDestinationAddImage(destination, &pixels, nil);
        size_t before = data->length;
        bool copied = O2ImageDestinationCopyImageSource(destination, source);
        bool expected = part == 0 && types[i].written;
        if (copied != expected || data->length != before + (expected ? 5 : 0) || (part != 4 && before != 0)) {
            printf("FAIL: %s: copy, part %d: %d, %zu and then %zu bytes\n", types[i].uti->c, part, copied, before, data->length);
            failures++;
        }
        if (copied && lastConsumer->references != 0) {
            printf("FAIL: %s: the copy keeps %d references\n", types[i].uti->c, lastConsumer->references);
            failures++;
        }
        // after a refused copy images can still be added
        if (part == 3) {
            O2ImageDestinationAddImage(destination, &pixels, nil);
            O2ImageDestinationAddImage(destination, &pixels, nil);
            if (data->length != (types[i].written ? (i == 0 ? 4 : 0) + 16 : 0)) {
                printf("FAIL: %s: two images after a refused copy: %zu bytes\n", types[i].uti->c, data->length);
                failures++;
            }
        }
        if (part != 2 && O2ImageDestinationFinalize(destination) != (part >= 3 && types[i].written)) {
            printf("FAIL: %s: Finalize after a copy, part %d\n", types[i].uti->c, part);
            failures++;
        }
        [destination dealloc]; // in part 2 without a Finalize
        if (lastConsumer->references != 0 || liveFiles != 0) {
            printf("FAIL: %s: part %d keeps %d references and %d files\n", types[i].uti->c, part, lastConsumer->references, liveFiles);
            failures++;
        }
    }
    if (O2ImageDestinationCopyImageSource(nil, source)) {
        printf("FAIL: a copy to no destination returned true\n");
        failures++;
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
