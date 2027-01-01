// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef ONYX2D_GAUSSIAN_BLUR_MOCK_H
#define ONYX2D_GAUSSIAN_BLUR_MOCK_H

#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

typedef int BOOL;
#define YES 1
#define NO 0

typedef float O2Float32;
#ifdef __LP64__
typedef double O2Float;
#else
typedef float O2Float;
#endif

typedef struct {
    uint8_t b;
    uint8_t g;
    uint8_t r;
    uint8_t a;
} O2argb8u;

typedef struct {
    O2Float32 a;
    O2Float32 r;
    O2Float32 g;
    O2Float32 b;
} O2argb32f;

typedef struct {
    size_t count;
    O2Float components[4];
} O2ColorMock;

typedef const O2ColorMock *O2ColorRef;

#define RI_ASSERT(x) ((void) 0)
#define RI_MAX_GAUSSIAN_STD_DEVIATION 128.0f

static inline int RI_INT_MAX(int a, int b) {
    return (a > b) ? a : b;
}

static inline int RI_INT_MIN(int a, int b) {
    return (a < b) ? a : b;
}

static inline int RI_FLOOR_TO_INT(double value) {
    if (value < 0)
        return (int) floor(value);
    return (int) value;
}

// Matches Onyx2D/include/Onyx2D/O2argb32f.h:98-101 verbatim.
static inline uint8_t O2ByteFromFloat(O2Float c) {
    return (uint8_t) RI_INT_MIN(
            RI_INT_MAX(RI_FLOOR_TO_INT(c * (O2Float) 0xFF + 0.5f), 0), 0xFF);
}

static inline O2argb32f O2argb32fInit(O2Float r, O2Float g, O2Float b,
                                      O2Float a)
{
    O2argb32f result;
    result.r = (O2Float32) r;
    result.g = (O2Float32) g;
    result.b = (O2Float32) b;
    result.a = (O2Float32) a;
    return result;
}

static inline O2argb32f O2argb32fMultiplyByFloat(O2argb32f result,
                                                 O2Float value)
{
    result.r = (O2Float32) (result.r * value);
    result.g = (O2Float32) (result.g * value);
    result.b = (O2Float32) (result.b * value);
    result.a = (O2Float32) (result.a * value);
    return result;
}

static inline O2argb32f O2argb32fAdd(O2argb32f result, O2argb32f other) {
    result.r += other.r;
    result.g += other.g;
    result.b += other.b;
    result.a += other.a;
    return result;
}

static inline void *NSZoneMalloc(void *zone, size_t size) {
    (void) zone;
    return malloc(size);
}

static inline void NSZoneFree(void *zone, void *ptr) {
    (void) zone;
    free(ptr);
}

static inline size_t O2ColorGetNumberOfComponents(O2ColorRef color) {
    return color->count;
}

static inline const O2Float *O2ColorGetComponents(O2ColorRef color) {
    return color->components;
}

typedef struct O2Image {
    size_t _width;
    size_t _height;
    O2argb32f *pixels;
    int returnDirect;
} O2Image;

typedef struct O2Surface {
    size_t _width;
    size_t _height;
    O2argb32f *pixels;
    int returnDirect;
    size_t _bytesPerRow;
    unsigned char *_pixelBytes;
    void (*_writeargb8u)(struct O2Surface *self, int x, int y, O2argb8u *span,
                          int length);
    void (*_writeargb32f)(struct O2Surface *self, int x, int y,
                          O2argb32f *span, int length);
    O2argb32f *floatOut;
    size_t writeCallCount;
    int maxChunkSeen;
} O2Surface;

static inline O2argb32f *O2Image_read_argb32f(O2Image *img, int x, int y,
                                              O2argb32f *buffer, int length)
{
    if (img->pixels == NULL || y < 0 || (size_t) y >= img->_height || x < 0 ||
        (size_t) (x + length) > img->_width)
        return NULL;

    O2argb32f *row = img->pixels + (size_t) y * img->_width + (size_t) x;
    if (img->returnDirect)
        return row;

    memcpy(buffer, row, (size_t) length * sizeof(O2argb32f));
    return NULL;
}

static inline void mock_write_argb8u_BGRA8888(O2Surface *self, int x, int y,
                                              O2argb8u *span, int length)
{
    if (length > self->maxChunkSeen)
        self->maxChunkSeen = length;
    uint8_t *dst = self->_pixelBytes + (size_t) y * self->_bytesPerRow +
            (size_t) x * 4;
    for (int i = 0; i < length; i++) {
        *dst++ = span[i].b;
        *dst++ = span[i].g;
        *dst++ = span[i].r;
        *dst++ = span[i].a;
    }
}

static inline void O2SurfaceWriteSpan_largb32f_PRE(O2Surface *self, int x,
                                                   int y, O2argb32f *span,
                                                   int length)
{
    if (length <= 0)
        return;
    self->writeCallCount++;
    if (self->floatOut != NULL) {
        memcpy(self->floatOut + (size_t) y * self->_width + (size_t) x, span,
               (size_t) length * sizeof(O2argb32f));
    }
    if (self->_writeargb32f != NULL)
        self->_writeargb32f(self, x, y, span, length);
}

typedef struct O2GaussianKernel {
    int refCount;
    int xSize;
    int xShift;
    O2Float xScale;
    O2Float *xValues;
    int ySize;
    int yShift;
    O2Float yScale;
    O2Float *yValues;
} O2GaussianKernel;

static inline void free_kernel(O2GaussianKernel *k) {
    free(k->xValues);
    free(k->yValues);
    free(k);
}

static inline O2argb32f *alloc_pixels(size_t w, size_t h) {
    return calloc(w * h, sizeof(O2argb32f));
}

static inline void init_surface(O2Surface *s, size_t w, size_t h,
                                O2argb32f *pixels, int returnDirect,
                                void (*writer)(O2Surface *, int, int,
                                               O2argb32f *, int))
{
    memset(s, 0, sizeof(*s));
    s->_width = w;
    s->_height = h;
    s->_bytesPerRow = w * 4;
    s->_pixelBytes = calloc(w * h, 4);
    s->floatOut = calloc(w * h, sizeof(O2argb32f));
    s->pixels = pixels;
    s->returnDirect = returnDirect;
    s->_writeargb8u = mock_write_argb8u_BGRA8888;
    s->_writeargb32f = writer;
}

static inline void free_surface(O2Surface *s) {
    free(s->_pixelBytes);
    free(s->floatOut);
    s->_pixelBytes = NULL;
    s->floatOut = NULL;
}

static inline void fill_dense_pattern(O2argb32f *px, size_t w, size_t h) {
    uint32_t state = 0x12345678u;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            state = state * 1664525u + 1013904223u;
            O2Float32 a = (O2Float32) ((state >> 24) & 0xFF) / 255.0f;
            O2Float32 r = (O2Float32) (((x * 37u + y * 13u) & 0xFF)) / 255.0f;
            O2Float32 g = (O2Float32) (((x * 17u + y * 53u) & 0xFF)) / 255.0f;
            O2Float32 b = (O2Float32) (((x * 71u + y * 29u) & 0xFF)) / 255.0f;
            px[y * w + x] = O2argb32fInit(r, g, b, a);
        }
    }
}

static inline void fill_sparse_rect(O2argb32f *px, size_t w, size_t h,
                                    size_t rx, size_t ry, size_t rw, size_t rh)
{
    memset(px, 0, w * h * sizeof(O2argb32f));
    for (size_t y = ry; y < ry + rh && y < h; y++)
        for (size_t x = rx; x < rx + rw && x < w; x++)
            px[y * w + x] = O2argb32fInit(0.8f, 0.4f, 0.2f, 0.9f);
}

#endif
