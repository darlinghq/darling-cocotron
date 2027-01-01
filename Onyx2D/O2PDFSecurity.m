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

#import <Onyx2D/O2PDFObject_Integer.h>
#import <Onyx2D/O2PDFSecurity.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFString.h>
#import <CommonCrypto/CommonCryptor.h>
#import <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <string.h>

// ISO 32000-1 7.6.3.3, algorithm 2.
static const unsigned char passwordPadding[32] = {
    0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41, 0x64, 0x00, 0x4E, 0x56, 0xFF, 0xFA, 0x01, 0x08,
    0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80, 0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A};

// ISO 32000-2 7.6.4.3.3 takes at most this much of a password.
#define MAX_PASSWORD 127

// Clears key material; the volatile access keeps the compiler from dropping it.
static void wipe(void *pointer, size_t length) {
    volatile unsigned char *p = pointer;

    while (length--)
        *p++ = 0;
}

// The time does not depend on where the two differ.
static BOOL equalBytes(const unsigned char *a, const unsigned char *b, size_t length) {
    unsigned char difference = 0;

    for (size_t i = 0; i < length; i++)
        difference |= a[i] ^ b[i];
    return difference == 0;
}

static BOOL rc4(const unsigned char *key, size_t keyLength, const void *input, void *output, size_t length) {
    size_t moved = 0;

    return CCCrypt(kCCEncrypt, kCCAlgorithmRC4, 0, key, keyLength, NULL, input, length, output, length,
                   &moved) == kCCSuccess &&
           moved == length;
}

static BOOL aes(CCOperation operation, const unsigned char *key, size_t keyLength, const unsigned char *iv,
                const void *input, void *output, size_t length) {
    size_t moved = 0;

    return CCCrypt(operation, kCCAlgorithmAES, 0, key, keyLength, iv, input, length, output, length,
                   &moved) == kCCSuccess &&
           moved == length;
}

static void padPassword(const char *password, unsigned char padded[32]) {
    size_t length = strlen(password);

    if (length > 32)
        length = 32;
    memcpy(padded, password, length);
    memcpy(padded + length, passwordPadding, 32 - length);
}

// The hash of a revision 5 or 6 password (ISO 32000-2 algorithm 2.B); revision 5 stops after the first SHA-256.
// userData is the 48 byte U entry when the owner password is being checked.
static BOOL passwordHash(int revision, const char *password, size_t passwordLength, const unsigned char *salt,
                         const unsigned char *userData, unsigned char result[32]) {
    size_t userLength = userData ? 48 : 0;
    unsigned char k[CC_SHA512_DIGEST_LENGTH];
    size_t kLength = CC_SHA256_DIGEST_LENGTH;
    CC_SHA256_CTX context;

    CC_SHA256_Init(&context);
    CC_SHA256_Update(&context, password, (CC_LONG) passwordLength);
    CC_SHA256_Update(&context, salt, 8);
    if (userData)
        CC_SHA256_Update(&context, userData, 48);
    CC_SHA256_Final(k, &context);
    wipe(&context, sizeof context);

    if (revision >= 6) {
        const size_t capacity = 64 * (MAX_PASSWORD + CC_SHA512_DIGEST_LENGTH + 48);
        unsigned char *input = malloc(capacity);
        unsigned char *encrypted = malloc(capacity);
        BOOL ok = input != NULL && encrypted != NULL;

        for (int round = 1; ok; round++) {
            size_t unit = passwordLength + kLength + userLength;

            memcpy(input, password, passwordLength);
            memcpy(input + passwordLength, k, kLength);
            if (userData)
                memcpy(input + passwordLength + kLength, userData, 48);
            for (int i = 1; i < 64; i++)
                memcpy(input + i * unit, input, unit);
            if (!(ok = aes(kCCEncrypt, k, 16, k + 16, input, encrypted, 64 * unit)))
                break;

            // The first 16 bytes as a big-endian number, modulo 3: 256 is 1 modulo 3, so the byte sum will do.
            unsigned sum = 0;
            for (int i = 0; i < 16; i++)
                sum += encrypted[i];
            switch (sum % 3) {
            case 0:
                CC_SHA256(encrypted, (CC_LONG)(64 * unit), k);
                kLength = CC_SHA256_DIGEST_LENGTH;
                break;
            case 1:
                CC_SHA384(encrypted, (CC_LONG)(64 * unit), k);
                kLength = CC_SHA384_DIGEST_LENGTH;
                break;
            default:
                CC_SHA512(encrypted, (CC_LONG)(64 * unit), k);
                kLength = CC_SHA512_DIGEST_LENGTH;
                break;
            }
            // At least 64 rounds, then until the last byte of E is no greater than the round number less 32.
            if (round >= 64 && encrypted[64 * unit - 1] <= round - 32)
                break;
        }
        if (input) {
            wipe(input, capacity);
            free(input);
        }
        if (encrypted) {
            wipe(encrypted, capacity);
            free(encrypted);
        }
        if (!ok) {
            wipe(k, sizeof k);
            return NO;
        }
    }
    memcpy(result, k, 32);
    wipe(k, sizeof k);
    return YES;
}

static BOOL copyString(O2PDFDictionary *dictionary, const char *key, unsigned char *result, size_t length) {
    O2PDFString *string;

    if (![dictionary getStringForKey: key value: &string] || [string length] < length)
        return NO;
    memcpy(result, [string bytes], length);
    return YES;
}

@implementation O2PDFSecurity

// The method of a crypt filter named in the CF dictionary (ISO 32000-1 7.6.5); NO when it is not supported.
- (BOOL) getMethod: (O2PDFCryptMethod *) method ofCryptFilter: (const char *) name {
    O2PDFDictionary *filters, *filter;
    const char *cfm;

    if (strcmp(name, "Identity") == 0) {
        *method = kO2PDFCryptIdentity;
        return YES;
    }
    if (![_encrypt getDictionaryForKey: "CF" value: &filters] ||
        ![filters getDictionaryForKey: name value: &filter])
        return NO;
    if (![filter getNameForKey: "CFM" value: &cfm] || strcmp(cfm, "None") == 0)
        *method = kO2PDFCryptIdentity;
    else if (strcmp(cfm, "V2") == 0)
        *method = kO2PDFCryptRC4;
    else if (strcmp(cfm, "AESV2") == 0 || strcmp(cfm, "AESV3") == 0)
        *method = kO2PDFCryptAES;
    else
        return NO;
    return YES;
}

- initWithDictionary: (O2PDFDictionary *) dictionary
          identifier: (NSData *) identifier
{
    const char *filter, *name;
    O2PDFInteger version = 0, revision = 0, length = 40, permissions;
    O2PDFBoolean encryptMetadata = YES;

    _encrypt = [dictionary retain];
    _identifier = [identifier copy];
    if (![dictionary getNameForKey: "Filter" value: &filter] || strcmp(filter, "Standard") != 0 ||
        ![dictionary getIntegerForKey: "V" value: &version] ||
        ![dictionary getIntegerForKey: "R" value: &revision] ||
        ![dictionary getIntegerForKey: "P" value: &permissions])
        goto unsupported;
    _version = version;
    _revision = revision;
    // /P is 32 bits, written signed or unsigned; macOS reads the unsigned form as the signed number. Anything that
    // does not fit allows nothing (a clamped number would set every permission).
    long long exact = permissions;
    O2PDFObject *object = nil;
    if ([dictionary getObjectForKey: "P" value: &object] && [object respondsToSelector: @selector(exactValue)])
        exact = [(O2PDFObject_Integer *) object exactValue];
    _permissions = exact >= INT32_MIN && exact <= UINT32_MAX ? (int32_t) (uint32_t) exact : 0;
    if ([dictionary getBooleanForKey: "EncryptMetadata" value: &encryptMetadata])
        _encryptMetadata = encryptMetadata;
    else
        _encryptMetadata = YES;
    [dictionary getIntegerForKey: "Length" value: &length];

    if ((version == 1 || version == 2) && (revision == 2 || revision == 3)) {
        _keyLength = version == 1 ? 5 : length / 8;
        _stringMethod = _streamMethod = _embeddedFileMethod = kO2PDFCryptRC4;
    } else if ((version == 4 && revision == 4) || (version == 5 && (revision == 5 || revision == 6))) {
        _keyLength = version == 4 ? 16 : 32;
        _stringMethod = _streamMethod = kO2PDFCryptIdentity;
        if ([dictionary getNameForKey: "StmF" value: &name] &&
            ![self getMethod: &_streamMethod ofCryptFilter: name])
            goto unsupported;
        if ([dictionary getNameForKey: "StrF" value: &name] &&
            ![self getMethod: &_stringMethod ofCryptFilter: name])
            goto unsupported;
        _embeddedFileMethod = _streamMethod;
        if ([dictionary getNameForKey: "EFF" value: &name] &&
            ![self getMethod: &_embeddedFileMethod ofCryptFilter: name])
            goto unsupported;
    } else
        goto unsupported;
    // 40 to 128 bits before version 5.
    if (version != 5 && (_keyLength < 5 || _keyLength > 16))
        goto unsupported;

    if (version == 5) {
        if (!copyString(dictionary, "O", _owner, 48) || !copyString(dictionary, "U", _user, 48) ||
            !copyString(dictionary, "OE", _ownerKey, 32) || !copyString(dictionary, "UE", _userKey, 32))
            goto unsupported;
    } else if (!copyString(dictionary, "O", _owner, 32) || !copyString(dictionary, "U", _user, 32))
        goto unsupported;
    return self;

unsupported:
    [self release];
    return nil;
}

- (void) dealloc {
    wipe(_fileKey, sizeof _fileKey);
    [_encrypt release];
    [_identifier release];
    [super dealloc];
}

- (int) revision {
    return _revision;
}

- (int32_t) permissions {
    return _permissions;
}

- (O2PDFCryptMethod) stringMethod {
    return _stringMethod;
}

// Algorithms 2 and 4 to 6 of ISO 32000-1, for a password already padded to 32 bytes.
- (BOOL) checkPaddedUserPassword: (const unsigned char *) padded {
    unsigned char digest[CC_MD5_DIGEST_LENGTH], key[16], check[32], xored[16];
    uint32_t p = (uint32_t) _permissions;
    unsigned char permissions[4] = {p, p >> 8, p >> 16, p >> 24};
    CC_MD5_CTX context;
    size_t n = _keyLength > 16 ? 16 : _keyLength;
    BOOL ok = NO;

    CC_MD5_Init(&context);
    CC_MD5_Update(&context, padded, 32);
    CC_MD5_Update(&context, _owner, 32);
    CC_MD5_Update(&context, permissions, 4);
    CC_MD5_Update(&context, [_identifier bytes], (CC_LONG)[_identifier length]);
    if (_revision >= 4 && !_encryptMetadata) {
        static const unsigned char all[4] = {0xFF, 0xFF, 0xFF, 0xFF};
        CC_MD5_Update(&context, all, 4);
    }
    CC_MD5_Final(digest, &context);
    if (_revision >= 3) {
        for (int i = 0; i < 50; i++)
            CC_MD5(digest, (CC_LONG) n, digest);
    }
    memcpy(key, digest, n);

    if (_revision == 2) {
        ok = rc4(key, n, passwordPadding, check, 32) && equalBytes(check, _user, 32);
    } else {
        CC_MD5_Init(&context);
        CC_MD5_Update(&context, passwordPadding, 32);
        CC_MD5_Update(&context, [_identifier bytes], (CC_LONG)[_identifier length]);
        CC_MD5_Final(check, &context);
        ok = YES;
        for (int i = 0; i < 20 && ok; i++) {
            for (size_t j = 0; j < n; j++)
                xored[j] = key[j] ^ i;
            ok = rc4(xored, n, check, check, 16);
        }
        ok = ok && equalBytes(check, _user, 16);
    }
    if (ok) {
        memcpy(_fileKey, key, n);
        _hasFileKey = YES;
    }
    wipe(&context, sizeof context);
    wipe(digest, sizeof digest);
    wipe(key, sizeof key);
    wipe(xored, sizeof xored);
    return ok;
}

// Algorithm 7 of ISO 32000-1: the O entry holds the user password, encrypted with a key made from the owner's.
- (BOOL) checkOwnerPassword: (const char *) password {
    unsigned char digest[CC_MD5_DIGEST_LENGTH], padded[32], user[32], xored[16];
    size_t n = _keyLength > 16 ? 16 : _keyLength;
    BOOL ok;

    padPassword(password, padded);
    CC_MD5(padded, 32, digest);
    if (_revision >= 3) {
        for (int i = 0; i < 50; i++)
            CC_MD5(digest, sizeof digest, digest);
    }
    memcpy(user, _owner, 32);
    ok = YES;
    for (int i = _revision == 2 ? 0 : 19; i >= 0 && ok; i--) {
        for (size_t j = 0; j < n; j++)
            xored[j] = digest[j] ^ i;
        ok = rc4(xored, n, user, user, 32);
    }
    ok = ok && [self checkPaddedUserPassword: user];
    wipe(digest, sizeof digest);
    wipe(padded, sizeof padded);
    wipe(user, sizeof user);
    wipe(xored, sizeof xored);
    return ok;
}

// Algorithms 2.A, 11 and 12 of ISO 32000-2.
- (BOOL) checkRevision5Password: (const char *) password owner: (BOOL) owner {
    unsigned char hash[32], key[32];
    static const unsigned char zeroIV[16];
    const unsigned char *entry = owner ? _owner : _user;
    const unsigned char *userData = owner ? _user : NULL;
    size_t length = strlen(password);
    BOOL ok;

    if (length > MAX_PASSWORD)
        length = MAX_PASSWORD;
    ok = passwordHash(_revision, password, length, entry + 32, userData, hash) && equalBytes(hash, entry, 32) &&
         passwordHash(_revision, password, length, entry + 40, userData, key) &&
         aes(kCCDecrypt, key, 32, zeroIV, owner ? _ownerKey : _userKey, _fileKey, 32);
    if (ok)
        _hasFileKey = YES;
    wipe(hash, sizeof hash);
    wipe(key, sizeof key);
    return ok;
}

- (BOOL) authenticatePassword: (const char *) password isOwner: (BOOL *) isOwner {
    BOOL owner, user = NO;

    if (_version == 5) {
        owner = [self checkRevision5Password: password owner: YES];
        if (!owner)
            user = [self checkRevision5Password: password owner: NO];
    } else {
        owner = [self checkOwnerPassword: password];
        if (!owner) {
            unsigned char padded[32];

            padPassword(password, padded);
            user = [self checkPaddedUserPassword: padded];
            wipe(padded, sizeof padded);
        }
    }
    if (owner || user)
        *isOwner = owner;
    return owner || user;
}

- (O2PDFCryptMethod) methodForStreamWithDictionary: (O2PDFDictionary *) dictionary {
    O2PDFDictionary *parameters = nil;
    O2PDFArray *filters, *parameterArray;
    const char *filter, *name, *type = NULL;
    BOOL crypt = NO;

    // A Crypt filter, which has to come first, overrides the document's (ISO 32000-1 7.4.10).
    if ([dictionary getNameForKey: "Filter" value: &filter]) {
        crypt = strcmp(filter, "Crypt") == 0;
        if (crypt)
            [dictionary getDictionaryForKey: "DecodeParms" value: &parameters];
    } else if ([dictionary getArrayForKey: "Filter" value: &filters] && [filters getNameAtIndex: 0 value: &filter]) {
        crypt = strcmp(filter, "Crypt") == 0;
        if (crypt && [dictionary getArrayForKey: "DecodeParms" value: &parameterArray])
            [parameterArray getDictionaryAtIndex: 0 value: &parameters];
    }
    if (crypt) {
        O2PDFCryptMethod method = kO2PDFCryptIdentity;

        if ([parameters getNameForKey: "Name" value: &name])
            [self getMethod: &method ofCryptFilter: name];
        return method;
    }

    [dictionary getNameForKey: "Type" value: &type];
    if (type != NULL && strcmp(type, "XRef") == 0)
        return kO2PDFCryptIdentity;
    if (type != NULL && strcmp(type, "Metadata") == 0 && !_encryptMetadata)
        return kO2PDFCryptIdentity;
    if (type != NULL && strcmp(type, "EmbeddedFile") == 0)
        return _embeddedFileMethod;
    return _streamMethod;
}

// Algorithm 1 (and 1.A) of ISO 32000.
- (NSData *) decryptData: (NSData *) data
                  method: (O2PDFCryptMethod) method
            objectNumber: (O2PDFInteger) number
              generation: (O2PDFInteger) generation
{
    unsigned char key[32];
    size_t keyLength = _keyLength;

    if (method == kO2PDFCryptIdentity || !_hasFileKey)
        return data;

    if (_version == 5)
        memcpy(key, _fileKey, 32);
    else {
        unsigned char extra[5] = {number, number >> 8, number >> 16, generation, generation >> 8};
        CC_MD5_CTX context;

        CC_MD5_Init(&context);
        CC_MD5_Update(&context, _fileKey, (CC_LONG) _keyLength);
        CC_MD5_Update(&context, extra, sizeof extra);
        if (method == kO2PDFCryptAES)
            CC_MD5_Update(&context, "sAlT", 4);
        CC_MD5_Final(key, &context);
        wipe(&context, sizeof context);
        keyLength = _keyLength + 5 > 16 ? 16 : _keyLength + 5;
    }

    NSMutableData *result = nil;
    const unsigned char *bytes = [data bytes];
    size_t length = [data length];

    if (method == kO2PDFCryptRC4) {
        result = [NSMutableData dataWithLength: length];
        if (length != 0 && !rc4(key, keyLength, bytes, [result mutableBytes], length))
            result = nil;
    } else if (length >= 16) {
        // The first block is the initialisation vector; the last one ends with the padding.
        size_t whole = (length - 16) & ~(size_t) 15;
        size_t moved = 0;

        result = [NSMutableData dataWithLength: whole];
        if (whole != 0) {
            if (CCCrypt(kCCDecrypt, kCCAlgorithmAES, 0, key, keyLength, bytes, bytes + 16, whole,
                        [result mutableBytes], whole, &moved) != kCCSuccess ||
                moved != whole)
                result = nil;
            else {
                unsigned padding = ((const unsigned char *) [result bytes])[whole - 1];

                if (padding >= 1 && padding <= 16)
                    [result setLength: whole - padding];
            }
        }
    }
    wipe(key, sizeof key);
    return result != nil ? result : [NSData data];
}

@end

@implementation O2PDFObject (O2PDFSecurity)

- (void) decryptWithSecurity: (O2PDFSecurity *) security
                objectNumber: (O2PDFInteger) number
                  generation: (O2PDFInteger) generation
{
}

@end
