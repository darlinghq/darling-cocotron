/*------------------------------------------------------------------------
 *
 * Derivative of the OpenVG 1.0.1 Reference Implementation
 * -------------------------------------
 *
 * Copyright (c) 2007 The Khronos Group Inc.
 * Copyright (c) 2008 Christopher J. W. Lloyd
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and /or associated documentation files
 * (the "Materials "), to deal in the Materials without restriction,
 * including without limitation the rights to use, copy, modify, merge,
 * publish, distribute, sublicense, and/or sell copies of the Materials,
 * and to permit persons to whom the Materials are furnished to do so,
 * subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included
 * in all copies or substantial portions of the Materials.
 *
 * THE MATERIALS ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 * EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 * MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
 * DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
 * OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE MATERIALS OR
 * THE USE OR OTHER DEALINGS IN THE MATERIALS.
 *
 *-------------------------------------------------------------------*/

#include <limits.h>
#import <Foundation/NSData.h>
#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2Context.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2ImageSource_JPEG.h>
#import <Onyx2D/O2ImageSource_PNG.h>
#import <Onyx2D/O2Surface.h>

#include "O2PixelSamples.h"

@implementation O2Image

ONYX2D_STATIC_INLINE const void *scanlineAtY(O2Image *self, int y);

// What a reader gives for a pixel that the data does not hold: zero, but for an image mask the sample that paints
// nothing, as masks do on macOS 26.7.3.
ONYX2D_STATIC_INLINE uint8_t blankSample(O2Image *self) {
    return self->_isMask ? 0xFF : 0;
}

// The row, or NULL with the span blanked when the data does not hold it: what a reader leaves there is painted and
// written into encoded files.
ONYX2D_STATIC const uint8_t *scanlineOrBlank(O2Image *self, int y, void *span, NSInteger spanBytes) {
    const uint8_t *scanline = scanlineAtY(self, y);
    if (scanline == NULL && spanBytes > 0)
        memset(span, blankSample(self), spanBytes);
    return scanline;
}

ONYX2D_STATIC O2argb8u *O2ImageRead_G1_to_argb8u(O2Image *self, int x, int y, O2argb8u *span, int length) {
    // scanlineAtY loads the pixel bytes on first use
    const uint8_t *src = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    if (src == NULL)
        return NULL;
    // The data may hold fewer pixels a row than the width says
    for (NSInteger i = 0; i < length && i < (NSInteger)self->_width - x &&
                          (size_t)((x + i) / 8) < self->_bytesPerRow; ++i) {
        NSInteger bitIndex = (x + i) % 8;
        uint8_t byte = src[(x + i) / 8];
        uint8_t val = (byte & (0x80 >> bitIndex)) ? 255 : 0;
        span[i].r = val;
        span[i].g = val;
        span[i].b = val;
        span[i].a = 255;
    }
    return NULL;
}

ONYX2D_STATIC uint8_t *O2ImageRead_G1_to_A8(O2Image *self, int x, int y, uint8_t *alpha, int length) {
    // scanlineAtY loads the pixel bytes on first use
    const uint8_t *src = scanlineOrBlank(self, y, alpha, length * (NSInteger) sizeof(*alpha));
    if (src == NULL)
        return NULL;
    // The data may hold fewer pixels a row than the width says
    for (NSInteger i = 0; i < length && i < (NSInteger)self->_width - x &&
                          (size_t)((x + i) / 8) < self->_bytesPerRow; ++i) {
        NSInteger bitIndex = (x + i) % 8;
        uint8_t byte = src[(x + i) / 8];
        alpha[i] = (byte & (0x80 >> bitIndex)) ? 255 : 0;
    }
    return NULL;
}

// The 2- or 4-bit gray sample of a column, scaled to 0...255, or -1 past the pixels or the bytes of the row.
ONYX2D_STATIC_INLINE int smallGrayAtColumn(O2Image *self, const uint8_t *row, NSInteger column) {
    NSInteger bits = self->_bitsPerPixel;
    size_t byte = column / (8 / bits);
    if (column >= (NSInteger) self->_width || byte >= self->_bytesPerRow)
        return -1;
    return O2UnpackGraySample(row, column, bits);
}

ONYX2D_STATIC O2argb8u *readSmallGray_argb8u(O2Image *self, int x, int y, O2argb8u *span, int length) {
    const uint8_t *row = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int gray;
    for (NSInteger i = 0; row != NULL && i < length && (gray = smallGrayAtColumn(self, row, x + i)) >= 0; i++)
        span[i] = (O2argb8u) {.r = gray, .g = gray, .b = gray, .a = 255};
    return NULL;
}

ONYX2D_STATIC uint8_t *readSmallGray_A8(O2Image *self, int x, int y, uint8_t *alpha, int length) {
    const uint8_t *row = scanlineOrBlank(self, y, alpha, length * (NSInteger) sizeof(*alpha));
    int gray;
    for (NSInteger i = 0; row != NULL && i < length && (gray = smallGrayAtColumn(self, row, x + i)) >= 0; i++)
        alpha[i] = gray;
    return NULL;
}

// Pixels of 16-bit (integer or half-float) and 32-bit float components in gray, RGB or CMYK, with an optional alpha
// component first or last, and CMYK with 8-bit components. They are read as straight floats and converted to the
// premultiplied RGB the paint code takes: gray repeats into the three channels, CMYK is converted as the colour
// conversion for device CMYK colours is, values are clamped to 0...1. 16- and 32-bit components are big-endian
// unless the byte order says little (the 16 and 32 byte orders mean the same here: they describe each component).
typedef struct {
    size_t components;
    size_t bytesPerComponent;
    BOOL alphaFirst;
    BOOL hasAlphaComponent;
    BOOL premultiplied;
    BOOL skipsAlpha;
    BOOL isFloat;
    BOOL littleEndian;
} O2WideLayout;

static BOOL wideLayout(O2WideLayout *layout, size_t bitsPerComponent, size_t bitsPerPixel,
                       O2ColorSpaceRef colorSpace, O2BitmapInfo bitmapInfo)
{
    BOOL cmyk;

    if (colorSpace == nil)
        return NO;
    switch ([colorSpace type]) {
    case kO2ColorSpaceModelMonochrome:
    case kO2ColorSpaceModelRGB:
        cmyk = NO;
        break;
    case kO2ColorSpaceModelCMYK:
        cmyk = YES;
        break;
    default:
        return NO;
    }
    if (!(bitsPerComponent == 16 || bitsPerComponent == 32 || (cmyk && bitsPerComponent == 8)))
        return NO;

    O2BitmapInfo alpha = bitmapInfo & kO2BitmapAlphaInfoMask;
    size_t components = O2ColorSpaceGetNumberOfComponents(colorSpace);
    O2BitmapInfo order = bitmapInfo & kO2BitmapByteOrderMask;

    layout->components = components;
    layout->bytesPerComponent = bitsPerComponent / 8;
    layout->alphaFirst = alpha == kO2ImageAlphaFirst || alpha == kO2ImageAlphaPremultipliedFirst ||
                         alpha == kO2ImageAlphaNoneSkipFirst;
    layout->hasAlphaComponent = alpha != kO2ImageAlphaNone;
    layout->premultiplied = alpha == kO2ImageAlphaPremultipliedFirst || alpha == kO2ImageAlphaPremultipliedLast;
    layout->skipsAlpha = alpha == kO2ImageAlphaNoneSkipFirst || alpha == kO2ImageAlphaNoneSkipLast;
    layout->isFloat = bitsPerComponent == 32 || (bitmapInfo & kO2BitmapFloatComponents) != 0;
    layout->littleEndian = order == kO2BitmapByteOrder16Little || order == kO2BitmapByteOrder32Little;

    if (alpha >= kO2ImageAlphaOnly || (bitsPerComponent == 8 && layout->isFloat))
        return NO;
    return bitsPerPixel == bitsPerComponent * (components + (layout->hasAlphaComponent ? 1 : 0));
}

static float wideComponent(const uint8_t *bytes, const O2WideLayout *layout) {
    if (layout->bytesPerComponent == 2 && !layout->isFloat)
        return O2ReadSample16(bytes, layout->littleEndian) / 65535.0f;

    uint32_t bits = 0;

    for (size_t i = 0; i < layout->bytesPerComponent; i++)
        bits = (bits << 8) | bytes[layout->littleEndian ? layout->bytesPerComponent - 1 - i : i];

    float value;
    if (layout->bytesPerComponent == 1) {
        value = bits / 255.0f;
    } else if (layout->bytesPerComponent == 4) {
        memcpy(&value, &bits, sizeof(value));
    } else {
        // IEEE 754 half precision
        unsigned exponent = (bits >> 10) & 0x1F, fraction = bits & 0x3FF;
        float magnitude = exponent == 0   ? ldexpf((float) fraction, -24)
                          : exponent == 31 ? (fraction ? NAN : INFINITY)
                                           : ldexpf((float) (1024 + fraction), (int) exponent - 25);
        value = (bits & 0x8000) ? -magnitude : magnitude;
    }
    return value > 0 ? (value < 1 ? value : 1) : 0;
}

static O2argb32f *readWide_argb32f(O2Image *self, int x, int y, O2argb32f *span, int length) {
    if (length <= 0)
        return NULL;
    O2WideLayout layout;
    const uint8_t *scanline = scanlineAtY(self, y);

    if (scanline == NULL || !wideLayout(&layout, self->_bitsPerComponent, self->_bitsPerPixel, self->_colorSpace,
                                        self->_bitmapInfo))
    {
        float blank = blankSample(self) / 255.0f;
        for (int i = 0; i < length; i++)
            span[i] = (O2argb32f) {.r = blank, .g = blank, .b = blank, .a = blank};
        return NULL;
    }

    size_t step = layout.bytesPerComponent;
    size_t stride = step * (layout.components + layout.hasAlphaComponent);
    int count = length;
    if (x < 0 || (size_t) x >= self->_width)
        count = 0;
    else if ((size_t) length > self->_width - x)
        count = (int) (self->_width - x);
    if (count < length)
        memset(span + count, 0, (length - count) * sizeof(*span));
    if (count <= 0)
        return NULL;
    scanline += x * stride;
    for (int i = 0; i < count; i++) {
        float c[4] = {0, 0, 0, 0};
        float a = 1;

        if (layout.hasAlphaComponent && layout.alphaFirst) {
            if (!layout.skipsAlpha)
                a = wideComponent(scanline, &layout);
            scanline += step;
        }
        for (size_t k = 0; k < layout.components; k++, scanline += step)
            c[k] = wideComponent(scanline, &layout);
        if (layout.hasAlphaComponent && !layout.alphaFirst) {
            if (!layout.skipsAlpha)
                a = wideComponent(scanline, &layout);
            scanline += step;
        }

        O2argb32f result;
        if (layout.components == 4) {
            result.r = (1 - c[0]) * (1 - c[3]);
            result.g = (1 - c[1]) * (1 - c[3]);
            result.b = (1 - c[2]) * (1 - c[3]);
        } else {
            result.r = c[0];
            result.g = layout.components == 1 ? c[0] : c[1];
            result.b = layout.components == 1 ? c[0] : c[2];
        }
        result.a = a;
        if (layout.premultiplied && layout.components == 1)
            result.r = result.g = result.b = MIN(result.r, a);
        if (!layout.premultiplied) {
            result.r *= a;
            result.g *= a;
            result.b *= a;
        }
        *span++ = result;
    }
    return NULL;
}

// An opaque gray pixel as the word an O2argb8u is on either byte order; compilers turn loops of it into vector code.
static inline uint32_t grayWord(unsigned gray) {
    return 0xFF000000u | gray * 0x00010101u;
}

static O2argb8u *readWide_argb8u(O2Image *self, int x, int y, O2argb8u *span, int length) {
    if (length <= 0)
        return NULL;
    O2WideLayout layout;
    if (self->_bitsPerComponent == 16 &&
        wideLayout(&layout, 16, self->_bitsPerPixel, self->_colorSpace, self->_bitmapInfo) &&
        !layout.isFloat && layout.components <= 3) {
        const uint8_t *row = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
        if (row == NULL)
            return NULL;
        int count = length;
        if (x < 0 || (size_t) x >= self->_width)
            count = 0;
        else if ((size_t) length > self->_width - x)
            count = (int) (self->_width - x);
        if (count < length)
            memset(span + count, 0, (length - count) * sizeof(*span));
        if (count == 0)
            return NULL;
        size_t stride = 2 * (layout.components + layout.hasAlphaComponent);
        const uint8_t *pixel = row + x * stride;
        if (layout.components == 1 && !layout.hasAlphaComponent) {
            // whole samples, unlike O2ReadSample16(): this loop turns into vector code
#ifdef __BIG_ENDIAN__
            BOOL swap = layout.littleEndian;
#else
            BOOL swap = !layout.littleEndian;
#endif
            for (int i = 0; i < count; i++) {
                uint16_t sample;
                memcpy(&sample, pixel + i * 2, sizeof(sample));
                if (swap)
                    sample = (uint16_t) (sample << 8 | sample >> 8);
                uint32_t word = grayWord(O2Sample16To8(sample));
                memcpy(span + i, &word, sizeof(word));
            }
            return NULL;
        }
        for (int i = 0; i < count; i++, pixel += stride) {
            O2SampleRGBA8 result = O2ReadInteger16Pixel8(pixel, layout.components, layout.littleEndian,
                                                        layout.alphaFirst, layout.hasAlphaComponent && !layout.skipsAlpha,
                                                        layout.premultiplied);
            span[i].r = result.r;
            span[i].g = result.g;
            span[i].b = result.b;
            span[i].a = result.a;
        }
        return NULL;
    }

    O2argb32f floats[64];

    for (int done = 0; done < length; done += 64) {
        int chunk = length - done < 64 ? length - done : 64;

        readWide_argb32f(self, x + done, y, floats, chunk);
        for (int i = 0; i < chunk; i++) {
            span[done + i].r = O2ByteFromFloat(floats[i].r);
            span[done + i].g = O2ByteFromFloat(floats[i].g);
            span[done + i].b = O2ByteFromFloat(floats[i].b);
            span[done + i].a = O2ByteFromFloat(floats[i].a);
        }
    }
    return NULL;
}

static uint8_t *readGray16_A8(O2Image *self, int x, int y, uint8_t *span, int length) {
    if (length <= 0)
        return NULL;
    const uint8_t *row = scanlineOrBlank(self, y, span, length);
    if (row == NULL)
        return NULL;
    O2BitmapInfo order = self->_bitmapInfo & kO2BitmapByteOrderMask;
    BOOL little = order == kO2BitmapByteOrder16Little || order == kO2BitmapByteOrder32Little;
    int count = length;
    if (x < 0 || (size_t) x >= self->_width)
        count = 0;
    else if ((size_t) length > self->_width - x)
        count = (int) (self->_width - x);
    for (int i = 0; i < count; i++)
        span[i] = O2Sample16To8(O2ReadSample16(row + ((size_t) x + i) * 2, little));
    if (count < length)
        memset(span + count, 0, length - count);
    return NULL;
}

// An alpha-only image has no color: every byte is the alpha of a pixel whose (premultiplied) color is zero.
static O2argb8u *O2ImageRead_A8_to_argb8u(O2Image *self, int x, int y, O2argb8u *span, int length);

ONYX2D_STATIC BOOL initFunctionsForMonochrome(O2Image *self,
                                              size_t bitsPerComponent,
                                              size_t bitsPerPixel,
                                              O2BitmapInfo bitmapInfo)
{
    switch (bitsPerComponent) {
    case 1:
        if (bitsPerPixel == 1) {
            self->_read_a8u = O2ImageRead_G1_to_A8;
            self->_read_argb8u = O2ImageRead_G1_to_argb8u;
            return YES;
        }
        break;
    case 2:
    case 4:
        if (bitsPerPixel == bitsPerComponent) {
            self->_read_a8u = readSmallGray_A8;
            self->_read_argb8u = readSmallGray_argb8u;
            return YES;
        }
        break;
    case 8:
        switch (bitsPerPixel) {
        case 8:
            self->_read_a8u = O2ImageRead_G8_to_A8;
            self->_read_argb8u = O2ImageRead_G8_to_argb8u;
            return YES;

        case 16:
            // Gray and alpha bytes (gray first), as a bitmap context makes them.
            self->_read_argb8u = O2ImageRead_GA88_to_argb8u;
            return YES;
        }
        break;
    }
    return NO;
}

static O2argb8u *readBGRA8888Unpremultiplied(O2Image *self, int x, int y, O2argb8u *span, int length);

ONYX2D_STATIC BOOL initFunctionsForRGBColorSpace(O2Image *self,
                                                 size_t bitsPerComponent,
                                                 size_t bitsPerPixel,
                                                 O2BitmapInfo bitmapInfo)
{

    switch (bitsPerComponent) {

    case 8:
        switch (bitsPerPixel) {

        case 8:
            self->_read_a8u = O2ImageRead_G8_to_A8;
            self->_read_argb8u = O2ImageRead_G8_to_argb8u;
            return YES;

        case 16:
            self->_read_argb8u = O2ImageRead_GA88_to_argb8u;
            return YES;

        case 24:
            switch (bitmapInfo & kO2BitmapAlphaInfoMask) {
            case kO2ImageAlphaNone:
                // Three bytes per pixel are R, G, B in memory whatever the byte
                // order flag says (it describes 16- and 32-bit words): reading
                // them as 4-byte pixels skewed every image with 24-bit samples,
                // like DeviceRGB images in PDFs.
                self->_read_argb8u = O2ImageRead_RGB888_to_argb8u;
                return YES;
            }
            break;

        case 32:
            switch (bitmapInfo & kO2BitmapAlphaInfoMask) {
            case kO2ImageAlphaNone:
                break;

            case kO2ImageAlphaLast:
            case kO2ImageAlphaPremultipliedLast:
                switch (bitmapInfo & kO2BitmapByteOrderMask) {
                case kO2BitmapByteOrder16Little:
                case kO2BitmapByteOrder32Little:
                    self->_read_argb8u = O2ImageRead_ABGR8888_to_argb8u;
                    return YES;

                case kO2BitmapByteOrder16Big:
                case kO2BitmapByteOrder32Big:
                    self->_read_argb8u = O2ImageRead_RGBA8888_to_argb8u;
                    return YES;
                }
                break;

            case kO2ImageAlphaFirst:
            case kO2ImageAlphaPremultipliedFirst:
                switch (bitmapInfo & kO2BitmapByteOrderMask) {
                case kO2BitmapByteOrder16Little:
                case kO2BitmapByteOrder32Little:
                    self->_read_argb8u = (bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaFirst
                                                 ? readBGRA8888Unpremultiplied
                                                 : O2ImageRead_BGRA8888_to_argb8u;
                    return YES;

                case kO2BitmapByteOrder16Big:
                case kO2BitmapByteOrder32Big:
                    // A, R, G, B bytes; the XRGB reader keeps the first byte as alpha.
                    self->_read_argb8u = O2ImageRead_XRGB8888_to_argb8u;
                    return YES;
                }
                break;

            case kO2ImageAlphaNoneSkipLast:
                switch (bitmapInfo & kO2BitmapByteOrderMask) {
                case kO2BitmapByteOrder16Little:
                case kO2BitmapByteOrder32Little:
                    self->_read_argb8u = O2ImageRead_ABGR8888_to_argb8u;
                    return YES;

                case kO2BitmapByteOrder16Big:
                case kO2BitmapByteOrder32Big:
                    self->_read_argb8u = O2ImageRead_RGBA8888_to_argb8u;
                    return YES;
                }
                break;

            case kO2ImageAlphaNoneSkipFirst:
                switch (bitmapInfo & kO2BitmapByteOrderMask) {

                case kO2BitmapByteOrder16Little:
                case kO2BitmapByteOrder32Little:
                    self->_read_argb8u = O2ImageRead_BGRX8888_to_argb8u;
                    return YES;

                case kO2BitmapByteOrder16Big:
                case kO2BitmapByteOrder32Big:
                    self->_read_argb8u = O2ImageRead_XRGB8888_to_argb8u;
                    return YES;
                }
                break;
            }

            break;
        }
        break;

    case 5:
        switch (bitsPerPixel) {

        case 16:
            if ((bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaNoneSkipFirst) {
                self->_read_argb8u = O2ImageRead_G3B5X1R5G2_to_argb8u;
                return YES;
            }
            break;
        }
        break;

    case 4:
        switch (bitsPerPixel) {
        case 4:
            break;
        case 12:
            break;
        case 16:
            switch (bitmapInfo & kO2BitmapByteOrderMask) {
            case kO2BitmapByteOrder16Little:
            case kO2BitmapByteOrder32Little:
                self->_read_argb8u = O2ImageRead_BARG4444_to_argb8u;
                return YES;

            case kO2BitmapByteOrder16Big:
            case kO2BitmapByteOrder32Big:
                self->_read_argb8u = O2ImageRead_RGBA4444_to_argb8u;
                return YES;
            }

            return YES;
        }
        break;

    case 2:
        switch (bitsPerPixel) {
        case 2:
            break;
        case 6:
            break;
        case 8:
            self->_read_argb8u = O2ImageRead_RGBA2222_to_argb8u;
            return YES;
        }
        break;

    case 1:
        switch (bitsPerPixel) {
        case 1:
            //   self->_read_argb32f=O2ImageReadPixelSpan_01;
            //  return YES;

        case 3:
            break;
        }
        break;
    }
    return NO;
}

ONYX2D_STATIC BOOL initFunctionsForIndexedColorSpace(O2Image *self,
                                                     size_t bitsPerComponent,
                                                     size_t bitsPerPixel,
                                                     O2ColorSpaceRef colorSpace,
                                                     O2BitmapInfo bitmapInfo)
{

    // The reader takes one index a pixel, of up to 8 bits.
    if (bitsPerPixel != bitsPerComponent ||
        !(bitsPerPixel == 1 || bitsPerPixel == 2 || bitsPerPixel == 4 || bitsPerPixel == 8))
        return NO;

    switch ([[(O2ColorSpace_indexed *) colorSpace baseColorSpace] type]) {

    case kO2ColorSpaceModelRGB:
        self->_read_argb8u = O2ImageRead_I8_to_argb8u;
        return YES;

    default:
        return NO;
    }
}

ONYX2D_STATIC BOOL initFunctionsForParameters(O2Image *self,
                                              size_t bitsPerComponent,
                                              size_t bitsPerPixel,
                                              O2ColorSpaceRef colorSpace,
                                              O2BitmapInfo bitmapInfo)
{

    self->_read_a8u = O2Image_read_a8u_src_argb8u;
    self->_read_a32f = O2ImageRead_ANY_to_A8_to_Af;
    self->_read_argb32f = O2ImageRead_ANY_to_argb8u_to_argb32f;

    if ((bitmapInfo & kO2BitmapByteOrderMask) == kO2BitmapByteOrderDefault) {
        switch (bitmapInfo & kO2BitmapAlphaInfoMask) {
        case kO2ImageAlphaLast:
        case kO2ImageAlphaPremultipliedLast:
        case kO2ImageAlphaNoneSkipLast:
            // R, G, B, A in memory, as for a bitmap context with the same flags
            bitmapInfo |= kO2BitmapByteOrder32Big;
            break;

        case kO2ImageAlphaFirst:
        case kO2ImageAlphaPremultipliedFirst:
        case kO2ImageAlphaNoneSkipFirst:
            // 8-bit components with the alpha first: A, R, G, B in memory, as
            // for a bitmap context with the same flags. Callers that hold
            // BGRA data say so with the little-endian byte order.
            if (bitsPerComponent == 8 && bitsPerPixel == 32) {
                bitmapInfo |= kO2BitmapByteOrder32Big;
                break;
            }
            // fall through

        default:
#ifdef __LITTLE_ENDIAN__
            bitmapInfo |= kO2BitmapByteOrder32Little;
#else
            bitmapInfo |= kO2BitmapByteOrder32Big;
#endif
        }
    }

    O2WideLayout wide;
    if (wideLayout(&wide, bitsPerComponent, bitsPerPixel, colorSpace, self->_bitmapInfo)) {
        self->_read_argb8u = readWide_argb8u;
        self->_read_argb32f = readWide_argb32f;
        if (bitsPerComponent == 16 && !wide.isFloat && wide.components == 1 && !wide.hasAlphaComponent)
            self->_read_a8u = readGray16_A8;
        return YES;
    }

    if (colorSpace == nil && bitsPerComponent == 8 && bitsPerPixel == 8 &&
        (bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaOnly) {
        self->_read_a8u = O2ImageRead_G8_to_A8;
        self->_read_argb8u = O2ImageRead_A8_to_argb8u;
        return YES;
    }

    switch ([colorSpace type]) {
    case kO2ColorSpaceModelMonochrome:
        return initFunctionsForMonochrome(self, bitsPerComponent, bitsPerPixel,
                                          bitmapInfo);
    case kO2ColorSpaceModelRGB:
        return initFunctionsForRGBColorSpace(self, bitsPerComponent,
                                             bitsPerPixel, bitmapInfo);
    case kO2ColorSpaceModelIndexed:
        return initFunctionsForIndexedColorSpace(
                self, bitsPerComponent, bitsPerPixel, colorSpace, bitmapInfo);
    default:
        return NO;
    }
}

// An image has pixels: the edge readers would ask one without for column or row -1.
- (BOOL) mayBeEmpty {
    return NO;
}

- initWithWidth: (size_t) width
                  height: (size_t) height
        bitsPerComponent: (size_t) bitsPerComponent
            bitsPerPixel: (size_t) bitsPerPixel
             bytesPerRow: (size_t) bytesPerRow
              colorSpace: (O2ColorSpaceRef) colorSpace
              bitmapInfo: (O2BitmapInfo) bitmapInfo
                 decoder: (O2ImageDecoder *) decoder
                provider: (O2DataProvider *) provider
                  decode: (const O2Float *) decode
             interpolate: (BOOL) interpolate
         renderingIntent: (O2ColorRenderingIntent) renderingIntent
{
    _width = width;
    _height = height;
    _bitsPerComponent = bitsPerComponent;
    _bitsPerPixel = bitsPerPixel;
    _bytesPerRow = bytesPerRow;
    _colorSpace = [colorSpace retain];
    _bitmapInfo = bitmapInfo;
    _decoder = [decoder retain];
    _provider = [provider retain];
    _decode = NULL;
    _interpolate = interpolate;
    _isMask = NO;
    _renderingIntent = renderingIntent;
    _mask = nil;
    _contentHeadroom = 0;

    _directBytes = NULL;
    _directLength = 0;

    _clampExternalPixels = NO; // only do this if premultiplied format

    if ((width == 0 || height == 0) && ![self mayBeEmpty]) {
        NSLog(@"O2Image: no image of size %zu x %zu", width, height);
        [self release];
        return nil;
    }

    // The readers walk `width` pixels along each row, so a row must hold them.
    if (bitsPerPixel == 0 || width > (SIZE_MAX - 7) / bitsPerPixel ||
        bytesPerRow < (width * bitsPerPixel + 7) / 8) {
        NSLog(@"O2Image: %zu bytes per row do not hold %zu pixels of %zu bits", bytesPerRow, width, bitsPerPixel);
        [self release];
        return nil;
    }

    if (!initFunctionsForParameters(self, bitsPerComponent, bitsPerPixel,
                                    colorSpace, bitmapInfo)) {
        NSLog(@"O2Image failed to init with bpc=%zu, "
              @"bpp=%zu,colorSpace=%@,bitmapInfo=0x%0X",
              bitsPerComponent, bitsPerPixel, colorSpace, bitmapInfo);
        [self release];
        return nil;
    }

    return self;
}

// The image of the JPEG data, decoded as the image source for JPEG decodes it. A decode array is not applied
// (no initializer here does), the other parameters are kept. Not a JPEG, or a damaged one: nil.
- initWithJPEGDataProvider: (O2DataProvider *) jpegProvider
                    decode: (const O2Float *) decode
               interpolate: (BOOL) interpolate
           renderingIntent: (O2ColorRenderingIntent) renderingIntent
{
    [self release];
    O2ImageSource_JPEG *source = [[O2ImageSource_JPEG alloc] initWithDataProvider: jpegProvider
                                                                          options: nil];
    O2Image *image = (O2Image *) [source createImageAtIndex: 0 options: NULL];
    [source release];
    if (image != nil) {
        image->_interpolate = interpolate;
        image->_renderingIntent = renderingIntent;
    }
    return image;
}

- initWithPNGDataProvider: (O2DataProvider *) pngProvider
                   decode: (const O2Float *) decode
              interpolate: (BOOL) interpolate
          renderingIntent: (O2ColorRenderingIntent) renderingIntent
{
    [self release];
    O2ImageSource_PNG *source = [[O2ImageSource_PNG alloc] initWithDataProvider: pngProvider
                                                                        options: nil];
    O2Image *image = (O2Image *) [source createImageAtIndex: 0 options: NULL];
    [source release];
    if (image != nil) {
        image->_interpolate = interpolate;
        image->_renderingIntent = renderingIntent;
    }
    return image;
}

- initMaskWithWidth: (size_t) width
                  height: (size_t) height
        bitsPerComponent: (size_t) bitsPerComponent
            bitsPerPixel: (size_t) bitsPerPixel
             bytesPerRow: (size_t) bytesPerRow
                provider: (O2DataProvider *) provider
                  decode: (const O2Float *) decode
             interpolate: (BOOL) interpolate
{
    O2ColorSpaceRef gray = O2ColorSpaceCreateDeviceGray();

    if ((self = [self initWithWidth: width
                             height: height
                   bitsPerComponent: bitsPerComponent
                       bitsPerPixel: bitsPerPixel
                        bytesPerRow: bytesPerRow
                         colorSpace: gray
                         bitmapInfo: kO2ImageAlphaNone
                            decoder: NULL
                           provider: provider
                             decode: decode
                        interpolate: interpolate
                    renderingIntent: kO2RenderingIntentDefault]) == nil) {
        O2ColorSpaceRelease(gray);
        return nil;
    }

    O2ColorSpaceRelease(gray);
    _isMask = YES;
    return self;
}

- (void) dealloc {
    [_colorSpace release];
    [_decoder release];
    [_provider release];
    if (_decode != NULL)
        NSZoneFree(NULL, _decode);
    [_mask release];
    [_directData release];
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

/* The same pixels read in another colour space; nothing is converted. CGImageCreateCopyWithColorSpace documents that
   the new space must have as many components as the image's own, and gives NULL otherwise (and for an image mask).
   The mask of the image is not carried over. */
- (O2Image *) copyWithColorSpace: (O2ColorSpaceRef) colorSpace {
    if (colorSpace == nil || _isMask || _colorSpace == nil ||
        O2ColorSpaceGetNumberOfComponents(colorSpace) != O2ColorSpaceGetNumberOfComponents(_colorSpace)) {
        return nil;
    }

    return [[O2Image alloc] initWithWidth: _width
                                   height: _height
                         bitsPerComponent: _bitsPerComponent
                             bitsPerPixel: _bitsPerPixel
                              bytesPerRow: _bytesPerRow
                               colorSpace: colorSpace
                               bitmapInfo: _bitmapInfo
                                  decoder: _decoder
                                 provider: _provider
                                   decode: _decode
                              interpolate: _interpolate
                          renderingIntent: _renderingIntent];
}

- (void) setMask: (O2Image *) image {
    [image retain];
    [_mask release];
    _mask = image;
}

// The coverage that a mask given to CGImageCreateWithMask gives each pixel of an image of width by height pixels, as an 8-bit
// DeviceGray image of that size (0 not painted, 255 painted), which is what the image paint applies (O2Paint_image). The mask is
// stretched to the image. A sample S of an image mask (CGImageMaskCreate) paints where it decodes to 0 and masks where it decodes
// to 1, while the sample S of a grayscale image that is the mask is the alpha that the image is painted with: 0 masks, 1 paints
// (Quartz 2D Programming Guide, "Masking an Image with an Image"; observed so black-box on Mac OS X 10.14.4). Both come out as
// one coverage by drawing the mask over black: an image mask paints white where it lets the image through, and a gray image is
// its own coverage. NULL when it cannot be made.
static O2Image *createCoverageOfMask(O2Image *mask, size_t width, size_t height) {
    if (width == 0 || height == 0 || width > SIZE_MAX / 4 / height)
        return nil;
    size_t rowBytes = width * 4;
    uint8_t *rgba = calloc(height, rowBytes);
    if (rgba == NULL)
        return nil;
    O2ColorSpaceRef rgb = O2ColorSpaceCreateDeviceRGB();
    O2ContextRef context = O2BitmapContextCreate(rgba, width, height, 8, rowBytes, rgb,
                                                 kO2ImageAlphaPremultipliedLast | kO2BitmapByteOrder32Big);
    O2ColorSpaceRelease(rgb);
    if (context == NULL) {
        free(rgba);
        return nil;
    }
    O2Rect all = O2RectMake(0, 0, width, height);
    O2ContextSetGrayFillColor(context, 0, 1);
    O2ContextFillRect(context, all);
    if (mask->_isMask)
        O2ContextSetGrayFillColor(context, 1, 1);
    // a mask made without interpolation keeps the edges of its samples when it is stretched
    if (!mask->_interpolate)
        O2ContextSetInterpolationQuality(context, kO2InterpolationNone);
    O2ContextDrawImage(context, all, mask);
    O2ContextRelease(context);

    NSMutableData *gray = [NSMutableData dataWithLength: width * height];
    uint8_t *out = [gray mutableBytes];
    for (size_t y = 0; y < height; y++)
        for (size_t x = 0; x < width; x++)
            out[y * width + x] = rgba[y * rowBytes + x * 4];
    free(rgba);

    O2DataProviderRef provider = O2DataProviderCreateWithCFData((CFDataRef) gray);
    O2ColorSpaceRef graySpace = O2ColorSpaceCreateDeviceGray();
    O2Image *coverage = O2ImageCreate(width, height, 8, 8, width, graySpace, kO2ImageAlphaNone, provider, NULL, NO,
                                      kO2RenderingIntentDefault);
    O2ColorSpaceRelease(graySpace);
    O2DataProviderRelease(provider);
    return coverage;
}

// CGImageCreateWithMask: a copy of the image that is drawn through the mask (createCoverageOfMask). NULL for a mask that is NULL,
// and for an image that is a mask itself or already has one, which the documentation of CGImageCreateWithMask excludes.
- copyWithMask: (O2Image *) image {
    if (image == nil || _isMask || _mask != nil)
        return nil;
    O2Image *coverage = createCoverageOfMask(image, _width, _height);
    if (coverage == nil)
        return nil;
    O2Image *result = O2ImageCreate(_width, _height, _bitsPerComponent, _bitsPerPixel, _bytesPerRow, _colorSpace, _bitmapInfo,
                                    _provider, _decode, _interpolate, _renderingIntent);
    if (result != nil)
        [result setMask: coverage];
    O2ImageRelease(coverage);
    return result;
}

- copyWithMaskingColors: (const O2Float *) components {
    O2BitmapInfo alpha = _bitmapInfo & kO2BitmapAlphaInfoMask;
    O2ColorSpaceModel model = _colorSpace != nil ? O2ColorSpaceGetModel(_colorSpace) : (O2ColorSpaceModel) -1;
    if (components == NULL || _isMask || _mask != nil ||
        (model != kO2ColorSpaceModelMonochrome && model != kO2ColorSpaceModelRGB) ||
        (_bitmapInfo & kO2BitmapFloatComponents) ||
        (alpha != kO2ImageAlphaNone && alpha != kO2ImageAlphaNoneSkipFirst && alpha != kO2ImageAlphaNoneSkipLast) ||
        (_bitsPerComponent != 8 && _bitsPerComponent != 16) || _width == 0 || _height == 0 ||
        _width > SIZE_MAX / _height || _height > INT_MAX)
        return nil;

    size_t colors = O2ColorSpaceGetNumberOfComponents(_colorSpace);
    size_t step = _bitsPerComponent / 8;
    size_t stride = (colors + (alpha != kO2ImageAlphaNone)) * step;
    if (_bitsPerPixel != stride * 8 || _width > _bytesPerRow / stride)
        return nil;

    uint8_t *coverage = malloc(_width * _height);
    if (coverage == NULL)
        return nil;
    O2BitmapInfo order = _bitmapInfo & kO2BitmapByteOrderMask;
    BOOL little = order == kO2BitmapByteOrder16Little || order == kO2BitmapByteOrder32Little;
    BOOL reverse = little && step == 1 && stride == 4;
    BOOL skipFirst = alpha != kO2ImageAlphaNone && ((alpha == kO2ImageAlphaNoneSkipFirst) != reverse);

    for (size_t y = 0; y < _height; y++) {
        const uint8_t *row = scanlineAtY(self, (int) y);
        if (row == NULL) {
            free(coverage);
            return nil;
        }
        const uint8_t *pixel = row + (skipFirst ? step : 0);
        for (size_t x = 0; x < _width; x++, pixel += stride) {
            BOOL matches = YES;
            for (size_t c = 0; c < colors; c++) {
                unsigned sample = step == 2 ? O2ReadSample16(pixel + c * 2, little)
                                            : pixel[reverse ? colors - 1 - c : c];
                matches = matches && sample >= components[c * 2] && sample <= components[c * 2 + 1];
            }
            coverage[y * _width + x] = matches ? 0 : 255;
        }
    }

    NSData *data = [[NSData alloc] initWithBytesNoCopy: coverage length: _width * _height];
    O2DataProviderRef provider = O2DataProviderCreateWithCFData((CFDataRef) data);
    O2ColorSpaceRef gray = O2ColorSpaceCreateDeviceGray();
    O2ImageRef mask = O2ImageCreate(_width, _height, 8, 8, _width, gray, kO2ImageAlphaNone, provider, NULL,
                                    _interpolate, kO2RenderingIntentDefault);
    O2ColorSpaceRelease(gray);
    O2DataProviderRelease(provider);
    [data release];
    if (mask == nil)
        return nil;
    O2ImageRef image = O2ImageCreate(_width, _height, _bitsPerComponent, _bitsPerPixel, _bytesPerRow,
                                    _colorSpace, _bitmapInfo, _provider, _decode, _interpolate, _renderingIntent);
    [image setMask: mask];
    O2ImageRelease(mask);
    return image;
}

ONYX2D_STATIC_INLINE const void *directBytes(O2Image *self) {
    if (self->_directBytes == NULL) {
        if ([self->_provider isDirectAccess]) {
            self->_directData = [[self->_provider data] retain];
            self->_directBytes = [self->_provider bytes];
            self->_directLength = [self->_provider length];
        } else {
            self->_directData =
                    (NSData *) O2DataProviderCopyData(self->_provider);
            self->_directBytes = [self->_directData bytes];
            self->_directLength = [self->_directData length];
        }
    }
    return self->_directBytes;
}

ONYX2D_STATIC_INLINE const void *scanlineAtY(O2Image *self, int y) {
    const void *bytes = directBytes(self);

    size_t rowBytes = (self->_width * self->_bitsPerPixel + 7) / 8;

    // A row is there when its pixels are: the last one need not be padded to bytesPerRow. Divided, not multiplied,
    // so that nothing can wrap.
    if (y < 0 || rowBytes == 0 || rowBytes > self->_directLength ||
        (y > 0 && self->_bytesPerRow > (self->_directLength - rowBytes) / (size_t) y))
        return NULL;

    return bytes + self->_bytesPerRow * (size_t) y;
}

const void *O2ImageGetRow(O2Image *self, int y) {
    return scanlineAtY(self, y);
}

- (NSData *) directData {
    directBytes(self);
    return _directData;
}

- (const void *) directBytes {
    return directBytes(self);
}

- (void) releaseDirectDataIfPossible {
    if (![_provider isDirectAccess]) {
        [_directData release];
        _directData = nil;
        _directBytes = NULL;
        _directLength = 0;
    }
}

O2ImageRef O2ImageCreate(size_t width, size_t height, size_t bitsPerComponent,
                         size_t bitsPerPixel, size_t bytesPerRow,
                         O2ColorSpaceRef colorSpace, O2BitmapInfo bitmapInfo,
                         O2DataProviderRef dataProvider, const O2Float *decode,
                         BOOL shouldInterpolate,
                         O2ColorRenderingIntent renderingIntent)
{
    O2ImageRef image = [[O2Image alloc] initWithWidth: width
                                               height: height
                                     bitsPerComponent: bitsPerComponent
                                         bitsPerPixel: bitsPerPixel
                                          bytesPerRow: bytesPerRow
                                           colorSpace: colorSpace
                                           bitmapInfo: bitmapInfo
                                              decoder: NULL
                                             provider: dataProvider
                                               decode: decode
                                          interpolate: shouldInterpolate
                                      renderingIntent: renderingIntent];

    // On macOS 26.7.3 data without all the pixels of its last row gives no image, but a mask
    // is still made from data that holds some of the rows (O2ImageMaskCreate).
    // A guess: data of unknown length is not read to find out.
    if (image != NULL && O2DataProviderKnowsLength(dataProvider) && scanlineAtY(image, height - 1) == NULL) {
        [image release];
        return NULL;
    }
    return image;
}

O2ImageRef O2ImageMaskCreate(size_t width, size_t height,
                             size_t bitsPerComponent, size_t bitsPerPixel,
                             size_t bytesPerRow, O2DataProviderRef dataProvider,
                             const O2Float *decode, BOOL shouldInterpolate)
{
    // QUIRK: an 8-bit mask with 16 or 32 bits per pixel takes the first byte of each pixel and is from then on an
    // 8-bit, tightly packed mask (bits per pixel 8, bytes per row the width). Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2). Test: coregraphics-image-mask-wide-pixels.
    O2DataProviderRef packedProvider = NULL;
    size_t stride = bitsPerPixel / 8;
    if (bitsPerComponent == 8 && (bitsPerPixel == 16 || bitsPerPixel == 32) && width > 0 && height > 0 &&
        width <= bytesPerRow / stride && height <= SIZE_MAX / bytesPerRow) {
        NSData *data = (NSData *) O2DataProviderCopyData(dataProvider);
        if ([data length] >= (height - 1) * bytesPerRow + width * stride) {
            NSMutableData *packed = [NSMutableData dataWithLength: width * height];
            const uint8_t *source = [data bytes];
            uint8_t *destination = [packed mutableBytes];
            for (size_t y = 0; y < height; y++)
                for (size_t x = 0; x < width; x++)
                    destination[y * width + x] = source[y * bytesPerRow + x * stride];
            packedProvider = O2DataProviderCreateWithCFData((CFDataRef) packed);
            dataProvider = packedProvider;
            bitsPerPixel = 8;
            bytesPerRow = width;
        }
        [data release];
    }

    O2Image *mask = [[O2Image alloc] initMaskWithWidth: width
                                       height: height
                             bitsPerComponent: bitsPerComponent
                                 bitsPerPixel: bitsPerPixel
                                  bytesPerRow: bytesPerRow
                                     provider: dataProvider
                                       decode: decode
                                  interpolate: shouldInterpolate];
    O2DataProviderRelease(packedProvider);
    return mask;
}

O2ImageRef O2ImageCreateCopy(O2ImageRef self) {
    return [self copy];
}

O2ImageRef O2ImageCreateCopyWithColorSpace(O2ImageRef self,
                                           O2ColorSpaceRef colorSpace)
{
    return [self copyWithColorSpace: colorSpace];
}

O2ImageRef
O2ImageCreateWithJPEGDataProvider(O2DataProviderRef jpegProvider,
                                  const O2Float *decode, BOOL interpolate,
                                  O2ColorRenderingIntent renderingIntent)
{
    return [[O2Image alloc] initWithJPEGDataProvider: jpegProvider
                                              decode: decode
                                         interpolate: interpolate
                                     renderingIntent: renderingIntent];
}

O2ImageRef
O2ImageCreateWithPNGDataProvider(O2DataProviderRef pngProvider,
                                 const O2Float *decode, BOOL interpolate,
                                 O2ColorRenderingIntent renderingIntent)
{
    return [[O2Image alloc] initWithPNGDataProvider: pngProvider
                                             decode: decode
                                        interpolate: interpolate
                                    renderingIntent: renderingIntent];
}

O2ImageRef O2ImageCreateWithImageInRect(O2ImageRef self, O2Rect rect) {
    if (self == NULL)
        return NULL;
    if (!isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
        !isfinite(rect.size.width) || !isfinite(rect.size.height))
        return NULL;

    O2Rect bounds = O2RectMake(0, 0, self->_width, self->_height);
    rect = O2RectIntersection(O2RectIntegral(rect), bounds);
    if (rect.size.width <= 0 || rect.size.height <= 0)
        return NULL;

    size_t x = rect.origin.x;
    size_t y = rect.origin.y;
    size_t width = rect.size.width, height = rect.size.height;
    size_t bits = self->_bitsPerPixel;
    if (width == 0 || height == 0 || bits == 0 || x > SIZE_MAX / bits || width > (SIZE_MAX - 7) / bits)
        return NULL;
    size_t startBit = x * bits;
    // Sub-byte pixels that do not start on a byte boundary cannot be copied row-wise.
    if (startBit % 8 != 0)
        return NULL;

    size_t startByte = startBit / 8;
    size_t childBytesPerRow = (width * bits + 7) / 8;
    const uint8_t *pixelBytes = directBytes(self);
    if (pixelBytes == NULL || startByte > self->_bytesPerRow ||
        childBytesPerRow > self->_bytesPerRow - startByte ||
        startByte + childBytesPerRow > self->_directLength ||
        height > SIZE_MAX / childBytesPerRow || y > SIZE_MAX - height ||
        y + height - 1 > (self->_directLength - startByte - childBytesPerRow) / self->_bytesPerRow)
        return NULL;

    size_t childLength = height * childBytesPerRow;
    uint8_t *childPixelBytes = malloc(childLength);
    if (childPixelBytes == NULL)
        return NULL;

    for (size_t row = 0; row < height; row++)
        memcpy(childPixelBytes + row * childBytesPerRow,
               pixelBytes + (y + row) * self->_bytesPerRow + startByte, childBytesPerRow);

    // Owned outright, not autoreleased: the pixels go with the image even
    // when the caller has no autorelease pool, as with CoreGraphics' C API.
    NSData *data = [[NSData alloc] initWithBytesNoCopy: childPixelBytes
                                                length: childLength];
    O2DataProviderRef provider =
            O2DataProviderCreateWithCFData((CFDataRef) data);
    [data release];

    O2ImageRef result = O2ImageCreate(
            width, height, self->_bitsPerComponent, self->_bitsPerPixel,
            childBytesPerRow, self->_colorSpace, self->_bitmapInfo, provider,
            self->_decode, self->_interpolate, self->_renderingIntent);

    O2DataProviderRelease(provider);

    if (result != NULL)
        result->_contentHeadroom = self->_contentHeadroom;

    return result;
}

float O2ImageGetContentHeadroom(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_contentHeadroom;
}

O2ImageRef O2ImageCreateCopyWithContentHeadroom(O2ImageRef self,
                                                float headroom)
{
    if (self == NULL)
        return NULL;

    O2ImageRef result = O2ImageCreate(
            self->_width, self->_height, self->_bitsPerComponent,
            self->_bitsPerPixel, self->_bytesPerRow, self->_colorSpace,
            self->_bitmapInfo, self->_provider, self->_decode,
            self->_interpolate, self->_renderingIntent);

    if (result != NULL) {
        result->_contentHeadroom = headroom;
        [result setMask: self->_mask];
    }

    return result;
}

O2ImageRef O2ImageCreateWithMask(O2ImageRef self, O2ImageRef mask) {
    return [self copyWithMask: mask];
}

O2ImageRef O2ImageCreateWithMaskingColors(O2ImageRef self,
                                          const O2Float *components)
{
    return [self copyWithMaskingColors: components];
}

O2ImageRef O2ImageRetain(O2ImageRef self) {
    return (self != NULL) ? (O2ImageRef) CFRetain(self) : NULL;
}

uint32_t O2ImageGetCachingFlags(O2ImageRef self) {
    return (self != NULL) ? self->_cachingFlags : 0;
}

void O2ImageSetCachingFlags(O2ImageRef self, uint32_t flags) {
    if (self != NULL)
        self->_cachingFlags = flags;
}

void O2ImageRelease(O2ImageRef self) {
    if (self != NULL)
        CFRelease(self);
}

BOOL O2ImageIsMask(O2ImageRef self) {
    if (self == NULL)
        return NO;

    return self->_isMask;
}

size_t O2ImageGetWidth(O2Image *self) {
    if (self == NULL)
        return 0;

    return self->_width;
}

size_t O2ImageGetHeight(O2Image *self) {
    if (self == NULL)
        return 0;

    return self->_height;
}

size_t O2ImageGetBitsPerComponent(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_bitsPerComponent;
}

size_t O2ImageGetBitsPerPixel(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_bitsPerPixel;
}

size_t O2ImageGetBytesPerRow(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_bytesPerRow;
}

O2ColorSpaceRef O2ImageGetColorSpace(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_colorSpace;
}

O2ImageAlphaInfo O2ImageGetAlphaInfo(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_bitmapInfo & kO2BitmapAlphaInfoMask;
}

O2DataProviderRef O2ImageGetDataProvider(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_provider;
}

const O2Float *O2ImageGetDecode(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_decode;
}

BOOL O2ImageGetShouldInterpolate(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_interpolate;
}

O2ColorRenderingIntent O2ImageGetRenderingIntent(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_renderingIntent;
}

O2BitmapInfo O2ImageGetBitmapInfo(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_bitmapInfo;
}

O2ImageRef O2ImageGetMask(O2ImageRef self) {
    if (self == NULL)
        return 0;

    return self->_mask;
}

O2ImageDecoderRef O2ImageGetImageDecoder(O2ImageRef self) {
    if (self == NULL)
        return NULL;

    return self->_decoder;
}

O2argb32f *O2ImageRead_ANY_to_argb8u_to_argb32f(O2Image *self, int x, int y,
                                                O2argb32f *span, int length)
{
    O2argb8u *span8888 = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = self->_read_argb8u(self, x, y, span8888, length);

    if (direct != NULL)
        span8888 = direct;

    int i;
    for (i = 0; i < length; i++) {
        O2argb32f result;

        result.r = O2Float32FromByte(span8888[i].r);
        result.g = O2Float32FromByte(span8888[i].g);
        result.b = O2Float32FromByte(span8888[i].b);
        result.a = O2Float32FromByte(span8888[i].a);
        *span++ = result;
    }
    return NULL;
}

uint8_t *O2ImageRead_G8_to_A8(O2Image *self, int x, int y, uint8_t *alpha,
                              int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, alpha, length * (NSInteger) sizeof(*alpha));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x;
    for (i = 0; i < length; i++) {
        *alpha++ = *scanline++;
    }
    return NULL;
}

uint8_t *O2Image_read_a8u_src_argb8u(O2Image *self, int x, int y,
                                     uint8_t *alpha, int length)
{
    O2argb8u *span = __builtin_alloca(length * sizeof(O2argb8u));
    int i;

    O2argb8u *direct = self->_read_argb8u(self, x, y, span, length);
    if (direct != NULL)
        span = direct;

    for (i = 0; i < length; i++) {
        *alpha++ = span[i].a;
    }
    return NULL;
}

O2Float *O2ImageRead_ANY_to_A8_to_Af(O2Image *self, int x, int y,
                                     O2Float *alpha, int length)
{
    uint8_t span[length];
    int i;

    self->_read_a8u(self, x, y, span, length);
    for (i = 0; i < length; i++)
        alpha[i] = O2Float32FromByte(span[i]);

    return NULL;
}

O2argb8u *O2ImageRead_G8_to_argb8u(O2Image *self, int x, int y, O2argb8u *span,
                                   int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x;
    for (i = 0; i < length; i++) {
        uint32_t word = grayWord(scanline[i]);
        memcpy(span + i, &word, sizeof(word));
    }
    return NULL;
}

static O2argb8u *O2ImageRead_A8_to_argb8u(O2Image *self, int x, int y, O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));

    if (scanline == NULL)
        return NULL;

    scanline += x;
    for (int i = 0; i < length; i++) {
        O2argb8u result;

        result.r = 0;
        result.g = 0;
        result.b = 0;
        result.a = *scanline++;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_GA88_to_argb8u(O2Image *self, int x, int y, O2argb8u *span,
                                     int length)
{
    if (length <= 0)
        return NULL;
    const uint8_t *row = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    if (row == NULL)
        return NULL;
    O2BitmapInfo alpha = self->_bitmapInfo & kO2BitmapAlphaInfoMask;
    BOOL first = alpha == kO2ImageAlphaFirst || alpha == kO2ImageAlphaPremultipliedFirst ||
                 alpha == kO2ImageAlphaNoneSkipFirst;
    BOOL skip = alpha == kO2ImageAlphaNoneSkipFirst || alpha == kO2ImageAlphaNoneSkipLast;
    BOOL straight = alpha == kO2ImageAlphaFirst || alpha == kO2ImageAlphaLast;
    int count = length;
    if (x < 0 || (size_t) x >= self->_width)
        count = 0;
    else if ((size_t) length > self->_width - x)
        count = (int) (self->_width - x);
    for (int i = 0; i < count; i++) {
        const uint8_t *pixel = row + ((size_t) x + i) * 2;
        unsigned a = skip ? 255 : pixel[!first];
        unsigned gray = pixel[first];
        span[i].r = span[i].g = span[i].b = O2ReadGrayAlpha8(gray, a, straight);
        span[i].a = a;
    }
    if (count < length)
        memset(span + count, 0, (length - count) * sizeof(*span));
    return NULL;
}

// The alpha byte of a NoneSkip pixel is padding, not coverage: such pixels are opaque.
static inline BOOL imageSkipsAlpha(O2Image *self) {
    O2BitmapInfo alpha = self->_bitmapInfo & kO2BitmapAlphaInfoMask;
    return alpha == kO2ImageAlphaNoneSkipLast ||
           alpha == kO2ImageAlphaNoneSkipFirst;
}

O2argb8u *O2ImageRead_RGBA8888_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.r = scanline[0];
        result.g = scanline[1];
        result.b = scanline[2];
        result.a = imageSkipsAlpha(self) ? 255 : scanline[3];
        if ((self->_bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaLast) {
            result.r = (result.r * result.a + 127) / 255;
            result.g = (result.g * result.a + 127) / 255;
            result.b = (result.b * result.a + 127) / 255;
        }
        *span++ = result;
        scanline += 4;
    }
    return NULL;
}

O2argb8u *O2ImageRead_ABGR8888_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.a = *scanline++;
        if (imageSkipsAlpha(self))
            result.a = 255;
        result.b = *scanline++;
        result.g = *scanline++;
        result.r = *scanline++;
        if ((self->_bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaLast) {
            result.r = (result.r * result.a + 127) / 255;
            result.g = (result.g * result.a + 127) / 255;
            result.b = (result.b * result.a + 127) / 255;
        }
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_BGRA8888_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 4;
#ifdef __LITTLE_ENDIAN__
    return (O2argb8u *) scanline;
#endif

    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.b = *scanline++;
        result.g = *scanline++;
        result.r = *scanline++;
        result.a = *scanline++;
        *span++ = result;
    }
    return NULL;
}

// Pixels with the alpha channel first and not premultiplied (kO2ImageAlphaFirst), in little endian words.
static O2argb8u *readBGRA8888Unpremultiplied(O2Image *self, int x, int y, O2argb8u *span, int length) {
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.b = *scanline++;
        result.g = *scanline++;
        result.r = *scanline++;
        result.a = *scanline++;
        result.r = (result.r * result.a + 127) / 255;
        result.g = (result.g * result.a + 127) / 255;
        result.b = (result.b * result.a + 127) / 255;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_RGB888_to_argb8u(O2Image *self, int x, int y,
                                       O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 3;

    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.r = *scanline++;
        result.g = *scanline++;
        result.b = *scanline++;
        result.a = 255;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_BGRX8888_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 4;

    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.b = *scanline++;
        result.g = *scanline++;
        result.r = *scanline++;
        result.a = 255;
        scanline++;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_XRGB8888_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 4;

    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.a = *scanline++;
        if (imageSkipsAlpha(self))
            result.a = 255;
        result.r = *scanline++;
        result.g = *scanline++;
        result.b = *scanline++;
        if ((self->_bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaFirst) {
            result.r = (result.r * result.a + 127) / 255;
            result.g = (result.g * result.a + 127) / 255;
            result.b = (result.b * result.a + 127) / 255;
        }
        *span++ = result;
    }
    return NULL;
}

// 5 bits per component, 16 bits per pixel, kO2ImageAlphaNoneSkipFirst: one 16-bit word per pixel, X R G B from the
// high bit down. Little-endian words for kO2BitmapByteOrder16Little/32Little, big-endian otherwise.
O2argb8u *O2ImageRead_G3B5X1R5G2_to_argb8u(O2Image *self, int x, int y,
                                           O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    O2BitmapInfo order = self->_bitmapInfo & kO2BitmapByteOrderMask;
    BOOL little = order == kO2BitmapByteOrder16Little || order == kO2BitmapByteOrder32Little;
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 2;
    for (i = 0; i < length; i++, scanline += 2) {
        unsigned short value = little ? (scanline[0] | (scanline[1] << 8)) : ((scanline[0] << 8) | scanline[1]);
        unsigned r = (value >> 10) & 0x1F, g = (value >> 5) & 0x1F, b = value & 0x1F;
        O2argb8u result;

        // Widen 5 bits to 8 so that 31 becomes 255.
        result.r = (r << 3) | (r >> 2);
        result.g = (g << 3) | (g >> 2);
        result.b = (b << 3) | (b >> 2);
        result.a = 255;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_RGBA4444_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 2;
    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.r = *scanline & 0xF0;
        result.g = (*scanline & 0x0F) << 4;
        scanline++;
        result.b = *scanline & 0xF0;
        result.a = (*scanline & 0x0F) << 4;
        scanline++;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_BARG4444_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x * 2;
    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.b = *scanline & 0xF0;
        result.a = (*scanline & 0x0F) << 4;
        scanline++;
        result.r = *scanline & 0xF0;
        result.g = (*scanline & 0x0F) << 4;
        scanline++;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_RGBA2222_to_argb8u(O2Image *self, int x, int y,
                                         O2argb8u *span, int length)
{
    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    int i;

    if (scanline == NULL)
        return NULL;

    scanline += x;
    for (i = 0; i < length; i++) {
        O2argb8u result;

        result.r = *scanline & 0xC0;
        result.g = (*scanline & 0x03) << 2;
        result.b = (*scanline & 0x0C) << 4;
        result.a = (*scanline & 0x03) << 6;
        scanline++;
        *span++ = result;
    }
    return NULL;
}

O2argb8u *O2ImageRead_I8_to_argb8u(O2Image *self, int x, int y, O2argb8u *span,
                                   int length)
{
    O2ColorSpace_indexed *indexed = (O2ColorSpace_indexed *) self->_colorSpace;
    size_t hival = [indexed hival];
    const unsigned char *palette = [indexed paletteBytes];

    const uint8_t *scanline = scanlineOrBlank(self, y, span, length * (NSInteger) sizeof(*span));
    size_t bits = self->_bitsPerPixel;
    int i;

    if (scanline == NULL)
        return NULL;

    for (i = 0; i < length; i++) {
        // Indexes under 8 bits are packed from the high bit down.
        size_t bit = (size_t) (x + i) * bits;
        unsigned index = (scanline[bit / 8] >> (8 - bits - bit % 8)) & ((1u << bits) - 1);
        O2argb8u argb;

        index = RI_INT_CLAMP(index, 0, hival); // it is external data after all

        argb.r = palette[index * 3 + 0];
        argb.g = palette[index * 3 + 1];
        argb.b = palette[index * 3 + 2];
        argb.a = 255;
        *span++ = argb;
    }

    return NULL;
}

/*-------------------------------------------------------------------*/ /*!
                                                                         * \brief
                                                                         *Reads
                                                                         *a
                                                                         *texel
                                                                         *(u,v)
                                                                         *at the
                                                                         *given
                                                                         *mipmap
                                                                         *level.
                                                                         *Tiling
                                                                         *modes
                                                                         *and
                                                                         *			color
                                                                         *space
                                                                         *conversion
                                                                         *are
                                                                         *applied.
                                                                         *Outputs
                                                                         *color
                                                                         *in
                                                                         *premultiplied
                                                                         *			format.
                                                                         * \param
                                                                         * \return
                                                                         * \note
                                                                         */
/*-------------------------------------------------------------------*/

/* O2ImageReadTileSpanExtendEdge__ is used by the image resampling functions to
   read translated spans. When a coordinate is outside the image it uses the
   edge value. This works better than say, zero, with averaging algorithms
   (bilinear,bicubic, etc) as you get good values at the edges.

   Ideally the averaging algorithms would only use the available pixels on the
   edges */

ONYX2D_STATIC_INLINE void
O2ImageReadTileSpanExtendEdge_largb8u_PRE(O2Image *self, int u, int v,
                                          O2argb8u *span, int length)
{
    if (length <= 0 || self->_width == 0 || self->_height == 0)
        return;

    int maxV = (self->_height < (size_t) INT_MAX ? (int) self->_height : INT_MAX) - 1;
    int maxU = (self->_width < (size_t) INT_MAX ? (int) self->_width : INT_MAX) - 1;
    v = RI_INT_CLAMP(v, 0, maxV);

    if (scanlineOrBlank(self, v, span, length * (NSInteger) sizeof(*span)) == NULL)
        return;

    int64_t u64 = u;
    int64_t w64 = (int64_t) maxU + 1;
    int i = 0;

    if (u64 < 0) {
        int64_t need = -u64;
        int leftCount = (int) (need < (int64_t) length ? need : (int64_t) length);
        O2argb8u px = {0, 0, 0, 0};
        O2argb8u *direct = self->_read_argb8u(self, 0, v, &px, 1);
        if (direct != NULL)
            px = direct[0];
        for (int k = 0; k < leftCount; k++)
            span[k] = px;
        i = leftCount;
        u64 += leftCount;
    }

    if (i < length && u64 < w64) {
        int64_t rem = (int64_t) (length - i);
        int64_t avail = w64 - u64;
        int chunk = (int) (rem < avail ? rem : avail);
        O2argb8u *direct = self->_read_argb8u(self, (int) u64, v, span + i, chunk);
        if (direct != NULL)
            memmove(span + i, direct, (size_t) chunk * sizeof(O2argb8u));
        i += chunk;
    }

    if (i < length) {
        O2argb8u px = {0, 0, 0, 0};
        O2argb8u *direct = self->_read_argb8u(self, maxU, v, &px, 1);
        if (direct != NULL)
            px = direct[0];
        for (; i < length; i++)
            span[i] = px;
    }
}

ONYX2D_STATIC_INLINE const O2argb8u *
O2ImageReadRowSlice_largb8u_PRE(O2Image *self, int v, int uLo, int sliceLen,
                                O2argb8u *buf)
{
    // Without a buffer the caller wants the reader's own pointer, and there is nothing to blank.
    if (scanlineOrBlank(self, v, buf, buf != NULL ? sliceLen * (NSInteger) sizeof(*buf) : 0) == NULL)
        return buf;
    O2argb8u *direct = self->_read_argb8u(self, uLo, v, buf, sliceLen);
    return (direct != NULL) ? direct : buf;
}

ONYX2D_STATIC_INLINE BOOL
O2ImageIsDirectBGRA8888(O2Image *self)
{
#ifdef __LITTLE_ENDIAN__
    return self->_read_argb8u == O2ImageRead_BGRA8888_to_argb8u;
#else
    (void) self;
    return NO;
#endif
}

void O2ImageReadTileSpanExtendEdge__largb32f_PRE(O2Image *self, int u, int v,
                                                 O2argb32f *span, int length)
{
    int i;
    O2argb32f *direct;

    v = RI_INT_CLAMP(v, 0, self->_height - 1);

    for (i = 0; i < length && u < 0; u++, i++) {
        direct = O2Image_read_argb32f(self, 0, v, span + i, 1);
        if (direct != NULL)
            span[i] = direct[0];
    }

    // Signed: at or past the right edge there is nothing to copy
    int chunk = RI_MIN(length - i, RI_MAX((NSInteger)self->_width - u, 0));
    direct = O2Image_read_argb32f(self, u, v, span + i, chunk);
    if (direct != NULL) {
        int k;

        for (k = 0; k < chunk; k++)
            span[i + k] = direct[k];
    }
    i += chunk;
    u += chunk;

    for (; i < length; i++) {
        direct = O2Image_read_argb32f(self, self->_width - 1, v, span + i, 1);
        if (direct != NULL)
            span[i] = direct[0];
    }
}

ONYX2D_STATIC_INLINE int cubic_8(int v0, int v1, int v2, int v3, int fraction) {
    int p = (v3 - v2) - (v0 - v1);
    int q = (v0 - v1) - p;

    return RI_INT_CLAMP((p * (fraction * fraction * fraction)) /
                                        (256 * 256 * 256) +
                                (q * fraction * fraction) / (256 * 256) +
                                ((v2 - v0) * fraction) / 256 + v1,
                        0, 255);
}

ONYX2D_STATIC_INLINE O2argb8u bicubic_largb8u_PRE(O2argb8u a, O2argb8u b,
                                                  O2argb8u c, O2argb8u d,
                                                  int fraction)
{
    O2argb8u result;

    result.r = cubic_8(a.r, b.r, c.r, d.r, fraction);
    result.b = cubic_8(a.g, b.g, c.g, d.g, fraction);
    result.g = cubic_8(a.b, b.b, c.b, d.b, fraction);
    result.a = cubic_8(a.a, b.a, c.a, d.a, fraction);

    return result;
}

void O2ImageBicubic_largb8u_PRE(O2Image *self, int x, int y, O2argb8u *span,
                                int length, O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        uv.x -= 0.5f;
        uv.y -= 0.5f;
        int u = RI_FLOOR_TO_INT(uv.x);
        int ufrac = coverageFromZeroToOne(uv.x - u);

        int v = RI_FLOOR_TO_INT(uv.y);
        int vfrac = coverageFromZeroToOne(uv.y - v);

        O2argb8u t0, t1, t2, t3;
        O2argb8u cspan[4];

        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u - 1, v - 1, cspan, 4);
        t0 = bicubic_largb8u_PRE(cspan[0], cspan[1], cspan[2], cspan[3], ufrac);

        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u - 1, v, cspan, 4);
        t1 = bicubic_largb8u_PRE(cspan[0], cspan[1], cspan[2], cspan[3], ufrac);

        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u - 1, v + 1, cspan, 4);
        t2 = bicubic_largb8u_PRE(cspan[0], cspan[1], cspan[2], cspan[3], ufrac);

        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u - 1, v + 2, cspan, 4);
        t3 = bicubic_largb8u_PRE(cspan[0], cspan[1], cspan[2], cspan[3], ufrac);

        span[i] = bicubic_largb8u_PRE(t0, t1, t2, t3, vfrac);

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

ONYX2D_STATIC_INLINE O2Float cubic_f(O2Float v0, O2Float v1, O2Float v2,
                                     O2Float v3, O2Float fraction)
{
    O2Float p = (v3 - v2) - (v0 - v1);
    O2Float q = (v0 - v1) - p;

    return RI_CLAMP((p * (fraction * fraction * fraction)) +
                            (q * fraction * fraction) + ((v2 - v0) * fraction) +
                            v1,
                    0, 1);
}

O2argb32f bicubic_largb32f_PRE(O2argb32f a, O2argb32f b, O2argb32f c,
                               O2argb32f d, O2Float fraction)
{
    return O2argb32fInit(cubic_f(a.r, b.r, c.r, d.r, fraction),
                         cubic_f(a.g, b.g, c.g, d.g, fraction),
                         cubic_f(a.b, b.b, c.b, d.b, fraction),
                         cubic_f(a.a, b.a, c.a, d.a, fraction));
}

void O2ImageBicubic_largb32f_PRE(O2Image *self, int x, int y, O2argb32f *span,
                                 int length, O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        uv.x -= 0.5f;
        uv.y -= 0.5f;
        int u = RI_FLOOR_TO_INT(uv.x);
        O2Float ufrac = uv.x - u;

        int v = RI_FLOOR_TO_INT(uv.y);
        O2Float vfrac = uv.y - v;

        O2argb32f t0, t1, t2, t3;
        O2argb32f cspan[4];

        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, u - 1, v - 1, cspan,
                                                    4);
        t0 = bicubic_largb32f_PRE(cspan[0], cspan[1], cspan[2], cspan[3],
                                  ufrac);

        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, u - 1, v, cspan, 4);
        t1 = bicubic_largb32f_PRE(cspan[0], cspan[1], cspan[2], cspan[3],
                                  ufrac);

        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, u - 1, v + 1, cspan,
                                                    4);
        t2 = bicubic_largb32f_PRE(cspan[0], cspan[1], cspan[2], cspan[3],
                                  ufrac);

        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, u - 1, v + 2, cspan,
                                                    4);
        t3 = bicubic_largb32f_PRE(cspan[0], cspan[1], cspan[2], cspan[3],
                                  ufrac);

        span[i] = bicubic_largb32f_PRE(t0, t1, t2, t3, vfrac);

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

void O2ImageBilinear_largb8u_PRE(O2Image *self, int x, int y, O2argb8u *span,
                                 int length, O2AffineTransform surfaceToImage)
{
    if (length <= 0 || self->_width == 0 || self->_height == 0)
        return;

    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    double a = surfaceToImage.a * COVERAGE_MULTIPLIER_FLOAT;
    double b = surfaceToImage.b * COVERAGE_MULTIPLIER_FLOAT;
    int i;

    du -= 0.5;
    dv -= 0.5;

    // Coordinates are pre-scaled by 256 to avoid float multiplication and
    // subtraction inside the loop for generating the coverage amount.

    du *= COVERAGE_MULTIPLIER_FLOAT;
    dv *= COVERAGE_MULTIPLIER_FLOAT;

    if (surfaceToImage.b == 0.0 && self->_width <= (size_t) (INT_MAX / 4) &&
        self->_height <= (size_t) INT_MAX)
    {
        double duLast = du + (double) (length - 1) * a;
        if (isfinite(du) && isfinite(dv) && isfinite(duLast) &&
            fabs(dv) < 2.0e9 && fabs(du) < 2.0e9 && fabs(duLast) < 2.0e9)
        {
            int uvy = (int) dv;
            int v = uvy >> 8;
            uint32_t fv = (uint32_t) (uvy & 0xFF);
            uint32_t oneMinusFv = inverseCoverage(fv);
            int maxU = (int) self->_width - 1;
            int maxV = (int) self->_height - 1;
            int v0 = RI_INT_CLAMP(v, 0, maxV);
            int v1 = RI_INT_CLAMP(v + 1, 0, maxV);
            BOOL singleRow = (fv == 0 || v0 == v1);
            int uStart = ((int) du) >> 8;
            int uEnd = ((int) duLast) >> 8;
            int uLo = RI_INT_CLAMP(RI_INT_MIN(uStart, uEnd) - 1, 0, maxU);
            int uHi = RI_INT_CLAMP(RI_INT_MAX(uStart, uEnd) + 2, 0, maxU);
            int sliceLen = uHi - uLo + 1;
            enum { kStackRowCap = 512 };
            BOOL isDirect = O2ImageIsDirectBGRA8888(self);

            if (isDirect || sliceLen <= kStackRowCap ||
                (int64_t) sliceLen <= (int64_t) length * 4)
            {
                O2argb8u stack0[kStackRowCap];
                O2argb8u stack1[kStackRowCap];
                O2argb8u *heapBuf = NULL;
                O2argb8u *buf0 = NULL;
                O2argb8u *buf1 = NULL;
                BOOL ok = YES;

                if (!isDirect) {
                    if (sliceLen <= kStackRowCap) {
                        buf0 = stack0;
                        buf1 = stack1;
                    } else {
                        size_t rows = singleRow ? 1u : 2u;
                        if ((size_t) sliceLen > SIZE_MAX / (rows * sizeof(O2argb8u))) {
                            ok = NO;
                        } else {
                            heapBuf = malloc((size_t) sliceLen * rows * sizeof(O2argb8u));
                            if (heapBuf == NULL) {
                                ok = NO;
                            } else {
                                buf0 = heapBuf;
                                buf1 = singleRow ? NULL : heapBuf + sliceLen;
                            }
                        }
                    }
                }

                if (ok) {
                    const O2argb8u *row0 =
                            O2ImageReadRowSlice_largb8u_PRE(self, v0, uLo, sliceLen, buf0);
                    const O2argb8u *row1 = singleRow
                            ? row0
                            : O2ImageReadRowSlice_largb8u_PRE(self, v1, uLo, sliceLen, buf1);

                    if (row0 != NULL && row1 != NULL) {
                        if (singleRow) {
                            for (i = 0; i < length; i++) {
                                int uvx = (int) du;
                                int u = uvx >> 8;
                                uint32_t fu = (uint32_t) (uvx & 0xFF);
                                uint32_t oneMinusFu = inverseCoverage(fu);
                                int i0 = RI_INT_CLAMP(u, uLo, uHi) - uLo;
                                int i1 = RI_INT_CLAMP(u + 1, uLo, uHi) - uLo;
                                span[i] = O2argb8uMultiplyByCoverageAdd(
                                        row0[i0], oneMinusFu, row0[i1], fu);
                                du += a;
                            }
                        } else {
                            for (i = 0; i < length; i++) {
                                int uvx = (int) du;
                                int u = uvx >> 8;
                                uint32_t fu = (uint32_t) (uvx & 0xFF);
                                uint32_t oneMinusFu = inverseCoverage(fu);
                                int i0 = RI_INT_CLAMP(u, uLo, uHi) - uLo;
                                int i1 = RI_INT_CLAMP(u + 1, uLo, uHi) - uLo;
                                O2argb8u c0 = O2argb8uMultiplyByCoverageAdd(
                                        row0[i0], oneMinusFu, row0[i1], fu);
                                O2argb8u c1 = O2argb8uMultiplyByCoverageAdd(
                                        row1[i0], oneMinusFu, row1[i1], fu);
                                span[i] = O2argb8uMultiplyByCoverageAdd(
                                        c0, oneMinusFv, c1, fv);
                                du += a;
                            }
                        }
                        free(heapBuf);
                        return;
                    }
                    free(heapBuf);
                }
            }
        }
    }

    for (i = 0; i < length; i++, x++) {
        int uvx = du;
        int uvy = dv;

        int u = uvx >> 8;
        int v = uvy >> 8;

        uint32_t fu = uvx & 0xFF;
        uint32_t oneMinusFu = inverseCoverage(fu);

        O2argb8u line0[2];
        O2argb8u line1[2];
        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u, v, line0, 2);
        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u, v + 1, line1, 2);

        O2argb8u c0 = O2argb8uMultiplyByCoverageAdd(line0[0], oneMinusFu,
                                                    line0[1], fu);
        O2argb8u c1 = O2argb8uMultiplyByCoverageAdd(line1[0], oneMinusFu,
                                                    line1[1], fu);

        uint32_t fv = uvy & 0xFF;
        uint32_t oneMinusFv = inverseCoverage(fv);

        span[i] = O2argb8uMultiplyByCoverageAdd(c0, oneMinusFv, c1, fv);

        du += a;
        dv += b;
    }
}

void O2ImageBilinear_largb32f_PRE(O2Image *self, int x, int y, O2argb32f *span,
                                  int length, O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        uv.x -= 0.5f;
        uv.y -= 0.5f;
        int u = RI_FLOOR_TO_INT(uv.x);
        int v = RI_FLOOR_TO_INT(uv.y);
        O2argb32f c00c01[2];
        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, u, v, c00c01, 2);

        O2argb32f c01c11[2];
        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, u, v + 1, c01c11, 2);

        O2Float fu = uv.x - (O2Float) u;
        O2Float fv = uv.y - (O2Float) v;
        O2argb32f c0 =
                O2argb32fAdd(O2argb32fMultiplyByFloat(c00c01[0], (1.0f - fu)),
                             O2argb32fMultiplyByFloat(c00c01[1], fu));
        O2argb32f c1 =
                O2argb32fAdd(O2argb32fMultiplyByFloat(c01c11[0], (1.0f - fu)),
                             O2argb32fMultiplyByFloat(c01c11[1], fu));
        span[i] = O2argb32fAdd(O2argb32fMultiplyByFloat(c0, (1.0f - fv)),
                               O2argb32fMultiplyByFloat(c1, fv));

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

void O2ImagePointSampling_largb8u_PRE(O2Image *self, int x, int y,
                                      O2argb8u *span, int length,
                                      O2AffineTransform surfaceToImage)
{
    if (length <= 0 || self->_width == 0 || self->_height == 0)
        return;

    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    if (surfaceToImage.b == 0.0 && self->_width <= (size_t) (INT_MAX / 4) &&
        self->_height <= (size_t) INT_MAX)
    {
        double duLast = du + (double) (length - 1) * surfaceToImage.a;
        double maxAbs = fabs(du) > fabs(duLast) ? fabs(du) : fabs(duLast);
        if (isfinite(du) && isfinite(dv) && isfinite(duLast) &&
            fabs(dv) < 2.0e9 && fabs(du) < 2.0e9 && fabs(duLast) < 2.0e9 &&
            (sizeof(O2Float) == sizeof(double) || maxAbs < 16777216.0) &&
            (double) length * maxAbs * 2.22e-16 < 1.0)
        {
            int maxU = (int) self->_width - 1;
            int maxV = (int) self->_height - 1;
            int v = RI_INT_CLAMP(RI_FLOOR_TO_INT((O2Float) dv), 0, maxV);
            int uStart = RI_FLOOR_TO_INT((O2Float) du);
            int uEnd = RI_FLOOR_TO_INT((O2Float) duLast);
            int uLo = RI_INT_CLAMP(RI_INT_MIN(uStart, uEnd) - 2, 0, maxU);
            int uHi = RI_INT_CLAMP(RI_INT_MAX(uStart, uEnd) + 2, 0, maxU);
            int sliceLen = uHi - uLo + 1;
            enum { kStackRowCap = 512 };
            BOOL isDirect = O2ImageIsDirectBGRA8888(self);

            if (isDirect || sliceLen <= kStackRowCap ||
                (int64_t) sliceLen <= (int64_t) length * 4)
            {
                O2argb8u stack0[kStackRowCap];
                O2argb8u *heapBuf = NULL;
                O2argb8u *buf = NULL;
                BOOL ok = YES;

                if (!isDirect) {
                    if (sliceLen <= kStackRowCap) {
                        buf = stack0;
                    } else if ((size_t) sliceLen > SIZE_MAX / sizeof(O2argb8u)) {
                        ok = NO;
                    } else {
                        heapBuf = malloc((size_t) sliceLen * sizeof(O2argb8u));
                        if (heapBuf == NULL)
                            ok = NO;
                        else
                            buf = heapBuf;
                    }
                }

                if (ok) {
                    const O2argb8u *row =
                            O2ImageReadRowSlice_largb8u_PRE(self, v, uLo, sliceLen, buf);
                    if (row != NULL) {
                        for (i = 0; i < length; i++) {
                            int u = RI_FLOOR_TO_INT((O2Float) du);
                            span[i] = row[RI_INT_CLAMP(u, uLo, uHi) - uLo];
                            du += surfaceToImage.a;
                        }
                        free(heapBuf);
                        return;
                    }
                    free(heapBuf);
                }
            }
        }
    }

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, RI_FLOOR_TO_INT(uv.x),
                                                  RI_FLOOR_TO_INT(uv.y),
                                                  span + i, 1);

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

void O2ImagePointSampling_largb32f_PRE(O2Image *self, int x, int y,
                                       O2argb32f *span, int length,
                                       O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        O2ImageReadTileSpanExtendEdge__largb32f_PRE(self, RI_FLOOR_TO_INT(uv.x),
                                                    RI_FLOOR_TO_INT(uv.y),
                                                    span + i, 1);

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

// Float translate, or float translate with flip
void O2ImageBilinearFloatTranslate_largb8u_PRE(O2Image *self, int x, int y,
                                               O2argb8u *span, int length,
                                               O2AffineTransform surfaceToImage)
{
    if (length <= 0 || self->_width == 0 || self->_height == 0 ||
        length >= INT_MAX)
        return;

    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    du -= 0.5;
    dv -= 0.5;

    O2Float uvx = du;
    O2Float uvy = dv;

    int u = RI_FLOOR_TO_INT(uvx);
    int v = RI_FLOOR_TO_INT(uvy);
    unsigned fu = coverageFromZeroToOne(uvx - (O2Float) u);
    unsigned oneMinusFu = inverseCoverage(fu);
    unsigned fv = coverageFromZeroToOne(uvy - (O2Float) v);
    unsigned oneMinusFv = inverseCoverage(fv);

    if (self->_width <= (size_t) (INT_MAX / 4) && self->_height <= (size_t) INT_MAX &&
        v < INT_MAX) {
        int maxV = (int) self->_height - 1;
        int v0 = RI_INT_CLAMP(v, 0, maxV);
        int v1 = RI_INT_CLAMP(v + 1, 0, maxV);
        BOOL singleRow = (fv == 0 || v0 == v1);
        int lineLen = length + 1;
        enum { kStackLineCap = 513 };
        O2argb8u stack0[kStackLineCap];
        O2argb8u stack1[kStackLineCap];
        O2argb8u *heapBuf = NULL;
        O2argb8u *buf0 = NULL;
        O2argb8u *buf1 = NULL;
        BOOL interior = (u >= 0 && (int64_t) u + (int64_t) length < (int64_t) self->_width);
        BOOL isDirect = interior && O2ImageIsDirectBGRA8888(self);
        BOOL ok = YES;

        if (!isDirect) {
            if (lineLen <= kStackLineCap) {
                buf0 = stack0;
                buf1 = stack1;
            } else {
                size_t rows = singleRow ? 1u : 2u;
                if ((size_t) lineLen > SIZE_MAX / (rows * sizeof(O2argb8u))) {
                    ok = NO;
                } else {
                    heapBuf = malloc((size_t) lineLen * rows * sizeof(O2argb8u));
                    if (heapBuf == NULL) {
                        ok = NO;
                    } else {
                        buf0 = heapBuf;
                        buf1 = singleRow ? NULL : heapBuf + lineLen;
                    }
                }
            }
        }

        if (ok) {
            const O2argb8u *line0 = NULL;
            const O2argb8u *line1 = NULL;

            if (interior) {
                line0 = O2ImageReadRowSlice_largb8u_PRE(self, v0, u, lineLen, buf0);
                line1 = singleRow
                        ? line0
                        : O2ImageReadRowSlice_largb8u_PRE(self, v1, u, lineLen, buf1);
            } else {
                O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u, v0, buf0, lineLen);
                line0 = buf0;
                if (singleRow) {
                    line1 = buf0;
                } else {
                    O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u, v1, buf1, lineLen);
                    line1 = buf1;
                }
            }

            if (line0 != NULL && line1 != NULL) {
                if (singleRow) {
                    for (i = 0; i < length; i++)
                        span[i] = O2argb8uMultiplyByCoverageAdd(
                                line0[i], oneMinusFu, line0[i + 1], fu);
                } else {
                    for (i = 0; i < length; i++) {
                        O2argb8u c0 = O2argb8uMultiplyByCoverageAdd(
                                line0[i], oneMinusFu, line0[i + 1], fu);
                        O2argb8u c1 = O2argb8uMultiplyByCoverageAdd(
                                line1[i], oneMinusFu, line1[i + 1], fu);
                        span[i] = O2argb8uMultiplyByCoverageAdd(
                                c0, oneMinusFv, c1, fv);
                    }
                }
                free(heapBuf);
                return;
            }
            free(heapBuf);
        }
    }

    for (i = 0; i < length; i++) {
        O2argb8u l0[2], l1[2];
        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u + i, v + 0, l0, 2);
        O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, u + i, v + 1, l1, 2);
        O2argb8u c0 = O2argb8uMultiplyByCoverageAdd(l0[0], oneMinusFu, l0[1], fu);
        O2argb8u c1 = O2argb8uMultiplyByCoverageAdd(l1[0], oneMinusFu, l1[1], fu);
        span[i] = O2argb8uMultiplyByCoverageAdd(c0, oneMinusFv, c1, fv);
    }
}

// Translate or translate with -1 flip
void O2ImageIntegerTranslate_largb8u_PRE(O2Image *self, int x, int y,
                                         O2argb8u *span, int length,
                                         O2AffineTransform surfaceToImage)
{
    int du = x + surfaceToImage.tx;
    int dv = ((y + 0.5) * surfaceToImage.d + surfaceToImage.ty) - 0.5;

    O2ImageReadTileSpanExtendEdge_largb8u_PRE(self, du, dv, span, length);
}

// clamp premultiplied color to alpha to enforce consistency
ONYX2D_STATIC void clampSpan_largb32f_PRE(O2argb32f *span, int length) {
    int i;

    for (i = 0; i < length; i++) {
        span[i].r = RI_MIN(span[i].r, span[i].a);
        span[i].g = RI_MIN(span[i].g, span[i].a);
        span[i].b = RI_MIN(span[i].b, span[i].a);
    }
}

ONYX2D_STATIC_INLINE void O2RGBPremultiplySpan(O2argb32f *span, int length) {
    int i;

    for (i = 0; i < length; i++) {
        span[i].r *= span[i].a;
        span[i].g *= span[i].a;
        span[i].b *= span[i].a;
    }
}

O2argb8u *O2Image_read_argb8u(O2Image *self, int x, int y, O2argb8u *span,
                              int length)
{
    return self->_read_argb8u(self, x, y, span, length);
}

O2argb32f *O2Image_read_argb32f(O2Image *self, int x, int y, O2argb32f *span,
                                int length)
{
    O2argb32f *direct = self->_read_argb32f(self, x, y, span, length);

    if (direct != NULL)
        span = direct;

    if (self->_clampExternalPixels)
        clampSpan_largb32f_PRE(span,
                               length); // We don't need to do this for
                                        // internally generated images (context)

    return NULL;
}

uint8_t *O2Image_read_a8u(O2Image *self, int x, int y, uint8_t *coverage,
                          int length)
{
    return self->_read_a8u(self, x, y, coverage, length);
}

O2Float *O2ImageReadSpan_Af_MASK(O2Image *self, int x, int y, O2Float *coverage,
                                 int length)
{
    return self->_read_a32f(self, x, y, coverage, length);
}

void O2ImageReadTexelTileRepeat_largb8u_PRE(O2Image *self, int u, int v,
                                            O2argb8u *span, int length)
{
    int i;

    v = RI_INT_MOD(v, self->_height);

    for (i = 0; i < length; i++, u++) {
        u = RI_INT_MOD(u, self->_width);

        O2argb8u *direct = O2Image_read_argb8u(self, u, v, span + i, 1);

        if (direct != NULL)
            span[i] = direct[0];
    }
}

void O2ImageReadTexelTileRepeat_largb32f_PRE(O2Image *self, int u, int v,
                                             O2argb32f *span, int length)
{
    int i;

    v = RI_INT_MOD(v, self->_height);

    for (i = 0; i < length; i++, u++) {
        u = RI_INT_MOD(u, self->_width);

        O2argb32f *direct = O2Image_read_argb32f(self, u, v, span + i, 1);
        if (direct != NULL)
            span[i] = direct[0];
    }
}

void O2ImagePattern_Bilinear(O2Image *self, O2Float x, O2Float y,
                             O2argb32f *span, int length,
                             O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        uv.x -= 0.5f;
        uv.y -= 0.5f;
        int u = RI_FLOOR_TO_INT(uv.x);
        int v = RI_FLOOR_TO_INT(uv.y);
        O2argb32f c00c01[2];
        O2ImageReadTexelTileRepeat_largb32f_PRE(self, u, v, c00c01, 2);

        O2argb32f c01c11[2];
        O2ImageReadTexelTileRepeat_largb32f_PRE(self, u, v + 1, c01c11, 2);

        O2Float fu = uv.x - (O2Float) u;
        O2Float fv = uv.y - (O2Float) v;
        O2argb32f c0 =
                O2argb32fAdd(O2argb32fMultiplyByFloat(c00c01[0], (1.0f - fu)),
                             O2argb32fMultiplyByFloat(c00c01[1], fu));
        O2argb32f c1 =
                O2argb32fAdd(O2argb32fMultiplyByFloat(c01c11[0], (1.0f - fu)),
                             O2argb32fMultiplyByFloat(c01c11[1], fu));
        span[i] = O2argb32fAdd(O2argb32fMultiplyByFloat(c0, (1.0f - fv)),
                               O2argb32fMultiplyByFloat(c1, fv));

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

void O2ImagePattern_PointSampling_largb8u_PRE(O2Image *self, O2Float x,
                                              O2Float y, O2argb8u *span,
                                              int length,
                                              O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        O2ImageReadTexelTileRepeat_largb8u_PRE(self, RI_FLOOR_TO_INT(uv.x),
                                               RI_FLOOR_TO_INT(uv.y), span + i,
                                               1);

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

void O2ImagePattern_PointSampling_largb32f_PRE(O2Image *self, O2Float x,
                                               O2Float y, O2argb32f *span,
                                               int length,
                                               O2AffineTransform surfaceToImage)
{
    double du = (x + 0.5) * surfaceToImage.a + (y + 0.5) * surfaceToImage.c +
                surfaceToImage.tx;
    double dv = (x + 0.5) * surfaceToImage.b + (y + 0.5) * surfaceToImage.d +
                surfaceToImage.ty;
    int i;

    for (i = 0; i < length; i++, x++) {
        O2Point uv = O2PointMake(du, dv);

        O2ImageReadTexelTileRepeat_largb32f_PRE(self, RI_FLOOR_TO_INT(uv.x),
                                                RI_FLOOR_TO_INT(uv.y), span + i,
                                                1);

        du += surfaceToImage.a;
        dv += surfaceToImage.b;
    }
}

void O2ImageReadPatternSpan_largb8u_PRE(O2Image *self, O2Float x, O2Float y,
                                        O2argb8u *span, int length,
                                        O2AffineTransform surfaceToImage,
                                        O2PatternTiling distortion)
{

    switch (distortion) {
    case kO2PatternTilingNoDistortion:
    case kO2PatternTilingConstantSpacingMinimalDistortion:
    case kO2PatternTilingConstantSpacing:
        O2ImagePattern_PointSampling_largb8u_PRE(self, x, y, span, length,
                                                 surfaceToImage);
        break;
    }
}

void O2ImageReadPatternSpan_largb32f_PRE(O2Image *self, O2Float x, O2Float y,
                                         O2argb32f *span, int length,
                                         O2AffineTransform surfaceToImage,
                                         O2PatternTiling distortion)
{

    switch (distortion) {
    case kO2PatternTilingNoDistortion:
        O2ImagePattern_PointSampling_largb32f_PRE(self, x, y, span, length,
                                                  surfaceToImage);
        break;

    case kO2PatternTilingConstantSpacingMinimalDistortion:
    case kO2PatternTilingConstantSpacing:
    default:
        O2ImagePattern_Bilinear(self, x, y, span, length, surfaceToImage);
        break;
    }
}

- (NSString *) description {
    return [NSString
            stringWithFormat:
                    @"<%@:%p> "
                    @"width=%zu,height=%zu,bpc=%zu,bpp=%zu,bpr=%zu,bminfo=%x data "
                    @"length=%zu",
                    [self class], self, _width, _height, _bitsPerComponent,
                    _bitsPerPixel, _bytesPerRow, _bitmapInfo,
                    [_provider length]];
}

@end
