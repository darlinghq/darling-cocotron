// Checks the spans O2Image's 2- and 4-bit gray readers write: the samples of the row, no more than the length asked
// for, nothing past the row, and for a row the data does not hold zeros, or 255 for an image mask, which paints
// nothing there on macOS (https://github.com/cristim/darling/actions/runs/51236326322). Run tests/onyx2d-image-small-gray-readers.sh, which
// extracts the functions from Onyx2D/O2Image.m. Spans and pixels have their exact size, so that AddressSanitizer
// sees any access outside them.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline

typedef long NSInteger;

typedef struct {
    uint8_t b, g, r, a;
} O2argb8u;

typedef struct {
    size_t _width, _bitsPerPixel, _bytesPerRow, _directLength;
    const void *_directBytes;
    int _isMask;
} O2Image;

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

#include "O2PixelSamples.h"
#include "readers.inc"

enum { WIDTH = 23, HEIGHT = 3, UNTOUCHED = 0x5A };

static int sample(int bits, int x, int y) {
    return (x * x + x / 3 + y * 5) & ((1 << bits) - 1);
}

static void check(O2Image *image, int x, int y, int length) {
    int bits = image->_bitsPerPixel;
    int hasRow = y * image->_bytesPerRow + (image->_width * bits + 7) / 8 <= image->_directLength;
    size_t entries = length > 0 ? length : 0;
    O2argb8u *span = malloc(entries * sizeof(*span));
    uint8_t *alpha = malloc(entries);
    memset(span, UNTOUCHED, entries * sizeof(*span));
    memset(alpha, UNTOUCHED, entries);

    // NULL says that the span, not some other pointer, holds the pixels.
    int ok = readSmallGray_argb8u(image, x, y, span, length) == NULL && readSmallGray_A8(image, x, y, alpha, length) == NULL;
    for (int i = 0; i < length; i++) {
        int column = x + i;
        int written = hasRow && column < (int) image->_width && (size_t) (column * bits / 8) < image->_bytesPerRow;
        int blank = image->_isMask ? 255 : 0;
        int gray = !hasRow ? blank : written ? sample(bits, column, y) * (bits == 2 ? 85 : 17) : UNTOUCHED;
        ok &= span[i].r == gray && span[i].g == gray && span[i].b == gray && alpha[i] == gray &&
              span[i].a == (!hasRow ? blank : written ? 255 : UNTOUCHED);
    }
    free(span);
    free(alpha);
    if (!ok) {
        printf("FAIL: %d bits, x=%d y=%d length=%d\n", bits, x, y, length);
        exit(1);
    }
}

int main(void) {
    for (int bits = 2; bits <= 4; bits += 2) {
        size_t rowBytes = (WIDTH * bits + 7) / 8;
        // The last row is one byte short.
        size_t size = HEIGHT * rowBytes - 1;
        uint8_t *pixels = calloc(1, size);
        for (int y = 0; y < HEIGHT; y++)
            for (int x = 0; x < WIDTH; x++)
                if (y * rowBytes + x * bits / 8 < size)
                    pixels[y * rowBytes + x * bits / 8] |= sample(bits, x, y) << (8 - bits - x * bits % 8);
        O2Image image = {WIDTH, bits, rowBytes, size, pixels};
        for (int y = 0; y < HEIGHT; y++)
            for (int x = 0; x <= WIDTH; x++)
                for (int length = -1; length <= WIDTH - x + 9; length++)
                    check(&image, x, y, length);
        check(&image, -5, 0, 0);

        O2Image mask = {WIDTH, bits, rowBytes, size, pixels, 1};
        for (int x = 0; x <= WIDTH; x++)
            check(&mask, x, HEIGHT - 1, WIDTH - x);

        // Fewer bytes a row than the width needs. No image is made so, but the readers still stop at that many. The data
        // holds the whole row: one that it holds only in part is missing.
        uint8_t *whole = malloc(rowBytes);
        memcpy(whole, pixels, rowBytes);
        O2Image narrow = {WIDTH, bits, 2, rowBytes, whole};
        for (int x = 0; x < WIDTH; x++)
            check(&narrow, x, 0, WIDTH);
        free(whole);
        free(pixels);
    }
    printf("PASS: 2- and 4-bit gray readers\n");
    return 0;
}
