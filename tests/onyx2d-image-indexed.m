// Checks O2Image's indexed colour reader: indexes of 1, 2, 4 and 8 bits, none
// read past its row, and none past the palette. Run
// tests/onyx2d-image-indexed.sh, which extracts the functions from
// Onyx2D/O2Image.m. Rows and palettes are allocated at their exact size, so
// that AddressSanitizer sees any access outside them.

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline
#define RI_ASSERT(x)
#define YES 1
#define NO 0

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
enum { kO2ColorSpaceModelRGB = 1 };

static size_t paletteHival;
static unsigned char *palette;

// Stands for the indexed space and its RGB base space.
@interface O2ColorSpace_indexed {
    Class isa;
}
+ (Class) class;
- (O2ColorSpace_indexed *) baseColorSpace;
- (int) type;
- (size_t) hival;
- (const unsigned char *) paletteBytes;
@end

@implementation O2ColorSpace_indexed
+ (Class) class {
    return self;
}
- (O2ColorSpace_indexed *) baseColorSpace {
    return self;
}
- (int) type {
    return kO2ColorSpaceModelRGB;
}
- (size_t) hival {
    return paletteHival;
}
- (const unsigned char *) paletteBytes {
    return palette;
}
@end

typedef O2ColorSpace_indexed *O2ColorSpaceRef;
typedef struct O2Image O2Image;
struct O2Image {
    size_t _width, _bytesPerRow, _bitsPerPixel;
    const void *_directBytes;
    size_t _directLength;
    O2ColorSpaceRef _colorSpace;
    O2argb8u *(*_read_argb8u)(O2Image *, int, int, O2argb8u *, int);
    int _isMask;
};

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

#include "indexed.inc"

enum { WIDTH = 9 };

// Reads every run of a row of WIDTH pixels, each pixel `bits` wide, high bits
// first. A palette of `entries` colours; larger indexes take the last one.
static int checkRead(O2ColorSpaceRef space, int bits, int entries) {
    size_t rowBytes = (WIDTH * bits + 7) / 8;
    uint8_t *row = calloc(1, rowBytes);
    int indexes[WIDTH];
    for (int x = 0; x < WIDTH; x++) {
        indexes[x] = (x * 7 + 3) % (1 << bits);
        row[x * bits / 8] |= indexes[x] << (8 - bits - x * bits % 8);
    }
    paletteHival = entries - 1;
    palette = malloc(entries * 3);
    for (int i = 0; i < entries * 3; i++)
        palette[i] = i;

    O2Image image = {WIDTH, rowBytes, bits, row, rowBytes, space, NULL};
    int ok = 1;
    for (int x = 0; x < WIDTH && ok; x++) {
        O2argb8u *span = malloc((WIDTH - x) * sizeof(*span));
        O2ImageRead_I8_to_argb8u(&image, x, 0, span, WIDTH - x);
        for (int i = 0; i < WIDTH - x && ok; i++) {
            int index = indexes[x + i] < entries ? indexes[x + i] : entries - 1;
            if (span[i].r != index * 3 || span[i].g != index * 3 + 1 || span[i].b != index * 3 + 2 || span[i].a != 255)
                ok = 0, printf("FAIL: %d bits, %d colours, x=%d: red %d, not %d\n", bits, entries, x + i, span[i].r,
                               index * 3);
        }
        free(span);
    }
    fflush(stdout);
    free(palette);
    free(row);
    return ok;
}

static int checkFormat(O2ColorSpaceRef space, size_t bitsPerComponent, size_t bitsPerPixel, int taken) {
    O2Image image = {0};
    if (initFunctionsForIndexedColorSpace(&image, bitsPerComponent, bitsPerPixel, space, 0) == taken)
        return 1;
    printf("FAIL: %zu bits a component and %zu a pixel %s\n", bitsPerComponent, bitsPerPixel,
           taken ? "refused" : "taken");
    return 0;
}

int main(void) {
    O2ColorSpaceRef space = (O2ColorSpaceRef) class_createInstance([O2ColorSpace_indexed class], 0);
    int ok = 1;
    for (int bits = 1; bits <= 8; bits *= 2) {
        ok &= checkRead(space, bits, 1 << bits);
        // Fewer colours than the indexes can name.
        ok &= checkRead(space, bits, 1);
        ok &= checkRead(space, bits, 2);
        ok &= checkFormat(space, bits, bits, 1);
    }
    static const int refused[][2] = {{8, 16}, {8, 4}, {4, 8}, {3, 3}, {16, 16}, {8, 32}, {0, 0}};
    for (size_t i = 0; i < sizeof(refused) / sizeof(refused[0]); i++)
        ok &= checkFormat(space, refused[i][0], refused[i][1], 0);
    free(space);
    if (!ok)
        return 1;
    printf("PASS: indexed pixels of 1 to 8 bits stay inside the row and the palette\n");
    return 0;
}
