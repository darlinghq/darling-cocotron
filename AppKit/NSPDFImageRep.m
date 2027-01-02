/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSPDFImageRep.h>
#import <ApplicationServices/ApplicationServices.h>

@interface NSPDFImageRep (Loading)
- (void) _useData: (NSData *) data;
@end

@implementation NSPDFImageRep

+ (NSArray *) imageUnfilteredFileTypes {
    return [NSArray arrayWithObjects: @"pdf", nil];
}

+ (BOOL) canInitWithData: (NSData *) data {
    if ([data length] >= 4 && strncmp([data bytes], "%PDF", 4) == 0) {
        return YES;
    }
    return NO;
}

+ (NSArray *) imageRepsWithContentsOfFile: (NSString *) path {
    NSMutableArray *result = [NSMutableArray array];
    NSData *data = [NSData dataWithContentsOfFile: path];
    NSPDFImageRep *pdf;

    if (data == nil)
        return nil;
    if ((pdf = [[[self alloc] initWithData: data] autorelease]) == nil)
        return nil;

    [result addObject: pdf];

    return result;
}

// QUIRK: -initWithData: never returns nil: nil data, empty data and data that is not a PDF
// document all give a representation, which then has no pages (zero page count, empty size,
// nothing to draw). Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2),
// MC26.8 (probe v271-defaults.m). Test: appkit-pdf-image-rep.m
// (test_quirk_unreadable_data_gives_a_page_less_rep)
- initWithData: (NSData *) data {
    self = [super init];
    if (self)
        [self _useData: data];
    return self;
}

- (void) _useData: (NSData *) data {
    _pdf = [data retain];
    _currentPage = 0;
    if ([_pdf length] > 0) {
        CGDataProviderRef provider =
                CGDataProviderCreateWithCFData((CFDataRef) _pdf);
        @try {
            _document = CGPDFDocumentCreateWithProvider(provider);
        }
        @catch (id ex) {
            _document = NULL;
        }
        @finally {
            CGDataProviderRelease(provider);
        }
    }
}

// After the image rep part an NSArchiver archive holds the PDF data, the current page and one
// more int (unknown). The size comes from the image rep part, as it was archived.
- initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) == nil)
        return nil;

    NSData *data = [coder decodeObject];
    int page, unknown;

    [coder decodeValuesOfObjCTypes: "ii", &page, &unknown];
    [self _useData: [data isKindOfClass: [NSData class]] ? data : nil];
    _currentPage = page > 0 ? page : 0;
    return self;
}

- (void) dealloc {
    [_pdf release];
    if (_document)
        CGPDFDocumentRelease(_document);
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    NSPDFImageRep *result = [super copyWithZone: zone];

    result->_pdf = [_pdf copy];
    result->_document = _document ? CGPDFDocumentRetain(_document) : NULL;

    return result;
}

+ (NSArray *) imageRepsWithData: (NSData *) data {
    id result = [self imageRepWithData: data];

    if (result == nil)
        return nil;

    return [NSArray arrayWithObject: result];
}

+ imageRepWithData: (NSData *) data {
    return [[[self alloc] initWithData: data] autorelease];
}

- (NSData *) PDFRepresentation {
    return _pdf;
}

- (NSInteger) pageCount {
    return _document ? CGPDFDocumentGetNumberOfPages(_document) : 0;
}

- (NSInteger) currentPage {
    return _currentPage;
}

- (void) setCurrentPage: (NSInteger) page {
    if (page >= 0 && page < [self pageCount])
        _currentPage = (int) page;
}

// The crop box of the current page moved to the origin, whatever size the representation has been given.
- (NSRect) bounds {
    CGPDFPageRef page = _document ? CGPDFDocumentGetPage(_document, _currentPage + 1) : NULL;
    if (page == NULL)
        return NSZeroRect;
    NSRect box = CGPDFPageGetBoxRect(page, kCGPDFCropBox);
    return NSMakeRect(0, 0, NSWidth(box), NSHeight(box));
}

- (NSSize) size {
    // A size given with -setSize: (or archived) replaces the page's media box.
    if (_size.width > 0 && _size.height > 0)
        return _size;
    if (_document == NULL)
        return NSZeroSize;

    CGPDFPageRef page = CGPDFDocumentGetPage(_document, _currentPage + 1);
    if (page == NULL)
        return NSZeroSize;
    NSRect mediaBox = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);

    return mediaBox.size;
}

- (BOOL) draw {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGPDFPageRef page = _document ? CGPDFDocumentGetPage(_document, _currentPage + 1) : NULL;

    if (page == nil)
        return NO;

    CGContextSaveGState(context);
    CGContextDrawPDFPage(context, page);
    CGContextRestoreGState(context);
    return YES;
}

- (BOOL) drawInRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    CGPDFPageRef page = _document ? CGPDFDocumentGetPage(_document, _currentPage + 1) : NULL;

    if (page == nil)
        return NO;

    CGSize pageSize = CGPDFPageGetBoxRect(page, kCGPDFMediaBox).size;
    // A /Rotate that is not a multiple of 90 leaves the size as it is.
    int halfTurnRest = CGPDFPageGetRotationAngle(page) % 180;
    if (halfTurnRest == 90 || halfTurnRest == -90)
        pageSize = CGSizeMake(pageSize.height, pageSize.width);
    if (pageSize.width <= 0 || pageSize.height <= 0)
        return NO;

    CGContextSaveGState(context);
    CGContextTranslateCTM(context, rect.origin.x, rect.origin.y);
    // NSImageRep fills the requested rectangle, including when it enlarges the page.
    CGContextScaleCTM(context, rect.size.width / pageSize.width, rect.size.height / pageSize.height);
    CGRect pageRect = CGRectMake(0, 0, pageSize.width, pageSize.height);
    CGContextConcatCTM(context,
        CGPDFPageGetDrawingTransform(page, kCGPDFMediaBox, pageRect, 0, false));
    CGContextDrawPDFPage(context, page);
    CGContextRestoreGState(context);
    return YES;
}

@end
