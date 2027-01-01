// Checks the spans O2Image's edge-extending tile readers give for starts left
// of, inside and right of the image: every pixel is the nearest one of the
// nearest row. Run tests/onyx2d-image-edge-tile.sh, which extracts the
// functions from Onyx2D. Spans and pixels are allocated at their exact size,
// so that AddressSanitizer sees any access outside them.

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

typedef long NSInteger;
typedef double O2Float;

typedef struct {
    uint8_t b, g, r, a;
} O2argb8u;

typedef struct {
    float a, r, g, b;
} O2argb32f;

typedef struct O2Image O2Image;

struct O2Image {
    size_t _width, _height;
    const void *_directBytes;
    size_t _bytesPerRow;
    size_t _directLength;
    O2argb8u *(*_read_argb8u)(O2Image *, int, int, O2argb8u *, int);
    size_t _bitsPerPixel;
    int _isMask;
};

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

// The float spans come from the same readers; NULL says the span is filled.
static O2argb32f *O2Image_read_argb32f(O2Image *self, int x, int y, O2argb32f *span, int length) {
    O2argb8u bytes[64];
    for (int i = 0; i < length; i++)
        bytes[i] = (O2argb8u){0x5A, 0x5A, 0x5A, 0x5A};
    self->_read_argb8u(self, x, y, bytes, length);
    for (int i = 0; i < length; i++)
        span[i] = (O2argb32f){bytes[i].a, bytes[i].r, bytes[i].g, bytes[i].b};
    return NULL;
}

#include "edge_tile.inc"

enum { WIDTH = 16, HEIGHT = 3, SPAN = 24, UNTOUCHED = 0x5A };

static int gray8(int x, int y) {
    return 100 + x + 32 * y;
}

static int gray1(int x, int y) {
    // The last column differs from its neighbour in every row.
    return (x + y) % 2 ? 255 : 0;
}

static int nearest(int value, int count) {
    return value < 0 ? 0 : value >= count ? count - 1 : value;
}

static int check(O2Image *image, int (*gray)(int, int), int u, int v, int length) {
    O2argb8u *bytes = malloc(length * sizeof(*bytes));
    O2argb32f *floats = malloc(length * sizeof(*floats));
    memset(bytes, UNTOUCHED, length * sizeof(*bytes));
    for (int i = 0; i < length; i++)
        floats[i] = (O2argb32f){-1, -1, -1, -1};

    O2ImageReadTileSpanExtendEdge_largb8u_PRE(image, u, v, bytes, length);
    O2ImageReadTileSpanExtendEdge__largb32f_PRE(image, u, v, floats, length);

    int ok = 1;
    for (int i = 0; i < length && ok; i++) {
        int want = gray(nearest(u + i, WIDTH), nearest(v, HEIGHT));
        if (bytes[i].r != want || bytes[i].a != 255)
            ok = 0, printf("FAIL: bytes, width=%d u=%d v=%d length=%d, pixel %d is %d, not %d\n",
                           WIDTH, u, v, length, i, bytes[i].r, want);
        else if (floats[i].r != want || floats[i].a != 255)
            ok = 0, printf("FAIL: floats, width=%d u=%d v=%d length=%d, pixel %d is %g, not %d\n",
                           WIDTH, u, v, length, i, floats[i].r, want);
    }
    fflush(stdout);
    free(bytes);
    free(floats);
    return ok;
}

int main(void) {
    uint8_t *pixels8 = malloc(WIDTH * HEIGHT);
    uint8_t *pixels1 = calloc(HEIGHT, WIDTH / 8);
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++) {
            pixels8[y * WIDTH + x] = gray8(x, y);
            pixels1[y * (WIDTH / 8) + x / 8] |= (gray1(x, y) & 1) << (7 - x % 8);
        }

    O2Image image8 = {WIDTH, HEIGHT, pixels8, WIDTH, WIDTH * HEIGHT, O2ImageRead_G8_to_argb8u, 8};
    O2Image image1 = {WIDTH, HEIGHT, pixels1, WIDTH / 8, HEIGHT * (WIDTH / 8), O2ImageRead_G1_to_argb8u, 1};

    // Below zero, inside, at the width, just past it and far past it.
    static const int starts[] = {-1000, -SPAN, -3, -1,        0,         5,         WIDTH - 2,
                                 WIDTH - 1, WIDTH, WIDTH + 1, WIDTH + 2, WIDTH + 1000, 1 << 30};
    static const int rows[] = {-1000, -1, 0, 1, HEIGHT - 1, HEIGHT, HEIGHT + 1000};
    for (size_t s = 0; s < sizeof(starts) / sizeof(starts[0]); s++)
        for (size_t r = 0; r < sizeof(rows) / sizeof(rows[0]); r++)
            for (int length = 1; length <= SPAN; length++)
                if (!check(&image8, gray8, starts[s], rows[r], length) ||
                    !check(&image1, gray1, starts[s], rows[r], length))
                    return 1;

    free(pixels8);
    free(pixels1);
    printf("PASS: tile spans repeat the edge pixels outside the image\n");
    return 0;
}
