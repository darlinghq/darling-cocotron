/* Copyright (c) 2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#include <stdlib.h>
#import <Foundation/NSData.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Onyx2D/O2ImageSource_JPEG.h>
#import <Onyx2D/O2LZW.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFFilter.h>
#import <Onyx2D/O2PDFObject.h>
#import <Onyx2D/O2zlib.h>
#import <string.h>

// A 12-bit LZW code, which takes at least 9 bits, stands for less than 4096 bytes. The fixed
// limit keeps a small stream from asking for any amount of memory.
static unsigned O2PDFLZWLimit(NSData *data) {
    return (unsigned) MIN((uint64_t) [data length] * 3641, (uint64_t) 1 << 28);
}

// Undoes the Predictor of FlateDecode (PDF 7.4.4.4): 2 is TIFF
// predictor 2, 10-15 the PNG predictors, each row starting with its filter
// type (None, Sub, Up, Average, Paeth), applied byte-wise with the bytes per
// pixel as distance to the left and the decoded previous row above.
static NSData *O2PDFUndoPredictor(NSData *data, O2PDFDictionary *parameters,
                                  O2PDFInteger predictor, size_t *pBytesPerRow)
{
    O2PDFInteger colors, bitsPerComponent, columns;

    if (![parameters getIntegerForKey: "Colors" value: &colors])
        colors = 1;
    if (![parameters getIntegerForKey: "BitsPerComponent" value: &bitsPerComponent])
        bitsPerComponent = 8;
    if (![parameters getIntegerForKey: "Columns" value: &columns])
        columns = 1;
    // A row of no bytes, or of more than can be counted, would never be passed.
    O2PDFInteger pixelBits, rowBits;
    if (colors < 1 || bitsPerComponent < 1 || columns < 1 ||
        __builtin_mul_overflow(colors, bitsPerComponent, &pixelBits) ||
        __builtin_mul_overflow(pixelBits, columns, &rowBits))
        return nil;

    size_t bytesPerRow = ((size_t) rowBits + 7) / 8;
    size_t bpp = (colors * bitsPerComponent + 7) / 8;
    const uint8_t *in = [data bytes];
    size_t length = [data length];

    if (pBytesPerRow != NULL)
        *pBytesPerRow = bytesPerRow;

    if (predictor == 2) {
        // TIFF predictor 2, 8-bit components: each byte adds the one a pixel
        // to its left.
        NSMutableData *result = [NSMutableData dataWithData: data];
        uint8_t *out = [result mutableBytes];

        if (bitsPerComponent != 8)
            return data;
        for (size_t row = 0; row + bytesPerRow <= length; row += bytesPerRow)
            for (size_t i = bpp; i < bytesPerRow; i++)
                out[row + i] += out[row + i - bpp];
        return result;
    }

    size_t numberOfRows = length / (bytesPerRow + 1);
    NSMutableData *result = [NSMutableData dataWithLength: numberOfRows * bytesPerRow];
    uint8_t *out = [result mutableBytes];

    for (size_t row = 0; row < numberOfRows; row++) {
        uint8_t filter = in[0];

        if (filter > 4) {
            O2PDFError(__FILE__, __LINE__, @"Unknown PNG predictor filter %d", filter);
            filter = 0;
        }
        const uint8_t *src = in + 1;
        uint8_t *cur = out + row * bytesPerRow;
        const uint8_t *prev = row > 0 ? cur - bytesPerRow : NULL;

        for (size_t i = 0; i < bytesPerRow; i++) {
            int left = i >= bpp ? cur[i - bpp] : 0;
            int up = prev ? prev[i] : 0;
            int upLeft = (prev && i >= bpp) ? prev[i - bpp] : 0;
            int value = src[i];

            switch (filter) {
            case 0:
                break;
            case 1:
                value += left;
                break;
            case 2:
                value += up;
                break;
            case 3:
                value += (left + up) / 2;
                break;
            case 4: {
                int p = left + up - upLeft;
                int pa = abs(p - left), pb = abs(p - up), pc = abs(p - upLeft);

                value += (pa <= pb && pa <= pc) ? left : (pb <= pc ? up : upLeft);
                break;
            }
            }
            cur[i] = (uint8_t) value;
        }
        in += bytesPerRow + 1;
    }
    return result;
}

static BOOL isPDFWhiteSpace(uint8_t c) {
    return c == 0 || c == '\t' || c == '\n' || c == '\f' || c == '\r' || c == ' ';
}

// ASCIIHexDecode (PDF 32000-1 7.4.2): > ends the data, a last digit alone counts as followed by 0.
static NSData *O2PDFDecodeASCIIHex(NSData *data) {
    const uint8_t *in = [data bytes];
    NSMutableData *result = [NSMutableData data];
    int high = -1;

    for (size_t i = 0; i < [data length] && in[i] != '>'; i++) {
        uint8_t c = in[i], digit;

        if (isPDFWhiteSpace(c))
            continue;
        if (c >= '0' && c <= '9')
            digit = c - '0';
        else if ((c | 32) >= 'a' && (c | 32) <= 'f')
            digit = (c | 32) - 'a' + 10;
        else
            return nil;
        if (high < 0)
            high = digit;
        else {
            uint8_t byte = high << 4 | digit;
            [result appendBytes: &byte length: 1];
            high = -1;
        }
    }
    if (high >= 0) {
        uint8_t byte = high << 4;
        [result appendBytes: &byte length: 1];
    }
    return result;
}

// ASCII85Decode (7.4.3): ~> ends the data, z stands for four zero bytes, and a last group of n
// characters gives n - 1 bytes.
static NSData *O2PDFDecodeASCII85(NSData *data) {
    const uint8_t *in = [data bytes];
    NSMutableData *result = [NSMutableData data];
    uint64_t value = 0;
    int count = 0;

    for (size_t i = 0; i < [data length] && in[i] != '~'; i++) {
        uint8_t c = in[i];

        if (isPDFWhiteSpace(c))
            continue;
        if (c == 'z' && count == 0) {
            [result increaseLengthBy: 4];
            continue;
        }
        if (c < '!' || c > 'u')
            return nil;
        value = value * 85 + (c - '!');
        if (++count == 5) {
            if (value > 0xFFFFFFFFu)
                return nil;
            uint8_t bytes[4] = {value >> 24, value >> 16, value >> 8, value};
            [result appendBytes: bytes length: 4];
            value = 0;
            count = 0;
        }
    }
    if (count == 1)
        return nil;
    if (count > 1) {
        for (int i = count; i < 5; i++)
            value = value * 85 + 84;
        if (value > 0xFFFFFFFFu)
            return nil;
        uint8_t bytes[4] = {value >> 24, value >> 16, value >> 8, value};
        [result appendBytes: bytes length: count - 1];
    }
    return result;
}

// RunLengthDecode (7.4.5): a length below 128 copies that many bytes and one more, one above
// repeats the next byte 257 - length times, 128 ends the data.
static NSData *O2PDFDecodeRunLength(NSData *data) {
    const uint8_t *in = [data bytes];
    size_t length = [data length];
    NSMutableData *result = [NSMutableData data];

    for (size_t i = 0; i + 1 < length && in[i] != 128;) {
        int run = in[i++];

        if (run < 128) {
            size_t count = MIN((size_t) run + 1, length - i);

            [result appendBytes: in + i length: count];
            i += count;
        } else {
            uint8_t repeated[128];

            memset(repeated, in[i++], 257 - run);
            [result appendBytes: repeated length: 257 - run];
        }
    }
    return result;
}

@implementation O2PDFFilter

+ (NSData *) FlateDecode_data: (NSData *) data
                   parameters: (O2PDFDictionary *) parameters
{
    int len;
    unsigned char *result =
            stbi_zlib_decode_malloc([data bytes], [data length], &len);

    if (result == NULL)
        return nil;

    return [NSData dataWithBytesNoCopy: result length: len];
}

+ (NSData *) LZWDecode_data: (NSData *) data
                 parameters: (O2PDFDictionary *) parameters
{
    return LZWDecodeWithExpectedResultLength(data, O2PDFLZWLimit(data));
}

+ (NSData *) decodeWithName: (const char *) name
                       data: (NSData *) data
                 parameters: (O2PDFDictionary *) parameters
                bytesPerRow: (size_t *) pBytesPerRow
{
    // an earlier filter of the chain gave nothing
    if (data == nil)
        return nil;

    if ((strcmp(name, "FlateDecode") == 0) || (strcmp(name, "FL") == 0))
        data = [self FlateDecode_data: data parameters: parameters];
    else if ((strcmp(name, "DCTDecode") == 0) || (strcmp(name, "DCT") == 0)) {
        return O2DCTDecode(data, pBytesPerRow);
    } else if ((strcmp(name, "LZWDecode") == 0) || (strcmp(name, "LZW") == 0)) {
        data = LZWDecodeWithExpectedResultLength(data, O2PDFLZWLimit(data));
    } else if (strcmp(name, "ASCIIHexDecode") == 0) {
        return O2PDFDecodeASCIIHex(data);
    } else if (strcmp(name, "ASCII85Decode") == 0) {
        return O2PDFDecodeASCII85(data);
    } else if (strcmp(name, "RunLengthDecode") == 0) {
        return O2PDFDecodeRunLength(data);
    } else {
        O2PDFError(__FILE__, __LINE__,
                   @"Unknown O2PDFFilter name = %s, parameters=%@", name,
                   parameters);
        return nil;
    }

    O2PDFInteger predictor = 0;

    if ([parameters getIntegerForKey: "Predictor" value: &predictor] &&
        predictor > 1)
        data = O2PDFUndoPredictor(data, parameters, predictor, pBytesPerRow);

    return data;
}

@end
