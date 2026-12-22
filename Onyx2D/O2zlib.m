/* Copyright (c) 2007 Christopher J. W. Lloyd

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

/*  zlib decode is based on the public domain implementation by Sean Barrett
 * http://www.nothings.org/stb_image.c  V 0.57 */

#import <Foundation/NSString.h>
#import <Onyx2D/O2zlib.h>

#import <assert.h>
#import <limits.h>
#import <memory.h>
#import <stdlib.h>
#import <zlib.h>

typedef unsigned short uint16;
static int e(const char *str) {
    NSLog(@"STB ERROR %s", str);
    return 0;
}

// fast-way is faster to check than jpeg huffman, but slow way is slower
#define ZFAST_BITS 9 // accelerate all cases in default tables
#define ZFAST_MASK ((1 << ZFAST_BITS) - 1)

typedef struct {
    uint16 fast[1 << ZFAST_BITS];
    uint16 firstcode[16];
    int maxcode[17];
    uint16 firstsymbol[16];
    unsigned char size[288];
    uint16 value[288];
} zhuffman;

static int bitreverse16(int n) {
    n = ((n & 0xAAAA) >> 1) | ((n & 0x5555) << 1);
    n = ((n & 0xCCCC) >> 2) | ((n & 0x3333) << 2);
    n = ((n & 0xF0F0) >> 4) | ((n & 0x0F0F) << 4);
    n = ((n & 0xFF00) >> 8) | ((n & 0x00FF) << 8);
    return n;
}

static int bit_reverse(int v, int bits) {
    assert(bits <= 16);
    // to bit reverse n bits, reverse 16 and shift
    // e.g. 11 bits, bit reverse and shift away 5
    return bitreverse16(v) >> (16 - bits);
}

static int zbuild_huffman(zhuffman *z, const unsigned char *sizelist, int num) {
    int i, k = 0;
    int code, next_code[16], sizes[17];

    // DEFLATE spec for generating codes
    memset(sizes, 0, sizeof(sizes));
    memset(z->fast, 255, sizeof(z->fast));
    for (i = 0; i < num; ++i)
        ++sizes[sizelist[i]];
    sizes[0] = 0;
    for (i = 1; i < 16; ++i)
        assert(sizes[i] <= (1 << i));
    code = 0;
    for (i = 1; i < 16; ++i) {
        next_code[i] = code;
        z->firstcode[i] = (uint16) code;
        z->firstsymbol[i] = (uint16) k;
        code = (code + sizes[i]);
        if (sizes[i])
            if (code - 1 >= (1 << i))
                return e("bad codelengths");
        z->maxcode[i] = code << (16 - i); // preshift for inner loop
        code <<= 1;
        k += sizes[i];
    }
    z->maxcode[16] = 0x10000; // sentinel
    for (i = 0; i < num; ++i) {
        int s = sizelist[i];
        if (s) {
            int c = next_code[s] - z->firstcode[s] + z->firstsymbol[s];
            z->size[c] = s;
            z->value[c] = (uint16) i;
            if (s <= ZFAST_BITS) {
                int k = bit_reverse(next_code[s], s);
                while (k < (1 << ZFAST_BITS)) {
                    z->fast[k] = (uint16) c;
                    k += (1 << s);
                }
            }
            ++next_code[s];
        }
    }
    return 1;
}

// zlib-from-memory implementation for PNG reading
//    because PNG allows splitting the zlib stream arbitrarily,
//    and it's annoying structurally to have PNG call ZLIB call PNG,
//    we require PNG read all the IDATs and combine them into a single
//    memory buffer

typedef struct {
    const unsigned char *inBytes;
    unsigned inLength;
    unsigned inPosition;

    unsigned char *outBytes;
    unsigned outLength;
    unsigned outPosition;

    unsigned int code_buffer;
    int num_bits;
    zhuffman z_length;
    zhuffman z_distance;
} O2FlateDecode;

static unsigned char O2FlateDecodeNextByte(O2FlateDecode *inflate) {
    if (inflate->inPosition < inflate->inLength)
        return inflate->inBytes[inflate->inPosition++];

    return 0;
}

static int length_base[31] = {3,  4,   5,   6,   7,   8,   9,   10, 11, 13, 15,
                              17, 19,  23,  27,  31,  35,  43,  51, 59, 67, 83,
                              99, 115, 131, 163, 195, 227, 258, 0,  0};

static int length_extra[31] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                               3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0, 0, 0};

static int dist_base[32] = {1,    2,    3,    4,     5,     7,     9,    13,
                            17,   25,   33,   49,    65,    97,    129,  193,
                            257,  385,  513,  769,   1025,  1537,  2049, 3073,
                            4097, 6145, 8193, 12289, 16385, 24577, 0,    0};

static int dist_extra[32] = {0, 0, 0,  0,  1,  1,  2,  2,  3,  3,
                             4, 4, 5,  5,  6,  6,  7,  7,  8,  8,
                             9, 9, 10, 10, 11, 11, 12, 12, 13, 13};

static void fill_bits(O2FlateDecode *inflate) {
    do {
        assert(inflate->code_buffer < (1U << inflate->num_bits));

        inflate->code_buffer |= O2FlateDecodeNextByte(inflate)
                                << inflate->num_bits;
        inflate->num_bits += 8;
    } while (inflate->num_bits <= 24);
}

static unsigned int zreceive(O2FlateDecode *inflate, int n) {
    unsigned int k;

    if (inflate->num_bits < n)
        fill_bits(inflate);

    k = inflate->code_buffer & ((1 << n) - 1);
    inflate->code_buffer >>= n;
    inflate->num_bits -= n;

    return k;
}

static int zhuffman_decode(O2FlateDecode *inflate, zhuffman *z) {
    int b, s, k;

    if (inflate->num_bits < 16)
        fill_bits(inflate);

    b = z->fast[inflate->code_buffer & ZFAST_MASK];
    if (b < 0xffff) {
        s = z->size[b];
        inflate->code_buffer >>= s;
        inflate->num_bits -= s;

        return z->value[b];
    }

    // not resolved by fast table, so compute it the slow way
    // use jpeg approach, which requires MSbits at top
    k = bit_reverse(inflate->code_buffer, 16);
    for (s = ZFAST_BITS + 1;; ++s)
        if (k < z->maxcode[s])
            break;
    if (s == 16)
        return -1; // invalid code!

    // code size is s, so:
    b = (k >> (16 - s)) - z->firstcode[s] + z->firstsymbol[s];

    assert(z->size[b] == s);

    inflate->code_buffer >>= s;
    inflate->num_bits -= s;

    return z->value[b];
}

unsigned char *stbi_zlib_decode_malloc(const unsigned char *buffer, int len,
                                       int *outlen)
{
    // RFC 1950: the method is deflate, the header check holds, and no preset
    // dictionary is used.
    if (len < 2 || (buffer[0] & 15) != Z_DEFLATED ||
        (buffer[0] * 256 + buffer[1]) % 31 != 0 || (buffer[1] & 32) != 0) {
        NSLog(@"O2zlib: bad zlib header");
        return NULL;
    }

    // Raw inflate of what follows the header, so the Adler-32 trailer is not
    // required: PDF streams with a damaged or missing one stay readable.
    z_stream stream = {0};
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK)
        return NULL;
    stream.next_in = (Bytef *) buffer + 2;
    stream.avail_in = len - 2;

    size_t capacity = 8192, length = 0;
    unsigned char *out = malloc(capacity);
    int status = out != NULL ? Z_OK : Z_MEM_ERROR;

    while (status == Z_OK) {
        if (length == capacity) {
            // The length is returned in an int.
            size_t larger = capacity > INT_MAX / 2 ? INT_MAX : capacity * 2;
            unsigned char *grown =
                    larger > capacity ? realloc(out, larger) : NULL;
            if (grown == NULL) {
                status = Z_MEM_ERROR;
                break;
            }
            out = grown;
            capacity = larger;
        }
        stream.next_out = out + length;
        stream.avail_out = capacity - length;
        status = inflate(&stream, Z_NO_FLUSH);
        length = capacity - stream.avail_out;
    }
    inflateEnd(&stream);

    // Z_BUF_ERROR with room left to write means the input ran out. A truncated
    // stream gives what it holds; PDF files are often slightly damaged.
    if (status != Z_STREAM_END && status != Z_BUF_ERROR) {
        NSLog(@"O2zlib: inflate failed: %d", status);
        free(out);
        return NULL;
    }

    *outlen = (int) length;
    return out;
}
