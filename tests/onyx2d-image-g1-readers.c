// Checks the spans O2Image's 1-bit gray readers write: no more than the length
// asked for, nothing past the end of the row or of its bytes, and zeros for a
// row the data does not hold. Run tests/onyx2d-image-g1-readers.sh, which extracts the
// functions from Onyx2D/O2Image.m. Spans and pixels are allocated at their
// exact size, so that AddressSanitizer sees any access outside them.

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
    size_t _width;
    const void *_directBytes;
    size_t _bytesPerRow;
    size_t _directLength;
    size_t _bitsPerPixel;
    int _isMask;
} O2Image;

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

#include "g1_readers.inc"

typedef O2argb8u *(*ReadARGB)(O2Image *, int, int, O2argb8u *, int);
typedef uint8_t *(*ReadA8)(O2Image *, int, int, uint8_t *, int);

// Neither the width nor the rows end on a byte or repeat every eight pixels.
enum { WIDTH = 71, HEIGHT = 3, ROW_BYTES = 9, UNTOUCHED = 0x5A };

static int bit(int x, int y) {
    return (x * x + x / 3 + y * 2) % 5 < 2;
}

static int check(O2Image *image, int x, int y, int length, int hasRow) {
    size_t entries = length > 0 ? length : 1;
    O2argb8u *span = malloc(entries * sizeof(*span));
    uint8_t *alpha = malloc(entries);
    memset(span, UNTOUCHED, entries * sizeof(*span));
    memset(alpha, UNTOUCHED, entries);

    // NULL says that the span, not some other pointer, holds the pixels.
    int ok = ((ReadARGB) O2ImageRead_G1_to_argb8u)(image, x, y, span, length) == NULL;
    ok &= ((ReadA8) O2ImageRead_G1_to_A8)(image, x, y, alpha, length) == NULL;

    for (int i = 0; i < (int) entries; i++) {
        int written = hasRow && i < length && x + i < (int) image->_width &&
                      (size_t) (x + i) / 8 < image->_bytesPerRow;
        int zeroed = !hasRow && i < length;
        int gray = written ? (bit(x + i, y) ? 255 : 0) : zeroed ? 0 : UNTOUCHED;
        int opaque = written ? 255 : zeroed ? 0 : UNTOUCHED;
        ok &= span[i].r == gray && span[i].g == gray && span[i].b == gray &&
              span[i].a == opaque && alpha[i] == gray;
    }
    if (!ok) {
        printf("FAIL: x=%d y=%d length=%d\n", x, y, length);
        fflush(stdout);
    }
    free(span);
    free(alpha);
    return ok;
}

int main(void) {
    uint8_t *pixels = calloc(HEIGHT, ROW_BYTES);
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++)
            pixels[y * ROW_BYTES + x / 8] |= bit(x, y) << (7 - x % 8);

    // Every start in the row and every length, up to past the row end. A
    // negative length writes nothing either.
    O2Image image = {WIDTH, pixels, ROW_BYTES, HEIGHT * ROW_BYTES, 1};
    for (int y = 0; y < HEIGHT; y++)
        for (int x = 0; x < WIDTH; x++)
            for (int length = -1; length <= WIDTH - x + 9; length++)
                if (!check(&image, x, y, length, 1))
                    return 1;

    // The edge-extending tile reader can ask for no pixels left of the image,
    // or right of it.
    static const int outside[] = {-100, -9, -1, WIDTH, WIDTH + 1, WIDTH + 100};
    for (size_t i = 0; i < sizeof(outside) / sizeof(outside[0]); i++)
        for (int length = 0; length <= (outside[i] < 0 ? 0 : 4); length++)
            if (!check(&image, outside[i], 0, length, 1))
                return 1;

    // Rows of fewer bytes than the width needs, down to none.
    for (size_t rowBytes = 0; rowBytes <= 2; rowBytes++) {
        // The data holds all 64 pixels; only bytesPerRow is short.
        uint8_t *bytes = malloc(8);
        memcpy(bytes, pixels, 8);
        O2Image narrow = {64, bytes, rowBytes, 8, 1};
        for (int x = 0; x < 64; x++)
            for (int length = 0; length <= 20; length++)
                if (!check(&narrow, x, 0, length, 1))
                    return 1;
        free(bytes);
    }

    // Data that ends one byte short of the last row, and a row below the image.
    uint8_t *cut = malloc(HEIGHT * ROW_BYTES - 1);
    memcpy(cut, pixels, HEIGHT * ROW_BYTES - 1);
    O2Image truncated = {WIDTH, cut, ROW_BYTES, HEIGHT * ROW_BYTES - 1, 1};
    if (!check(&truncated, 0, HEIGHT - 2, 4, 1) || !check(&truncated, 0, HEIGHT - 1, 4, 0) ||
        !check(&truncated, 13, HEIGHT - 1, 4, 0) || !check(&truncated, 13, HEIGHT, 4, 0))
        return 1;

    free(cut);
    free(pixels);
    printf("PASS: 1-bit readers keep to the span, the row and the data\n");
    return 0;
}
