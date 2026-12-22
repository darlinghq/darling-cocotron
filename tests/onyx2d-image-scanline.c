// Checks which row O2Image's scanlineAtY hands out for images of over 2^31
// bytes. Run tests/onyx2d-image-scanline.sh, which extracts the function from
// Onyx2D/O2Image.m. No pixels are allocated or read.

#include <limits.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#define ONYX2D_STATIC_INLINE static inline

typedef struct {
    const void *_directBytes;
    size_t _bytesPerRow;
    size_t _directLength;
    size_t _width;
    size_t _bitsPerPixel;
} O2Image;

static const void *directBytes(O2Image *self) {
    return self->_directBytes;
}

#include "scanline_at_y.inc"

// An address only; nothing is stored there.
#define BASE ((uintptr_t) 1 << 40)

static int checkPixels(size_t width, size_t bitsPerPixel, size_t bytesPerRow, size_t length, int y, int inside) {
    O2Image image = {(const void *) BASE, bytesPerRow, length, width, bitsPerPixel};
    uintptr_t expected = inside ? BASE + (size_t) y * bytesPerRow : 0;
    uintptr_t row = (uintptr_t) scanlineAtY(&image, y);
    if (row == expected)
        return 1;
    printf("FAIL: %zu bytes a row, %zu in all, y=%d: row at %td, expected %s\n",
           bytesPerRow, length, y, (ptrdiff_t) (row - BASE), inside ? "inside" : "NULL");
    return 0;
}

// Rows that the width fills with 32-bit pixels.
static int check(size_t bytesPerRow, size_t length, int y, int inside) {
    return checkPixels(bytesPerRow / 4, 32, bytesPerRow, length, y, inside);
}

int main(void) {
    static const size_t widths[] = {32768, 40000, 16};
    const int height = 32768;

    for (size_t i = 0; i < sizeof(widths) / sizeof(widths[0]); i++) {
        size_t bytesPerRow = widths[i] * 4, length = bytesPerRow * height;
        for (int y = 0; y < height; y++)
            if (!check(bytesPerRow, length, y, 1))
                return 1;
        const int outside[] = {-1, INT_MIN, height, INT_MAX};
        for (size_t j = 0; j < sizeof(outside) / sizeof(outside[0]); j++)
            if (!check(bytesPerRow, length, outside[j], 0))
                return 1;
    }
    // A last row that the data cuts short, and no data at all.
    if (!check(4, 11, 1, 1) || !check(4, 11, 2, 0) || !check(4, 0, 0, 0))
        return 1;
    // A last row without the padding holds all its pixels; one byte less does not.
    if (!checkPixels(8, 8, 32, 40, 1, 1) || !checkPixels(8, 8, 32, 39, 1, 0) || !checkPixels(9, 1, 4, 6, 1, 1) ||
        !checkPixels(9, 1, 4, 5, 1, 0))
        return 1;
    // A row whose offset wraps to nothing in 32 bits.
    if (!checkPixels(8, 8, 1020, 1020, 4210752, 0))
        return 1;
    printf("PASS: every row inside the data is returned, every other is NULL\n");
    return 0;
}
