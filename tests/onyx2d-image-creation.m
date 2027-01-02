// Checks which images O2Image's initializer makes: one has pixels, and a row
// holds those the width declares, so that no reader walks past it. A surface
// may be empty, and drawing an empty one does nothing. Run tests/onyx2d-image-creation.sh, which extracts the
// functions from Onyx2D. Pixels and spans are allocated at their exact size, so that
// AddressSanitizer sees any access outside them.

#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline
#define RI_ASSERT(x)
#define NSLog(...)
#define nil ((id) 0)
#define YES 1
#define NO 0

typedef signed char BOOL;
typedef long NSInteger;
typedef struct objc_class *Class;
typedef struct objc_object {
    Class isa;
} *id;
extern id class_createInstance(Class cls, size_t extra);

@interface Root {
    Class isa;
}
+ (id) alloc;
+ (Class) class;
- (id) retain;
- (void) release;
@end

// Counted, not leak checked: libobjc never frees its own start-up tables.
static int releases;

@implementation Root
+ (id) alloc {
    return class_createInstance(self, 0);
}
+ (Class) class {
    return self;
}
- (id) retain {
    return (id) self;
}
- (void) release {
    releases++;
    free(self);
}
@end

typedef double O2Float;
typedef int O2BitmapInfo, O2ColorRenderingIntent;
typedef Root O2ColorSpace, O2ImageDecoder, O2DataProvider;
typedef O2ColorSpace *O2ColorSpaceRef;

typedef struct {
    uint8_t b, g, r, a;
} O2argb8u;

@class O2Image;
typedef O2argb8u *(*ReadARGB)(O2Image *, int, int, O2argb8u *, int);

@interface O2Image : Root {
@public
    size_t _width, _height, _bitsPerComponent, _bitsPerPixel, _bytesPerRow;
    O2ColorSpaceRef _colorSpace;
    O2BitmapInfo _bitmapInfo;
    O2ImageDecoder *_decoder;
    O2DataProvider *_provider;
    O2Float *_decode;
    BOOL _interpolate, _isMask, _clampExternalPixels;
    O2ColorRenderingIntent _renderingIntent;
    id _mask;
    float _contentHeadroom;
    const void *_directBytes;
    size_t _directLength;
    ReadARGB _read_argb8u;
}
- initWithWidth: (size_t) width
                  height: (size_t) height
        bitsPerComponent: (size_t) bitsPerComponent
            bitsPerPixel: (size_t) bitsPerPixel
             bytesPerRow: (size_t) bytesPerRow
              colorSpace: (O2ColorSpaceRef) colorSpace
              bitmapInfo: (O2BitmapInfo) bitmapInfo
                 decoder: (O2ImageDecoder *) decoder
                provider: (O2DataProvider *) provider
                  decode: (const O2Float *) decode
             interpolate: (BOOL) interpolate
         renderingIntent: (O2ColorRenderingIntent) renderingIntent;
@end

// The content of the provider that O2ImageCreate is tested with
static const void *providedBytes;
static size_t providedLength;

static const void *directBytes(O2Image *self) {
    if (self->_directBytes == NULL) {
        self->_directBytes = providedBytes;
        self->_directLength = providedLength;
    }
    return self->_directBytes;
}

#include "readers.inc"

static BOOL initFunctionsForParameters(O2Image *self, size_t bitsPerComponent, size_t bitsPerPixel,
                                       O2ColorSpaceRef colorSpace, O2BitmapInfo bitmapInfo) {
    self->_read_argb8u = O2ImageRead_G8_to_argb8u;
    return YES;
}

@implementation O2Image
#include "init.inc"
@end

@interface O2Surface : O2Image
@end

@implementation O2Surface
#include "surface.inc"
@end

static O2Image *create(Class class, size_t width, size_t height, size_t bitsPerPixel, size_t bytesPerRow) {
    return [[class alloc] initWithWidth: width
                                 height: height
                       bitsPerComponent: 8
                           bitsPerPixel: bitsPerPixel
                            bytesPerRow: bytesPerRow
                             colorSpace: nil
                             bitmapInfo: 0
                                decoder: nil
                               provider: nil
                                 decode: NULL
                            interpolate: NO
                        renderingIntent: 0];
}

static int failures;

static void expect(const char *what, size_t width, size_t height, size_t bitsPerPixel, size_t bytesPerRow,
                   int made) {
    int before = releases;
    O2Image *image = create([O2Image class], width, height, bitsPerPixel, bytesPerRow);
    if ((image != nil) != made) {
        printf("FAIL: %s: %s\n", what, made ? "no image" : "an image was made");
        failures++;
    }
    [image release];
    // Made or not, the object is freed, once.
    if (releases != before + 1) {
        printf("FAIL: %s: the object was not freed\n", what);
        failures++;
    }
}

#include "size.inc"

typedef struct {
    O2Float x, y, width, height;
} O2Rect;
typedef O2Image *O2ImageRef;
typedef O2DataProvider *O2DataProviderRef;

static BOOL lengthIsKnown;
static BOOL O2DataProviderKnowsLength(O2DataProviderRef provider) {
    return lengthIsKnown;
}

#include "create.inc"

// O2ImageCreate with 4 rows of 6 bytes of pixels and 2 of padding, over `length` bytes
static void expectFromData(const char *what, size_t length, BOOL known, int made) {
    static const uint8_t bytes[4 * 8];
    int before = releases;
    providedBytes = bytes;
    providedLength = length;
    lengthIsKnown = known;
    O2ImageRef image = O2ImageCreate(6, 4, 8, 8, 8, nil, 0, nil, NULL, NO, 0);
    if ((image != nil) != made) {
        printf("FAIL: %s: %s\n", what, made ? "no image" : "an image was made");
        failures++;
    }
    [image release];
    if (releases != before + 1) {
        printf("FAIL: %s: the object was not freed\n", what);
        failures++;
    }
    providedBytes = NULL;
    providedLength = 0;
}

@interface O2Context_builtin : Root
- (void) drawImage: (O2Image *) image inRect: (O2Rect) rect;
- (void) drawImageAsIs: (O2Image *) image inRect: (O2Rect) rect;
- (BOOL) beginShadowGroup;
- (void) endTransparencyLayer;
@end

// How often drawImage:inRect: went on to rasterize, which reads edge pixels.
static int rasterized;

static O2ImageRef createImageInSurfaceSpace(O2Context_builtin *self, O2ImageRef image) {
    return NULL;
}

static void O2ImageRelease(O2ImageRef image) {
}

@implementation O2Context_builtin
- (void) drawImageAsIs: (O2Image *) image inRect: (O2Rect) rect {
    rasterized++;
}
- (BOOL) beginShadowGroup {
    return NO;
}
- (void) endTransparencyLayer {
}
#include "draw.inc"
@end

static void expectDraw(size_t width, size_t height, int drawn) {
    O2Image *surface = create([O2Surface class], width, height, 8, width);
    O2Context_builtin *context = [O2Context_builtin alloc];
    int before = rasterized;
    [context drawImage: surface inRect: (O2Rect){0, 0, 4, 4}];
    if (rasterized != before + drawn) {
        printf("FAIL: a %zu x %zu surface was %s\n", width, height, drawn ? "not drawn" : "drawn");
        failures++;
    }
    [context release];
    [surface release];
}

int main(void) {
    // Rows of 4 bytes under a width of 16: if the image is made, reading its
    // last row runs past the data, as drawing it would.
    enum { WIDTH = 16, HEIGHT = 4, SHORT_ROW = 4 };
    O2Image *narrow = create([O2Image class], WIDTH, HEIGHT, 8, SHORT_ROW);
    if (narrow != nil) {
        uint8_t *pixels = calloc(HEIGHT, SHORT_ROW);
        O2argb8u *span = malloc(WIDTH * sizeof(*span));
        narrow->_directBytes = pixels;
        narrow->_directLength = HEIGHT * SHORT_ROW;
        fflush(stdout);
        narrow->_read_argb8u(narrow, 0, HEIGHT - 1, span, WIDTH);
        free(span);
        free(pixels);
        [narrow release];
    }

    expect("a short row", WIDTH, HEIGHT, 8, SHORT_ROW, 0);
    expect("a row one byte short", WIDTH, HEIGHT, 32, WIDTH * 4 - 1, 0);
    expect("an exact row", WIDTH, HEIGHT, 32, WIDTH * 4, 1);
    expect("a padded row", WIDTH, HEIGHT, 32, WIDTH * 4 + 12, 1);
    expect("1-bit pixels, the last byte missing", 9, HEIGHT, 1, 1, 0);
    expect("1-bit pixels, a partly used last byte", 9, HEIGHT, 1, 2, 1);
    expect("a row size that does not fit", SIZE_MAX / 8 + 2, HEIGHT, 32, 4, 0);
    expect("no bits per pixel", WIDTH, HEIGHT, 0, WIDTH, 0);

    // With no columns or no rows there is no edge pixel to repeat: if the image
    // is made, the edge reader reads in front of its data.
    static const size_t empty[][2] = {{0, HEIGHT}, {WIDTH, 0}, {0, 0}};
    for (size_t i = 0; i < sizeof(empty) / sizeof(empty[0]); i++) {
        size_t width = empty[i][0], height = empty[i][1];
        int before = releases;
        O2Image *image = create([O2Image class], width, height, 8, width);
        if (image != nil) {
            uint8_t *pixels = malloc(width * height);
            O2argb8u span[1];
            image->_directBytes = pixels;
            image->_directLength = width * height;
            printf("FAIL: an empty image was made: %zu x %zu\n", width, height);
            failures++;
            fflush(stdout);
            O2ImageReadTileSpanExtendEdge_largb8u_PRE(image, -1, -1, span, 1);
            free(pixels);
            [image release];
        }
        if (releases != before + 1) {
            printf("FAIL: the empty image was not freed: %zu x %zu\n", width, height);
            failures++;
        }
        O2Image *surface = create([O2Surface class], width, height, 8, width);
        if (surface == nil) {
            printf("FAIL: no surface of size %zu x %zu\n", width, height);
            failures++;
        }
        [surface release];
    }

    expectFromData("all rows", 32, YES, 1);
    expectFromData("all rows but the last padding", 30, YES, 1);
    expectFromData("the last pixel missing", 29, YES, 0);
    expectFromData("half of the rows", 16, YES, 0);
    expectFromData("no data", 0, YES, 0);
    // a file or callbacks: not read before the image is drawn
    expectFromData("data of unknown length", 0, NO, 1);

    expectDraw(WIDTH, HEIGHT, 1);
    expectDraw(0, HEIGHT, 0);
    expectDraw(WIDTH, 0, 0);

    if (failures)
        return 1;
    printf("PASS: only images with pixels and whole rows are made\n");
    return 0;
}
