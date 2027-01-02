/* Copyright(c) 2008 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files(the "Software"), to deal in the
Software without restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the
Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <CoreGraphics/CoreGraphics.h>
#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFxref.h>
#import <Onyx2D/O2PDFString.h>
#import <objc/runtime.h>
#include <string.h>

CGPDFDocumentRef CGPDFDocumentRetain(CGPDFDocumentRef self) {
    return (CGPDFDocumentRef)[self retain];
}

void CGPDFDocumentRelease(CGPDFDocumentRef self) {
    [self release];
}

CGPDFDocumentRef CGPDFDocumentCreateWithProvider(CGDataProviderRef provider) {
    return (CGPDFDocumentRef)[[O2PDFDocument alloc] initWithDataProvider: (O2DataProvider*)provider];
}

CGPDFDocumentRef CGPDFDocumentCreateWithURL(CFURLRef url) {
    return (CGPDFDocumentRef)[[O2PDFDocument alloc] initWithURL: (NSURL*)url];
}

static bool parsePDFVersionBytes(const unsigned char *bytes, size_t len, int *majorOut, int *minorOut) {
    if (bytes == NULL || len != 3 || bytes[1] != '.')
        return false;
    if (bytes[0] < '0' || bytes[0] > '9' || bytes[2] < '0' || bytes[2] > '9')
        return false;
    *majorOut = bytes[0] - '0';
    *minorOut = bytes[2] - '0';
    return true;
}

void CGPDFDocumentGetVersion(CGPDFDocumentRef self, int *majorVersion, int *minorVersion) {
    int major = 0;
    int minor = 0;

    if (self != NULL) {
        O2PDFString *headerVersion = [(O2PDFDocument *)self version];
        if (headerVersion != NULL) {
            parsePDFVersionBytes([headerVersion bytes], [headerVersion length], &major, &minor);
        }

        // ISO 32000-1 7.5.2, 7.7.2: catalog /Version overrides the header only when newer.
        const char *catalogVersion = NULL;
        if ([[(O2PDFDocument *)self catalog] getNameForKey: "Version" value: &catalogVersion] &&
            catalogVersion != NULL) {
            int cMaj = 0;
            int cMin = 0;
            if (parsePDFVersionBytes((const unsigned char *)catalogVersion, strlen(catalogVersion), &cMaj, &cMin) &&
                (cMaj > major || (cMaj == major && cMin > minor))) {
                major = cMaj;
                minor = cMin;
            }
        }
    }

    if (majorVersion != NULL)
        *majorVersion = major;
    if (minorVersion != NULL)
        *minorVersion = minor;
}

size_t CGPDFDocumentGetNumberOfPages(CGPDFDocumentRef self) {
    return [self pageCount];
}

CGPDFPageRef CGPDFDocumentGetPage(CGPDFDocumentRef self, size_t pageNumber) {
    return (CGPDFPageRef)[self pageAtNumber: pageNumber];
}

// The deprecated per-page accessors of the document. Observed on Mac OS X 10.14.4 (i386): a page the document does not
// have (0 or past the last) has a null media box and a rotation angle of 0.
CGRect CGPDFDocumentGetMediaBox(CGPDFDocumentRef self, int pageNumber) {
    CGPDFPageRef page = pageNumber > 0 ? CGPDFDocumentGetPage(self, (size_t) pageNumber) : NULL;

    return page ? CGPDFPageGetBoxRect(page, kCGPDFMediaBox) : CGRectNull;
}

int CGPDFDocumentGetRotationAngle(CGPDFDocumentRef self, int pageNumber) {
    CGPDFPageRef page = pageNumber > 0 ? CGPDFDocumentGetPage(self, (size_t) pageNumber) : NULL;

    return page ? CGPDFPageGetRotationAngle(page) : 0;
}

CGPDFDictionaryRef CGPDFDocumentGetInfo(CGPDFDocumentRef self) {
    return (CGPDFDictionaryRef)[(O2PDFDocument *)self infoDictionary];
}

// The catalog and the file identifier are what the trailer's Root and ID name, owned by the document.
// Both are given for a locked document too.
// QUIRK: NULL for an ID that is absent or not an array. An array is returned as it is: measured for an empty one
// and for one or two strings, assumed for other contents.
// Evidence: black-box observation through the public API on macOS 26.7.3 (tier 2).
// Test: tests/coregraphics-pdf-catalog-and-id.c
// GUESS: NULL for a NULL document and for a Root that is absent or not a dictionary (macOS 26.7.3 does not open
// such a file).
CGPDFDictionaryRef CGPDFDocumentGetCatalog(CGPDFDocumentRef document) {
    return (CGPDFDictionaryRef)[(O2PDFDocument *)document catalog];
}

CGPDFArrayRef CGPDFDocumentGetID(CGPDFDocumentRef document) {
    O2PDFArray *identifier;

    if (![[[(O2PDFDocument *)document xref] trailer] getArrayForKey: "ID" value: &identifier])
        return NULL;
    return (CGPDFArrayRef)identifier;
}

// QUIRK: NULL for the ten names tried, also for those that the file defines in its Dests dictionary or name tree.
// Evidence: black-box observation on macOS 26.7.3 (tier 2). GUESS: the type of the name, which only C strings
// survived, and that of the result.
// Test: tests/coregraphics-pdf-catalog-and-id.c
const void *CGPDFDocumentGetDestination(CGPDFDocumentRef document, const char *name) {
    return NULL;
}

// Reads the /Outlines tree of the catalog: NULL when the catalog has none (observed on macOS 26.7.3 and
// Mac OS X 10.14.4, as is NULL for a NULL document), else a dictionary with one key, kCGPDFOutlineChildren,
// an array of dictionaries with kCGPDFOutlineTitle and, for an item with sub-items, kCGPDFOutlineChildren.
// The one-key shape of the root is the observed count; that the key is Children is inferred from the
// documented outline layout (an outline is a tree of children). Test: coregraphics-pdf-outline.
// Limitation: destinations (kCGPDFOutlineDestination) are not read.
// The result is owned by the document, as for the other Get functions, and lives as long as it.
static const char outlineKey;
static const int maxOutlineDepth = 32;

static NSArray *outlineItems(O2PDFDictionary *parent, int depth) {
    NSMutableArray *items = [NSMutableArray array];
    O2PDFDictionary *item;
    // A damaged file may link the siblings in a loop, so the number of items is bounded.
    NSUInteger budget = 100000;

    if (depth > maxOutlineDepth || ![parent getDictionaryForKey: "First" value: &item])
        return items;
    while (item != nil && budget-- > 0) {
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        O2PDFString *title;

        if ([item getStringForKey: "Title" value: &title]) {
            CFStringRef text = CGPDFStringCopyTextString((CGPDFStringRef) title);

            if (text != NULL) {
                [entry setObject: (NSString *) text forKey: (NSString *) kCGPDFOutlineTitle];
                CFRelease(text);
            }
        }
        NSArray *children = outlineItems(item, depth + 1);

        if ([children count] > 0)
            [entry setObject: children forKey: (NSString *) kCGPDFOutlineChildren];
        [items addObject: entry];
        if (![item getDictionaryForKey: "Next" value: &item])
            break;
    }
    return items;
}

CFDictionaryRef CGPDFDocumentGetOutline(CGPDFDocumentRef document) {
    if (document == NULL)
        return NULL;
    O2PDFDocument *pdf = (O2PDFDocument *) document;
    NSDictionary *cached = objc_getAssociatedObject(pdf, &outlineKey);

    if (cached != nil)
        return (CFDictionaryRef) cached;

    O2PDFDictionary *root;

    if (![[pdf catalog] getDictionaryForKey: "Outlines" value: &root])
        return NULL;
    cached = [NSDictionary dictionaryWithObject: outlineItems(root, 0)
                                         forKey: (NSString *) kCGPDFOutlineChildren];
    objc_setAssociatedObject(pdf, &outlineKey, cached, OBJC_ASSOCIATION_RETAIN);
    return (CFDictionaryRef) cached;
}

bool CGPDFDocumentIsEncrypted(CGPDFDocumentRef self) {
    return [(O2PDFDocument *)self encryptDictionary] != nil;
}

bool CGPDFDocumentIsUnlocked(CGPDFDocumentRef self) {
    return [(O2PDFDocument *)self isUnlocked];
}

// An unencrypted document is unlocked whatever the password, NULL included (macOS 26.7.3 agrees). A wrong
// password locks an encrypted document again, also one that was unlocked (black-box observation on macOS 26.7.3
// and 10.14.4). A NULL password crashes there on a locked document; here it is false. GUESS: false for a NULL
// document.
bool CGPDFDocumentUnlockWithPassword(CGPDFDocumentRef document, const char *password) {
    return document != NULL && [(O2PDFDocument *)document unlockWithPassword: password];
}

CGPDFAccessPermissions CGPDFDocumentGetAccessPermissions(CGPDFDocumentRef document) {
    return [(O2PDFDocument *)document accessPermissions];
}

bool CGPDFDocumentAllowsCopying(CGPDFDocumentRef self) {
    return [(O2PDFDocument *)self allowsCopying];
}

bool CGPDFDocumentAllowsPrinting(CGPDFDocumentRef self) {
    return [(O2PDFDocument *)self allowsPrinting];
}
