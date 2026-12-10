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

#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContentStream.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFDocument.h>
#import <Onyx2D/O2PDFOperatorTable.h>
#import <Onyx2D/O2PDFPage.h>
#import <Onyx2D/O2PDFScanner.h>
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

BOOL O2PDFGetPageObjectForKey(O2PDFPage *page, const char *key,
                              O2PDFObject **object)
{
    O2PDFDictionary *dictionary = [page dictionary];

    do {
        O2PDFObject *check;

        if ([dictionary getObjectForKey: key value: &check]) {
            *object = check;
            return YES;
        }

    } while ([dictionary getDictionaryForKey: "Parent" value: &dictionary]);

    return NO;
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

- (int) rotationAngle {
    O2PDFObject *object;
    if (!O2PDFGetPageObjectForKey(self, "Rotate", &object)) return 0;
    O2PDFInteger rotation;
    if (![object checkForType:kO2PDFObjectTypeInteger value:&rotation] ||
        rotation < INT_MIN || rotation > INT_MAX || rotation % 90 != 0)
        [NSException raise:NSInvalidArgumentException format:@"Invalid PDF page rotation"];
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

    // macOS uses the unrotated box if the requested angle is not a quarter turn.
    int turns = 0;
    if (clockwiseDegrees % 90 == 0) {
        turns = ([self rotationAngle] / 90 % 4 + clockwiseDegrees / 90 % 4 + 8) % 4;
    }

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
