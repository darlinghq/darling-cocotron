// Checks what O2Image's narrow readers put in a span for a row that the data
// does not hold: zeros, as the wide-format readers do, not whatever was there;
// for an image mask 255, which paints nothing.
// Run tests/onyx2d-image-missing-row.sh, which extracts the functions from
// Onyx2D/O2Image.m.

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline
#define RI_ASSERT(x)

typedef signed char BOOL;
typedef long NSInteger;
typedef struct objc_class *Class;
typedef struct objc_object {
    Class isa;
} *id;
extern id class_createInstance(Class cls, size_t extra);

typedef struct {
    uint8_t b, g, r, a;
} O2argb8u;

typedef int O2BitmapInfo;
enum {
    kO2ImageAlphaLast = 3,
    kO2ImageAlphaFirst = 4,
    kO2ImageAlphaNoneSkipLast = 5,
    kO2ImageAlphaNoneSkipFirst = 6,
    kO2BitmapAlphaInfoMask = 0x1F,
    kO2BitmapByteOrderMask = 0x7000,
    kO2BitmapByteOrder16Little = 0x1000,
    kO2BitmapByteOrder32Little = 0x2000,
};

// A full palette with no black entry.
@interface O2ColorSpace_indexed {
    Class isa;
}
+ (Class) class;
- (size_t) hival;
- (const unsigned char *) paletteBytes;
@end

@implementation O2ColorSpace_indexed
+ (Class) class {
    return self;
}
- (size_t) hival {
    return 255;
}
- (const unsigned char *) paletteBytes {
    static unsigned char palette[256 * 3];
    memset(palette, 40, sizeof(palette));
    return palette;
}
@end

typedef struct {
    size_t _width;
    const void *_directBytes;
    size_t _bytesPerRow;
    size_t _directLength;
    O2BitmapInfo _bitmapInfo;
    id _colorSpace;
    size_t _bitsPerPixel;
    BOOL _isMask;
} O2Image;

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

#include "readers.inc"

typedef void *(*Reader)(O2Image *, int, int, void *, int);

enum { WIDTH = 8, LENGTH = WIDTH, PADDING = 3, UNTOUCHED = 0x5A };

static id indexedSpace;

// Reads row 1 of an image whose data ends `cut` bytes before the last pixel of
// that row. The data never has the padding that follows the row.
static int checkRow(const char *name, Reader read, size_t entry, size_t bitsPerPixel, size_t cut, BOOL isMask) {
    size_t rowBytes = (WIDTH * bitsPerPixel + 7) / 8;
    size_t length = rowBytes + PADDING + rowBytes - cut;
    uint8_t *pixels = malloc(length);
    memset(pixels, 0xC3, length);
    O2Image image = {WIDTH, pixels, rowBytes + PADDING, length, 0, indexedSpace, bitsPerPixel, isMask};
    uint8_t *span = malloc(LENGTH * entry);
    uint8_t *missing = malloc(LENGTH * entry);
    memset(missing, isMask ? 0xFF : 0, LENGTH * entry);
    int ok = 1;

    memset(span, UNTOUCHED, LENGTH * entry);
    fflush(stdout);
    void *direct = read(&image, 0, 1, span, LENGTH);
    int blank = memcmp(direct != NULL ? direct : span, missing, LENGTH * entry) == 0;
    if (cut == 0 && blank)
        ok = 0, printf("FAIL: %s: nothing read from a row that is there\n", name);
    if (cut != 0 && (direct != NULL || !blank))
        ok = 0, printf("FAIL: %s: the span of a missing %s row is not blank\n", name, isMask ? "mask" : "image");

    free(missing);
    free(span);
    free(pixels);
    return ok;
}

static int check(const char *name, Reader read, size_t entry, size_t bitsPerPixel) {
    int ok = checkRow(name, read, entry, bitsPerPixel, 0, 0);
    ok &= checkRow(name, read, entry, bitsPerPixel, 1, 0);
    return checkRow(name, read, entry, bitsPerPixel, 1, 1) && ok;
}

int main(void) {
    indexedSpace = class_createInstance([O2ColorSpace_indexed class], 0);
    int ok = 1;
#define CHECK(reader, type, bitsPerPixel) ok &= check(#reader, (Reader) reader, sizeof(type), bitsPerPixel)
    CHECK(O2ImageRead_G1_to_argb8u, O2argb8u, 1);
    CHECK(O2ImageRead_G1_to_A8, uint8_t, 1);
    CHECK(O2ImageRead_G8_to_A8, uint8_t, 8);
    CHECK(O2ImageRead_G8_to_argb8u, O2argb8u, 8);
    CHECK(O2ImageRead_A8_to_argb8u, O2argb8u, 8);
    CHECK(O2ImageRead_GA88_to_argb8u, O2argb8u, 16);
    CHECK(O2ImageRead_RGBA8888_to_argb8u, O2argb8u, 32);
    CHECK(O2ImageRead_ABGR8888_to_argb8u, O2argb8u, 32);
    CHECK(O2ImageRead_BGRA8888_to_argb8u, O2argb8u, 32);
    CHECK(readBGRA8888Unpremultiplied, O2argb8u, 32);
    CHECK(O2ImageRead_RGB888_to_argb8u, O2argb8u, 24);
    CHECK(O2ImageRead_BGRX8888_to_argb8u, O2argb8u, 32);
    CHECK(O2ImageRead_XRGB8888_to_argb8u, O2argb8u, 32);
    CHECK(O2ImageRead_G3B5X1R5G2_to_argb8u, O2argb8u, 16);
    CHECK(O2ImageRead_RGBA4444_to_argb8u, O2argb8u, 16);
    CHECK(O2ImageRead_BARG4444_to_argb8u, O2argb8u, 16);
    CHECK(O2ImageRead_RGBA2222_to_argb8u, O2argb8u, 8);
    CHECK(O2ImageRead_I8_to_argb8u, O2argb8u, 8);
    free(indexedSpace);
    if (!ok)
        return 1;
    printf("PASS: a missing row reads as blank\n");
    return 0;
}
