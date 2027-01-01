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

#include <stdio.h>
#include <inttypes.h>
#include <zlib.h>

#define ELFCALLS_STRIP(fn) (fn)
#include "../Onyx2D/O2PNGDecode.h"
#include "../Onyx2D/O2TIFFDecode.h"
#include "image-depth-fixtures.h"

#include <jpeglib.h>
#define ELFCALL(object, method) ((object)->method)
typedef bool BOOL;
#include "jpeg.inc"

typedef struct {
    const uint8_t *bytes;
    size_t length, position;
} TIFFInput;

static tmsize_t readTIFF(thandle_t handle, void *target, tmsize_t want) {
    TIFFInput *input = (TIFFInput *) handle;
    if (want < 0 || input->position > input->length)
        return 0;
    size_t size = input->length - input->position;
    if ((uintmax_t) want < size)
        size = want;
    memcpy(target, input->bytes + input->position, size);
    input->position += size;
    return size;
}

static tmsize_t noWrite(thandle_t handle, void *source, tmsize_t size) {
    (void) handle;
    (void) source;
    (void) size;
    return 0;
}

static toff_t seekTIFF(thandle_t handle, toff_t offset, int mode) {
    TIFFInput *input = (TIFFInput *) handle;
    if (mode == SEEK_CUR)
        offset += input->position;
    else if (mode == SEEK_END)
        offset += input->length;
    if (offset > input->length)
        return (toff_t) -1;
    return input->position = offset;
}

static toff_t sizeTIFF(thandle_t handle) {
    return ((TIFFInput *) handle)->length;
}

static int closeTIFF(thandle_t handle) {
    (void) handle;
    return 0;
}

static bool decodeTIFF(const uint8_t *data, size_t length, O2TIFFDecoded *image, const DepthFixture *spec) {
    TIFFInput input = {data, length, 0};
    TIFF *tif = TIFFClientOpen("fixture", "r", &input, readTIFF, noWrite, seekTIFF,
                              closeTIFF, sizeTIFF, NULL, NULL);
    if (tif == NULL)
        return false;
    uint32_t width = 0, height = 0;
    TIFFGetField(tif, TIFFTAG_IMAGEWIDTH, &width);
    TIFFGetField(tif, TIFFTAG_IMAGELENGTH, &height);
    // Fuzz these small samples within the memory budget of the host test.
    bool decoded = width != 0 && height != 0 && width <= 64 && height <= 64 && O2TIFFReadNative(tif, width, height, image);
    if (!decoded && spec && (spec->sourceDepth == 32 || (spec->model == 2 && spec->depth == 16))) {
        uint32_t fallback[fixtureWidth * fixtureHeight];
        bool rgba = width == fixtureWidth && height == fixtureHeight &&
                    TIFFReadRGBAImageOriented(tif, width, height, fallback, ORIENTATION_TOPLEFT, 1);
        uint8_t converted[fixtureWidth * fixtureHeight * 4];
        bool convertedOK = width == fixtureWidth && height == fixtureHeight &&
                           TIFFSetDirectory(tif, 0) && O2TIFFReadFallback(tif, width, height, converted);
        if (convertedOK && spec->model != 2)
            for (size_t i = 0; i < sizeof(spec->drawing); i++)
                if (abs((int) converted[i] - spec->drawing[i]) > 2)
                    convertedOK = false;
        printf("fallback %s: libtiff %s, explicit RGBA8 %s\n", spec->name,
               rgba ? "RGBA8" : "rejected", convertedOK ? "PASS" : "FAIL");
        if (!rgba && !convertedOK) {
            TIFFClose(tif);
            exit(1);
        }
    }
    TIFFClose(tif);
    return decoded;
}

static bool checkSpan(const DepthFixture *spec, const uint8_t *bytes, unsigned depth, unsigned bpp,
                      unsigned bitmap, unsigned model) {
    if (model == 2)
        return true;
    unsigned colors = model == 0 ? 1 : 3;
    unsigned stride = bpp / 8;
    unsigned alpha = bitmap & 31;
    for (unsigned x = 0; x < fixtureWidth; x++) {
        const uint8_t *pixel = bytes + x * stride;
        O2SampleRGBA8 rgba;
        if (depth == 16) {
            rgba = O2ReadInteger16Pixel8(pixel, colors, 1, 0, alpha == 1 || alpha == 3, alpha == 1);
        } else if (model == 0) {
            rgba.a = alpha ? pixel[1] : 255;
            rgba.r = pixel[0];
            if (alpha)
                rgba.r = O2ReadGrayAlpha8(rgba.r, rgba.a, alpha == 3);
            if (spec->flags & linearChunk)
                rgba.r = O2FloatTIFFTo8(rgba.r / 255.0f, true);
            rgba.g = rgba.b = rgba.r;
        } else {
            rgba.a = alpha == 1 || alpha == 3 ? pixel[3] : 255;
            rgba.r = alpha == 3 ? O2Premultiply8(pixel[0], rgba.a) : pixel[0];
            rgba.g = alpha == 3 ? O2Premultiply8(pixel[1], rgba.a) : pixel[1];
            rgba.b = alpha == 3 ? O2Premultiply8(pixel[2], rgba.a) : pixel[2];
        }
        uint8_t actual[] = {rgba.r, rgba.g, rgba.b, rgba.a};
        for (unsigned c = 0; c < 4; c++)
            if (abs((int) actual[c] - spec->drawing[4 * x + c]) > (model == 0 ? 2 : 1))
                return false;
    }
    return true;
}

static bool checkRows(const DepthFixture *spec, const uint8_t *bytes, unsigned depth, unsigned bpp,
                      size_t rowBytes, unsigned bitmap, unsigned model, bool legacy) {
    if (spec->format == pngFile && (spec->flags & paletteChunk) && !spec->hasAlpha) {
        static const uint8_t paletteRGBA[] = {
            10,11,12,255,37,38,39,255,19,20,21,255,49,50,51,255,31,32,33,255,
            13,14,15,255,43,44,45,255,25,26,27,255,55,56,57,255,34,35,36,255,
            16,17,18,255,46,47,48,255,28,29,30,255,10,11,12,255,40,41,42,255
        };
        return depth == 8 && bpp == 32 && rowBytes == 20 && bitmap == 0x4005 && model == 1 &&
               memcmp(paletteRGBA, bytes, sizeof(paletteRGBA)) == 0 && checkSpan(spec, bytes, depth, bpp, bitmap, model);
    }
    unsigned expectedBitmap = spec->bitmap;
    if (legacy)
        expectedBitmap = spec->hasAlpha ? 0x4001 : 0x4005;
    if (depth != spec->depth || bpp != spec->pixelBits || rowBytes != spec->rowBytes ||
        bitmap != expectedBitmap || model != spec->model)
        return false;

    uint8_t expected[120];
    size_t count = rowBytes * fixtureHeight;
    memcpy(expected, spec->rows, count);
    if (spec->whiteZero)
        for (size_t i = 0; i < count; i++)
            expected[i] ^= 255;
    if (legacy && spec->hasAlpha)
        for (size_t i = 0; i < count; i += 4)
            for (size_t c = 0; c < 3; c++)
                expected[i + c] = (expected[i + c] * expected[i + 3] + 127) / 255;
    return memcmp(expected, bytes, count) == 0 && checkSpan(spec, bytes, depth, bpp, bitmap, model);
}

static bool checkImage(const DepthFixture *spec, const uint8_t *data, size_t length, bool logFallback) {
    if (spec->format == pngFile) {
        O2PNGDecoded image;
        if (!load_png_image(data, length, &image))
            return false;
        unsigned bitmap = image.depth == 16 ? 0x1000 : 0;
        if (image.legacyRGB)
            bitmap |= 0x4000;
        bitmap |= image.hasAlpha ? (image.premultiplied ? 1 : 3) : (image.channels == 4 ? 5 : 0);
        bool match = image.width == fixtureWidth && image.height == fixtureHeight &&
                     image.linearGray == !!(spec->flags & linearChunk) &&
                     checkRows(spec, image.pixels, image.depth, image.depth * image.channels, image.rowBytes,
                               bitmap, image.gray ? 0 : 1, image.legacyRGB);
        free(image.pixels);
        free(image.profile);
        return match;
    }
    O2TIFFDecoded image;
    bool native = decodeTIFF(data, length, &image, logFallback ? spec : NULL);
    bool fallback = spec->sourceDepth == 32 || (spec->model == 2 && spec->depth == 16);
    if (native != !fallback) {
        if (native)
            free(image.pixels);
        return false;
    }
    if (fallback)
        return true;
    unsigned bitmap = (image.depth == 16 ? 0x1000 : 0) | image.alpha;
    unsigned model = image.photometric <= 1 ? 0 : (image.photometric == 5 ? 2 : 1);
    bool match = checkRows(spec, image.pixels, image.depth, image.depth * image.channels, image.rowBytes,
                           bitmap, model, false);
    free(image.pixels);
    return match;
}

static uint32_t randomState = 17299;

static uint32_t randomWord(void) {
    randomState ^= randomState << 13;
    randomState ^= randomState >> 17;
    randomState ^= randomState << 5;
    return randomState;
}

static bool testEncodings(const char *path) {
    unsigned cases = 0;
    const unsigned codecs[] = {COMPRESSION_NONE, COMPRESSION_PACKBITS, COMPRESSION_LZW, COMPRESSION_ADOBE_DEFLATE,
                                COMPRESSION_DEFLATE, COMPRESSION_LZMA, COMPRESSION_ZSTD};
    for (size_t codec = 0; codec < sizeof(codecs) / sizeof(*codecs); codec++) {
        if (!TIFFIsCODECConfigured(codecs[codec]))
            continue;
        for (unsigned mode = 0; mode < 16; mode++) {
            bool tile = (mode & 1) != 0, separate = (mode & 2) != 0, big = (mode & 4) != 0, gray = (mode & 8) != 0;
            uint32_t width = 17, height = 18;
            unsigned samples = gray ? 2 : 4, planes = separate ? samples : 1;
            unsigned channels = separate ? 1 : samples;
            TIFF *file = TIFFOpen(path, big ? "wb" : "wl");
            if (file == NULL)
                return false;
            uint16_t extra = EXTRASAMPLE_UNASSALPHA;
            TIFFSetField(file, TIFFTAG_IMAGEWIDTH, width);
            TIFFSetField(file, TIFFTAG_IMAGELENGTH, height);
            TIFFSetField(file, TIFFTAG_BITSPERSAMPLE, 16);
            TIFFSetField(file, TIFFTAG_SAMPLESPERPIXEL, samples);
            TIFFSetField(file, TIFFTAG_EXTRASAMPLES, 1, &extra);
            TIFFSetField(file, TIFFTAG_PHOTOMETRIC, gray ? PHOTOMETRIC_MINISBLACK : PHOTOMETRIC_RGB);
            TIFFSetField(file, TIFFTAG_PLANARCONFIG, separate ? PLANARCONFIG_SEPARATE : PLANARCONFIG_CONTIG);
            TIFFSetField(file, TIFFTAG_COMPRESSION, codecs[codec]);
            if (codecs[codec] != COMPRESSION_NONE && codecs[codec] != COMPRESSION_PACKBITS)
                TIFFSetField(file, TIFFTAG_PREDICTOR, PREDICTOR_HORIZONTAL);
            if (tile) {
                TIFFSetField(file, TIFFTAG_TILEWIDTH, 16);
                TIFFSetField(file, TIFFTAG_TILELENGTH, 16);
            } else {
                TIFFSetField(file, TIFFTAG_ROWSPERSTRIP, 7);
            }
            for (unsigned p = 0; p < planes; p++) {
                unsigned step = tile ? 16 : 1;
                for (unsigned y = 0; y < height; y += step)
                    for (unsigned x = 0; x < width; x += tile ? 16 : width) {
                        uint16_t data[16 * 17 * 4];
                        unsigned columns = tile ? 16 : width;
                        for (unsigned r = 0; r < step; r++)
                            for (unsigned c = 0; c < columns; c++)
                                for (unsigned k = 0; k < channels; k++)
                                    data[(r * columns + c) * channels + k] =
                                            (uint16_t) (((y + r) * width + x + c) * 131 + (p + k) * 2731);
                        if ((tile ? TIFFWriteTile(file, data, x, y, 0, p)
                                  : TIFFWriteScanline(file, data, y, p)) < 0) {
                            TIFFClose(file);
                            return false;
                        }
                    }
            }
            TIFFClose(file);

            file = TIFFOpen(path, "r");
            if (file == NULL)
                return false;
            O2TIFFDecoded image;
            bool ok = O2TIFFReadNative(file, width, height, &image);
            TIFFClose(file);
            if (!ok) {
                printf("FAIL TIFF codec %u mode %u\n", codecs[codec], mode);
                return false;
            }
            for (size_t pixel = 0; pixel < width * height; pixel++)
                for (unsigned k = 0; k < samples; k++)
                    if (O2ReadSample16(image.pixels + (pixel * samples + k) * 2, 1) != (uint16_t) (pixel * 131 + k * 2731))
                        ok = false;
            free(image.pixels);
            if (!ok) {
                printf("FAIL TIFF samples codec %u mode %u\n", codecs[codec], mode);
                return false;
            }
            cases++;
        }
    }
    printf("PASS %u TIFF combinations (compression, predictor, byte order, planar, strips/tiles, gray/RGB)\n", cases);
    return true;
}

static bool testPackedTIFF(const char *path) {
    unsigned cases = 0;
    const unsigned codecs[] = {COMPRESSION_NONE, COMPRESSION_PACKBITS, COMPRESSION_LZW,
                               COMPRESSION_ADOBE_DEFLATE, COMPRESSION_CCITTRLE,
                               COMPRESSION_CCITTFAX3, COMPRESSION_CCITTFAX4};
    for (size_t codec = 0; codec < sizeof(codecs) / sizeof(*codecs); codec++) {
        if (!TIFFIsCODECConfigured(codecs[codec]))
            continue;
        for (unsigned depth = 1; depth <= (codec < 4 ? 4u : 1u); depth *= 4) {
            for (unsigned order = 1; order <= 2; order++) {
                for (unsigned polarity = 0; polarity <= 1; polarity++) {
                    TIFF *file = TIFFOpen(path, "w");
                    if (file == NULL)
                        return false;
                    TIFFSetField(file, TIFFTAG_IMAGEWIDTH, 17);
                    TIFFSetField(file, TIFFTAG_IMAGELENGTH, 3);
                    TIFFSetField(file, TIFFTAG_BITSPERSAMPLE, depth);
                    TIFFSetField(file, TIFFTAG_SAMPLESPERPIXEL, 1);
                    TIFFSetField(file, TIFFTAG_PHOTOMETRIC, polarity);
                    TIFFSetField(file, TIFFTAG_PLANARCONFIG, PLANARCONFIG_CONTIG);
                    TIFFSetField(file, TIFFTAG_COMPRESSION, codecs[codec]);
                    TIFFSetField(file, TIFFTAG_FILLORDER, order);
                    TIFFSetField(file, TIFFTAG_ROWSPERSTRIP, 2);
                    bool ok = true;
                    for (unsigned y = 0; y < 3; y++) {
                        uint8_t bytes[9] = {0};
                        for (unsigned x = 0; x < 17; x++)
                            bytes[x * depth / 8] |= fixtureSample(y * 17 + x, depth) << (8 - depth - x * depth % 8);
                        ok = ok && TIFFWriteScanline(file, bytes, y, 0) >= 0;
                    }
                    TIFFClose(file);
                    if (!ok)
                        return false;
                    file = TIFFOpen(path, "r");
                    if (file == NULL)
                        return false;
                    O2TIFFDecoded image;
                    ok = O2TIFFReadNative(file, 17, 3, &image);
                    TIFFClose(file);
                    if (!ok)
                        return false;
                    for (unsigned i = 0; i < 17 * 3; i++) {
                        unsigned expected = fixtureSample(i, depth) * (depth == 1 ? 255 : 17);
                        ok = ok && image.pixels[i] == (polarity ? expected : 255 - expected);
                    }
                    free(image.pixels);
                    if (!ok) {
                        printf("FAIL packed TIFF codec %u, depth %u, fill order %u, polarity %u\n",
                               codecs[codec], depth, order, polarity);
                        return false;
                    }
                    cases++;
                }
            }
        }
    }
    printf("PASS %u packed TIFF combinations (compression, fill order, gray polarity)\n", cases);
    return true;
}

static bool testSamples(void) {
    static const uint8_t big[] = {0x13, 0x57, 0x80, 0x00, 0xf0, 0x43, 0x80, 0x01};
    static const uint8_t little[] = {0x57, 0x13, 0x00, 0x80, 0x43, 0xf0, 0x01, 0x80};
    uint8_t packed[8];
    O2PackStraightSamples(packed, little, 1, 16, 16, 3, 3, 1, 0, 1, 0, 1, 1, 0);
    if (memcmp(packed, big, sizeof(big)) != 0)
        return false;
    O2PackStraightSamples(packed, big, 1, 16, 8, 3, 3, 0, 0, 1, 0, 1, 1, 0);
    static const uint8_t reduced[] = {19, 128, 239, 128};
    if (memcmp(packed, reduced, sizeof(reduced)) != 0)
        return false;
    for (unsigned i = 0; i <= 65535; i++) {
        unsigned alpha = (i * 13) & 65535;
        unsigned reference = ((uint64_t) i * alpha * 255 + UINT64_C(2147418112)) / UINT64_C(4294836225);
        if (O2PremultipliedSample16To8(i, alpha) != reference)
            return false;
    }
    puts("PASS explicit byte orders, 16-bit reduction and premultiplication");
    return true;
}

static bool testPNGProfile(void) {
    DepthFixture spec = {.sourceDepth = 16, .colors = 1};
    uint8_t input[512], file[1024], profile[192] = {0}, chunk[512] = {'g', 'r', 'a', 'y', 0, 0};
    size_t inputLength = fixturePNG(input, &spec, 0);
    // ICC v4 monitor/gray/XYZ header, D50 illuminant, white point and gray curve.
    fixtureWord(profile, sizeof(profile), 4, 1);
    profile[8] = 4;
    memcpy(profile + 12, "mntrGRAYXYZ ", 12);
    memcpy(profile + 36, "acsp", 4);
    fixtureWord(profile + 68, 0xf6d6, 4, 1);
    fixtureWord(profile + 72, 0x10000, 4, 1);
    fixtureWord(profile + 76, 0xd32d, 4, 1);
    fixtureWord(profile + 128, 2, 4, 1);
    memcpy(profile + 132, "wtpt", 4);
    fixtureWord(profile + 136, 156, 4, 1);
    fixtureWord(profile + 140, 20, 4, 1);
    memcpy(profile + 144, "kTRC", 4);
    fixtureWord(profile + 148, 176, 4, 1);
    fixtureWord(profile + 152, 14, 4, 1);
    memcpy(profile + 156, "XYZ ", 4);
    memcpy(profile + 164, profile + 68, 12);
    memcpy(profile + 176, "curv", 4);
    fixtureWord(profile + 184, 1, 4, 1);
    fixtureWord(profile + 188, 563, 2, 1);
    uLongf compressed = sizeof(chunk) - 6;
    if (compress2(chunk + 6, &compressed, profile, sizeof(profile), Z_NO_COMPRESSION) != Z_OK)
        return false;
    const size_t ihdrEnd = 33;
    memcpy(file, input, ihdrEnd);
    size_t end = ihdrEnd + fixtureChunk(file + ihdrEnd, "iCCP", chunk, compressed + 6);
    memcpy(file + end, input + ihdrEnd, inputLength - ihdrEnd);
    O2PNGDecoded image;
    if (!load_png_image(file, inputLength - ihdrEnd + end, &image))
        return false;
    bool ok = image.gray && image.depth == 16 && image.profileLength == sizeof(profile) &&
              memcmp(image.profile, profile, sizeof(profile)) == 0;
    free(image.profile);
    free(image.pixels);
    if (ok)
        puts("PASS gray PNG embeds and extracts an ICC payload without changing depth");
    else
        puts("FAIL gray PNG ICC payload");
    return ok;
}

static bool testJPEG(void) {
    for (unsigned colors = 1; colors <= 3; colors += 2) {
        struct jpeg_compress_struct jpeg;
        struct jpeg_error_mgr errors;
        jpeg.err = jpeg_std_error(&errors);
        jpeg_create_compress(&jpeg);
        unsigned char *file = NULL;
        unsigned long bytes = 0;
        jpeg_mem_dest(&jpeg, &file, &bytes);
        jpeg.image_width = jpeg.image_height = 8;
        jpeg.input_components = colors;
        jpeg.in_color_space = colors == 1 ? JCS_GRAYSCALE : JCS_RGB;
        jpeg_set_defaults(&jpeg);
        jpeg_set_quality(&jpeg, 100, TRUE);
        jpeg_start_compress(&jpeg, TRUE);
        uint8_t input[24];
        memset(input, 123, sizeof(input));
        JSAMPROW row = input;
        while (jpeg.next_scanline < jpeg.image_height)
            jpeg_write_scanlines(&jpeg, &row, 1);
        jpeg_finish_compress(&jpeg);
        jpeg_destroy_compress(&jpeg);

        int width, height;
        BOOL gray;
        uint8_t *pixels = stbi_jpeg_load_from_memory(file, bytes, &width, &height, &gray);
        if (pixels == NULL || width != 8 || height != 8 || gray != (colors == 1)) {
            free(pixels);
            free(file);
            return false;
        }
        unsigned stride = gray ? 1 : 4;
        for (unsigned i = 0; i < 64 * stride; i++)
            if (pixels[i] != (stride == 4 && i % 4 == 3 ? 255 : 123)) {
                free(pixels);
                free(file);
                return false;
            }
        free(pixels);

        for (size_t cut = 0; cut < bytes; cut++) {
            pixels = stbi_jpeg_load_from_memory(file, cut, &width, &height, &gray);
            free(pixels);
        }
        free(file);
    }
    puts("PASS gray and color JPEG pixels and truncated prefixes");
    return true;
}

int main(int argc, char **argv) {
    if (argc != 2 && argc != 3)
        return 2;
    TIFFSetErrorHandler(NULL);
    TIFFSetWarningHandler(NULL);
    const size_t count = sizeof(depthFixtures) / sizeof(*depthFixtures);
    unsigned adam7 = 0;
    for (size_t i = 0; i < count; i++) {
        const DepthFixture *spec = depthFixtures + i;
        uint8_t buffer[512];
        size_t length = spec->format == pngFile ? fixturePNG(buffer, spec, 0) : fixtureTIFF(buffer, spec);
        if (!checkImage(spec, buffer, length, true)) {
            printf("FAIL generated %s\n", spec->name);
            return 1;
        }
        if (spec->format == pngFile) {
            length = fixturePNG(buffer, spec, 1);
            if (!checkImage(spec, buffer, length, false)) {
                printf("FAIL Adam7 %s\n", spec->name);
                return 1;
            }
            adam7++;
        }
        if (argc == 3) {
            char path[1024];
            unsigned char exact[4096];
            snprintf(path, sizeof(path), "%s/%s", argv[2], spec->name);
            FILE *input = fopen(path, "rb");
            if (input == NULL)
                return 1;
            length = fread(exact, 1, sizeof(exact), input);
            bool eof = feof(input);
            fclose(input);
            if (!eof || !checkImage(spec, exact, length, false)) {
                printf("FAIL supplied %s\n", spec->name);
                return 1;
            }
        }
    }
    DepthFixture trns = depthFixtures[0];
    for (size_t i = 0; i < count; i++)
        if (!strcmp(depthFixtures[i].name, "rgb8.png"))
            trns = depthFixtures[i];
    trns.flags = transparencyChunk;
    trns.bitmap = 3;
    trns.hasAlpha = 1;
    trns.rows[7] = 0;
    memset(trns.drawing + 4, 0, 4);
    uint8_t encoded[512];
    for (int interlaced = 0; interlaced < 2; interlaced++) {
        size_t length = fixturePNG(encoded, &trns, interlaced);
        if (!checkImage(&trns, encoded, length, false)) {
            puts("FAIL RGB8 tRNS");
            return 1;
        }
    }
    // The significant bits of sBIT do not change the samples.
    const char *names[] = {"g8.png", "ga8.png", "rgb8.png", "rgba8.png", "g16.png", "rgb16.png"};
    for (size_t n = 0; n < sizeof(names) / sizeof(*names); n++)
        for (size_t i = 0; i < count; i++)
            if (!strcmp(depthFixtures[i].name, names[n])) {
                DepthFixture spec = depthFixtures[i];
                spec.flags |= significantBitsChunk;
                size_t length = fixturePNG(encoded, &spec, 0);
                if (!checkImage(&spec, encoded, length, false)) {
                    printf("FAIL sBIT %s\n", names[n]);
                    return 1;
                }
            }
    printf("PASS layout, samples and row-0 spans for %zu generated fixtures, %u Adam7 variants, RGB8 tRNS, sBIT%s\n",
           count, adam7, argc == 3 ? ", and the supplied fixture directory" : "");
    if (!testSamples() || !testPNGProfile() || !testJPEG() || !testEncodings(argv[1]) || !testPackedTIFF(argv[1]))
        return 1;

    for (unsigned attempt = 0; attempt < 22000; attempt++) {
        const DepthFixture *spec = depthFixtures + randomWord() % count;
        uint8_t original[512];
        size_t length = spec->format == pngFile ? fixturePNG(original, spec, attempt & 1) : fixtureTIFF(original, spec);
        if (attempt % 3 == 0)
            length = randomWord() % length;
        uint8_t *buffer = malloc(length ? length : 1);
        memcpy(buffer, original, length);
        if (length)
            for (unsigned i = 0; i <= attempt % 4; i++)
                buffer[randomWord() % length] ^= (uint8_t) randomWord();
        if (spec->format == pngFile) {
            // Repair the IDAT CRC for some mutations to exercise the inflater.
            for (size_t j = 8; j + 12 <= length;) {
                uint32_t size = ((uint32_t) buffer[j] << 24) | ((uint32_t) buffer[j + 1] << 16) |
                                ((uint32_t) buffer[j + 2] << 8) | buffer[j + 3];
                if (size > length - j - 12)
                    break;
                if (attempt % 2 && memcmp(buffer + j + 4, "IDAT", 4) == 0)
                    fixtureWord(buffer + j + 8 + size, fixtureCRC(buffer + j + 4, size + 4), 4, 1);
                j += size + 12;
            }
            O2PNGDecoded image;
            if (load_png_image(buffer, length, &image)) {
                free(image.pixels);
                free(image.profile);
            }
        } else {
            O2TIFFDecoded image;
            if (decodeTIFF(buffer, length, &image, NULL))
                free(image.pixels);
        }
        free(buffer);
    }
    puts("PASS 22000 deterministic mutated or shortened PNG/TIFF inputs");
    return 0;
}
