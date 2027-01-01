// Copyright (C) 2026 Lubos Dolezel
#import <Onyx2D/O2EncoderPixels.h>
#import <Onyx2D/O2argb8u.h>

#include "O2PixelSamples.h"
#include <limits.h>
#include <string.h>

static bool copyEncoderSamples(O2ImageRef image, unsigned maxDepth, bool forceRGBA, bool padRows, bool keepPremultiplied,
                               O2EncoderSamples *samples) {
    size_t width = O2ImageGetWidth(image), height = O2ImageGetHeight(image);
    if (width == 0 || height == 0 || width > INT_MAX || height > INT_MAX)
        return false;

    O2ColorSpaceRef space = O2ImageGetColorSpace(image);
    O2ColorSpaceModel model = space != NULL ? O2ColorSpaceGetModel(space) : (O2ColorSpaceModel) -1;
    O2BitmapInfo info = O2ImageGetBitmapInfo(image);
    O2BitmapInfo alpha = info & kO2BitmapAlphaInfoMask;
    bool hasAlpha = alpha != kO2ImageAlphaNone && alpha != kO2ImageAlphaNoneSkipFirst &&
                    alpha != kO2ImageAlphaNoneSkipLast;
    bool extra = alpha != kO2ImageAlphaNone;
    bool first = alpha == kO2ImageAlphaPremultipliedFirst || alpha == kO2ImageAlphaFirst ||
                 alpha == kO2ImageAlphaNoneSkipFirst;
    bool premultiplied = alpha == kO2ImageAlphaPremultipliedFirst || alpha == kO2ImageAlphaPremultipliedLast;
    unsigned depth = O2ImageGetBitsPerComponent(image);
    unsigned colors = model == kO2ColorSpaceModelMonochrome ? 1 : 3;
    bool direct = (model == kO2ColorSpaceModelMonochrome || model == kO2ColorSpaceModelRGB) &&
                  (depth == 8 || depth == 16) && (info & kO2BitmapFloatComponents) == 0 &&
                  alpha <= kO2ImageAlphaNoneSkipFirst &&
                  O2ImageGetBitsPerPixel(image) == depth * (colors + extra);

    // The span readers give premultiplied colors whatever the image has.
    bool outPremultiplied = keepPremultiplied && hasAlpha && (premultiplied || !direct);
    unsigned outDepth = direct && depth == 16 && maxDepth == 16 ? 16 : 8;
    unsigned outColors = forceRGBA ? 3 : colors;
    bool outAlpha = forceRGBA || hasAlpha;
    unsigned pixelBytes = (outColors + outAlpha) * (outDepth / 8);
    if (width > SIZE_MAX / pixelBytes / height)
        return false;
    size_t rowBytes = width * pixelBytes;
    uint8_t *bytes = NSZoneMalloc(NULL, rowBytes * height);
    if (bytes == NULL)
        return false;

    if (direct) {
        size_t sourceRow = O2ImageGetBytesPerRow(image);
        unsigned sourcePixel = (colors + extra) * (depth / 8);
        const uint8_t *source = [image directBytes];
        size_t sourceLength = [[image directData] length];
        size_t rows = 0;
        if (source != NULL && width <= sourceRow / sourcePixel && width <= sourceLength / sourcePixel) {
            rows = 1 + (sourceLength - width * sourcePixel) / sourceRow;
            rows = MIN(rows, height);
        }
        if (rows < height && !padRows) {
            NSZoneFree(NULL, bytes);
            return false;
        }
        O2BitmapInfo order = info & kO2BitmapByteOrderMask;
        bool little = order == kO2BitmapByteOrder16Little || order == kO2BitmapByteOrder32Little;
        bool reverse = little && depth == 8 && colors == 3 && extra;
        for (size_t y = 0; y < rows; y++)
            O2PackStraightSamples(bytes + y * rowBytes, source + y * sourceRow, width,
                                  depth, outDepth, colors, outColors, little, reverse, extra, first != reverse,
                                  hasAlpha, outAlpha, premultiplied && !outPremultiplied);
        if (rows < height)
            memset(bytes + rows * rowBytes, 0, (height - rows) * rowBytes);
    } else {
        if (image->_read_argb8u == NULL) {
            NSZoneFree(NULL, bytes);
            return false;
        }
        O2argb8u span[64];
        size_t sourceRow = O2ImageGetBytesPerRow(image);
        size_t sourceRows = padRows && sourceRow != 0 ? [[image directData] length] / sourceRow : 0;
        for (size_t y = 0; y < height; y++) {
            uint8_t *out = bytes + y * rowBytes;
            if (padRows && y >= sourceRows) {
                memset(out, 0, rowBytes);
                continue;
            }
            for (size_t x = 0; x < width; x += 64) {
                int count = width - x < 64 ? width - x : 64;
                memset(span, 0, count * sizeof(*span));
                O2argb8u *row = O2Image_read_argb8u(image, (int) x, (int) y, span, count);
                if (row == NULL)
                    row = span;
                for (int i = 0; i < count; i++) {
                    O2argb8u pixel = row[i];
                    unsigned a = hasAlpha ? pixel.a : 255;
                    unsigned divisor = outPremultiplied ? 255 : a;
                    *out++ = O2UnpremultiplySample(pixel.r, divisor, 255);
                    if (outColors == 3) {
                        *out++ = O2UnpremultiplySample(pixel.g, divisor, 255);
                        *out++ = O2UnpremultiplySample(pixel.b, divisor, 255);
                    }
                    if (outAlpha)
                        *out++ = a;
                }
            }
        }
    }
    samples->bytes = bytes;
    samples->rowBytes = rowBytes;
    samples->depth = outDepth;
    samples->colors = outColors;
    samples->hasAlpha = hasAlpha;
    samples->premultiplied = outPremultiplied;
    return true;
}

bool O2ImageCopyEncoderSamples(O2ImageRef image, unsigned maxDepth, bool keepPremultiplied, O2EncoderSamples *samples) {
    return copyEncoderSamples(image, maxDepth, false, false, keepPremultiplied, samples);
}

bool O2ImageCopyPDFSamples(O2ImageRef image, O2EncoderSamples *samples) {
    return copyEncoderSamples(image, 16, false, true, false, samples);
}

uint8_t *O2ImageCreateStraightRGBA8(O2ImageRef image, bool *hasAlpha) {
    O2EncoderSamples samples;
    if (!copyEncoderSamples(image, 8, true, false, false, &samples))
        return NULL;
    if (hasAlpha != NULL)
        *hasAlpha = samples.hasAlpha;
    return samples.bytes;
}
