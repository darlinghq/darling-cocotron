// Checks which images the context's direct path draws, by what their data holds: one whose last row is there, padded or
// not, is copied to the surface; one without its last row is left to the general path. Run
// tests/onyx2d-image-direct-rows.sh, which extracts the functions from Onyx2D. The data has its exact size, so that
// AddressSanitizer sees any access outside it.

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(__aarch64__)
#include <arm_neon.h>
#endif

#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define YES 1
#define NO 0
#define nil ((id) 0)

typedef signed char BOOL;
typedef struct objc_class *Class;
typedef struct objc_object {
    Class isa;
} *id;
extern id class_createInstance(Class cls, size_t extra);

typedef double O2Float;
typedef unsigned O2BitmapInfo;
enum {
    kO2ImageAlphaNone = 0,
    kO2ImageAlphaPremultipliedLast = 1,
    kO2ImageAlphaPremultipliedFirst = 2,
    kO2ImageAlphaLast = 3,
    kO2ImageAlphaFirst = 4,
    kO2ImageAlphaNoneSkipLast = 5,
    kO2ImageAlphaNoneSkipFirst = 6,
    kO2BitmapAlphaInfoMask = 0x1F,
    kO2BitmapByteOrderMask = 0x7000,
    kO2BitmapByteOrderDefault = 0,
    kO2BitmapByteOrder32Little = 0x2000,
    kO2BitmapByteOrder32Big = 0x4000,
};
enum { kO2BlendModeNormal, kO2BlendModeCopy };
enum { kO2ColorSpaceModelRGB = 1 };

typedef struct {
    uint8_t b, g, r, a;
} O2argb8u;
typedef struct {
    O2Float a, b, c, d, tx, ty;
} O2AffineTransform;
typedef struct {
    O2Float _alpha;
    int _blendMode;
} O2GState;

@interface Layers {
    Class isa;
}
- (size_t) count;
@end

@implementation Layers
- (size_t) count {
    return 0;
}
@end

// An image, and the surface too, which has the same fields here
@interface O2Image {
@public
    Class isa;
    size_t _width, _height, _bitsPerPixel, _bytesPerRow, _directLength;
    O2BitmapInfo _bitmapInfo;
    uint8_t *_directBytes;
    O2argb8u *(*_read_argb8u)(void *, int, int, O2argb8u *, int);
}
+ (Class) class;
- (const void *) directBytes;
@end

@implementation O2Image
+ (Class) class {
    return self;
}
- (const void *) directBytes {
    return _directBytes;
}
@end

typedef O2Image O2Surface;

typedef struct {
    O2Surface *_surface;
    id _clipMask;
    Layers *_layerStack;
    int _vpx, _vpy, _vpwidth, _vpheight;
} O2Context_builtin;

static O2GState state = {1, kO2BlendModeCopy};

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

#include "rows.inc"

static O2GState *O2ContextCurrentGState(O2Context_builtin *self) {
    return &state;
}
static void *O2ImageGetMask(O2Image *self) {
    return NULL;
}
static BOOL O2ImageIsMask(O2Image *self) {
    return NO;
}
static const O2Float *O2ImageGetDecode(O2Image *self) {
    return NULL;
}
static O2BitmapInfo O2ImageGetBitmapInfo(O2Image *self) {
    return self->_bitmapInfo;
}
static size_t O2ImageGetBitsPerPixel(O2Image *self) {
    return self->_bitsPerPixel;
}
static size_t O2ImageGetBitsPerComponent(O2Image *self) {
    return 8;
}
static void *O2ImageGetColorSpace(O2Image *self) {
    return NULL;
}
static int O2ColorSpaceGetModel(void *space) {
    return kO2ColorSpaceModelRGB;
}
static size_t O2ImageGetWidth(O2Image *self) {
    return self->_width;
}
static size_t O2ImageGetHeight(O2Image *self) {
    return self->_height;
}
static size_t O2ImageGetBytesPerRow(O2Image *self) {
    return self->_bytesPerRow;
}
static uint8_t *O2SurfaceGetPixelBytes(O2Surface *self) {
    return self->_directBytes;
}
static BOOL readsPremultipliedSamples(O2Image *image) {
    return NO;
}
static void O2BlendPixelSpan_PRE(const uint32_t *from, uint32_t *to, int count, BOOL swap) {
    abort();
}

#include "draw.inc"

enum { WIDTH = 5, HEIGHT = 3, ROW = WIDTH * 4 };

static int failures;

static O2Image *makeImage(size_t bytesPerRow, size_t length, int value) {
    O2Image *image = (O2Image *) class_createInstance([O2Image class], 0);
    image->_width = WIDTH;
    image->_height = HEIGHT;
    image->_bitsPerPixel = 32;
    image->_bytesPerRow = bytesPerRow;
    image->_directLength = length;
    image->_bitmapInfo = kO2ImageAlphaNoneSkipFirst | kO2BitmapByteOrder32Little;
    image->_directBytes = malloc(length);
    memset(image->_directBytes, value, length);
    return image;
}

static void check(const char *name, size_t bytesPerRow, size_t length, BOOL drawn) {
    O2Image *image = makeImage(bytesPerRow, length, 0x33);
    O2Image *surface = makeImage(ROW, HEIGHT * ROW, 0);
    Layers *layers = nil;
    O2Context_builtin context = {surface, nil, layers, 0, 0, WIDTH, HEIGHT};
    O2AffineTransform identity = {1, 0, 0, 1, 0, 0};

    BOOL result = drawImagePixelForPixel(&context, image, identity);
    int written = 0;
    for (int i = 0; i < HEIGHT * ROW; i += 4)
        written += surface->_directBytes[i] == 0x33;
    if (result != drawn || written != (drawn ? WIDTH * HEIGHT : 0)) {
        printf("FAIL: %s: returned %d, %d pixels written\n", name, result, written);
        failures++;
    }
    free(image->_directBytes);
    free(surface->_directBytes);
    free(image);
    free(surface);
}

int main(void) {
    check("whole rows", ROW + 8, HEIGHT * (ROW + 8), YES);
    check("last row without its padding", ROW + 8, (HEIGHT - 1) * (ROW + 8) + ROW, YES);
    check("last row one byte short", ROW + 8, (HEIGHT - 1) * (ROW + 8) + ROW - 1, NO);
    check("no last row", ROW, (HEIGHT - 1) * ROW, NO);
    if (failures)
        return 1;
    printf("PASS: the direct path draws only images whose last row is there\n");
    return 0;
}
