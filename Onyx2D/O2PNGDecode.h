/* Copyright (C) 2026 Lubos Dolezel

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#ifndef O2_PNG_DECODE_H
#define O2_PNG_DECODE_H

#include <png.h>
#include <setjmp.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include "O2PixelSamples.h"

typedef struct {
    const uint8_t *data;
    size_t length;
} O2PNGInput;

typedef struct {
    uint8_t *pixels;
    uint8_t *profile;
    size_t profileLength;
    size_t rowBytes;
    unsigned width, height, depth, channels;
    bool gray, hasAlpha, premultiplied, legacyRGB, linearGray;
} O2PNGDecoded;

static void png_read_data(png_structp png, png_bytep dest, png_size_t length) {
    O2PNGInput *input = png_get_io_ptr(png);
    if (length > input->length)
        png_error(png, "read past the end of the data");
    memcpy(dest, input->data, length);
    input->data += length;
    input->length -= length;
}

static bool load_png_image(const uint8_t *buffer, size_t length, O2PNGDecoded *decoded) {
    O2PNGInput input = {buffer, length};
    png_structp png = png_create_read_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);
    if (png == NULL)
        return false;
    png_infop info = png_create_info_struct(png);
    if (info == NULL) {
        png_destroy_read_struct(&png, NULL, NULL);
        return false;
    }

    uint8_t *volatile pixels = NULL;
    png_bytepp volatile rows = NULL;
    bool success = false;
    jmp_buf *jump = png_set_longjmp_fn(png, ELFCALLS_STRIP(longjmp), sizeof(jmp_buf));
    if (jump == NULL || setjmp(*jump))
        goto done;

    png_set_read_fn(png, &input, ELFCALLS_STRIP(png_read_data));
    png_read_info(png, info);
    png_uint_32 width = png_get_image_width(png, info);
    png_uint_32 height = png_get_image_height(png, info);
    int depth = png_get_bit_depth(png, info);
    int color = png_get_color_type(png, info);
    bool gray = color == PNG_COLOR_TYPE_GRAY || color == PNG_COLOR_TYPE_GRAY_ALPHA;
    bool transparent = png_get_valid(png, info, PNG_INFO_tRNS) != 0;
    bool hasAlpha = transparent || (color & PNG_COLOR_MASK_ALPHA) != 0;
    bool legacyRGB = !gray && !transparent && (depth == 8 || color == PNG_COLOR_TYPE_PALETTE);

    if (color == PNG_COLOR_TYPE_PALETTE)
        png_set_palette_to_rgb(png);
    // QUIRK: packed gray expands to 8 bits, while 16-bit samples are exposed little-endian. The samples are not
    // scaled down to the significant bits of sBIT.
    // Evidence: black-box observation, macOS 10.14.4, 26.7.3 and 27.3. Test: onyx2d-image-depths.
    if (gray && depth < 8)
        png_set_expand_gray_1_2_4_to_8(png);
    if (transparent)
        png_set_tRNS_to_alpha(png);

    if (!gray && !hasAlpha && depth <= 8)
        png_set_filler(png, 255, PNG_FILLER_AFTER);

    png_set_interlace_handling(png);
    png_read_update_info(png, info);
    size_t rowBytes = png_get_rowbytes(png, info);
    unsigned channels = png_get_channels(png, info);
    depth = png_get_bit_depth(png, info);
    size_t pixelBytes = channels * (depth / 8);
    if (width == 0 || height == 0 || pixelBytes == 0 || width > INT_MAX || height > INT_MAX ||
        width > SIZE_MAX / pixelBytes || rowBytes != width * pixelBytes ||
        rowBytes > SIZE_MAX / height || SIZE_MAX / height < sizeof(*rows))
        goto done;
    pixels = png_get_interlace_type(png, info) == PNG_INTERLACE_NONE
            ? malloc(rowBytes * height) : calloc(height, rowBytes);
    rows = malloc((size_t) height * sizeof(*rows));
    if (pixels == NULL || rows == NULL)
        goto done;
    for (png_uint_32 y = 0; y < height; y++)
        rows[y] = pixels + y * rowBytes;
    png_read_image(png, rows);
    png_read_end(png, NULL);

    if (depth == 16) {
        uint8_t *end = pixels + rowBytes * height;
        for (uint8_t *p = pixels; p < end; p += 2) {
            uint8_t high = p[0];
            p[0] = p[1];
            p[1] = high;
        }
    }

    if (legacyRGB && hasAlpha) {
        uint8_t *end = pixels + rowBytes * height;
        for (uint8_t *p = pixels; p < end; p += 4) {
            unsigned alpha = p[3];
            if (alpha != 255) {
                p[0] = O2Premultiply8(p[0], alpha);
                p[1] = O2Premultiply8(p[1], alpha);
                p[2] = O2Premultiply8(p[2], alpha);
            }
        }
    }

    png_fixed_point gamma;
    decoded->linearGray = gray && !png_get_valid(png, info, PNG_INFO_sRGB) &&
                          png_get_gAMA_fixed(png, info, &gamma) && gamma == 100000;
    png_charp profileName;
    png_bytep profile;
    png_uint_32 profileLength;
    int compression;
    decoded->profile = NULL;
    decoded->profileLength = 0;
    if (png_get_iCCP(png, info, &profileName, &compression, &profile, &profileLength)) {
        decoded->profile = malloc(profileLength);
        if (decoded->profile != NULL) {
            memcpy(decoded->profile, profile, profileLength);
            decoded->profileLength = profileLength;
        }
    }

    decoded->pixels = pixels;
    decoded->width = width;
    decoded->height = height;
    decoded->depth = depth;
    decoded->channels = channels;
    decoded->rowBytes = rowBytes;
    decoded->gray = gray;
    decoded->hasAlpha = hasAlpha;
    decoded->premultiplied = legacyRGB && hasAlpha;
    decoded->legacyRGB = legacyRGB;
    success = true;

done:
    png_destroy_read_struct(&png, &info, NULL);
    free(rows);
    if (!success)
        free(pixels);
    return success;
}

#endif
