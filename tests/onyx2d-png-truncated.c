// Feeds truncated and oversized PNGs to Onyx2D's load_png_image on the host. Run
// tests/onyx2d-png-truncated.sh, which includes the decoder from
// Onyx2D/O2PNGDecode.h and builds this with AddressSanitizer.

#include <png.h>
#include <setjmp.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

#define NO false
#define NSLog(...) ((void) 0)
#define ELFCALLS_STRIP(fn) (fn)

#include "../Onyx2D/O2PNGDecode.h"

static size_t fake_rowbytes;

size_t __real_png_get_rowbytes(png_const_structrp png, png_const_inforp info);

size_t __wrap_png_get_rowbytes(png_const_structrp png, png_const_inforp info) {
    return fake_rowbytes != 0 ? fake_rowbytes : __real_png_get_rowbytes(png, info);
}

static bool decode(const unsigned char *bytes, size_t length) {
    O2PNGDecoded image;
    if (!load_png_image(bytes, length, &image))
        return false;
    free(image.pixels);
    free(image.profile);
    return true;
}

static void put32(unsigned char *p, uint32_t value) {
    for (int i = 0; i < 4; i++)
        p[i] = (unsigned char) (value >> (24 - 8 * i));
}

// Decodes an RGB PNG whose header declares width x height.
static bool decode_declared_size(uint32_t width, uint32_t height) {
    unsigned char pixel[3] = {0}, file[256];
    png_image image = {.version = PNG_IMAGE_VERSION, .width = 1, .height = 1,
                       .format = PNG_FORMAT_RGB};
    png_alloc_size_t size = sizeof(file);
    if (!png_image_write_to_memory(&image, file, &size, 0, pixel, 0, NULL))
        return false;
    // IHDR: type at 12, width at 16, height at 20, CRC at 29.
    put32(file + 16, width);
    put32(file + 20, height);
    put32(file + 29, (uint32_t) crc32(0, file + 12, 17));

    return decode(file, size);
}

int main(void) {
    unsigned char pixels[16 * 16 * 4];
    for (size_t i = 0; i < sizeof(pixels); i++)
        pixels[i] = (unsigned char) (i * 31);

    png_image image = {.version = PNG_IMAGE_VERSION, .width = 16, .height = 16,
                       .format = PNG_FORMAT_RGBA};
    unsigned char file[4096];
    png_alloc_size_t size = sizeof(file);
    if (!png_image_write_to_memory(&image, file, &size, 0, pixels, 0, NULL)) {
        printf("FAIL: cannot write the PNG\n");
        return 1;
    }

    // Each prefix gets its own allocation so that ASan sees any over-read.
    for (size_t length = 0; length <= size; length++) {
        unsigned char *copy = malloc(length);
        memcpy(copy, file, length);
        bool decoded = decode(copy, length);
        free(copy);
        if (decoded != (length == size)) {
            printf("FAIL: %zu of %zu bytes decoded=%d\n", length, (size_t) size, decoded);
            return 1;
        }
    }
    printf("PASS: %zu truncated prefixes rejected, the whole PNG decodes\n", (size_t) size);

    // 4 bytes a pixel make these 2^32 and 2^32 + 2^17 bytes: 0 and 131072 in 32 bits.
    // The script caps one allocation at 1 GiB, so both allocations must fail.
    if (decode_declared_size(32768, 32768) || decode_declared_size(32769, 32768)) {
        printf("FAIL: a size over 32 bits was truncated\n");
        return 1;
    }
    printf("PASS: sizes over 32 bits are not truncated: the allocation fails cleanly under the test's 1 GiB cap\n");

    // 4 rows of 2^62 bytes do not fit in 64 bits either.
    fake_rowbytes = (size_t) 1 << 62;
    if (decode_declared_size(4, 4)) {
        printf("FAIL: a size over 64 bits was accepted\n");
        return 1;
    }
    fake_rowbytes = 0;
    printf("PASS: a size over 64 bits is refused\n");
    return 0;
}
