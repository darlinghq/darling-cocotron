/* SPDX-License-Identifier: GPL-3.0-only */
/* Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence. */
#ifndef ONYX2D_IMAGE_RESAMPLE_MOCK_H
#define ONYX2D_IMAGE_RESAMPLE_MOCK_H

#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef __LITTLE_ENDIAN__
#define __LITTLE_ENDIAN__ 1
#endif

typedef int BOOL;
#define YES 1
#define NO 0
typedef intptr_t NSInteger;
typedef size_t NSUInteger;
typedef double O2Float;
#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline

typedef struct { O2Float x, y; } O2Point;
typedef struct { O2Float a, b, c, d, tx, ty; } O2AffineTransform;
typedef uint32_t O2BitmapInfo;

enum {
    kO2BitmapAlphaInfoMask = 0x1F,
    kO2ImageAlphaNone = 0,
    kO2ImageAlphaPremultipliedLast = 1,
    kO2ImageAlphaPremultipliedFirst = 2,
    kO2ImageAlphaLast = 3,
    kO2ImageAlphaFirst = 4,
    kO2ImageAlphaNoneSkipLast = 5,
    kO2ImageAlphaNoneSkipFirst = 6,
};

static inline O2Point O2PointMake(O2Float x, O2Float y) {
    O2Point p = {x, y};
    return p;
}

static inline O2Float RI_MAX(O2Float a, O2Float b) { return a > b ? a : b; }
static inline O2Float RI_MIN(O2Float a, O2Float b) { return a < b ? a : b; }
static inline int RI_INT_MAX(int a, int b) { return a > b ? a : b; }
static inline int RI_INT_MIN(int a, int b) { return a < b ? a : b; }
static inline int RI_INT_CLAMP(int a, int l, int h) { return a < l ? l : (a > h ? h : a); }
static inline int RI_FLOOR_TO_INT(double value) { return value < 0 ? (int) floor(value) : (int) value; }

/* Exact layout and inline blending helper extracted from Onyx2D/include/Onyx2D/O2argb8u.h. */
typedef struct { uint8_t b, g, r, a; } O2argb8u_LE;
typedef O2argb8u_LE O2argb8u;
#define COVERAGE_MULTIPLIER 256
#define COVERAGE_MULTIPLIER_FLOAT 256.0f

static inline uint32_t inverseCoverage(uint32_t coverage) {
    return COVERAGE_MULTIPLIER - coverage;
}

static inline uint32_t coverageFromZeroToOne(O2Float value) {
    return (uint32_t) (value * COVERAGE_MULTIPLIER_FLOAT);
}

#include BLEND_HELPER_INC

typedef struct O2Image O2Image;
typedef O2argb8u *(*O2ReadArgb8uFn)(O2Image *self, int x, int y, O2argb8u *span, int length);

struct O2Image {
    size_t _width;
    size_t _height;
    size_t _bytesPerRow;
    O2BitmapInfo _bitmapInfo;
    const uint8_t *_directBytes;
    size_t _directLength;
    BOOL _isMask;
    O2ReadArgb8uFn _read_argb8u;
    int readCalls;
    int readPixels;
};

static inline const void *scanlineAtY(O2Image *self, int y) {
    if (self->_directBytes == NULL || y < 0 || self->_bytesPerRow == 0 ||
        (size_t) y >= self->_directLength / self->_bytesPerRow)
        return NULL;
    return self->_directBytes + self->_bytesPerRow * (size_t) y;
}

static inline BOOL imageSkipsAlpha(O2Image *self) {
    O2BitmapInfo a = self->_bitmapInfo & kO2BitmapAlphaInfoMask;
    return a == kO2ImageAlphaNoneSkipLast || a == kO2ImageAlphaNoneSkipFirst;
}

/* Matches real Onyx2D/O2Image.m readers with call/pixel counters for verification. */
static O2argb8u *O2ImageRead_BGRA8888_to_argb8u(O2Image *self, int x, int y,
                                                O2argb8u *span, int length)
{
    self->readCalls++;
    self->readPixels += length;
    if (length <= 0)
        return NULL;
    const uint8_t *scanline = (const uint8_t *) scanlineAtY(self, y);
    if (scanline == NULL)
        return NULL;
    scanline += (size_t) x * 4u;
    return (O2argb8u *) scanline;
}

static O2argb8u *O2ImageRead_RGBA8888_to_argb8u(O2Image *self, int x, int y,
                                                O2argb8u *span, int length)
{
    self->readCalls++;
    self->readPixels += length;
    if (length <= 0)
        return NULL;
    const uint8_t *scanline = (const uint8_t *) scanlineAtY(self, y);
    if (scanline == NULL)
        return NULL;
    scanline += (size_t) x * 4u;
    int skips = imageSkipsAlpha(self);
    int unpremul = (self->_bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaLast;
    for (int i = 0; i < length; i++) {
        O2argb8u result;
        result.r = scanline[0];
        result.g = scanline[1];
        result.b = scanline[2];
        result.a = skips ? 255 : scanline[3];
        if (unpremul) {
            result.r = (uint8_t) ((result.r * result.a + 127) / 255);
            result.g = (uint8_t) ((result.g * result.a + 127) / 255);
            result.b = (uint8_t) ((result.b * result.a + 127) / 255);
        }
        *span++ = result;
        scanline += 4;
    }
    return NULL;
}

#endif
