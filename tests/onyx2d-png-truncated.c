// Feeds truncated PNGs to Onyx2D's load_png_image on the host. Run
// tests/onyx2d-png-truncated.sh, which extracts the libpng decoder from
// Onyx2D/O2ImageSource_PNG.m and builds this with AddressSanitizer.

#include <png.h>
#include <setjmp.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define NO false
#define NSLog(...) ((void) 0)
#define ELFCALLS_STRIP(fn) (fn)

#include "load_png_image.inc"

static bool decode(const unsigned char *bytes, size_t length) {
    int width, height, comp;
    void *pixels = NULL;
    bool decoded = load_png_image(bytes, (int) length, &width, &height, &comp, &pixels);
    free(pixels);
    return decoded;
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
    return 0;
}
