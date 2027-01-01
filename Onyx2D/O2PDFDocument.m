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

#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFSecurity.h>

#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFFont.h>
#import <Onyx2D/O2PDFPage.h>
#import <Onyx2D/O2PDFScanner.h>
#import <Onyx2D/O2PDFString.h>
#import <Onyx2D/O2PDFxref.h>

#import <limits.h>

@implementation O2PDFDocument

- initWithData: (NSData *) data {
    O2PDFString *version = nil;
    if (!O2PDFScanVersion([data bytes], [data length], &version)) {
        [self dealloc];
        return nil;
    }
    _version = [version retain];

    if (!O2PDFParse_xref(data, &_xref)) {
        [self dealloc];
        return nil;
    }
    [_xref retain];
    [self setUpSecurity];

    return self;
}

- initWithDataProvider: (O2DataProvider *) provider {
    return [self initWithData: [provider data]];
}

- initWithURL: (NSURL *) url {
    return [self initWithData: [NSData dataWithContentsOfURL: url]];
}

- (void) dealloc {
    [_version release];
    [_xref release];
    [_security release];
    if (_fonts != NULL)
        NSFreeMapTable(_fonts);
    [super dealloc];
}

- (O2PDFFont *) fontForDictionary: (O2PDFDictionary *) dictionary {
    if (_fonts == NULL)
        _fonts = NSCreateMapTable(NSObjectMapKeyCallBacks,
                                  NSObjectMapValueCallBacks, 0);

    O2PDFFont *font = NSMapGet(_fonts, dictionary);

    if (font == nil &&
        (font = [O2PDFFont createWithPDFDictionary: dictionary]) != nil) {
        NSMapInsert(_fonts, dictionary, font);
        [font release];
    }
    return font;
}

- (O2PDFString *) version {
    return _version;
}

- (O2PDFxref *) xref {
    return _xref;
}

- (O2PDFDictionary *) trailer {
    return [_xref trailer];
}

- (O2PDFDictionary *) catalog {
    O2PDFDictionary *result;

    if (![[self trailer] getDictionaryForKey: "Root" value: &result])
        return nil;

    return result;
}

- (O2PDFDictionary *) infoDictionary {
    O2PDFDictionary *result;

    if (![[self trailer] getDictionaryForKey: "Info" value: &result])
        return nil;

    return result;
}

- (O2PDFDictionary *) encryptDictionary {
    O2PDFDictionary *result;

    if (![[self trailer] getDictionaryForKey: "Encrypt" value: &result])
        return nil;

    return result;
}

// A file encrypted with an empty user password opens unlocked (ISO 32000-1 7.6.3.1).
- (void) setUpSecurity {
    O2PDFObject *encryption = nil;

    // A trailer whose Encrypt is not a dictionary leaves nothing to decrypt.
    _encrypted = [self encryptDictionary] != nil;
    _unlocked = !_encrypted;
    if (!_encrypted) {
        _ownerUnlocked = ![[self trailer] getObjectForKey: "Encrypt" value: &encryption] ||
                         [encryption objectType] == kO2PDFObjectTypeNull;
        return;
    }

    O2PDFArray *identifiers;
    O2PDFString *identifier = nil;

    if ([[self trailer] getArrayForKey: "ID" value: &identifiers])
        [identifiers getStringAtIndex: 0 value: &identifier];
    _security = [[O2PDFSecurity alloc]
            initWithDictionary: [self encryptDictionary]
                    identifier: identifier ? [NSData dataWithBytes: [identifier bytes] length: [identifier length]]
                                           : [NSData data]];
    [self unlockWithPassword: ""];
}

- (BOOL) isUnlocked {
    return _unlocked;
}

- (BOOL) unlockWithPassword: (const char *) password {
    BOOL isOwner = NO;

    if (!_encrypted)
        return YES;
    _unlocked = password != NULL && [_security authenticatePassword: password isOwner: &isOwner];
    _ownerUnlocked = _unlocked && isOwner;
    // The file key is the same for every password, so objects are decrypted once.
    if (_unlocked && !_keyInstalled) {
        _keyInstalled = YES;
        [_xref setSecurity: _security
            skippingObject: [[self trailer] objectNumberOfReferenceForKey: "Encrypt"]];
    }
    return _unlocked;
}

// The permissions are those of ISO 32000-1 table 22; the owner password gives all of them.
- (BOOL) allowsCopying {
    return _ownerUnlocked || (_unlocked && ([_security permissions] & (1 << 4)) != 0);
}

- (BOOL) allowsPrinting {
    return _ownerUnlocked || (_unlocked && ([_security permissions] & (1 << 2)) != 0);
}

- (BOOL) isOwnerUnlocked {
    return _ownerUnlocked;
}

// Unlike unlockWithPassword:, a wrong password changes nothing here, so a caller need not keep the password that
// opened the document. The file key is the same for every password.
- (BOOL) addOwnerPassword: (const char *) password {
    BOOL isOwner = NO;

    if (_unlocked && password != NULL && [_security authenticatePassword: password isOwner: &isOwner] && isOwner)
        _ownerUnlocked = YES;
    return _ownerUnlocked;
}

// The bits of CGPDFAccessPermissions, from those of /P (numbered as in ISO 32000-1 table 22, from 1). Measured on
// macOS 26.7.3 with public API (runs 53087713482 and 53088073816), and looser than ISO in two places: high quality
// printing ignores bit 12, and document changes follow from bits 6, 9 or 11 too. Assembly follows from bit 4 too:
// looser than qpdf's reading; ISO is ambiguous here. The single bits were measured on revision 4 only, and printing
// or copying switched off not at all. Revisions 3 and 6 are assumed to follow the same rules (one restricted file
// of each was measured); revision 2 keeps its four bits.
- (uint32_t) accessPermissions {
    if (_ownerUnlocked)
        return 0xFF;
    if (!_unlocked)
        return 0;

    int32_t p = [_security permissions];
    BOOL later = [_security revision] >= 3;
    BOOL print = (p & (1 << 2)) != 0;
    BOOL modify = (p & (1 << 3)) != 0;
    BOOL copy = (p & (1 << 4)) != 0;
    BOOL annotate = (p & (1 << 5)) != 0;
    BOOL fill = later && (p & (1 << 8)) != 0;
    BOOL assemble = later && (p & (1 << 10)) != 0;
    uint32_t result = 0;

    if (print)
        result |= (1 << 0) | (1 << 1);
    if (modify || (later && (annotate || fill || assemble)))
        result |= 1 << 2;
    if (modify || assemble)
        result |= 1 << 3;
    if (copy)
        result |= 1 << 4;
    if (later ? (p & (1 << 9)) != 0 : copy)
        result |= 1 << 5;
    if (annotate)
        result |= 1 << 6;
    if (annotate || fill)
        result |= 1 << 7;
    return result;
}

- (O2PDFDictionary *) pagesRoot {
    O2PDFDictionary *result;

    if (![[self catalog] getDictionaryForKey: "Pages" value: &result])
        return nil;

    return result;
}

- (int) pageCount {
    O2PDFInteger result;

    if (![[self pagesRoot] getIntegerForKey: "Count" value: &result])
        return 0;

    return result < 0 ? 0 : result > INT_MAX ? INT_MAX : (int) result;
}

// A file may lead back to a Kids array or share one, so the walk notes how far it is with each. A shared
// one is searched again only when its count says that the page is in it, and only once.
enum { kKidsActive = 1, kKidsSearched, kKidsSearchedTwice };

// Pages nest a few levels in practice. This only keeps the recursion inside a small stack.
#define kMaximumPageTreeDepth 1000

- (O2PDFPage *) pageAtNumber: (int) pageNumber
                       pages: (O2PDFDictionary *) pages
                 pagesOffset: (int) pagesOffset
                     visited: (CFMutableDictionaryRef) visited
                       depth: (int) depth
{
    O2PDFArray *kids;
    O2PDFInteger i, kidsCount, pageCount;

    if (![pages getArrayForKey: "Kids" value: &kids])
        return nil;

    if (![pages getIntegerForKey: "Count" value: &pageCount])
        return nil;

    if (depth > kMaximumPageTreeDepth)
        return nil;
    CFDictionarySetValue(visited, kids, (void *) kKidsActive);

    kidsCount = [kids count];
    for (i = 0; i < kidsCount; i++) {
        O2PDFDictionary *check;
        const char *type;

        if (![kids getDictionaryAtIndex: i value: &check])
            return nil;

        if (![check getNameForKey: "Type" value: &type])
            return nil;

        if (strcmp(type, "Page") == 0) {
            if (pagesOffset == pageNumber)
                return [O2PDFPage pdfPageWithDocument: self
                                           pageNumber: pageNumber
                                           dictionary: check];

            pagesOffset++;
        } else if (strcmp(type, "Pages") == 0) {
            O2PDFArray *checkKids = nil;
            O2PDFInteger checkCount = 0;
            uintptr_t state = 0;
            BOOL counted = [check getIntegerForKey: "Count" value: &checkCount];

            if ([check getArrayForKey: "Kids" value: &checkKids])
                state = (uintptr_t) CFDictionaryGetValue(visited, checkKids);
            if (state == kKidsActive)
                continue;
            if (state != 0 && checkCount <= pageNumber - pagesOffset) {
                if (checkCount > 0)
                    pagesOffset += (int) checkCount;
                continue;
            }
            if (state == kKidsSearchedTwice)
                return nil;

            O2PDFPage *checkPage = [self pageAtNumber: pageNumber
                                                pages: check
                                          pagesOffset: pagesOffset
                                              visited: visited
                                                depth: depth + 1];

            if (checkPage != nil)
                return checkPage;
            else {
                if (checkKids != nil)
                    CFDictionarySetValue(visited, checkKids,
                                         (void *) (uintptr_t) (state ? kKidsSearchedTwice : kKidsSearched));
                if (!counted)
                    return nil;

                // The page was within this node's count and not found, or the count is nonsense.
                if (checkCount > pageNumber - pagesOffset)
                    return nil;
                if (checkCount > 0)
                    pagesOffset += (int) checkCount;
            }
        } else
            return nil;
    }
    return nil;
}

- (O2PDFPage *) pageAtNumber: (int) pageNumber {
    if (!_unlocked)
        return nil;

    O2PDFDictionary *pages = [self pagesRoot];
    CFMutableDictionaryRef visited = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    O2PDFPage *page = [self pageAtNumber: pageNumber - 1
                                   pages: pages
                             pagesOffset: 0
                                 visited: visited
                                   depth: 0];
    CFRelease(visited);

    return page;
}

@end
