// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* A PNG that cannot be written (the consumer takes fewer bytes than given, or libpng rejects the image) must make
 * O2ImageDestinationFinalize return false, free what the encoder allocated and raise no Objective-C exception:
 * in Darling one cannot unwind through the host libpng's frames. The .sh extracts the real code from Onyx2D. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <png.h>

#define NSLog(...)
// The host test calls the host libpng itself, so callbacks need no wrapper.
#define ELFCALLS_STRIP(function) function
#define TRUE 1
#define nil ((void *) 0)
id class_createInstance(Class cls, size_t extraBytes);
// GCC's Objective-C runtime keeps what it allocates while loading the program.
const char *__lsan_default_suppressions(void) { return "leak:__objc_exec_class"; }

__attribute__((objc_root_class))
@interface NSString { @public Class isa; const char *c; unsigned length; }
@end
@implementation NSString
@end

// Stands for Darling, where an exception raised in a libpng callback aborts the process.
__attribute__((objc_root_class))
@interface NSException
@end
@implementation NSException
+ (void) raise: (NSString *) name format: (NSString *) format, ... {
    printf("FAIL: an Objective-C exception was raised inside a libpng callback\n");
    exit(1);
}
@end

typedef size_t O2ImageRef, CFDictionaryRef; // the image is its width; it is one row high
typedef size_t *O2DataConsumerRef;          // counts the writes left before one comes up short
typedef struct O2PNGEncoder {
    O2DataConsumerRef _consumer;
    bool _failed;
} *O2PNGEncoderRef;

static size_t writes, bytesTaken;

static size_t O2DataConsumerPutBytes(O2DataConsumerRef left, const void *bytes, size_t count) {
    writes++;
    if (*left == 0)
        return 0;
    --*left;
    bytesTaken += count;
    return count;
}

static size_t O2ImageGetWidth(O2ImageRef image) { return image; }
static size_t O2ImageGetHeight(O2ImageRef image) { return 1; }

typedef const void *CFStringRef;
static CFStringRef kO2ColorSpaceLinearGray;
static CFStringRef O2ImageGetColorSpace(O2ImageRef image) { return NULL; }
static CFStringRef O2ColorSpaceGetName(CFStringRef space) { return space; }
static bool CFEqual(CFStringRef a, CFStringRef b) { return a == b; }

typedef struct {
    uint8_t *bytes;
    size_t rowBytes;
    unsigned depth, colors;
    bool hasAlpha, premultiplied;
} O2EncoderSamples;

static bool O2ImageCopyEncoderSamples(O2ImageRef image, unsigned maxDepth, bool keepPremultiplied, O2EncoderSamples *samples) {
    O2EncoderSamples result = {calloc(image + 1, 3), image * 3, 8, 3, false};
    *samples = result;
    return result.bytes != NULL;
}

static void NSZoneFree(void *zone, void *pointer) { free(pointer); }

// The encoder's png_write_info, without metadata
static void O2PNGWriteInfo(void *png, void *info, CFDictionaryRef properties, size_t width, size_t height) {
    png_write_info(png, info);
}

#include ENCODER_INC

// Just what Finalize names of the destination and of the other encoders.
enum { O2ImageFileUnknown, O2ImageFileTIFF, O2ImageFileBMP, O2ImageFileGIF, O2ImageFileJPEG, O2ImageFilePNG,
       O2ImageFileJPEG2000 };
__attribute__((objc_root_class))
@interface Consumer
@end
@implementation Consumer
+ (Class) class { return self; }
+ (void) release {}
@end
typedef struct {
    int _type;
    void *_encoder;
    Class _consumer;
    void *_options;
    bool _hasImage;
} *O2ImageDestinationRef;
typedef struct { bool _failed; } *O2TIFFEncoderRef;
static void O2TIFFEncoderEnd(void *encoder) {}
static void O2TIFFEncoderDealloc(void *encoder) {}
static void O2BMPEncoderDealloc(void *encoder) {}
static void O2GIFEncoderDealloc(void *encoder) {}
static void CFRelease(void *object) {}
static void O2PNGEncoderDealloc(void *encoder) { free(encoder); }

#include FINALIZE_INC

static bool encode(size_t width, size_t goodWrites) {
    size_t left = goodWrites;
    O2PNGEncoderRef encoder = calloc(1, sizeof(*encoder));
    encoder->_consumer = &left;
    __typeof__(*(O2ImageDestinationRef) 0) destination = {O2ImageFilePNG, encoder, [Consumer class], NULL, true};
    writes = bytesTaken = 0;
    O2PNGEncoderWriteImage(encoder, width, 0);
    return O2ImageDestinationFinalize(&destination);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0); // a leak report ends the process without flushing
    int failures = 0;
    if (!encode(16, SIZE_MAX) || bytesTaken < 40) {
        printf("FAIL: a good image was reported as not written (%zu bytes)\n", bytesTaken);
        failures++;
    }
    size_t total = writes;
    for (size_t good = 0; good < total; good++)
        if (encode(16, good)) {
            printf("FAIL: short write number %zu of %zu was not reported\n", good + 1, total);
            failures++;
            break;
        }
    if (encode(0, SIZE_MAX)) { // libpng rejects a width of 0
        printf("FAIL: an image libpng rejects was not reported\n");
        failures++;
    }
    printf("%s: %d failures, %zu writes in a good image\n", failures ? "FAIL" : "PASS", failures, total);
    return failures != 0;
}
