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

#ifndef O2_TIFF_DECODE_H
#define O2_TIFF_DECODE_H

#include <tiffio.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <math.h>
#include "O2PixelSamples.h"

// The alpha values match O2ImageAlphaInfo.
enum {
    O2TIFFAlphaNone = 0,
    O2TIFFAlphaAssociated = 1,
    O2TIFFAlphaStraight = 3,
};

typedef struct {
    uint8_t *pixels;
    size_t rowBytes;
    unsigned depth, channels, alpha;
    uint16_t photometric;
} O2TIFFDecoded;

/* Darwin arm64 and the host have different variadic calling conventions. */
// A libtiff built as Mach-O for arm64 (DARLING_NATIVE_MACHO) reads them from the stack, as the plain call passes them.
#if defined(DARLING) && defined(__arm64__) && !defined(DARLING_NATIVE_MACHO)
#define O2TIFFDefaultShort(t, tag, v) ((int (*)(TIFF *, uint32_t, uint16_t *)) TIFFGetFieldDefaulted)(t, tag, v)
#define O2TIFFGetLong(t, tag, v) ((int (*)(TIFF *, uint32_t, uint32_t *)) TIFFGetField)(t, tag, v)
#define O2TIFFGetShort(t, tag, v) ((int (*)(TIFF *, uint32_t, uint16_t *)) TIFFGetField)(t, tag, v)
#define O2TIFFGetExtras(t, n, v) ((int (*)(TIFF *, uint32_t, uint16_t *, uint16_t **)) TIFFGetField)(t, TIFFTAG_EXTRASAMPLES, n, v)
#else
#define O2TIFFDefaultShort(t, tag, v) TIFFGetFieldDefaulted(t, tag, v)
#define O2TIFFGetLong(t, tag, v) TIFFGetField(t, tag, v)
#define O2TIFFGetShort(t, tag, v) TIFFGetField(t, tag, v)
#define O2TIFFGetExtras(t, n, v) TIFFGetField(t, TIFFTAG_EXTRASAMPLES, n, v)
#endif

/* The byte order of the wide samples that libtiff returns: its own. That is not ours in a program of another byte
   order, whose calls are bridged to the host's library, so it is found from what libtiff did with the file's order. */
static bool O2TIFFLittleEndianSamples(TIFF *tif) {
    return (TIFFIsBigEndian(tif) != 0) == (TIFFIsByteSwapped(tif) != 0);
}

/* Wide samples become little-endian. Packed bits are MSB first. */
static void O2TIFFCopySamples(uint8_t *out, const uint8_t *in, size_t width,
                              unsigned depth, unsigned plane, unsigned readChannels, bool little,
                              const O2TIFFDecoded *layout) {
    unsigned writeChannels = layout->channels;
    if (depth == 32) {
        for (size_t x = 0; x < width; x++, out += writeChannels * 4)
            for (unsigned c = 0; c < readChannels; c++, in += 4)
                for (unsigned i = 0; i < 4; i++)
                    out[(c + plane) * 4 + i] = in[little ? i : 3 - i];
    } else if (depth == 16) {
        for (size_t x = 0; x < width; x++, out += writeChannels * 2) {
            for (unsigned c = 0; c < readChannels; c++, in += 2)
                O2WriteSample16LE(out + (c + plane) * 2, O2ReadSample16(in, little));
        }
    } else if (depth != 8) {
        for (size_t x = 0; x < width; x++)
            out[x] = O2UnpackGraySample(in, x, depth);
    } else if (writeChannels == readChannels) {
        memcpy(out, in, width * readChannels);
    } else {
        for (size_t x = 0; x < width; x++, out += writeChannels, in += readChannels)
            memcpy(out + plane, in, readChannels);
    }
}

static bool O2TIFFReadSamples(TIFF *tif, uint32_t width, uint32_t height, O2TIFFDecoded *layout,
                               bool fallback) {
    uint16_t depth, samples, planar, format, photometric, extraCount = 0, *extras = NULL;
    if (!O2TIFFDefaultShort(tif, TIFFTAG_BITSPERSAMPLE, &depth) ||
        !O2TIFFDefaultShort(tif, TIFFTAG_SAMPLESPERPIXEL, &samples) ||
        !O2TIFFDefaultShort(tif, TIFFTAG_PLANARCONFIG, &planar) ||
        !O2TIFFDefaultShort(tif, TIFFTAG_SAMPLEFORMAT, &format) ||
        !O2TIFFGetShort(tif, TIFFTAG_PHOTOMETRIC, &photometric) ||
        (planar != PLANARCONFIG_CONTIG && planar != PLANARCONFIG_SEPARATE))
        return false;
    O2TIFFGetExtras(tif, &extraCount, &extras);

    unsigned colors;
    switch (photometric) {
    case PHOTOMETRIC_MINISBLACK:
    case PHOTOMETRIC_MINISWHITE:
        colors = 1;
        break;
    case PHOTOMETRIC_RGB:
        colors = 3;
        break;
    case PHOTOMETRIC_SEPARATED: {
        uint16_t inkSet;
        if (!O2TIFFDefaultShort(tif, TIFFTAG_INKSET, &inkSet) || inkSet != INKSET_CMYK)
            return false;
        colors = 4;
        break;
    }
    default:
        return false;
    }
    if (fallback) {
        if (samples != colors ||
            !((format == SAMPLEFORMAT_IEEEFP && depth == 32 && colors != 4) ||
              (format == SAMPLEFORMAT_UINT && depth == 16 && colors == 4)))
            return false;
    } else {
        if (format != SAMPLEFORMAT_UINT || samples < colors || samples > colors + (colors != 4) ||
            (colors == 4 && depth != 8) ||
            (depth != 8 && depth != 16 && !(samples == 1 && (depth == 1 || depth == 4))))
            return false;
    }

    bool alpha = samples > colors;
    if (extraCount != alpha || (alpha && (extras == NULL || extras[0] > EXTRASAMPLE_UNASSALPHA)))
        return false;
    // QUIRK: an explicitly unspecified extra sample is straight alpha. Packed gray expands to 8 bits, RGB8 stays at
    // three samples (macOS 26 and later pad it to four). 16-bit integer samples are exposed little-endian.
    // Evidence: black-box observation, macOS 10.14.4, 26.7.3 and 27.3.
    // Tests: onyx2d-image-depths, coregraphics-image-source-depths.
    layout->alpha = alpha ? (extras[0] == EXTRASAMPLE_ASSOCALPHA ? O2TIFFAlphaAssociated : O2TIFFAlphaStraight)
                          : O2TIFFAlphaNone;
    layout->depth = depth < 8 ? 8 : depth;
    layout->channels = samples;
    layout->photometric = photometric;
    size_t pixelBytes = layout->channels * (layout->depth / 8);
    if (width == 0 || height == 0 || width > INT_MAX || height > INT_MAX ||
        width > SIZE_MAX / pixelBytes / height)
        return false;
    layout->rowBytes = width * pixelBytes;

    uint32_t blockWidth = width, blockHeight;
    bool tiled = TIFFIsTiled(tif) != 0;
    uint64_t inputRow;
    if (tiled) {
        if (!O2TIFFGetLong(tif, TIFFTAG_TILEWIDTH, &blockWidth) ||
            !O2TIFFGetLong(tif, TIFFTAG_TILELENGTH, &blockHeight))
            return false;
        inputRow = TIFFTileRowSize64(tif);
    } else {
#if defined(DARLING) && defined(__arm64__) && !defined(DARLING_NATIVE_MACHO)
        if (!((int (*)(TIFF *, uint32_t, uint32_t *)) TIFFGetFieldDefaulted)(tif, TIFFTAG_ROWSPERSTRIP, &blockHeight))
#else
        if (!TIFFGetFieldDefaulted(tif, TIFFTAG_ROWSPERSTRIP, &blockHeight))
#endif
            return false;
        if (blockHeight > height)
            blockHeight = height;
        inputRow = TIFFScanlineSize64(tif);
    }

    unsigned planes = planar == PLANARCONFIG_SEPARATE ? samples : 1;
    unsigned readChannels = planar == PLANARCONFIG_SEPARATE ? 1 : samples;
    uint64_t expectedRow = ((uint64_t) blockWidth * readChannels * depth + 7) / 8;
    if (blockWidth == 0 || blockHeight == 0 || inputRow != expectedRow ||
        inputRow > SIZE_MAX / blockHeight || inputRow > TIFF_TMSIZE_T_MAX / blockHeight)
        return false;
    size_t blockBytes = (size_t) inputRow * blockHeight;
    uint8_t *block = malloc(blockBytes);
    uint8_t *pixels = malloc(layout->rowBytes * height);
    bool complete = false, little = O2TIFFLittleEndianSamples(tif);
    if (block == NULL || pixels == NULL)
        goto done;

    for (unsigned plane = 0; plane < planes; plane++) {
        for (uint32_t y = 0; y < height;) {
            uint32_t rows = blockHeight < height - y ? blockHeight : height - y;
            for (uint32_t x = 0; x < width;) {
                uint32_t columns = blockWidth < width - x ? blockWidth : width - x;
                tmsize_t read;
                if (tiled)
                    read = TIFFReadEncodedTile(tif, TIFFComputeTile(tif, x, y, 0, plane), block, (tmsize_t) blockBytes);
                else
                    read = TIFFReadEncodedStrip(tif, TIFFComputeStrip(tif, y, plane), block, (tmsize_t) (inputRow * rows));
                if (read < 0 || (uint64_t) read < inputRow * rows)
                    goto done;
                for (uint32_t row = 0; row < rows; row++)
                    O2TIFFCopySamples(pixels + (y + row) * layout->rowBytes + x * pixelBytes,
                                      block + row * (size_t) inputRow, columns, depth, plane, readChannels,
                                      little, layout);
                x += columns;
            }
            y += rows;
        }
    }

    if (!fallback && photometric == PHOTOMETRIC_MINISWHITE) {
        // Use black-is-zero samples throughout the renderer and encoders.
        for (size_t i = 0; i < layout->rowBytes * height; i += pixelBytes) {
            uint8_t *p = pixels + i;
            unsigned white = layout->alpha == O2TIFFAlphaAssociated ? (depth == 16 ? O2ReadSample16(p + 2, 1) : p[1])
                                                : (depth == 16 ? 65535 : 255);
            unsigned value = depth == 16 ? O2ReadSample16(p, 1) : p[0];
            value = value < white ? white - value : 0;
            if (depth == 16)
                O2WriteSample16LE(p, value);
            else
                p[0] = value;
        }
    }
    layout->pixels = pixels;
    complete = true;

done:
    free(block);
    if (!complete)
        free(pixels);
    return complete;
}

static bool O2TIFFReadNative(TIFF *tif, uint32_t width, uint32_t height, O2TIFFDecoded *layout) {
    return O2TIFFReadSamples(tif, width, height, layout, false);
}

static uint8_t O2FloatTIFFTo8(float value, bool linear) {
    if (!(value > 0))
        return 0;
    if (value >= 1)
        return 255;
    if (linear)
        value = value <= 0.0031308f ? value * 12.92f : 1.055f * powf(value, 1.0f / 2.4f) - 0.055f;
    return (uint8_t) (value * 255 + 0.5f);
}

/* Some libtiff versions cannot make an RGBA raster for these sample formats. */
static bool O2TIFFReadFallback(TIFF *tif, uint32_t width, uint32_t height, uint8_t *rgba) {
    O2TIFFDecoded raw;
    if (!O2TIFFReadSamples(tif, width, height, &raw, true))
        return false;
    size_t count = (size_t) width * height;
    if (raw.photometric == PHOTOMETRIC_SEPARATED) {
        for (size_t i = 0; i < count; i++) {
            const uint8_t *pixel = raw.pixels + i * 8;
            unsigned black = 65535 - O2ReadSample16(pixel + 6, 1);
            for (unsigned c = 0; c < 3; c++)
                rgba[i * 4 + c] = O2PremultipliedSample16To8(65535 - O2ReadSample16(pixel + c * 2, 1), black);
            rgba[i * 4 + 3] = 255;
        }
    } else {
        // QUIRK: unprofiled RGB float TIFF draws as linear RGB, and float gray as gamma 2.2 gray.
        // Evidence: black-box observation, macOS 27.3. Test: onyx2d-image-depths.
        for (size_t i = 0; i < count; i++) {
            const uint8_t *pixel = raw.pixels + i * raw.channels * 4;
            for (unsigned c = 0; c < 3; c++) {
                const uint8_t *sample = pixel + (raw.channels == 1 ? 0 : c * 4);
                uint32_t bits = ((uint32_t) O2ReadSample16(sample + 2, 1) << 16) | O2ReadSample16(sample, 1);
                float value;
                memcpy(&value, &bits, sizeof(value));
                if (raw.photometric == PHOTOMETRIC_MINISWHITE)
                    value = 1 - value;
                rgba[i * 4 + c] = O2FloatTIFFTo8(value, raw.channels == 3);
            }
            rgba[i * 4 + 3] = 255;
        }
    }
    free(raw.pixels);
    return true;
}

#endif
