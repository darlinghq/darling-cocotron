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

#ifndef O2_PIXEL_SAMPLES_H
#define O2_PIXEL_SAMPLES_H

#include <stdint.h>
#include <stddef.h>

static inline unsigned O2ReadSample16(const uint8_t *sample, int littleEndian) {
    return littleEndian ? ((unsigned) sample[1] << 8) | sample[0]
                        : ((unsigned) sample[0] << 8) | sample[1];
}

static inline void O2WriteSample16BE(uint8_t *sample, unsigned value) {
    sample[0] = value >> 8;
    sample[1] = value;
}

static inline void O2WriteSample16LE(uint8_t *sample, unsigned value) {
    sample[0] = value;
    sample[1] = value >> 8;
}

static inline unsigned O2UnpackGraySample(const uint8_t *row, size_t x, unsigned depth) {
    unsigned mask = (1u << depth) - 1;
    return ((row[x / (8 / depth)] >> (8 - depth * (1 + x % (8 / depth)))) & mask) * (255 / mask);
}

static inline unsigned O2Premultiply8(unsigned component, unsigned alpha) {
    return (component * alpha + 127) / 255;
}

static inline unsigned O2UnpremultiplySample(unsigned component, unsigned alpha, unsigned max) {
    if (alpha == 0)
        return 0;
    if (component >= alpha)
        return max;
    return (component * max + alpha / 2) / alpha;
}

static inline unsigned O2Sample16To8(unsigned component) {
    return (component * 255 + 32895) >> 16; // component / 257, rounded
}

static inline unsigned O2PremultipliedSample16To8(unsigned component, unsigned alpha) {
    const uint32_t denominator = 65535u * 257u;
    return ((uint64_t) component * alpha + denominator / 2) / denominator;
}

typedef struct {
    uint8_t r, g, b, a;
} O2SampleRGBA8;

// QUIRK: drawing associated gray clips gray samples above alpha.
// Evidence: black-box observation, macOS 27.3. Test: onyx2d-image-depths.
static inline O2SampleRGBA8 O2ReadInteger16Pixel8(const uint8_t *pixel, unsigned colors, int little,
                                                 int alphaFirst, int hasAlpha, int premultiplied) {
    unsigned alpha = hasAlpha ? O2ReadSample16(pixel + (alphaFirst ? 0 : colors * 2), little) : 65535;
    const uint8_t *samples = pixel + (alphaFirst ? 2 : 0);
    unsigned rgb[3];
    for (unsigned c = 0; c < colors; c++) {
        unsigned sample = O2ReadSample16(samples + c * 2, little);
        if (premultiplied && colors == 1 && sample > alpha)
            sample = alpha;
        rgb[c] = premultiplied || alpha == 65535 ? O2Sample16To8(sample)
                                                : O2PremultipliedSample16To8(sample, alpha);
    }
    O2SampleRGBA8 result = {rgb[0], rgb[colors == 1 ? 0 : 1], rgb[colors == 1 ? 0 : 2], O2Sample16To8(alpha)};
    return result;
}

static inline unsigned O2ReadGrayAlpha8(unsigned gray, unsigned alpha, int straight) {
    return straight ? O2Premultiply8(gray, alpha) : (gray < alpha ? gray : alpha);
}

/* Pack one validated row. Sixteen-bit output uses the PNG and PDF byte order. */
static inline void O2PackStraightSamples(uint8_t *out, const uint8_t *in, size_t width,
                                         unsigned depth, unsigned outDepth, unsigned colors, unsigned outColors,
                                         int little, int reverse, int hasExtra, int alphaFirst,
                                         int hasAlpha, int outAlpha, int premultiplied) {
    unsigned step = depth / 8;
    unsigned max = depth == 16 ? 65535 : 255;
    unsigned stride = (colors + hasExtra) * step;
    unsigned offset = alphaFirst * step;
    unsigned alphaOffset = alphaFirst ? 0 : colors * step;
    for (size_t x = 0; x < width; x++, in += stride) {
        unsigned alpha = max;
        if (hasAlpha)
            alpha = step == 2 ? O2ReadSample16(in + alphaOffset, little) : in[alphaOffset];
        for (unsigned c = 0; c < outColors + outAlpha; c++) {
            unsigned sample = alpha;
            if (c < outColors) {
                unsigned source = colors == 1 ? 0 : (reverse ? colors - 1 - c : c);
                const uint8_t *value = in + offset + source * step;
                sample = step == 2 ? O2ReadSample16(value, little) : value[0];
                if (premultiplied)
                    sample = O2UnpremultiplySample(sample, alpha, max);
            }
            if (outDepth == 16) {
                O2WriteSample16BE(out, sample);
                out += 2;
            } else {
                *out++ = depth == 16 ? O2Sample16To8(sample) : sample;
            }
        }
    }
}

#endif
