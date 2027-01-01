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

#import <Onyx2D/O2PDFObject.h>

@class O2PDFDictionary, NSData;

typedef enum {
    kO2PDFCryptIdentity,
    kO2PDFCryptRC4,
    kO2PDFCryptAES,
} O2PDFCryptMethod;

// The standard security handler of ISO 32000-1 7.6, with revisions 5 and 6 of
// ISO 32000-2 7.6, for reading a document.
@interface O2PDFSecurity : NSObject {
    O2PDFDictionary *_encrypt;
    int _version;
    int _revision;
    size_t _keyLength;
    int32_t _permissions;
    BOOL _encryptMetadata;
    O2PDFCryptMethod _stringMethod;
    O2PDFCryptMethod _streamMethod;
    O2PDFCryptMethod _embeddedFileMethod;
    unsigned char _owner[48];
    unsigned char _user[48];
    unsigned char _ownerKey[32];
    unsigned char _userKey[32];
    NSData *_identifier;
    unsigned char _fileKey[32];
    BOOL _hasFileKey;
}

// nil for a security handler or a version of it that is not supported.
- initWithDictionary: (O2PDFDictionary *) dictionary
          identifier: (NSData *) identifier;

// Whether the password is the document's owner or user password; if it is, the
// file key is kept. *isOwner is set only on success.
- (BOOL) authenticatePassword: (const char *) password isOwner: (BOOL *) isOwner;

// The permission bits of the user password (ISO 32000-1 table 22).
- (int) revision;
- (int32_t) permissions;

- (O2PDFCryptMethod) stringMethod;
- (O2PDFCryptMethod) methodForStreamWithDictionary: (O2PDFDictionary *) dictionary;

- (NSData *) decryptData: (NSData *) data
                  method: (O2PDFCryptMethod) method
            objectNumber: (O2PDFInteger) number
              generation: (O2PDFInteger) generation;

@end

// Decrypts in place the strings and stream data that are direct parts of an
// indirect object. References are not followed.
@interface O2PDFObject (O2PDFSecurity)
- (void) decryptWithSecurity: (O2PDFSecurity *) security
                objectNumber: (O2PDFInteger) number
                  generation: (O2PDFInteger) generation;
@end
