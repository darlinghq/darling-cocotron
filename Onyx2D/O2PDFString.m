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
#import <Onyx2D/O2PDFString.h>
#import <Onyx2D/O2PDFSecurity.h>
#import <string.h>
#include "darling-ustring.h"

@implementation O2PDFString

- initWithBytes: (const unsigned char *) bytes length: (unsigned) length {
    _length = length;
    _noCopyNoFree = NO;
    _bytes = NSZoneMalloc(NULL, length);
    if (length)
        memcpy(_bytes, bytes, length);
    return self;
}

- initWithBytesNoCopyNoFree: (const unsigned char *) bytes
                     length: (unsigned) length
{
    _length = length;
    _noCopyNoFree = YES;
    _bytes = (unsigned char *) bytes;
    return self;
}

- (void) dealloc {
    if (!_noCopyNoFree)
        NSZoneFree(NULL, _bytes);
    [super dealloc];
}

+ pdfObjectWithBytes: (const unsigned char *) bytes length: (unsigned) length {
    return [[(O2PDFString *) [self alloc] initWithBytes: bytes
                                                 length: length] autorelease];
}

+ pdfObjectWithBytesNoCopyNoFree: (const unsigned char *) bytes
                          length: (unsigned) length
{
    return [[(O2PDFString *) [self alloc] initWithBytesNoCopyNoFree: bytes
                                                             length: length]
            autorelease];
}

+ pdfObjectWithCString: (const char *) cString {
    return [[(O2PDFString *) [self alloc]
            initWithBytes: (const unsigned char *) cString
                   length: strlen(cString)] autorelease];
}

// Whether the Latin-1 bytes of the text mean the same in a PDF text string (PDF 1.7, appendix D.2).
static BOOL isSameInPDFDocEncoding(NSString *string) {
    for (NSUInteger i = 0; i < [string length]; i++) {
        unichar c = [string characterAtIndex: i];
        if (!((c >= 0x20 && c < 0x7F) || c == '\t' || c == '\n' || c == '\r' || (c > 0xA0 && c <= 0xFF && c != 0xAD)))
            return NO;
    }
    return ![string hasPrefix: DARLING_USTR("\u00FE\u00FF")];
}

+ pdfObjectWithString: (NSString *) string {
    NSData *data;

    if (isSameInPDFDocEncoding(string))
        data = [string dataUsingEncoding: NSISOLatin1StringEncoding];
    else { // a text string is UTF-16 when it begins with this mark
        NSMutableData *unicode = [NSMutableData dataWithBytes: "\xFE\xFF" length: 2];
        [unicode appendData: [string dataUsingEncoding: NSUTF16BigEndianStringEncoding]];
        data = unicode;
    }

    return [[(O2PDFString *) [self alloc] initWithBytes: [data bytes]
                                                 length: [data length]]
            autorelease];
}

- (O2PDFObjectType) objectType {
    return kO2PDFObjectTypeString;
}

- (BOOL) checkForType: (O2PDFObjectType) type value: (void *) value {
    if (type != kO2PDFObjectTypeString)
        return NO;

    *((O2PDFString **) value) = self;
    return YES;
}

- (unsigned) length {
    return _length;
}

- (const unsigned char *) bytes {
    return _bytes;
}

size_t O2PDFStringGetLength(O2PDFStringRef string) {
    return string->_length;
}

const unsigned char *O2PDFStringGetBytePtr(O2PDFStringRef string) {
    return string->_bytes;
}

- (void) encodeWithPDFContext: (O2PDFContext *) encoder {
    [encoder appendPDFStringWithBytes: _bytes length: _length];
}

- (NSString *) description {
    char s[_length + 1];

    strncpy(s, (const char *) _bytes, _length);
    s[_length] = '\0';
    return [NSString stringWithFormat: @"<%@ %s>", [self class], s];
}

- (void) decryptWithSecurity: (O2PDFSecurity *) security
                objectNumber: (O2PDFInteger) number
                  generation: (O2PDFInteger) generation
{
    if ([security stringMethod] == kO2PDFCryptIdentity)
        return;

    NSData *plain = [security decryptData: [NSData dataWithBytes: _bytes length: _length]
                                   method: [security stringMethod]
                             objectNumber: number
                               generation: generation];
    unsigned char *bytes = NSZoneMalloc(NULL, [plain length]);

    if ([plain length])
        memcpy(bytes, [plain bytes], [plain length]);
    // The old bytes may point into the file's data.
    if (!_noCopyNoFree)
        NSZoneFree(NULL, _bytes);
    _bytes = bytes;
    _length = [plain length];
    _noCopyNoFree = NO;
}

@end
