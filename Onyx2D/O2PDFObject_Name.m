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

#import <Foundation/NSString.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2PDFObject_Name.h>
#import <ctype.h>
#import <stdio.h>
#import <string.h>

@implementation O2PDFObject_Name

- initWithBytes: (const char *) bytes length: (unsigned) length {
    _length = length;
    _bytes = NSZoneMalloc(NULL, length + 1);
    strncpy(_bytes, bytes, length);
    _bytes[length] = '\0';
    return self;
}

- (void) dealloc {
    NSZoneFree(NULL, _bytes);
    [super dealloc];
}

+ pdfObjectWithBytes: (const char *) bytes length: (unsigned) length {
    return [[(O2PDFObject_Name *) [self alloc] initWithBytes: bytes
                                                      length: length]
            autorelease];
}

+ pdfObjectWithCString: (const char *) cString {
    return [self pdfObjectWithBytes: cString length: strlen(cString)];
}

+ pdfObjectWithEncodedBytes: (const char *) bytes length: (unsigned) length {
    char *decoded = NSZoneMalloc(NULL, length + 1);
    unsigned count = 0;

    for (unsigned i = 0; i < length; i++) {
        unsigned value;
        if (bytes[i] == '#' && i + 2 < length && isxdigit((unsigned char) bytes[i + 1]) &&
            isxdigit((unsigned char) bytes[i + 2]) && sscanf(bytes + i + 1, "%2x", &value) == 1 &&
            value != 0) {
            decoded[count++] = value;
            i += 2;
        } else {
            decoded[count++] = bytes[i];
        }
    }

    O2PDFObject_Name *result = [self pdfObjectWithBytes: decoded length: count];
    NSZoneFree(NULL, decoded);
    return result;
}

- (const char *) name {
    return _bytes;
}

- (O2PDFObjectType) objectType {
    return kO2PDFObjectTypeName;
}

- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value {
    if (type != kO2PDFObjectTypeName)
        return NO;

    *((char **) value) = _bytes;
    return YES;
}

// bytes that are not regular characters are written as #xx (PDF 1.7, 7.3.5).
// Font names with spaces or non-ASCII characters were written as broken names.
- (void) encodeWithPDFContext: (O2PDFContext *) encoder {
    char *encoded = NSZoneMalloc(NULL, (NSUInteger) _length * 3 + 3);
    unsigned count = 0;

    encoded[count++] = '/';
    for (unsigned i = 0; i < _length; i++) {
        unsigned char c = _bytes[i];
        if (c < 0x21 || c > 0x7E || strchr("#()<>[]{}/%", c) != NULL)
            count += snprintf(encoded + count, 4, "#%02X", c);
        else
            encoded[count++] = c;
    }
    encoded[count++] = ' ';
    [encoder appendBytes: encoded length: count];
    NSZoneFree(NULL, encoded);
}

- (NSString *) description {
    return [NSString stringWithFormat: @"/%s", _bytes];
}

@end
