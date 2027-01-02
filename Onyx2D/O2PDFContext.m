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

#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSProcessInfo.h>
#import <Onyx2D/O2ClipPhase.h>
#import <Onyx2D/O2ClipState.h>
#import <Onyx2D/O2Color.h>
#import <Onyx2D/O2ColorSpace+PDF.h>
#import <Onyx2D/O2DataConsumer.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2Font+PDF.h>
#import <Onyx2D/O2GraphicsState.h>
#import <Onyx2D/O2Image+PDF.h>
#import <Onyx2D/O2MutablePath.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFObject_Name.h>
#import <Onyx2D/O2PDFObject_const.h>
#import <Onyx2D/O2PDFObject_R.h>
#import <Onyx2D/O2PDFPage.h>
#import <Onyx2D/O2PDFStream.h>
#import <Onyx2D/O2PDFString.h>
#import <Onyx2D/O2PDFxref.h>
#import <Onyx2D/O2PDFxrefEntry.h>
#import <Onyx2D/O2Shading+PDF.h>

const NSString *kO2PDFContextTitle = @"kO2PDFContextTitle";
const NSString *kO2PDFContextAuthor = @"kO2PDFContextAuthor";
const NSString *kO2PDFContextCreator = @"kO2PDFContextCreator";

static const char *O2PDFBoxNames[] = {
    "MediaBox", "CropBox", "BleedBox", "TrimBox", "ArtBox"};

static BOOL O2PDFReadBoxes(NSDictionary *info, O2Rect *boxes, BOOL *present) {
    for (NSUInteger i = 0; i < 5; i++) {
        id value = [info objectForKey:
            [NSString stringWithUTF8String:O2PDFBoxNames[i]]];
        if (value == nil)
            continue;
        if (![value isKindOfClass:[NSData class]] ||
            [value length] != sizeof(O2Rect))
            return NO;
        [value getBytes:&boxes[i] length:sizeof(O2Rect)];
        O2Rect box = boxes[i];
        if (!isfinite(box.origin.x) || !isfinite(box.origin.y) ||
            !isfinite(box.size.width) || !isfinite(box.size.height) ||
            !isfinite(box.origin.x + box.size.width) ||
            !isfinite(box.origin.y + box.size.height))
            return NO;
        present[i] = YES;
    }
    return YES;
}

@implementation O2PDFContext

- (void) clipToState: (O2ClipState *) clipState {
}

- initWithConsumer: (O2DataConsumer *) consumer
             mediaBox: (const O2Rect *) mediaBox
        auxiliaryInfo: (NSDictionary *) auxiliaryInfo
{
    [super init];

    _defaultBoxes[0] = mediaBox ? *mediaBox : O2RectMake(0, 0, 612, 792);
    _defaultBoxPresent[0] = YES;
    if (!O2PDFReadBoxes(auxiliaryInfo, _defaultBoxes, _defaultBoxPresent)) {
        [self release];
        return nil;
    }

    _dataConsumer = [consumer retain];
    // keyed by the font itself, as fonts made from data have no name.
    _fontCache = NSCreateMapTable(NSObjectMapKeyCallBacks,
                                  NSObjectMapValueCallBacks, 0);
    _objectToRef = NSCreateMapTable(NSObjectMapKeyCallBacks,
                                    NSObjectMapValueCallBacks, 0);
    _indirectObjects = [NSMutableArray new];
    _indirectEntries = [NSMutableArray new];
    _nextNumber = 1;
    _xref = [[O2PDFxref alloc] initWithData: nil];
    [_xref setTrailer: [O2PDFDictionary pdfDictionary]];

    [self appendCString: "%PDF-1.3\n"];

    _info = [[O2PDFDictionary pdfDictionary] retain];
    NSString *author = [auxiliaryInfo objectForKey: kO2PDFContextAuthor];
    NSString *creator = [auxiliaryInfo objectForKey: kO2PDFContextCreator];
    if (author == nil)
        author = NSFullUserName();
    if (creator == nil)
        creator = [[NSProcessInfo processInfo] processName];
    [_info setObjectForKey: "Author"
                     value: [O2PDFString pdfObjectWithString: author]];
    [_info setObjectForKey: "Creator"
                     value: [O2PDFString pdfObjectWithString: creator]];
    [_info setObjectForKey: "Producer"
                     value: [O2PDFString pdfObjectWithCString:
                                                 "THE COCOTRON "
                                                 "http://www.cocotron.org "
                                                 "O2PDFContext"]];
    [[_xref trailer] setObjectForKey: "Info" value: _info];

    _catalog = [[O2PDFDictionary pdfDictionary] retain];
    [[_xref trailer] setObjectForKey: "Root" value: _catalog];

    _pages = [[O2PDFDictionary pdfDictionary] retain];
    [_catalog setNameForKey: "Type" value: "Catalog"];
    [_catalog setObjectForKey: "Pages" value: _pages];
    [_pages setIntegerForKey: "Count" value: 0];

    _kids = [[O2PDFArray pdfArray] retain];
    [_pages setNameForKey: "Type" value: "Pages"];
    [_pages setObjectForKey: "Kids" value: _kids];

    _page = nil;
    _categoryToNext = [NSMutableDictionary new];
    _contentStreamStack = [NSMutableArray new];

    NSString *title = [auxiliaryInfo objectForKey: kO2PDFContextTitle];

    if (title == nil)
        title = @"Untitled";

    [_info setObjectForKey: "Title"
                     value: [O2PDFString pdfObjectWithString: title]];

    [self referenceForObject: _catalog];
    [self referenceForObject: _info];

    return self;
}

- (void) dealloc {
    // Releasing a PDF context finishes its document, as CGPDFContextClose() does: a context that is released with
    // the document not closed still has the trailer written (and an open page ended)
    if (_dataConsumer != nil) {
        if (_page != nil)
            [self endPage];
        [self close];
    }
    [_dataConsumer release];
    [_outline release];
    [_structure release];
    [_openTags release];
    if (_fontCache != NULL)
        NSFreeMapTable(_fontCache);
    [_destinations release];
    if (_objectToRef != NULL)
        NSFreeMapTable(_objectToRef);
    [_indirectObjects release];
    [_indirectEntries release];
    [_xref release];
    [_info release];
    [_catalog release];
    [_pages release];
    [_kids release];
    [_page release];
    [_categoryToNext release];
    [_textStateStack release];
    [_contentStreamStack release];
    [super dealloc];
}

- (NSUInteger) length {
    return _length;
}

- (BOOL) isBitmapContext {
    return NO;
}

- (void) appendBytes: (const void *) ptr length: (NSUInteger) length {
    _length += length;
    O2DataConsumerPutBytes(_dataConsumer, ptr, length);
}

- (void) appendData: (NSData *) data {
    [self appendBytes: [data bytes] length: [data length]];
}

- (void) appendCString: (const char *) cString {
    [self appendBytes: cString length: strlen(cString)];
}

- (void) appendString: (NSString *) string {
    NSData *data = [string dataUsingEncoding: NSASCIIStringEncoding];
    [self appendData: data];
}

- (void) appendFormat: (NSString *) format, ... {
    NSString *string;
    va_list arguments;

    va_start(arguments, format);

    string = [[NSString alloc] initWithFormat: format arguments: arguments];
    [self appendString: string];
    [string release];

    va_end(arguments);
}

- (void) appendPDFStringWithBytes: (const void *) bytesV
                           length: (NSUInteger) length
                         toObject: (id) data
{
    const unsigned char *bytes = bytesV;
    BOOL hex = NO;
    int i;

    for (i = 0; i < length; i++)
        if (bytes[i] < ' ' || bytes[i] >= 127 || bytes[i] == '(' ||
            bytes[i] == ')' || bytes[i] == '\\') {
            hex = YES;
            break;
        }

    if (hex) {
        const char *hex = "0123456789ABCDEF";
        NSInteger i, bufCount, bufSize = 256;
        char buf[bufSize];

        [data appendBytes: "<" length: 1];
        bufCount = 0;
        for (i = 0; i < length; i++) {
            buf[bufCount++] = hex[bytes[i] >> 4];
            buf[bufCount++] = hex[bytes[i] & 0xF];

            if (bufCount == bufSize) {
                [data appendBytes: buf length: bufCount];
                bufCount = 0;
            }
        }
        [data appendBytes: buf length: bufCount];
        [data appendBytes: "> " length: 2];
    } else {
        [data appendBytes: "(" length: 1];
        [data appendBytes: bytes length: length];
        [data appendBytes: ") " length: 2];
    }
}

- (void) appendPDFStringWithBytes: (const void *) bytes
                           length: (NSUInteger) length
{
    [self appendPDFStringWithBytes: bytes length: length toObject: self];
}

- (BOOL) hasReferenceForObject: (O2PDFObject *) object {
    O2PDFObject *result = NSMapGet(_objectToRef, object);

    return (result == nil) ? NO : YES;
}

- (O2PDFObject *) referenceForObject: (O2PDFObject *) object {
    O2PDFObject *result = NSMapGet(_objectToRef, object);

    if (result == nil) {
        O2PDFxrefEntry *entry =
                [O2PDFxrefEntry xrefEntryWithPosition: 0
                                               number: _nextNumber
                                           generation: 0];

        result = [O2PDFObject_R pdfObjectWithNumber: _nextNumber
                                         generation: 0
                                               xref: _xref];
        NSMapInsert(_objectToRef, object, result);

        [_xref addEntry: entry object: object];
        [_indirectObjects addObject: object];
        [_indirectEntries addObject: entry];

        _nextNumber++;
    }

    return result;
}

- (void) encodePDFObject: (O2PDFObject *) object {
    if (![object isByReference] && ![self hasReferenceForObject: object])
        [object encodeWithPDFContext: self];
    else {
        O2PDFObject *ref = [self referenceForObject: object];

        [ref encodeWithPDFContext: self];
    }
}

- (O2PDFObject *) encodeIndirectPDFObject: (O2PDFObject *) object {
    O2PDFObject *result = [self referenceForObject: object];

    return result;
}

- (void) contentWithString: (NSString *) string {
    NSData *data = [string dataUsingEncoding: NSASCIIStringEncoding];

    [[[_contentStreamStack lastObject] mutableData] appendData: data];
}

- (void) contentWithFormat: (NSString *) format, ... {
    NSString *string;
    va_list arguments;

    va_start(arguments, format);

    string = [[NSString alloc] initWithFormat: format arguments: arguments];
    [self contentWithString: string];
    [string release];

    va_end(arguments);
}

- (void) contentPDFStringWithBytes: (const void *) bytes
                            length: (NSUInteger) length
{
    [self appendPDFStringWithBytes: bytes
                            length: length
                          toObject: [[_contentStreamStack lastObject]
                                            mutableData]];
}

- (O2PDFObject *) referenceForFont: (O2Font *) font size: (O2Float) size {
    return [(NSDictionary *) NSMapGet(_fontCache, font)
            objectForKey: [NSNumber numberWithFloat: size]];
}

- (void) setReference: (O2PDFObject *) reference
              forFont: (O2Font *) font
                 size: (O2Float) size
{
    NSMutableDictionary *sizes = NSMapGet(_fontCache, font);

    if (sizes == nil) {
        sizes = [NSMutableDictionary dictionary];
        NSMapInsert(_fontCache, font, sizes);
    }

    [sizes setObject: reference forKey: [NSNumber numberWithFloat: size]];
}

- (O2PDFObject *) nameForResource: (O2PDFObject *) pdfObject
                       inCategory: (const char *) categoryName
{
    O2PDFDictionary *resources;
    O2PDFDictionary *category;

    if (![_page getDictionaryForKey: "Resources" value: &resources]) {
        resources = [O2PDFDictionary pdfDictionary];
        [_page setObjectForKey: "Resources" value: resources];
    }

    if (![resources getDictionaryForKey: categoryName value: &category]) {
        category = [O2PDFDictionary pdfDictionary];
        [resources setObjectForKey: categoryName value: category];
    }

    NSString *key = [NSString stringWithCString: categoryName
                                       encoding: NSISOLatin1StringEncoding];
    NSNumber *next = [_categoryToNext objectForKey: key];

    next = [NSNumber numberWithInt: (next == nil) ? 0 : [next intValue] + 1];
    [_categoryToNext setObject: next forKey: key];

    const char *objectName =
            [[NSString stringWithFormat: @"%s%d", categoryName, [next intValue]]
                    UTF8String];
    [category setObjectForKey: objectName value: pdfObject];

    return [O2PDFObject_Name pdfObjectWithCString: objectName];
}

- (void) emitPath: (O2PathRef) path {
    NSInteger i, numberOfElements = O2PathNumberOfElements(path);
    const unsigned char *elements = O2PathElements(path);
    const O2Point *points = O2PathPoints(path);
    NSInteger pi = 0;
    O2AffineTransform invertUserSpaceTransform = O2AffineTransformInvert(
            O2GStateUserSpaceTransform(O2ContextCurrentGState(self)));
    O2Point start = O2PointZero, current = O2PointZero;

    for (i = 0; i < numberOfElements; i++) {
        switch (elements[i]) {

        case kO2PathElementMoveToPoint: {
            O2Point point = O2PointApplyAffineTransform(
                    points[pi++], invertUserSpaceTransform);
            start = current = point;

            [self contentWithFormat: @"%f %f m ", point.x, point.y];
        } break;

        case kO2PathElementAddLineToPoint: {
            O2Point point = O2PointApplyAffineTransform(
                    points[pi++], invertUserSpaceTransform);
            current = point;

            [self contentWithFormat: @"%f %f l ", point.x, point.y];
        } break;

        case kO2PathElementAddQuadCurveToPoint: {
            O2Point c1 = O2PointApplyAffineTransform(points[pi++],
                                                     invertUserSpaceTransform);
            O2Point end = O2PointApplyAffineTransform(points[pi++],
                                                      invertUserSpaceTransform);

            // PDF has no curve with one control point; "v" is a cubic curve whose first control point is the
            // current point
            [self contentWithFormat: @"%f %f %f %f %f %f c ", (current.x + 2 * c1.x) / 3,
                                     (current.y + 2 * c1.y) / 3, (end.x + 2 * c1.x) / 3,
                                     (end.y + 2 * c1.y) / 3, end.x, end.y];
            current = end;
        } break;

        case kO2PathElementAddCurveToPoint: {
            O2Point c1 = O2PointApplyAffineTransform(points[pi++],
                                                     invertUserSpaceTransform);
            O2Point c2 = O2PointApplyAffineTransform(points[pi++],
                                                     invertUserSpaceTransform);
            O2Point end = O2PointApplyAffineTransform(points[pi++],
                                                      invertUserSpaceTransform);

            [self contentWithFormat: @"%f %f %f %f %f %f c ", c1.x, c1.y, c2.x,
                                     c2.y, end.x, end.y];
            current = end;
        } break;

        case kO2PathElementCloseSubpath:
            [self contentWithString: @"h "];
            current = start;
            break;
        }
    }
}

- (void) translateCTM: (O2Float) x: (O2Float) y {
    [self contentWithFormat: @"1 0 0 1 %f %f cm ", x, y];
}
- (void) scaleCTM: (O2Float) x: (O2Float) y {
    [self contentWithFormat: @"%f 0 0 %f 0 0 cm ", x, y];
}

- (void) emitSaveGState {
    [self contentWithString: @"q "];
}

- (void) emitRestoreGState {
    [self contentWithString: @"Q "];
}

- (void) emitColor: (O2ColorRef) color isStroke: (BOOL) isStroke {
    if (color == nil)
        return;

    O2ColorSpaceRef colorSpace = O2ColorGetColorSpace(color);
    if (colorSpace == nil)
        return;

    const O2Float *components = O2ColorGetComponents(color);

    switch ([colorSpace type]) {

    case kO2ColorSpaceModelMonochrome:
        [self contentWithFormat: isStroke ? @"%f G " : @"%f g ", components[0]];
        break;

    case kO2ColorSpaceModelRGB:
        [self contentWithFormat: isStroke ? @"%f %f %f RG " : @"%f %f %f rg ",
                                 components[0], components[1], components[2]];
        break;

    case kO2ColorSpaceModelCMYK:
        [self contentWithFormat: isStroke ? @"%f %f %f %f K " : @"%f %f %f %f k ",
                                 components[0], components[1], components[2],
                                 components[3]];
        break;

    default: {
        O2ColorSpaceRef rgbSpace = O2ColorSpaceCreateDeviceRGB();
        O2ColorRef rgbColor =
                O2ColorCreateCopyByMatchingToColorSpace(rgbSpace, color);
        if (rgbColor != NULL) {
            const O2Float *rgb = O2ColorGetComponents(rgbColor);
            [self contentWithFormat: isStroke ? @"%f %f %f RG " : @"%f %f %f rg ",
                                     rgb[0], rgb[1], rgb[2]];
            O2ColorRelease(rgbColor);
        } else {
            [self contentWithString: isStroke ? @"0 0 0 RG " : @"0 0 0 rg "];
        }
        O2ColorSpaceRelease(rgbSpace);
        break;
    }
    }
}

- (void) emitCurrentGState {
    O2GState *gState = O2ContextCurrentGState(self);
    [self emitColor: gState->_strokeColor isStroke: YES];
    [self emitColor: gState->_fillColor isStroke: NO];

    // The opacity of the fill and the stroke is not part of the colour
    // operators, it is the /ca and /CA entries of a graphics state parameter
    // dictionary, which the page resources hold.
    {
        O2Float globalAlpha = O2GStateAlpha(gState);
        O2Float fillAlpha = O2ColorGetAlpha(gState->_fillColor) * globalAlpha;
        O2Float strokeAlpha =
                O2ColorGetAlpha(gState->_strokeColor) * globalAlpha;

        if (fillAlpha < 1. || strokeAlpha < 1.) {
            O2PDFDictionary *opacity = [O2PDFDictionary pdfDictionary];

            [opacity setNameForKey: "Type" value: "ExtGState"];
            [opacity setNumberForKey: "ca" value: fillAlpha];
            [opacity setNumberForKey: "CA" value: strokeAlpha];
            [self contentWithFormat: @"%@ gs ",
                                     [self nameForResource: opacity
                                                inCategory: "ExtGState"]];
        }
    }

    [self contentWithFormat: @"%f Tc ", gState->_characterSpacing];
    [self contentWithFormat: @"%f w ", gState->_lineWidth];
    [self contentWithFormat: @"%d J ", gState->_lineCap];
    [self contentWithFormat: @"%d j ", gState->_lineJoin];
    [self contentWithFormat: @"%f M ", gState->_miterLimit];
    O2PDFArray *array = [O2PDFArray pdfArray];
    int i, count = gState->_dashLengthsCount;

    for (i = 0; i < count; i++)
        [array addNumber: gState->_dashLengths[i]];

    [self contentWithFormat: @"%@ %f d ", array, gState->_dashPhase];

    const char *name;

    switch (gState->_renderingIntent) {

    case kO2RenderingIntentAbsoluteColorimetric:
        name = "AbsoluteColorimetric";
        break;

    default:
    case kO2RenderingIntentRelativeColorimetric:
        name = "RelativeColorimetric";
        break;

    case kO2RenderingIntentSaturation:
        name = "Saturation";
        break;

    case kO2RenderingIntentPerceptual:
        name = "Perceptual";
        break;
    }
    [self contentWithFormat: @"/%s ri ", name];

    [self contentWithFormat: @"%f i ", gState->_flatness];

    O2AffineTransform matrix = gState->_userSpaceTransform;
    [self contentWithFormat: @"%f %f %f %f %f %f cm ", matrix.a, matrix.b,
                             matrix.c, matrix.d, matrix.tx, matrix.ty];

    NSArray *clipPhases = [O2GStateClipState(gState) clipPhases];

    for (NSUInteger i = 0; i < [clipPhases count]; i++) {
        O2ClipPhase *phase = [clipPhases objectAtIndex: i];
        switch (O2ClipPhasePhaseType(phase)) {

        case O2ClipPhaseNonZeroPath: {
            O2Path *path = O2ClipPhaseObject(phase);
            [self emitPath: path];
            [self contentWithString: @"W "];
        } break;

        case O2ClipPhaseEOPath: {
            O2Path *path = O2ClipPhaseObject(phase);
            [self emitPath: path];
            [self contentWithString: @"W* "];
        } break;

        case O2ClipPhaseMask: {
#if 0
      O2PDFObject *pdfObject=[image encodeReferenceWithContext:self];
      O2PDFObject *name=[self nameForResource:pdfObject inCategory:"XObject"];

     [self contentWithString:@"q "];
     [self translateCTM:rect.origin.x:rect.origin.y];
     [self scaleCTM:rect.size.width:rect.size.height];
     [self contentWithFormat:@"%@ Do ",name];
     [self contentWithString:@"Q "];
#endif
        } break;
        }

        [self contentWithString: @"n "];
    }
}

- (void) drawPath: (O2PathDrawingMode) pathMode {
    [self emitSaveGState];
    [self emitCurrentGState]; // spool the graphic state before the actual path,
                              // because some old Adobe Software,
    [self emitPath: _path];   // e.g. AR 7 and AI CS2, complain about "Invalid
                              // operation inside a path" otherwise.

    switch (pathMode) {

    case kO2PathFill:
        [self contentWithString: @"f "];
        break;

    case kO2PathEOFill:
        [self contentWithString: @"f* "];
        break;

    case kO2PathStroke:
        [self contentWithString: @"S "];
        break;

    case kO2PathFillStroke:
        [self contentWithString: @"B "];
        break;

    case kO2PathEOFillStroke:
        [self contentWithString: @"B* "];
        break;
    }
    O2PathReset(_path);
    [self emitRestoreGState];
}

- (void) showGlyphs: (const O2Glyph *) glyphs
           advances: (const O2Size *) advances
              count: (NSUInteger) count
{
    if (count == 0 || glyphs == NULL)
        return;

    O2GState *state = O2ContextCurrentGState(self);
    O2Font *font = O2GStateFont(state);
    if (font == nil)
        return;

    [self emitSaveGState];
    [self emitCurrentGState];
    [self contentWithString: @"BT "];

    O2PDFObject *pdfObject = [font
            encodeReferenceWithContext: self
                                  size: O2GStatePointSize(state)];
    O2PDFObject *name = [self nameForResource: pdfObject inCategory: "Font"];

    [self contentWithFormat: @"%@ %f Tf ", name, O2GStatePointSize(state)];

    O2AffineTransform matrix = O2ContextGetTextMatrix(self);
    [self contentWithFormat: @"%f %f %f %f %f %f Tm ", matrix.a, matrix.b,
                             matrix.c, matrix.d, matrix.tx, matrix.ty];

    if (advances != NULL) {
        NSUInteger i;
        for (i = 0; i < count; i++) {
            unsigned char byte = 0;
            if (i > 0)
                [self contentWithFormat: @"%f %f Td ", advances[i - 1].width,
                                         advances[i - 1].height];
            [font getMacRomanBytes: &byte forGlyphs: glyphs + i length: 1];
            [self contentPDFStringWithBytes: &byte length: 1];
            [self contentWithString: @"Tj "];
        }
        O2ContextConcatAdvancesToTextMatrix(self, advances, count);
    } else {
        enum { STACK_BYTES = 256 };
        unsigned char stackText[STACK_BYTES];
        unsigned char *heapText = NULL;
        unsigned char *text = stackText;
        if (count > STACK_BYTES) {
            heapText = malloc(count);
            if (heapText == NULL) {
                [self contentWithString: @"ET "];
                [self emitRestoreGState];
                return;
            }
            text = heapText;
        }

        NSUInteger offset = 0;
        while (offset < count) {
            NSUInteger chunk = count - offset;
            if (chunk > (NSUInteger) INT_MAX)
                chunk = (NSUInteger) INT_MAX;
            [font getMacRomanBytes: text + offset
                         forGlyphs: glyphs + offset
                            length: (unsigned) chunk];
            offset += chunk;
        }

        [self contentPDFStringWithBytes: text length: count];
        [self contentWithString: @" Tj "];
        free(heapText);

        O2Size defaultAdvances[64];
        offset = 0;
        while (offset < count) {
            NSUInteger chunk = count - offset;
            if (chunk > 64)
                chunk = 64;
            O2ContextGetDefaultAdvances(self, glyphs + offset, defaultAdvances,
                                        chunk);
            O2ContextConcatAdvancesToTextMatrix(self, defaultAdvances, chunk);
            offset += chunk;
        }
    }

    [self contentWithString: @"ET "];
    [self emitRestoreGState];
}

- (void) drawShading: (O2Shading *) shading {
    // PDF has no conic shading type; a conic shading is not written.
    if ([shading isConic])
        return;
    [self emitSaveGState];
    [self emitCurrentGState];
    O2PDFObject *pdfObject = [shading encodeReferenceWithContext: self];
    O2PDFObject *name = [self nameForResource: pdfObject inCategory: "Shading"];

    [self contentWithFormat: @"%@ sh ", name];
    [self emitRestoreGState];
}

- (void) setRepeatedImage: (O2Image *) image {
    [_repeatedName release];
    _repeatedName = nil;
    _repeatedImage = image;
    _repeatedRefused = NO;
}

- (void) drawImage: (O2Image *) image inRect: (O2Rect) rect {
    // A repeated image is encoded once, also when the encoder refuses it: encoding it for every tile grew the file
    // with each one.
    if (image == _repeatedImage && _repeatedRefused)
        return;
    O2PDFObject *name = image == _repeatedImage ? _repeatedName : nil;
    if (name == nil) {
        O2PDFObject *pdfObject = [image encodeReferenceWithContext: self];
        if (pdfObject == nil) {
            _repeatedRefused = image == _repeatedImage;
            return;
        }
        name = [self nameForResource: pdfObject inCategory: "XObject"];
        if (image == _repeatedImage)
            _repeatedName = [name retain];
    }

    [self emitSaveGState];
    [self emitCurrentGState];

    [self emitSaveGState];
    [self translateCTM: rect.origin.x: rect.origin.y];
    [self scaleCTM: rect.size.width: rect.size.height];
    [self contentWithFormat: @"%@ Do ", name];
    [self emitRestoreGState];

    [self emitRestoreGState];
}

- (void) drawLayer: (O2LayerRef) layer inRect: (O2Rect) rect {
}

// -size stays zero: the media box need not start at the origin, and its size may be negative.
- (O2Rect) deviceBounds {
    O2Rect box = _pageBounds;

    return O2RectMake(MIN(box.origin.x, box.origin.x + box.size.width),
                      MIN(box.origin.y, box.origin.y + box.size.height), fabs(box.size.width), fabs(box.size.height));
}

- (void) beginPDFPage: (NSDictionary *) pageInfo {
    [self beginPageWithInfo:pageInfo mediaBox:NULL];
}

- (void) beginPage: (const O2Rect *) mediaBox {
    [self beginPageWithInfo:nil mediaBox:mediaBox];
}

- (void) beginPageWithInfo: (NSDictionary *) pageInfo
                mediaBox: (const O2Rect *) mediaBox
{
    O2Rect boxes[5];
    BOOL present[5];
    for (NSUInteger i = 0; i < 5; i++) {
        boxes[i] = _defaultBoxes[i];
        present[i] = _defaultBoxPresent[i];
    }
    if (mediaBox != NULL)
        boxes[0] = *mediaBox;
    if (!O2PDFReadBoxes(pageInfo, boxes, present))
        [NSException raise:NSInvalidArgumentException
                    format:@"PDF page boxes must contain finite CGRect data"];
    _pageBounds = boxes[0];
    if (!present[1])
        boxes[1] = boxes[0];
    for (NSUInteger i = 2; i < 5; i++)
        if (!present[i])
            boxes[i] = boxes[1];
    O2PDFObject *stream;

    _page = [[O2PDFDictionary pdfDictionary] retain];

    [_page setNameForKey: "Type" value: "Page"];
    for (NSUInteger i = 0; i < 5; i++)
        [_page setObjectForKey:O2PDFBoxNames[i]
                        value:[O2PDFArray pdfArrayWithRect:boxes[i]]];

    stream = [O2PDFStream pdfStream];
    [_page setObjectForKey: "Contents" value: stream];
    [_contentStreamStack addObject: stream];

    [_page setObjectForKey: "Parent" value: [self referenceForObject: _pages]];

    [self referenceForObject: _page];
}

- (void) internIndirectObjects {
    NSInteger i;

    for (i = 0; i < [_indirectObjects count];
         i++) { // do not cache 'count', can grow during encoding
        O2PDFObject *object = [_indirectObjects objectAtIndex: i];
        O2PDFxrefEntry *entry = [_indirectEntries objectAtIndex: i];
        if (![object isKindOfClass: [NSNull class]]) {
            NSUInteger position = [self length];
            [entry setPosition: position];

            [self appendFormat: @"%d %d obj\n", [entry number],
                                [entry generation]];
            [object encodeWithPDFContext: self];
            [self appendFormat: @"endobj\n"];
        }
    }
    [_indirectObjects removeAllObjects];
    [_indirectEntries removeAllObjects];
}

- (void) internIndirectObjectsExcluding: (NSArray *) array {
    NSInteger i;

    for (i = 0; i < [_indirectObjects count];
         i++) { // do not cache 'count', can grow during encoding
        O2PDFObject *object =
                [[[_indirectObjects objectAtIndex: i] retain] autorelease];
        if (![array containsObject: object]) {
            O2PDFxrefEntry *entry = [_indirectEntries objectAtIndex: i];
            [_indirectObjects replaceObjectAtIndex: i
                                        withObject: [NSNull null]];
            if (![object isKindOfClass: [NSNull class]]) {
                NSUInteger position = [self length];
                [entry setPosition: position];

                [self appendFormat: @"%d %d obj\n", [entry number],
                                    [entry generation]];
                [object encodeWithPDFContext: self];
                [self appendFormat: @"endobj\n"];

                // We're done with this object
                NSMapRemove(_objectToRef, object);
            }
        }
    }
}

- (void) endPage {
    O2PDFInteger pageCount = 0;

    while ([_openTags count] > 0)
        [self endTag];
    [_contentStreamStack removeLastObject];

    [_kids addObject: _page];

    [_pages getIntegerForKey: "Count" value: &pageCount];
    pageCount++;
    [_pages setIntegerForKey: "Count" value: pageCount];

    [_page release];
    _page = nil;
    _pageBounds = O2RectZero;

    // Encode any indirect object now, so they can be released - don't encode
    // the catalog, kids or pages now else subsequent pages are not saved,
    // because the 'Kids' array has already been encoded and we get some invalid
    // PDF
    // FIXME: The following (i.e. per page spooling) does not work as supposed.
    // If uncommented, the generated PDF
    //        would contain the Kids object more than once, and its structure
    //        would be spoiled. Leaving this commented, deactivates per page
    //        spooling, however the final PDF will be perfectly valid.
    // [self internIndirectObjectsExcluding:[NSArray arrayWithObjects:_kids,
    // _pages, _catalog, nil]];
}

// the rect in default page space that covers rect in user space
- (O2Rect) pageRectForUserRect: (O2Rect) rect {
    O2AffineTransform ctm = O2ContextGetCTM(self);
    O2Point corners[4] = {
        O2PointMake(O2RectGetMinX(rect), O2RectGetMinY(rect)),
        O2PointMake(O2RectGetMaxX(rect), O2RectGetMinY(rect)),
        O2PointMake(O2RectGetMinX(rect), O2RectGetMaxY(rect)),
        O2PointMake(O2RectGetMaxX(rect), O2RectGetMaxY(rect)),
    };
    O2Float minX = INFINITY, minY = INFINITY, maxX = -INFINITY, maxY = -INFINITY;
    for (int i = 0; i < 4; i++) {
        O2Point p = O2PointApplyAffineTransform(corners[i], ctm);
        minX = MIN(minX, p.x);
        minY = MIN(minY, p.y);
        maxX = MAX(maxX, p.x);
        maxY = MAX(maxY, p.y);
    }
    return O2RectMake(minX, minY, maxX - minX, maxY - minY);
}

// a link annotation on the current page that covers rect and does nothing
// yet; the caller sets what activating it does
- (O2PDFDictionary *) addLinkForRect: (O2Rect) rect {
    O2PDFArray *annotations = nil;
    if (![_page getArrayForKey: "Annots" value: &annotations]) {
        annotations = [O2PDFArray pdfArray];
        [_page setObjectForKey: "Annots" value: annotations];
    }
    O2PDFDictionary *link = [O2PDFDictionary pdfDictionary];
    [link setNameForKey: "Type" value: "Annot"];
    [link setNameForKey: "Subtype" value: "Link"];
    [link setObjectForKey: "Rect"
                    value: [O2PDFArray pdfArrayWithRect: [self pageRectForUserRect: rect]]];
    // no visible border, as the link only marks an area of the page
    O2PDFInteger noBorder[3] = {0, 0, 0};
    [link setObjectForKey: "Border" value: [O2PDFArray pdfArrayWithIntegers: noBorder count: 3]];
    [annotations addObject: [self referenceForObject: link]];
    return link;
}

- (void) setURL: (NSURL *) url forRect: (O2Rect) rect {
    if (_page == nil || url == nil)
        return;
    O2PDFDictionary *action = [O2PDFDictionary pdfDictionary];
    [action setNameForKey: "S" value: "URI"];
    [action setObjectForKey: "URI"
                      value: [O2PDFString pdfObjectWithString: [url absoluteString]]];
    [[self addLinkForRect: rect] setObjectForKey: "A" value: action];
}

- (void) addDestinationWithName: (NSString *) name atPoint: (O2Point) point {
    if (_page == nil || name == nil)
        return;
    O2Point onPage = O2PointApplyAffineTransform(point, O2ContextGetCTM(self));
    // the page scrolled so that the point is at its top left, at the zoom the
    // reader already uses (null)
    O2PDFArray *destination = [O2PDFArray pdfArray];
    [destination addObject: [self referenceForObject: _page]];
    [destination addObject: [O2PDFObject_Name pdfObjectWithCString: "XYZ"]];
    [destination addNumber: onPage.x];
    [destination addNumber: onPage.y];
    [destination addObject: [O2PDFObject_const pdfObjectWithNull]];
    if (_destinations == nil)
        _destinations = [NSMutableDictionary new];
    [_destinations setObject: destination forKey: name];
}

- (void) setDestinationWithName: (NSString *) name forRect: (O2Rect) rect {
    if (_page == nil || name == nil)
        return;
    [[self addLinkForRect: rect] setObjectForKey: "Dest"
                                           value: [O2PDFString pdfObjectWithString: name]];
}

// the named destinations, as the name tree of the catalog's Names dictionary,
// whose keys must be in byte order
static NSInteger O2PDFDestinationNameOrder(id a, id b, void *context) {
    O2PDFString *x = [O2PDFString pdfObjectWithString: a];
    O2PDFString *y = [O2PDFString pdfObjectWithString: b];
    int order = memcmp([x bytes], [y bytes], MIN([x length], [y length]));
    if (order == 0)
        return [x length] < [y length] ? NSOrderedAscending : ([x length] > [y length] ? NSOrderedDescending : NSOrderedSame);
    return order < 0 ? NSOrderedAscending : NSOrderedDescending;
}

- (void) encodeDestinations {
    if ([_destinations count] == 0)
        return;
    NSArray *names = [[_destinations allKeys] sortedArrayUsingFunction: O2PDFDestinationNameOrder context: NULL];
    O2PDFArray *pairs = [O2PDFArray pdfArray];
    for (NSUInteger i = 0; i < [names count]; i++) {
        NSString *name = [names objectAtIndex: i];
        [pairs addObject: [O2PDFString pdfObjectWithString: name]];
        [pairs addObject: [_destinations objectForKey: name]];
    }
    O2PDFDictionary *tree = [O2PDFDictionary pdfDictionary];
    [tree setObjectForKey: "Names" value: pairs];
    O2PDFDictionary *catalogNames = [O2PDFDictionary pdfDictionary];
    [catalogNames setObjectForKey: "Dests" value: tree];
    [_catalog setObjectForKey: "Names" value: catalogNames];
}

- (void) beginStructure {
    O2PDFDictionary *root = [O2PDFDictionary pdfDictionary];
    O2PDFDictionary *markInfo = [O2PDFDictionary pdfDictionary];

    _structure = [[O2PDFDictionary pdfDictionary] retain];
    _openTags = [NSMutableArray new];
    [_structure setNameForKey: "Type" value: "StructElem"];
    [_structure setNameForKey: "S" value: "Document"];
    [_structure setObjectForKey: "P" value: [self referenceForObject: root]];
    [root setNameForKey: "Type" value: "StructTreeRoot"];
    [root setObjectForKey: "K" value: [self referenceForObject: _structure]];
    [markInfo setBooleanForKey: "Marked" value: YES];
    [_catalog setObjectForKey: "StructTreeRoot" value: [self referenceForObject: root]];
    [_catalog setObjectForKey: "MarkInfo" value: markInfo];
}

// The file has what macOS 26 writes: every mark is a /P with a number that is unique in the document, an element
// has its children or, without any, its mark as /K and its page as /Pg, and there is no /ParentTree.
- (void) beginTag: (const char *) type textEntries: (NSDictionary *) entries {
    if (_page == nil)
        return;
    if (_structure == nil)
        [self beginStructure];

    O2PDFDictionary *parent = [_openTags count] > 0 ? [_openTags lastObject] : _structure;
    O2PDFDictionary *element = [O2PDFDictionary pdfDictionary];
    O2PDFArray *children;

    [element setNameForKey: "Type" value: "StructElem"];
    [element setNameForKey: "S" value: type];
    [element setObjectForKey: "P" value: [self referenceForObject: parent]];
    [element setIntegerForKey: "K" value: ++_markCount];
    NSEnumerator *keys = [entries keyEnumerator];
    NSString *key;
    while ((key = [keys nextObject]) != nil)
        [element setObjectForKey: [key UTF8String]
                           value: [O2PDFString pdfObjectWithString: [entries objectForKey: key]]];
    if (![parent getArrayForKey: "K" value: &children]) {
        children = [O2PDFArray pdfArray];
        [parent setObjectForKey: "K" value: children];
    }
    [children addObject: [self referenceForObject: element]];
    [_openTags addObject: element];
    [self contentWithFormat: @"/P <</MCID %d>> BDC ", _markCount];
}

- (void) endTag {
    if ([_openTags count] == 0)
        return;

    O2PDFDictionary *element = [_openTags lastObject];
    O2PDFInteger mark;

    if ([element getIntegerForKey: "K" value: &mark])
        [element setObjectForKey: "Pg" value: [self referenceForObject: _page]];
    [_openTags removeLastObject];
    [self contentWithString: @"EMC "];
}

- (void) setOutline: (NSDictionary *) outline {
    [_outline autorelease];
    _outline = [outline copy];
}

// Writes the children of an outline item as indirect items linked with /Parent, /First, /Last, /Next and
// /Prev (PDF 32000-1 12.3.3); returns the item count of the level. `parent` is the reference of the parent
// item or of the outline root.
- (void) writeOutlineChildren: (NSArray *) children
                       parent: (O2PDFDictionary *) parent
                    parentRef: (O2PDFObject *) parentRef
{
    NSMutableArray *items = [NSMutableArray array];

    for (NSUInteger index = 0; index < [children count]; index++) {
        id child = [children objectAtIndex: index];
        if (![child isKindOfClass: [NSDictionary class]])
            continue;
        O2PDFDictionary *item = [O2PDFDictionary pdfDictionary];
        NSString *title = [child objectForKey: @"Title"];

        [item setObjectForKey: "Title"
                        value: [O2PDFString pdfObjectWithString: [title isKindOfClass: [NSString class]] ? title : @""]];
        [item setObjectForKey: "Parent" value: parentRef];
        [items addObject: item];
    }
    if ([items count] == 0)
        return;

    NSUInteger i = 0;

    for (NSUInteger index = 0; index < [children count]; index++) {
        id child = [children objectAtIndex: index];
        if (![child isKindOfClass: [NSDictionary class]])
            continue;
        O2PDFDictionary *item = [items objectAtIndex: i];

        if (i > 0)
            [item setObjectForKey: "Prev" value: [self referenceForObject: [items objectAtIndex: i - 1]]];
        if (i + 1 < [items count])
            [item setObjectForKey: "Next" value: [self referenceForObject: [items objectAtIndex: i + 1]]];

        NSArray *grandchildren = [child objectForKey: @"Children"];

        if ([grandchildren isKindOfClass: [NSArray class]])
            [self writeOutlineChildren: grandchildren parent: item parentRef: [self referenceForObject: item]];
        i++;
    }
    [parent setObjectForKey: "First" value: [self referenceForObject: [items objectAtIndex: 0]]];
    [parent setObjectForKey: "Last" value: [self referenceForObject: [items lastObject]]];
    [parent setIntegerForKey: "Count" value: [items count]];
}

- (void) close {
    [self encodeDestinations];
    if (_outline != nil) {
        O2PDFDictionary *root = [O2PDFDictionary pdfDictionary];
        NSArray *children = [_outline objectForKey: @"Children"];

        [root setNameForKey: "Type" value: "Outlines"];
        if ([children isKindOfClass: [NSArray class]])
            [self writeOutlineChildren: children parent: root parentRef: [self referenceForObject: root]];
        [_catalog setObjectForKey: "Outlines" value: [self referenceForObject: root]];
        [_outline release];
        _outline = nil;
    }
    // Encode the remaining references
    [self internIndirectObjects];
    [self encodePDFObject: (id) _xref];
    [_dataConsumer release];
    _dataConsumer = nil;
}

@end
