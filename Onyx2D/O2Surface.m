/*------------------------------------------------------------------------
 *
 * Derivative of the OpenVG 1.0.1 Reference Implementation
 * -------------------------------------
 *
 * Copyright (c) 2007 The Khronos Group Inc.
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

#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2DataProvider.h>
#import <Onyx2D/O2Surface.h>
#include <limits.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>

@implementation O2Surface

#define RI_MAX_GAUSSIAN_STD_DEVIATION 128.0f

/*-------------------------------------------------------------------*/ /*!
                                                                         * \brief
                                                                         * Converts
                                                                         * from
                                                                         * the
                                                                         * current
                                                                         * internal
                                                                         * format
                                                                         * to
                                                                         * another.
                                                                         * \param
                                                                         * \return
                                                                         * \note
                                                                         */
/*-------------------------------------------------------------------*/

// From Section 3.4.2 of OpenVG 1.0.1 spec
// 1: sRGB = gamma(lRGB)
// 2: lRGB = invgamma(sRGB)
// 3: lL = 0.2126 lR + 0.7152 lG + 0.0722 lB
// 4: lRGB = lL
// 5: sL = gamma(lL)
// 6: lL = invgamma(sL)
// 7: sRGB = sL

// Source/Dest lRGB sRGB   lL   sL
// lRGB          —    1    3    3,5
// sRGB          2    —    2,3  2,3,5
// lL            4    4,1  —    5
// sL            7,2  7    6    —

#if 0
// Can't use 'gamma' ?
static O2Float dogamma(O2Float c)
{    
	if( c <= 0.00304f )
		c *= 12.92f;
	else
		c = 1.0556f * (O2Float)pow(c, 1.0f/2.4f) - 0.0556f;
	return c;
}

static O2Float invgamma(O2Float c)
{
	if( c <= 0.03928f )
		c /= 12.92f;
	else
		c = (O2Float)pow((c + 0.0556f)/1.0556f, 2.4f);
	return c;
}

#endif
// An RGB pixel stored in a gray surface becomes the gray of the same luminance: the components are
// decoded with the sRGB curve, weighted with the luminance row of the sRGB primaries adapted to D50, and the
// result is encoded with the sRGB curve again. Plain gray pixels keep their value.
// QUIRK: macOS stores 130 for sRGB red and 145 for (0.2, 0.6, 0.9) in an 8-bit gray bitmap context, which is
// this conversion; weighting the encoded components (0.2126, 0.7152, 0.0722) would give 54 and 119. Evidence:
// black-box observation on macOS 26.7.3 (tier 2), mac-probes/v470-bitmap-context-formats.c.
// Test: gray8-bitmap-context.c (rgb fill into the gray context).
static O2Float grayFromEncodedRGB(O2Float r, O2Float g, O2Float b) {
    if (r == g && g == b)
        return r;

    O2Float linear[3] = {r, g, b};
    int i;
    for (i = 0; i < 3; i++) {
        O2Float c = linear[i] < 0 ? 0 : (linear[i] > 1 ? 1 : linear[i]);
        linear[i] = (c <= 0.04045f) ? c / 12.92f
                                    : powf((c + 0.055f) / 1.055f, 2.4f);
    }
    O2Float y = 0.2225f * linear[0] + 0.7169f * linear[1] + 0.0606f * linear[2];
    return (y <= 0.0031308f) ? y * 12.92f
                             : 1.055f * powf(y, 1.0f / 2.4f) - 0.055f;
}

// Premultiplied input: the gray is taken from the color without the alpha and multiplied by it again.
static O2Float premultipliedGray(O2Float r, O2Float g, O2Float b, O2Float a) {
    if (a <= 0)
        return 0;
    if (a >= 1)
        return grayFromEncodedRGB(r, g, b);
    return grayFromEncodedRGB(r / a, g / a, b / a) * a;
}

static void colorToBytesLittle(O2Float32 color, uint8_t *scanline) {
    union {
        unsigned char bytes[4];
        O2Float32 f;
    } u;

    u.f = color;

#ifdef __LITTLE_ENDIAN__
    scanline[0] = u.bytes[0];
    scanline[1] = u.bytes[1];
    scanline[2] = u.bytes[2];
    scanline[3] = u.bytes[3];
#else
    scanline[3] = u.bytes[0];
    scanline[2] = u.bytes[1];
    scanline[1] = u.bytes[2];
    scanline[0] = u.bytes[3];
#endif
}

static void O2SurfaceWrite_argb32f_to_argb32fLittle(O2Surface *self, int x,
                                                    int y, O2argb32f *span,
                                                    int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 16;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        colorToBytesLittle(rgba.r, scanline);
        scanline += 4;
        colorToBytesLittle(rgba.g, scanline);
        scanline += 4;
        colorToBytesLittle(rgba.b, scanline);
        scanline += 4;
        colorToBytesLittle(rgba.a, scanline);
        scanline += 4;
    }
}

static void colorToBytesBig(O2Float32 color, uint8_t *scanline) {
    union {
        unsigned char bytes[4];
        O2Float32 f;
    } u;

    u.f = color;

#ifdef __BIG_ENDIAN__
    scanline[0] = u.bytes[0];
    scanline[1] = u.bytes[1];
    scanline[2] = u.bytes[2];
    scanline[3] = u.bytes[3];
#else
    scanline[3] = u.bytes[0];
    scanline[2] = u.bytes[1];
    scanline[1] = u.bytes[2];
    scanline[0] = u.bytes[3];
#endif
}

static void O2SurfaceWrite_argb32f_to_argb32fBig(O2Surface *self, int x, int y,
                                                 O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 16;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        colorToBytesBig(rgba.r, scanline);
        scanline += 4;
        colorToBytesBig(rgba.g, scanline);
        scanline += 4;
        colorToBytesBig(rgba.b, scanline);
        scanline += 4;
        colorToBytesBig(rgba.a, scanline);
        scanline += 4;
    }
}

static unsigned char colorToNibble(O2Float c) {
    return RI_INT_MIN(RI_INT_MAX(RI_FLOOR_TO_INT(c * (O2Float) 0xF + 0.5f), 0),
                      0xF);
}

static void O2SurfaceWrite_argb32f_to_GA88(O2Surface *self, int x, int y,
                                           O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 2;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = O2ByteFromFloat(
                premultipliedGray(rgba.r, rgba.g, rgba.b, rgba.a));
        *scanline++ = O2ByteFromFloat(rgba.a);
    }
}

static void O2SurfaceWrite_argb8u_to_GA88(O2Surface *self, int x, int y,
                                          O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 2;
    for (i = 0; i < length; i++) {
        O2argb8u rgba = *span++;

        *scanline++ = O2ByteFromFloat(
                premultipliedGray(rgba.r / 255.0f, rgba.g / 255.0f,
                                  rgba.b / 255.0f, rgba.a / 255.0f));
        *scanline++ = rgba.a;
    }
}

static void O2SurfaceWrite_argb32f_to_G8(O2Surface *self, int x, int y,
                                         O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        // The surface has no alpha: the pixel is the blended, opaque result.
        *scanline++ = O2ByteFromFloat(
                grayFromEncodedRGB(rgba.r, rgba.g, rgba.b));
    }
}

static void O2SurfaceWrite_argb8u_to_G8(O2Surface *self, int x, int y,
                                        O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x;
    for (i = 0; i < length; i++) {
        O2argb8u rgba = *span++;

        if (rgba.r == rgba.g && rgba.g == rgba.b)
            *scanline++ = rgba.r;
        else
            *scanline++ = O2ByteFromFloat(grayFromEncodedRGB(
                    rgba.r / 255.0f, rgba.g / 255.0f, rgba.b / 255.0f));
    }
}

// Alpha-only surfaces: the pixel is the alpha of the blended result, there is no color.
static void O2SurfaceWrite_argb32f_to_A8(O2Surface *self, int x, int y,
                                         O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x;
    for (i = 0; i < length; i++)
        *scanline++ = O2ByteFromFloat((span++)->a);
}

static void O2SurfaceWrite_argb8u_to_A8(O2Surface *self, int x, int y,
                                        O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x;
    for (i = 0; i < length; i++)
        *scanline++ = (span++)->a;
}

static void O2SurfaceWrite_argb32f_to_argb8u(O2Surface *self, int x, int y,
                                             O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = O2ByteFromFloat(rgba.r);
        *scanline++ = O2ByteFromFloat(rgba.g);
        *scanline++ = O2ByteFromFloat(rgba.b);
        *scanline++ = O2ByteFromFloat(rgba.a);
    }
}

static void O2SurfaceWrite_argb8u_to_argb8u(O2Surface *self, int x, int y,
                                            O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u rgba = *span++;

        *scanline++ = rgba.r;
        *scanline++ = rgba.g;
        *scanline++ = rgba.b;
        *scanline++ = rgba.a;
    }
}

static void O2SurfaceWrite_argb32f_to_ABGR8888(O2Surface *self, int x, int y,
                                               O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = O2ByteFromFloat(rgba.a);
        *scanline++ = O2ByteFromFloat(rgba.b);
        *scanline++ = O2ByteFromFloat(rgba.g);
        *scanline++ = O2ByteFromFloat(rgba.r);
    }
}

static void O2SurfaceWrite_argb8u_to_ABGR8888(O2Surface *self, int x, int y,
                                              O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u rgba = *span++;

        *scanline++ = rgba.a;
        *scanline++ = rgba.b;
        *scanline++ = rgba.g;
        *scanline++ = rgba.r;
    }
}

static void O2SurfaceWrite_argb8u_to_BGRA8888(O2Surface *self, int x, int y,
                                              O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u rgba = *span++;

        *scanline++ = rgba.b;
        *scanline++ = rgba.g;
        *scanline++ = rgba.r;
        *scanline++ = rgba.a;
    }
}

static void O2SurfaceWrite_argb8u_to_XRGB8888(O2Surface *self, int x, int y,
                                              O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow + x * 4;
    for (int i = 0; i < length; ++i) {
        *scanline++ = 255;
        *scanline++ = span[i].r;
        *scanline++ = span[i].g;
        *scanline++ = span[i].b;
    }
}

static void O2SurfaceWrite_argb8u_to_ARGB8888(O2Surface *self, int x, int y,
                                              O2argb8u *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb8u rgba = *span++;

        *scanline++ = rgba.a;
        *scanline++ = rgba.r;
        *scanline++ = rgba.g;
        *scanline++ = rgba.b;
    }
}

static void O2SurfaceWrite_argb32f_to_RGBA4444(O2Surface *self, int x, int y,
                                               O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 2;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = colorToNibble(rgba.r) << 4 | colorToNibble(rgba.g);
        *scanline++ = colorToNibble(rgba.b) << 4 | colorToNibble(rgba.a);
    }
}

static void O2SurfaceWrite_argb32f_to_BARG4444(O2Surface *self, int x, int y,
                                               O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 2;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = colorToNibble(rgba.b) << 4 | colorToNibble(rgba.a);
        *scanline++ = colorToNibble(rgba.r) << 4 | colorToNibble(rgba.g);
    }
}

static void O2SurfaceWrite_argb32f_to_RGBA2222(O2Surface *self, int x, int y,
                                               O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = colorToNibble(rgba.a) << 6 | colorToNibble(rgba.a) << 6 |
                      colorToNibble(rgba.a) << 2 | colorToNibble(rgba.b);
    }
}

static void O2SurfaceWrite_argb32f_to_CMYK8888(O2Surface *self, int x, int y,
                                               O2argb32f *span, int length)
{
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow;
    int i;

    scanline += x * 4;
    for (i = 0; i < length; i++) {
        O2argb32f rgba = *span++;

        *scanline++ = O2ByteFromFloat(1.0 - rgba.r);
        *scanline++ = O2ByteFromFloat(1.0 - rgba.g);
        *scanline++ = O2ByteFromFloat(1.0 - rgba.b);
        *scanline++ = O2ByteFromFloat(0);
    }
}

static void O2SurfaceWrite_argb32f_to_argb8u_to_ANY(O2Surface *self, int x,
                                                    int y, O2argb32f *span,
                                                    int length)
{
    O2argb8u span8888[256];

    while (length > 0) {
        int chunk = length < 256 ? length : 256;
        int i;

        for (i = 0; i < chunk; i++) {
            O2argb32f rgba = *span++;

            span8888[i].r = O2ByteFromFloat(rgba.r);
            span8888[i].g = O2ByteFromFloat(rgba.g);
            span8888[i].b = O2ByteFromFloat(rgba.b);
            span8888[i].a = O2ByteFromFloat(rgba.a);
        }
        self->_writeargb8u(self, x, y, span8888, chunk);
        length -= chunk;
        if (length == 0)
            break;
        x += chunk;
    }
}

// 16-bit integer components, the gray one or R, G, B, A in this order, each big- or little-endian
static void putComponent16(uint8_t *bytes, O2Float32 value, BOOL little)
{
    unsigned word = value > 0 ? (value < 1 ? (unsigned) (value * 65535 + 0.5f) : 65535) : 0;

    bytes[little ? 1 : 0] = word >> 8;
    bytes[little ? 0 : 1] = word & 0xff;
}

static void O2SurfaceWrite_argb32f_to_16(O2Surface *self, int x, int y, O2argb32f *span, int length)
{
    O2BitmapInfo order = self->_bitmapInfo & kO2BitmapByteOrderMask;
    BOOL little = order == kO2BitmapByteOrder16Little || order == kO2BitmapByteOrder32Little;
    uint8_t *scanline = self->_pixelBytes + y * self->_bytesPerRow + x * (self->_bitsPerPixel / 8);

    for (int i = 0; i < length; i++) {
        O2argb32f c = *span++;

        if (self->_bitsPerPixel == 16) {
            putComponent16(scanline, premultipliedGray(c.r, c.g, c.b, c.a), little);
            scanline += 2;
        } else {
            putComponent16(scanline, c.r, little);
            putComponent16(scanline + 2, c.g, little);
            putComponent16(scanline + 4, c.b, little);
            putComponent16(scanline + 6,
                           (self->_bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaNoneSkipLast ? 1 : c.a,
                           little);
            scanline += 8;
        }
    }
}

static void O2SurfaceWrite_argb8u_to_16(O2Surface *self, int x, int y, O2argb8u *span, int length)
{
    O2argb32f floats[64];

    for (int done = 0; done < length; done += 64) {
        int chunk = length - done < 64 ? length - done : 64;

        for (int i = 0; i < chunk; i++) {
            floats[i].r = span[done + i].r / 255.0f;
            floats[i].g = span[done + i].g / 255.0f;
            floats[i].b = span[done + i].b / 255.0f;
            floats[i].a = span[done + i].a / 255.0f;
        }
        O2SurfaceWrite_argb32f_to_16(self, x + done, y, floats, chunk);
    }
}

static BOOL initFunctionsForParameters(O2Surface *self, size_t bitsPerComponent,
                                       size_t bitsPerPixel,
                                       O2ColorSpaceRef colorSpace,
                                       O2BitmapInfo bitmapInfo)
{
    self->_writeargb32f = O2SurfaceWrite_argb32f_to_argb8u_to_ANY; // default

    switch (bitsPerComponent) {

    case 16:
        // The formats bitmap contexts have: RGB with the alpha or a skipped component last, gray without alpha
        if (([colorSpace type] == kO2ColorSpaceModelRGB && bitsPerPixel == 64) ||
            ([colorSpace type] == kO2ColorSpaceModelMonochrome && bitsPerPixel == 16)) {
            self->_writeargb32f = O2SurfaceWrite_argb32f_to_16;
            self->_writeargb8u = O2SurfaceWrite_argb8u_to_16;
            return YES;
        }
        break;

    case 32:
        switch (bitsPerPixel) {
        case 32:
            break;
        case 128:
            switch (bitmapInfo & kO2BitmapByteOrderMask) {
            case kO2BitmapByteOrderDefault:
            case kO2BitmapByteOrder16Little:
            case kO2BitmapByteOrder32Little:
                self->_writeargb32f = O2SurfaceWrite_argb32f_to_argb32fLittle;
                return YES;

            case kO2BitmapByteOrder16Big:
            case kO2BitmapByteOrder32Big:
                self->_writeargb32f = O2SurfaceWrite_argb32f_to_argb32fBig;
                return YES;
            }
        }
        break;

    case 8:
        switch (bitsPerPixel) {

        case 8:
            if ((bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaOnly) {
                self->_writeargb32f = O2SurfaceWrite_argb32f_to_A8;
                self->_writeargb8u = O2SurfaceWrite_argb8u_to_A8;
                return YES;
            }
            self->_writeargb32f = O2SurfaceWrite_argb32f_to_G8;
            self->_writeargb8u = O2SurfaceWrite_argb8u_to_G8;
            return YES;

        case 16:
            self->_writeargb32f = O2SurfaceWrite_argb32f_to_GA88;
            self->_writeargb8u = O2SurfaceWrite_argb8u_to_GA88;
            return YES;

        case 24:
            break;

        case 32:
            if ([colorSpace type] == kO2ColorSpaceModelRGB) {

                switch (bitmapInfo & kO2BitmapAlphaInfoMask) {
                case kO2ImageAlphaNone:
                    break;

                case kO2ImageAlphaNoneSkipLast:
                case kO2ImageAlphaLast:
                case kO2ImageAlphaPremultipliedLast:
                    switch (bitmapInfo & kO2BitmapByteOrderMask) {
                    case kO2BitmapByteOrder16Little:
                    case kO2BitmapByteOrder32Little:
                        self->_writeargb32f =
                                O2SurfaceWrite_argb32f_to_ABGR8888;
                        self->_writeargb8u = O2SurfaceWrite_argb8u_to_ABGR8888;
                        return YES;

                    // With the alpha last, the default byte order is R, G, B, A in memory
                    case kO2BitmapByteOrderDefault:
                    case kO2BitmapByteOrder16Big:
                    case kO2BitmapByteOrder32Big:
                        self->_writeargb32f = O2SurfaceWrite_argb32f_to_argb8u;
                        self->_writeargb8u = O2SurfaceWrite_argb8u_to_argb8u;
                        return YES;
                    }

                    break;

                case kO2ImageAlphaPremultipliedFirst:
                    switch (bitmapInfo & kO2BitmapByteOrderMask) {
                    case kO2BitmapByteOrder16Little:
                    case kO2BitmapByteOrder32Little:
                        self->_writeargb8u = O2SurfaceWrite_argb8u_to_BGRA8888;
                        return YES;

                    // With the alpha first, the default byte order is A, R, G, B in memory
                    case kO2BitmapByteOrderDefault:
                    case kO2BitmapByteOrder16Big:
                    case kO2BitmapByteOrder32Big:
                        self->_writeargb8u = O2SurfaceWrite_argb8u_to_ARGB8888;
                        return YES;
                    }
                    break;

                case kO2ImageAlphaFirst:
                    break;

                case kO2ImageAlphaNoneSkipFirst:
                    switch (bitmapInfo & kO2BitmapByteOrderMask) {
                    case kO2BitmapByteOrder16Little:
                    case kO2BitmapByteOrder32Little:
                        self->_writeargb8u = O2SurfaceWrite_argb8u_to_BGRA8888;
                        return YES;
                    case kO2BitmapByteOrderDefault:
                    case kO2BitmapByteOrder16Big:
                    case kO2BitmapByteOrder32Big:
                        self->_writeargb8u = O2SurfaceWrite_argb8u_to_XRGB8888;
                        return YES;
                    }
                    break;
                }
            } else if ([colorSpace type] == kO2ColorSpaceModelCMYK) {
                switch (bitmapInfo & kO2BitmapByteOrderMask) {
                case kO2BitmapByteOrderDefault:
                case kO2BitmapByteOrder16Little:
                case kO2BitmapByteOrder32Little:
                    break;

                case kO2BitmapByteOrder16Big:
                case kO2BitmapByteOrder32Big:
                    self->_writeargb32f = O2SurfaceWrite_argb32f_to_CMYK8888;
                    return YES;
                }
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
            case kO2BitmapByteOrderDefault:
            case kO2BitmapByteOrder16Little:
            case kO2BitmapByteOrder32Little:
                self->_writeargb32f = O2SurfaceWrite_argb32f_to_BARG4444;
                return YES;

            case kO2BitmapByteOrder16Big:
            case kO2BitmapByteOrder32Big:
                self->_writeargb32f = O2SurfaceWrite_argb32f_to_RGBA4444;
                return YES;
            }
        }
        break;

    case 2:
        switch (bitsPerPixel) {
        case 2:
            break;
        case 6:
            break;
        case 8:
            self->_writeargb32f = O2SurfaceWrite_argb32f_to_RGBA2222;
            return YES;
        }
        break;

    case 1:
        switch (bitsPerPixel) {
        case 1:
            //  self->_writeargb32f=O2SurfaceWriteSpan_largb32f_PRE_01;
            return YES;

        case 3:
            break;
        }
        break;
    }
    return NO;
}

// The size of a pixel of a surface. Most formats are 32 bits per pixel; 8-bit gray surfaces are 8 bits per
// pixel, or 16 with an alpha channel (premultiplied last, or skipped last). An alpha-only surface (no color
// space) holds one 8-bit alpha value per pixel.
static int bitsPerPixelForParameters(size_t bitsPerComponent,
                                     O2ColorSpaceRef colorSpace,
                                     O2BitmapInfo bitmapInfo)
{
    if (bitsPerComponent == 8 &&
        (bitmapInfo & kO2BitmapAlphaInfoMask) == kO2ImageAlphaOnly)
        return 8;
    if (colorSpace != NULL && bitsPerComponent == 16 && (bitmapInfo & kO2BitmapFloatComponents) == 0) {
        O2BitmapInfo alpha = bitmapInfo & kO2BitmapAlphaInfoMask;

        if ([colorSpace type] == kO2ColorSpaceModelRGB &&
            (alpha == kO2ImageAlphaPremultipliedLast || alpha == kO2ImageAlphaNoneSkipLast))
            return 64;
        if ([colorSpace type] == kO2ColorSpaceModelMonochrome && alpha == kO2ImageAlphaNone)
            return 16;
    }
    if (colorSpace != NULL && bitsPerComponent == 8 &&
        [colorSpace type] == kO2ColorSpaceModelMonochrome) {
        switch (bitmapInfo & kO2BitmapAlphaInfoMask) {
        case kO2ImageAlphaNone:
            return 8;
        case kO2ImageAlphaPremultipliedLast:
        case kO2ImageAlphaNoneSkipLast:
            return 16;
        }
    }
    return 32;
}

// Large owned surfaces (>= 64 KiB) use anonymous mmap so the kernel supplies
// demand-zero pages on first write instead of eagerly memset-ing megabytes
// of recycled heap memory, and munmap returns physical pages immediately.
static const size_t kO2SurfaceMmapThreshold = 64 * 1024;

static void o2SurfaceReleaseMmap(void *info, const void *data, size_t size) {
    (void) info;
    if (data != NULL && size > 0)
        munmap((void *) data, size);
}

static O2DataProvider *o2SurfaceCreateOwnedProvider(size_t size) {
    if (size >= kO2SurfaceMmapThreshold) {
        void *mem = mmap(NULL, size, PROT_READ | PROT_WRITE,
                         MAP_PRIVATE | MAP_ANON, -1, 0);
        if (mem == MAP_FAILED)
            return nil;
        O2DataProvider *provider = O2DataProviderCreateWithData(
                NULL, mem, size, o2SurfaceReleaseMmap);
        if (provider == nil)
            munmap(mem, size);
        return provider;
    }

    NSMutableData *data = [[NSMutableData alloc] initWithLength: size];
    if (data == nil)
        return nil;
    O2DataProvider *provider =
            O2DataProviderCreateWithCFData((CFDataRef) data);
    [data release];
    return provider;
}

- initWithBytes: (void *) bytes
                   width: (size_t) width
                  height: (size_t) height
        bitsPerComponent: (size_t) bitsPerComponent
             bytesPerRow: (size_t) bytesPerRow
              colorSpace: (O2ColorSpaceRef) colorSpace
              bitmapInfo: (O2BitmapInfo) bitmapInfo
{
    O2DataProvider *provider;
    int bitsPerPixel =
            bitsPerPixelForParameters(bitsPerComponent, colorSpace, bitmapInfo);

    // Both local rejection and superclass initialization failure call dealloc.
    // Establish the mutex before either path can destroy it.
    pthread_mutex_init(&_lock, NULL);
    if (width > SIZE_MAX / (size_t)bitsPerPixel) {
        [self release];
        return nil;
    }
    size_t minimumRowBytes = width * (size_t)bitsPerPixel / 8;
    size_t effectiveRowBytes = bytesPerRow;
    if (bytes == NULL && effectiveRowBytes < minimumRowBytes)
        effectiveRowBytes = minimumRowBytes;
    if ((bytes != NULL && bytesPerRow < minimumRowBytes) ||
        (effectiveRowBytes != 0 && height > SIZE_MAX / effectiveRowBytes)) {
        [self release];
        return nil;
    }

    if (bytes != NULL) {
        // Released explicitly below, not autoreleased: a program that makes
        // bitmap contexts without an autorelease pool would never free it.
        provider = [[O2DataProvider alloc] initWithBytes: bytes
                                                  length: bytesPerRow * height];
        m_ownsData = NO;
    } else {
        if (bytesPerRow > 0 && bytesPerRow < (width * bitsPerPixel) / 8) {
            NSLog(@"invalid bytes per row=%zu", bytesPerRow);
            bytesPerRow = 0;
        }

        if (bytesPerRow == 0)
            bytesPerRow = (width * bitsPerPixel) / 8;

        // Zeroed; owned by the provider and released explicitly (see above):
        // the pixels of a context made with no data of the caller's are this
        // buffer, and it must go with the context.
        provider = o2SurfaceCreateOwnedProvider(bytesPerRow * height);
        if (provider == nil) {
            [self release];
            return nil;
        }
        m_ownsData = YES;
    }

    if ([super initWithWidth: width
                          height: height
                bitsPerComponent: bitsPerComponent
                    bitsPerPixel: bitsPerPixel
                     bytesPerRow: bytesPerRow
                      colorSpace: colorSpace
                      bitmapInfo: bitmapInfo
                         decoder: NULL
                        provider: provider
                          decode: NULL
                     interpolate: YES
                 renderingIntent: kO2RenderingIntentDefault] == nil) {
        [provider release];
        return nil;
    }

    if ([provider isDirectAccess])
        _pixelBytes = (void *) [provider bytes];
    [provider release]; // the image keeps it

    if (!initFunctionsForParameters(self, bitsPerComponent, _bitsPerPixel,
                                    colorSpace, bitmapInfo)) {
        NSLog(@"O2Surface -init error, return");
        // Nothing could draw into 16-bit components we have no writer for
        if (bitsPerComponent == 16) {
            [self release];
            return nil;
        }
    }

    _clampExternalPixels = NO; // only set to yes if premultiplied
    return self;
}

// A surface is made at the size of what it backs, which can be empty.
- (BOOL) mayBeEmpty {
    return YES;
}

- (void) dealloc {
    _pixelBytes =
            NULL; // if we own it, it's in the provider, if not, no release
    pthread_mutex_destroy(&_lock);

    [super dealloc];
}

void O2SurfaceLock(O2Surface *surface) {
    if (surface == NULL)
        return;
    pthread_mutex_lock(&(surface->_lock));
}

void O2SurfaceUnlock(O2Surface *surface) {
    if (surface == NULL)
        return;
    pthread_mutex_unlock(&(surface->_lock));
}

- (void *) pixelBytes {
    return _pixelBytes;
}

- (void) setWidth: (size_t) width
                          height: (size_t) height
        reallocateOnlyIfRequired: (BOOL) roir
{

    if (!m_ownsData)
        return;

    // Validate before changing dimensions or releasing the existing backing.
    // Otherwise a wrapped allocation size leaves a large surface over a small
    // buffer, and subsequent drawing can write beyond that buffer.
    if (_bitsPerPixel <= 0 || width > SIZE_MAX / (size_t)_bitsPerPixel)
        [NSException raise: NSInvalidArgumentException
                    format: @"O2Surface resize row size overflow"];
    size_t bytesPerRow = width * (size_t)_bitsPerPixel / 8;
    if (bytesPerRow != 0 && height > SIZE_MAX / bytesPerRow)
        [NSException raise: NSInvalidArgumentException
                    format: @"O2Surface resize allocation size overflow"];

    size_t size = bytesPerRow * height;
    size_t allocateSize = [_provider length];

    if ((size > allocateSize) || (!roir && size != allocateSize)) {
        // Not autoreleased (see -initWithBytes:...): the provider owns it.
        O2DataProvider *newProvider = o2SurfaceCreateOwnedProvider(size);
        if (newProvider == nil) {
            [NSException raise: NSMallocException
                        format: @"O2Surface resize allocation failed (%zu bytes)",
                                size];
        }
        // Drop any cached O2Image direct-bytes view before releasing/unmapping the old provider.
        [_directData release];
        _directData = nil;
        _directBytes = NULL;
        _directLength = 0;
        [_provider release];
        _provider = newProvider;
        _pixelBytes = [_provider isDirectAccess]
                ? (void *) [_provider bytes]
                : NULL;
    }

    _width = width;
    _height = height;
    _bytesPerRow = bytesPerRow;
}

void *O2SurfaceGetPixelBytes(O2Surface *surface) {
    return surface->_pixelBytes;
}

size_t O2SurfaceGetWidth(O2Surface *surface) {
    return surface->_width;
}

size_t O2SurfaceGetHeight(O2Surface *surface) {
    return surface->_height;
}

size_t O2SurfaceGetBytesPerRow(O2Surface *surface) {
    return surface->_bytesPerRow;
}

O2ImageRef O2SurfaceCreateImage(O2Surface *self) {
    NSData *data =
            [[NSData alloc] initWithBytes: self->_pixelBytes
                                   length: self->_bytesPerRow * self->_height];
    O2DataProviderRef provider =
            O2DataProviderCreateWithCFData((CFDataRef) data);

    O2Image *result = O2ImageCreate(
            self->_width, self->_height, self->_bitsPerComponent,
            self->_bitsPerPixel, self->_bytesPerRow, self->_colorSpace,
            self->_bitmapInfo, provider, self->_decode, self->_interpolate,
            self->_renderingIntent);

    O2DataProviderRelease(provider);
    [data release];

    return result;
}

void O2SurfaceWriteSpan_argb8u_PRE(O2Surface *self, int x, int y,
                                   O2argb8u *span, int length)
{
    if (length == 0)
        return;

    self->_writeargb8u(self, x, y, span, length);
}

void O2SurfaceWriteSpan_largb32f_PRE(O2Surface *self, int x, int y,
                                     O2argb32f *span, int length)
{
    if (length == 0)
        return;

    self->_writeargb32f(self, x, y, span, length);
}

/*-------------------------------------------------------------------*/ /*!
                                                                         * \brief
                                                                         * Applies
                                                                         * Gaussian
                                                                         * blur
                                                                         * filter.
                                                                         * \param
                                                                         * \return
                                                                         * \note
                                                                         */
/*-------------------------------------------------------------------*/

typedef struct O2GaussianKernel {
    int refCount;
    int xSize;
    int xShift;
    O2Float xScale;
    O2Float *xValues;

    int ySize;
    int yShift;
    O2Float yScale;
    O2Float *yValues;
} O2GaussianKernel;

O2GaussianKernel *O2CreateGaussianKernelWithDeviation(O2Float stdDeviation) {
    O2GaussianKernel *kernel = NSZoneMalloc(NULL, sizeof(O2GaussianKernel));

    kernel->refCount = 1;

    // No blur: the kernel of one entry that leaves the pixels as they are.
    if (stdDeviation <= 0) {
        kernel->xSize = kernel->ySize = 1;
        kernel->xShift = kernel->yShift = 0;
        kernel->xScale = kernel->yScale = 1;
        kernel->xValues = NSZoneMalloc(NULL, sizeof(O2Float));
        kernel->yValues = NSZoneMalloc(NULL, sizeof(O2Float));
        kernel->xValues[0] = kernel->yValues[0] = 1;
        return kernel;
    }

    O2Float stdDeviationX = stdDeviation;
    O2Float stdDeviationY = stdDeviation;

    RI_ASSERT(stdDeviationX > 0.0f && stdDeviationY > 0.0f);
    RI_ASSERT(stdDeviationX <= RI_MAX_GAUSSIAN_STD_DEVIATION &&
              stdDeviationY <= RI_MAX_GAUSSIAN_STD_DEVIATION);

    // find a size for the kernel
    O2Float totalWeightX = stdDeviationX * (O2Float) sqrt(2.0f * M_PI);
    O2Float totalWeightY = stdDeviationY * (O2Float) sqrt(2.0f * M_PI);
    const O2Float tolerance =
            0.99f; // use a kernel that covers 99% of the total Gaussian support

    O2Float expScaleX = -1.0f / (2.0f * stdDeviationX * stdDeviationX);
    O2Float expScaleY = -1.0f / (2.0f * stdDeviationY * stdDeviationY);

    int kernelWidth = 0;
    O2Float e = 0.0f;
    O2Float sumX = 1.0f; // the weight of the middle entry counted already
    do {
        kernelWidth++;
        e = (O2Float) exp((O2Float)(kernelWidth * kernelWidth) * expScaleX);
        sumX += e * 2.0f; // count left&right lobes
    } while (sumX < tolerance * totalWeightX);

    int kernelHeight = 0;
    e = 0.0f;
    O2Float sumY = 1.0f; // the weight of the middle entry counted already
    do {
        kernelHeight++;
        e = (O2Float) exp((O2Float)(kernelHeight * kernelHeight) * expScaleY);
        sumY += e * 2.0f; // count left&right lobes
    } while (sumY < tolerance * totalWeightY);

    // make a separable kernel
    kernel->xSize = kernelWidth * 2 + 1;
    kernel->xValues = NSZoneMalloc(NULL, sizeof(O2Float) * kernel->xSize);
    kernel->xShift = kernelWidth;
    kernel->xScale = 0.0f;
    int i;
    for (i = 0; i < kernel->xSize; i++) {
        int x = i - kernel->xShift;
        kernel->xValues[i] =
                (O2Float) exp((O2Float) x * (O2Float) x * expScaleX);
        kernel->xScale += kernel->xValues[i];
    }
    kernel->xScale =
            1.0f / kernel->xScale; // NOTE: using the mathematical definition of
                                   // the scaling term doesn't work since we cut
                                   // the filter support early for performance

    kernel->ySize = kernelHeight * 2 + 1;
    kernel->yValues = NSZoneMalloc(NULL, sizeof(O2Float) * kernel->ySize);
    kernel->yShift = kernelHeight;
    kernel->yScale = 0.0f;
    for (i = 0; i < kernel->ySize; i++) {
        int y = i - kernel->yShift;
        kernel->yValues[i] =
                (O2Float) exp((O2Float) y * (O2Float) y * expScaleY);
        kernel->yScale += kernel->yValues[i];
    }
    kernel->yScale =
            1.0f / kernel->yScale; // NOTE: using the mathematical definition of
                                   // the scaling term doesn't work since we cut
                                   // the filter support early for performance

    return kernel;
}

O2GaussianKernelRef O2GaussianKernelRetain(O2GaussianKernelRef kernel) {
    if (kernel != NULL)
        kernel->refCount++;

    return kernel;
}

void O2GaussianKernelRelease(O2GaussianKernelRef kernel) {
    if (kernel != NULL) {
        kernel->refCount--;
        if (kernel->refCount <= 0) {
            NSZoneFree(NULL, kernel->xValues);
            NSZoneFree(NULL, kernel->yValues);
            NSZoneFree(NULL, kernel);
        }
    }
}

static O2argb32f argbFromColor(O2ColorRef color) {
    size_t count = O2ColorGetNumberOfComponents(color);
    const O2Float *components = O2ColorGetComponents(color);

    if (count == 2)
        return O2argb32fInit(components[0], components[0], components[0],
                             components[1]);
    if (count == 4)
        return O2argb32fInit(components[0], components[1], components[2],
                             components[3]);

    return O2argb32fInit(1, 0, 0, 1);
}

static inline O2Float o2GaussianHorizClamped(const O2Float *alphaRow, int srcW,
                                             int xSize, int xShift,
                                             const O2Float *xValues, int i)
{
    int64_t kiStart = (int64_t) xShift - (int64_t) i;
    int64_t kiEnd = (int64_t) srcW + (int64_t) xShift - (int64_t) i;
    if (kiStart < 0)
        kiStart = 0;
    if (kiEnd > (int64_t) xSize)
        kiEnd = (int64_t) xSize;

    O2Float sum = 0.0f;
    for (int64_t ki = kiStart; ki < kiEnd; ki++) {
        int64_t x = (int64_t) i + ki - (int64_t) xShift;
        sum += alphaRow[x] * xValues[ki];
    }
    return sum;
}

void O2SurfaceGaussianBlur(O2Surface *self, O2Image *src,
                           O2GaussianKernel *kernel, O2ColorRef color)
{
    if (self == NULL || src == NULL || kernel == NULL || color == NULL ||
        kernel->xSize <= 0 || kernel->ySize <= 0 || kernel->xValues == NULL ||
        kernel->yValues == NULL)
        return;

    if (self->_width == 0 || self->_height == 0 || src->_width == 0 ||
        src->_height == 0)
        return;

    if (src->_width > (size_t) INT_MAX || src->_height > (size_t) INT_MAX ||
        self->_width > (size_t) INT_MAX || self->_height > (size_t) INT_MAX)
        return;

    O2argb32f argbColor = argbFromColor(color);
    O2Float cr = argbColor.r;
    O2Float cg = argbColor.g;
    O2Float cb = argbColor.b;
    O2Float ca = argbColor.a;

    // The area to be written is the intersection of source and destination
    // images with lower-left corners aligned.
    int srcW = (int) src->_width;
    int srcH = (int) src->_height;
    int w = (int) (self->_width < src->_width ? self->_width : src->_width);
    int h = (int) (self->_height < src->_height ? self->_height : src->_height);
    size_t srcW_sz = (size_t) srcW;
    size_t srcH_sz = (size_t) srcH;
    size_t w_sz = (size_t) w;

    if (w_sz > SIZE_MAX / sizeof(O2argb32f))
        return;

    // Identity 1x1 kernel (e.g. stdDeviation <= 0): skip convolution passes.
    if (kernel->xSize == 1 && kernel->ySize == 1 && kernel->xShift == 0 &&
        kernel->yShift == 0) {
        O2argb32f *rowBuf = NSZoneMalloc(NULL, w_sz * sizeof(O2argb32f));
        if (rowBuf == NULL)
            return;

        O2Float xFactor = kernel->xValues[0] * kernel->xScale;
        O2Float yFactor = kernel->yValues[0] * kernel->yScale;
        for (int j = 0; j < h; j++) {
            O2argb32f *direct = O2Image_read_argb32f(src, 0, j, rowBuf, w);
            const O2argb32f *srcRow = (direct != NULL) ? direct : rowBuf;
            for (int i = 0; i < w; i++) {
                O2Float a = ((ca * srcRow[i].a) * xFactor) * yFactor;
                rowBuf[i].r = cr * a;
                rowBuf[i].g = cg * a;
                rowBuf[i].b = cb * a;
                rowBuf[i].a = a;
            }
            O2SurfaceWriteSpan_largb32f_PRE(self, 0, j, rowBuf, w);
        }
        NSZoneFree(NULL, rowBuf);
        return;
    }

    if (srcW_sz > SIZE_MAX / sizeof(O2argb32f) || w_sz > SIZE_MAX / srcH_sz ||
        (w_sz * srcH_sz) > SIZE_MAX / sizeof(O2Float))
        return;

    O2argb32f *srcRow = NULL;
    O2Float *alphaRow = NULL;
    O2Float *horizBuf = NULL;
    uint8_t *rowNonZero = NULL;
    O2Float *rowAcc = NULL;
    O2argb32f *outRow = NULL;

    srcRow = NSZoneMalloc(NULL, srcW_sz * sizeof(O2argb32f));
    alphaRow = NSZoneMalloc(NULL, srcW_sz * sizeof(O2Float));
    horizBuf = NSZoneMalloc(NULL, w_sz * srcH_sz * sizeof(O2Float));
    rowNonZero = NSZoneMalloc(NULL, srcH_sz * sizeof(uint8_t));
    rowAcc = NSZoneMalloc(NULL, w_sz * sizeof(O2Float));
    outRow = NSZoneMalloc(NULL, w_sz * sizeof(O2argb32f));
    if (srcRow == NULL || alphaRow == NULL || horizBuf == NULL ||
        rowNonZero == NULL || rowAcc == NULL || outRow == NULL)
        goto cleanup;

    int xSize = kernel->xSize;
    int xShift = kernel->xShift;
    O2Float xScale = kernel->xScale;
    const O2Float *xValues = kernel->xValues;
    int ySize = kernel->ySize;
    int yShift = kernel->yShift;
    O2Float yScale = kernel->yScale;
    const O2Float *yValues = kernel->yValues;

    int64_t yStart64 = -(int64_t) yShift;
    if (yStart64 < 0)
        yStart64 = 0;
    if (yStart64 > (int64_t) srcH)
        yStart64 = (int64_t) srcH;

    int64_t yEnd64 = (int64_t) h + (int64_t) ySize - 1 - (int64_t) yShift;
    if (yEnd64 < yStart64)
        yEnd64 = yStart64;
    if (yEnd64 > (int64_t) srcH)
        yEnd64 = (int64_t) srcH;

    int yStart = (int) yStart64;
    int yEnd = (int) yEnd64;
    memset(rowNonZero, 0, srcH_sz);

    int64_t innerStart64 = xShift > 0 ? (int64_t) xShift : 0;
    int innerStart = innerStart64 > (int64_t) w ? w : (int) innerStart64;
    int64_t innerEnd64 =
            (int64_t) srcW + (int64_t) xShift - (int64_t) xSize + 1;
    int innerEnd = innerEnd64 < (int64_t) innerStart
            ? innerStart
            : (innerEnd64 > (int64_t) w ? w : (int) innerEnd64);

    // Stage 1: blur only scalar alpha horizontally, skipping all-zero rows.
    for (int j = yStart; j < yEnd; j++) {
        O2argb32f *direct = O2Image_read_argb32f(src, 0, j, srcRow, srcW);
        const O2argb32f *row = (direct != NULL) ? direct : srcRow;
        uint8_t nonZero = 0;

        for (int i = 0; i < srcW; i++) {
            O2Float a = ca * row[i].a;
            alphaRow[i] = a;
            if (a != 0.0f)
                nonZero = 1;
        }
        if (!nonZero)
            continue;

        rowNonZero[j] = 1;
        O2Float *hRow = horizBuf + (size_t) j * w_sz;

        for (int i = 0; i < innerStart; i++) {
            hRow[i] = o2GaussianHorizClamped(alphaRow, srcW, xSize, xShift,
                                             xValues, i) *
                    xScale;
        }
        for (int i = innerStart; i < innerEnd; i++) {
            int64_t offset = (int64_t) i - (int64_t) xShift;
            const O2Float *srcPtr = alphaRow + (size_t) offset;
            O2Float sum = 0.0f;
            for (int ki = 0; ki < xSize; ki++)
                sum += srcPtr[ki] * xValues[ki];
            hRow[i] = sum * xScale;
        }
        for (int i = innerEnd; i < w; i++) {
            hRow[i] = o2GaussianHorizClamped(alphaRow, srcW, xSize, xShift,
                                             xValues, i) *
                    xScale;
        }
    }

    // Stage 2: row-major vertical blur, one span write per scanline.
    BOOL outRowIsZero = NO;
    for (int j = 0; j < h; j++) {
        int64_t kjStart64 = (int64_t) yShift - (int64_t) j;
        int64_t kjEnd64 = (int64_t) srcH + (int64_t) yShift - (int64_t) j;
        if (kjStart64 < 0)
            kjStart64 = 0;
        if (kjEnd64 > (int64_t) ySize)
            kjEnd64 = (int64_t) ySize;

        BOOL anyNonZero = NO;
        for (int64_t kj = kjStart64; kj < kjEnd64; kj++) {
            int y = (int) ((int64_t) j + kj - (int64_t) yShift);
            if (!rowNonZero[y])
                continue;

            const O2Float *hRow = horizBuf + (size_t) y * w_sz;
            O2Float wy = yValues[kj];
            if (!anyNonZero) {
                for (int i = 0; i < w; i++)
                    rowAcc[i] = hRow[i] * wy;
                anyNonZero = YES;
            } else {
                for (int i = 0; i < w; i++)
                    rowAcc[i] += hRow[i] * wy;
            }
        }

        if (!anyNonZero) {
            if (!outRowIsZero) {
                memset(outRow, 0, w_sz * sizeof(O2argb32f));
                outRowIsZero = YES;
            }
        } else {
            for (int i = 0; i < w; i++) {
                O2Float a = rowAcc[i] * yScale;
                outRow[i].r = cr * a;
                outRow[i].g = cg * a;
                outRow[i].b = cb * a;
                outRow[i].a = a;
            }
            outRowIsZero = NO;
        }
        O2SurfaceWriteSpan_largb32f_PRE(self, 0, j, outRow, w);
    }

cleanup:
    if (srcRow != NULL)
        NSZoneFree(NULL, srcRow);
    if (alphaRow != NULL)
        NSZoneFree(NULL, alphaRow);
    if (horizBuf != NULL)
        NSZoneFree(NULL, horizBuf);
    if (rowNonZero != NULL)
        NSZoneFree(NULL, rowNonZero);
    if (rowAcc != NULL)
        NSZoneFree(NULL, rowAcc);
    if (outRow != NULL)
        NSZoneFree(NULL, outRow);
}

@end

// The weight a pixel gives to the ring over another one, by the distance of their centres.
static inline O2Float focusRingWeight(O2Float radius, int dx, int dy) {
    O2Float weight = 0.97f + 1.03f * (radius - sqrtf((float) (dx * dx + dy * dy)));

    return weight < 0 ? 0 : weight > 1 ? 1 : weight;
}

// Draws the focus ring of the alpha of src into self, an empty surface of the same size: radius pixels wide around what
// src covers and one pixel into it, proportional to its opacity.
//
// QUIRK: the shape of the ring. Not documented. Evidence: black-box observation of HIThemeBeginFocus on macOS 10.14.4
// and 26.7.3 (tier 2, the same pixels on both) with rectangles, opaque and at half opacity, one and several in a group:
// the two pixels outside an edge have 97% and 100% of the ring's opacity and the first one inside 100%, the pixels
// around a corner 74% and 12% at a distance of 2.24 and 2.83 pixels from the corner's pixel, all of them half as much
// for the shape at half opacity; there is nothing where shapes of a group touch or overlap, and the ring is as wide with
// a scaled CTM. Test: test_quirk_focus_ring_of_group in tests/coregraphics-focus-ring-group.c
void O2SurfaceFocusRing(O2Surface *self, O2Image *src, O2Float radius, O2ColorRef color) {
    if (self == NULL || src == NULL || color == NULL || !(radius > 0))
        return;

    size_t columns = O2ImageGetWidth(src), rows = O2ImageGetHeight(src);

    if (columns == 0 || rows == 0 || columns > INT_MAX / 2 || rows > INT_MAX / 2 || O2ImageGetWidth(self) != columns ||
        O2ImageGetHeight(self) != rows)
        return;

    int width = (int) columns, height = (int) rows;
    int reach = (int) ceilf(radius < 64 ? radius : 64) + 1; // no ring is wider than that
    int side = 2 * reach + 1;
    int left = width, right = -1, top = height, bottom = -1;
    O2argb32f ring = argbFromColor(color);
    O2argb32f *row = NSZoneMalloc(NULL, (size_t) width * sizeof(O2argb32f));
    O2Float *alpha = NSZoneCalloc(NULL, (size_t) width * (size_t) height, sizeof(O2Float));
    O2Float *weights = NSZoneMalloc(NULL, (size_t) (side * side) * sizeof(O2Float));

    if (row == NULL || alpha == NULL || weights == NULL)
        goto cleanup;

    for (int y = 0; y < height; y++) {
        O2argb32f *direct = O2Image_read_argb32f(src, 0, y, row, width);
        const O2argb32f *pixels = direct != NULL ? direct : row;

        for (int x = 0; x < width; x++) {
            O2Float a = pixels[x].a;

            if (!(a > 0))
                continue;
            alpha[(size_t) y * width + x] = a;
            if (x < left) left = x;
            if (x > right) right = x;
            if (y < top) top = y;
            bottom = y;
        }
    }
    if (right < 0)
        goto cleanup;
    for (int dy = -reach; dy <= reach; dy++)
        for (int dx = -reach; dx <= reach; dx++)
            weights[(dy + reach) * side + dx + reach] = focusRingWeight(radius, dx, dy);

    left = left > reach ? left - reach : 0;
    top = top > reach ? top - reach : 0;
    right = right + reach < width ? right + reach : width - 1;
    bottom = bottom + reach < height ? bottom + reach : height - 1;
    for (int y = top; y <= bottom; y++) {
        for (int x = left; x <= right; x++) {
            // the least of the pixel and those next to it: what the ring leaves out
            O2Float inside = alpha[(size_t) y * width + x], outside = 0;

            for (int dy = -1; dy <= 1 && inside > 0; dy++) {
                for (int dx = -1; dx <= 1; dx++) {
                    int px = x + dx, py = y + dy;
                    O2Float a = px < 0 || py < 0 || px >= width || py >= height ? inside : alpha[(size_t) py * width + px];

                    if (a < inside)
                        inside = a;
                }
            }
            for (int dy = -reach; dy <= reach && inside < 1 && outside < 1; dy++) {
                int py = y + dy;

                if (py < 0 || py >= height)
                    continue;
                for (int dx = -reach; dx <= reach; dx++) {
                    int px = x + dx;

                    if (px < 0 || px >= width)
                        continue;
                    O2Float a = alpha[(size_t) py * width + px] * weights[(dy + reach) * side + dx + reach];

                    if (a > outside)
                        outside = a;
                }
            }

            O2Float a = outside > inside ? ring.a * (outside - inside) : 0;

            row[x - left].r = ring.r * a;
            row[x - left].g = ring.g * a;
            row[x - left].b = ring.b * a;
            row[x - left].a = a;
        }
        O2SurfaceWriteSpan_largb32f_PRE(self, left, y, row, right - left + 1);
    }

cleanup:
    NSZoneFree(NULL, row);
    NSZoneFree(NULL, alpha);
    NSZoneFree(NULL, weights);
}
