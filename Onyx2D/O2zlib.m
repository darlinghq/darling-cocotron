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

/* The inflating is done by the system zlib (RFC 1950 and RFC 1951). */

#import <Foundation/NSString.h>
#import <Onyx2D/O2zlib.h>

#import <limits.h>
#import <stdlib.h>
#import <zlib.h>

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
