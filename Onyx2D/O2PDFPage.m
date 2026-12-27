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

#import <Onyx2D/O2ColorICC.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContentStream.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFOperatorTable.h>
#import <Onyx2D/O2PDFPage.h>
#import <Onyx2D/O2PDFScanner.h>
#import <Onyx2D/O2PDFStream.h>
#include <string.h>
#include <limits.h>
#include <math.h>

@implementation O2PDFPage

- initWithDocument: (O2PDFDocument *) document
        pageNumber: (int) pageNumber
        dictionary: (O2PDFDictionary *) dictionary
{
    _document = [document retain];
    _pageNumber = pageNumber;
    _dictionary = [dictionary retain];
    return self;
}

- (void) dealloc {
    O2ColorSpaceRelease(_groupColorSpace);
    [_document release];
    [_dictionary release];
    [super dealloc];
}

+ (O2PDFPage *) pdfPageWithDocument: (O2PDFDocument *) document
                         pageNumber: (int) pageNumber
                         dictionary: (O2PDFDictionary *) dictionary
{
    return [[[self alloc] initWithDocument: document
                                pageNumber: pageNumber
                                dictionary: dictionary] autorelease];
}

- (O2PDFDocument *) document {
    return _document;
}

- (int) pageNumber {
    return _pageNumber;
}

- (O2PDFDictionary *) dictionary {
    return _dictionary;
}

// Looks for key on the page, then on its ancestors. A null value is an absent one
// (PDF 32000-1 7.3.9). With integerOnly, entries of another type are passed over.
static BOOL findPageObject(O2PDFPage *page, const char *key, BOOL integerOnly,
                           O2PDFObject **object)
{
    O2PDFDictionary *dictionary = [page dictionary];
    CFMutableSetRef visited = NULL;
    BOOL found = NO;

    while (dictionary != nil) {
        O2PDFObject *value;
        O2PDFInteger integer;
        if ([dictionary getObjectForKey: key value: &value] &&
            [value objectType] != kO2PDFObjectTypeNull &&
            (!integerOnly || [value checkForType: kO2PDFObjectTypeInteger value: &integer])) {
            *object = value;
            found = YES;
            break;
        }

        O2PDFDictionary *parent;
        if (![dictionary getDictionaryForKey: "Parent" value: &parent])
            break;
        if (visited == NULL)
            visited = CFSetCreateMutable(NULL, 0, NULL);
        if (CFSetContainsValue(visited, parent))
            break;
        CFSetAddValue(visited, parent);
        dictionary = parent;
    }

    if (visited != NULL)
        CFRelease(visited);
    return found;
}

BOOL O2PDFGetPageObjectForKey(O2PDFPage *page, const char *key,
                              O2PDFObject **object)
{
    return findPageObject(page, key, NO, object);
}

static NSData *ICCProfileFromArray(O2PDFArray *array, O2PDFInteger *components) {
    O2PDFStream *stream;
    if (![array getStreamAtIndex: 1 value: &stream] ||
        ![[stream dictionary] getIntegerForKey: "N" value: components])
        return nil;
    return [stream data];
}

static BOOL readPDFColorValues(O2PDFDictionary *dict, const char *key,
                               O2Float *values, NSUInteger count, BOOL required) {
    O2PDFObject *object;
    if (![dict getObjectForKey: key value: &object])
        return !required;
    O2PDFArray *array;
    if (![object checkForType: kO2PDFObjectTypeArray value: &array] || [array count] != count)
        return NO;
    for (NSUInteger i = 0; i < count; i++) {
        if (![array getNumberAtIndex: i value: &values[i]] || !isfinite(values[i]))
            return NO;
    }
    return YES;
}

static O2ColorSpaceRef createTransparencyColorSpace(O2PDFObject *object) {
    const char *name;
    if ([object checkForType: kO2PDFObjectTypeName value: &name]) {
        if (strcmp(name, "DeviceGray") == 0)
            return O2ColorSpaceCreateDeviceGray();
        if (strcmp(name, "DeviceRGB") == 0)
            return O2ColorSpaceCreateDeviceRGB();
        if (strcmp(name, "DeviceCMYK") == 0)
            return O2ColorSpaceCreateDeviceCMYK();
        return nil;
    }

    O2PDFArray *array;
    if (![object checkForType: kO2PDFObjectTypeArray value: &array] ||
        ![array getNameAtIndex: 0 value: &name])
        return nil;
    if (strcmp(name, "ICCBased") == 0) {
        O2PDFInteger components = 0;
        NSData *profile = ICCProfileFromArray(array, &components);
        O2ColorSpaceRef space = O2ColorSpaceCreateWithICCData((CFDataRef)profile);
        if (space && O2ColorSpaceGetNumberOfComponents(space) != components) {
            O2ColorSpaceRelease(space);
            return nil;
        }
        return space;
    }

    O2PDFDictionary *parameters;
    O2Float white[3], black[3] = {0, 0, 0};
    if (![array getDictionaryAtIndex: 1 value: &parameters] ||
        !readPDFColorValues(parameters, "WhitePoint", white, 3, YES) ||
        !readPDFColorValues(parameters, "BlackPoint", black, 3, NO))
        return nil;

    if (strcmp(name, "CalGray") == 0) {
        O2Float gamma = 1;
        [parameters getNumberForKey: "Gamma" value: &gamma];
        return isfinite(gamma) && gamma > 0
            ? O2ColorSpaceCreateCalibratedGray(white, black, gamma) : nil;
    }
    if (strcmp(name, "CalRGB") == 0) {
        O2Float gamma[3] = {1, 1, 1};
        O2Float matrix[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
        if (readPDFColorValues(parameters, "Gamma", gamma, 3, NO) &&
            readPDFColorValues(parameters, "Matrix", matrix, 9, NO) &&
            gamma[0] > 0 && gamma[1] > 0 && gamma[2] > 0)
            return O2ColorSpaceCreateCalibratedRGB(white, black, gamma, matrix);
    }
    return nil;
}

- (O2ColorSpace *) groupColorSpace {
    @synchronized (self) {
        if (!_groupColorSpaceResolved) {
            O2PDFDictionary *group;
            const char *subtype;
            O2PDFObject *space;
            if ([_dictionary getDictionaryForKey: "Group" value: &group] &&
                [group getNameForKey: "S" value: &subtype] && strcmp(subtype, "Transparency") == 0 &&
                [group getObjectForKey: "CS" value: &space])
                _groupColorSpace = createTransparencyColorSpace(space);
            _groupColorSpaceResolved = YES;
        }
        return _groupColorSpace;
    }
}

static BOOL isWidePDFColorSpace(O2PDFObject *object) {
    O2PDFArray *array;
    const char *name;
    if (![object checkForType: kO2PDFObjectTypeArray value: &array] ||
        ![array getNameAtIndex: 0 value: &name] || strcmp(name, "ICCBased") != 0)
        return NO;
    O2PDFInteger components = 0;
    NSData *profile = ICCProfileFromArray(array, &components);
    return profile != nil && components == 3 && O2ICCProfileIsWideGamutRGB((CFDataRef)profile);
}

static void checkNamedColorSpace(const char *key, O2PDFObject *object, void *context) {
    (void)key;
    BOOL *wide = context;
    if (!*wide)
        *wide = isWidePDFColorSpace(object);
}

static void collectResourceDictionaries(const char *key, O2PDFObject *object, void *context) {
    (void)key;
    O2PDFStream *stream;
    O2PDFDictionary *dictionary;
    if ([object checkForType: kO2PDFObjectTypeStream value: &stream])
        dictionary = [stream dictionary];
    else if (![object checkForType: kO2PDFObjectTypeDictionary value: &dictionary])
        return;
    [(NSMutableArray *)context addObject: dictionary];
}

- (BOOL) containsWideGamutContent {
    O2PDFObject *object;
    O2PDFDictionary *resources;
    if (!O2PDFGetPageObjectForKey(self, "Resources", &object) ||
        ![object checkForType: kO2PDFObjectTypeDictionary value: &resources])
        return NO;

    // Resources can refer back to forms already visited. Track dictionary
    // identity and traverse the graph without using the call stack.
    CFMutableSetRef visited = CFSetCreateMutable(NULL, 0, NULL);
    NSMutableArray *pending = [NSMutableArray arrayWithObject: resources];
    BOOL wide = NO;
    while (!wide && [pending count] > 0) {
        O2PDFDictionary *dict = [[pending lastObject] retain];
        [pending removeLastObject];
        if (CFSetContainsValue(visited, dict)) {
            [dict release];
            continue;
        }
        CFSetAddValue(visited, dict);

        O2PDFDictionary *colorSpaces;
        O2PDFObject *colorSpace;
        if ([dict getDictionaryForKey: "ColorSpace" value: &colorSpaces])
            [colorSpaces applyFunction: checkNamedColorSpace info: &wide];
        else if ([dict getObjectForKey: "ColorSpace" value: &colorSpace])
            wide = isWidePDFColorSpace(colorSpace);

        O2PDFDictionary *children;
        if (!wide && [dict getDictionaryForKey: "Resources" value: &children])
            [pending addObject: children];
        if (!wide && [dict getDictionaryForKey: "XObject" value: &children])
            [children applyFunction: collectResourceDictionaries info: pending];
        [dict release];
    }
    CFRelease(visited);
    return wide;
}

BOOL O2PDFGetPageArrayForKey(O2PDFPage *page, const char *key,
                             O2PDFArray **arrayp)
{
    O2PDFObject *check;

    if (!O2PDFGetPageObjectForKey(page, key, &check))
        return NO;

    return [check checkForType: kO2PDFObjectTypeArray value: arrayp];
}

- (BOOL) getRect: (O2Rect *) rect forBox: (O2PDFBox) box {
    const char *string = NULL;
    O2PDFArray *array;
    O2PDFReal *numbers;
    NSUInteger count;

    switch (box) {
    case kO2PDFMediaBox:
        string = "MediaBox";
        break;
    case kO2PDFCropBox:
        string = "CropBox";
        break;
    case kO2PDFBleedBox:
        string = "BleedBox";
        break;
    case kO2PDFTrimBox:
        string = "TrimBox";
        break;
    case kO2PDFArtBox:
        string = "ArtBox";
        break;
    }

    if (string == NULL) {
        return NO;
    }
    if (!O2PDFGetPageArrayForKey(self, string, &array)) {
        // PDF 32000-1 14.11.2: a missing CropBox defaults to the MediaBox, and a
        // missing BleedBox, TrimBox or ArtBox to the CropBox.
        if (box == kO2PDFMediaBox)
            return NO;
        return [self getRect: rect
                      forBox: (box == kO2PDFCropBox) ? kO2PDFMediaBox : kO2PDFCropBox];
    }

    if (![array getNumbers: &numbers count: &count]) {
        return NO;
    }

    if (count != 4) {
        NSZoneFree(NULL, numbers);
        return NO;
    }

    // A rectangle is any two opposite corners, in either order.
    rect->origin.x = MIN(numbers[0], numbers[2]);
    rect->origin.y = MIN(numbers[1], numbers[3]);
    rect->size.width = fabs(numbers[2] - numbers[0]);
    rect->size.height = fabs(numbers[3] - numbers[1]);

    NSZoneFree(NULL, numbers);

    // Every other box is clipped to the MediaBox.
    O2Rect mediaBox;
    if (box != kO2PDFMediaBox && [self getRect: &mediaBox forBox: kO2PDFMediaBox])
        *rect = O2RectIntersection(*rect, mediaBox);

    return YES;
}

// QUIRK: /Rotate is returned as written (45, -45, 450), although the PDF
// specification allows only multiples of 90. It is the first integer on the page
// or its ancestors; an entry of another type, a real number included, is passed
// over, and an integer outside the range of int reads as 0 without looking
// further. Evidence: black-box observation of CGPDFPageGetRotationAngle on Mac OS
// X 10.14.4 and macOS 26.7.3 (tier 2). Test: tests/coregraphics-pdf-page-rotation.m.
- (int) rotationAngle {
    O2PDFObject *object;
    O2PDFInteger rotation;
    if (!findPageObject(self, "Rotate", YES, &object)) return 0;
    [object checkForType: kO2PDFObjectTypeInteger value: &rotation];
    if (rotation < INT_MIN || rotation > INT_MAX) return 0;
    return (int)rotation;
}

O2AffineTransform O2PDFPageGetDrawingTransform(O2PDFPageRef self, O2PDFBox box,
                                               O2Rect rect,
                                               int clockwiseDegrees,
                                               bool preserveAspectRatio)
{

    O2Rect pageBox;
    if (![self getRect: &pageBox forBox: box] ||
        pageBox.size.width <= 0 || pageBox.size.height <= 0)
        return O2AffineTransformIdentity;

    // QUIRK: the page's rotation and the requested one are added, and the
    // unrotated box is used if the sum is not a multiple of 90 (a page at 45
    // turns by a quarter when 45 is requested, and not at all when 90 is).
    // Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/coregraphics-pdf-page-rotation.m.
    int angle = ([self rotationAngle] % 360 + clockwiseDegrees % 360) % 360;
    int turns = angle % 90 == 0 ? (angle / 90 + 4) % 4 : 0;

    O2Float sourceWidth = turns % 2 ? pageBox.size.height : pageBox.size.width;
    O2Float sourceHeight = turns % 2 ? pageBox.size.width : pageBox.size.height;

    // macOS shrinks an oversized page to fit and centers a smaller page at
    // its original size. The two axes are constrained independently.
    O2Float scaleX = fmin(1, rect.size.width / sourceWidth);
    O2Float scaleY = fmin(1, rect.size.height / sourceHeight);
    if (preserveAspectRatio)
        scaleX = scaleY = fmin(scaleX, scaleY);

    static const O2AffineTransform clockwise[] = {
        { 1,  0,  0,  1, 0, 0},
        { 0, -1,  1,  0, 0, 0},
        {-1,  0,  0, -1, 0, 0},
        { 0,  1, -1,  0, 0, 0},
    };
    O2AffineTransform result = O2AffineTransformMakeTranslation(
        rect.origin.x + rect.size.width / 2, rect.origin.y + rect.size.height / 2);
    result = O2AffineTransformScale(result, scaleX, scaleY);
    result = O2AffineTransformConcat(clockwise[turns], result);
    return O2AffineTransformTranslate(result,
        -(pageBox.origin.x + pageBox.size.width / 2),
        -(pageBox.origin.y + pageBox.size.height / 2));
}

- (void) drawInContext: (O2Context *) context {
    O2PDFContentStream *contentStream =
            [[[O2PDFContentStream alloc] initWithPage: self] autorelease];
    O2PDFOperatorTable *operatorTable =
            [O2PDFOperatorTable renderingOperatorTable];
    O2PDFScanner *scanner =
            [[[O2PDFScanner alloc] initWithContentStream: contentStream
                                           operatorTable: operatorTable
                                                    info: context] autorelease];

    [scanner scan];
}

@end
