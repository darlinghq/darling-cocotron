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

#import <Foundation/NSMapTable.h>
#import <Onyx2D/O2Context.h>

@class O2PDFContext, O2PDFxref, O2PDFObject, O2PDFDictionary, O2PDFArray,
        NSMutableData, NSMutableDictionary, O2DataConsumer, O2Font;

extern const NSString *kO2PDFContextTitle;
extern const NSString *kO2PDFContextAuthor;
extern const NSString *kO2PDFContextCreator;

@interface O2PDFContext : O2Context {
    O2DataConsumer *_dataConsumer;
    NSMapTable *_fontCache;
    NSMapTable *_objectToRef;
    NSMutableArray *_indirectObjects;
    NSMutableArray *_indirectEntries;
    NSUInteger _nextNumber;
    O2PDFxref *_xref;
    O2PDFDictionary *_info;
    O2PDFDictionary *_catalog;
    O2PDFDictionary *_pages;
    O2PDFArray *_kids;
    O2PDFDictionary *_page;
    NSMutableDictionary *_categoryToNext;
    NSMutableArray *_textStateStack;
    NSMutableArray *_contentStreamStack;
    size_t _length;
    O2Rect _defaultBoxes[5];
    BOOL _defaultBoxPresent[5];
    O2Rect _pageBounds; // the media box of the current page, zero outside a page
    O2Image *_repeatedImage;
    O2PDFObject *_repeatedName; // its resource name on the current page
    BOOL _repeatedRefused; // the encoder refused it
    NSMutableDictionary *_destinations;
    NSDictionary *_outline;
    O2PDFDictionary *_structure; // the Document element, nil until the first tag
    NSMutableArray *_openTags; // the structure elements of the open tags
    int _markCount;
}

- initWithConsumer: (O2DataConsumer *) consumer
             mediaBox: (const O2Rect *) mediaBox
        auxiliaryInfo: (NSDictionary *) auxiliaryInfo;

- (void) beginPDFPage: (NSDictionary *) pageInfo;
- (void) beginPageWithInfo: (NSDictionary *) pageInfo
                mediaBox: (const O2Rect *) mediaBox;

// Sets the document outline (a dictionary whose "Children" array holds dictionaries with a "Title" and
// optional "Children"), written into the catalog when the context is closed. nil removes it.
- (void) setOutline: (NSDictionary *) outline;

- (NSUInteger) length;

- (void) appendData: (NSData *) data;
- (void) appendBytes: (const void *) ptr length: (NSUInteger) length;
- (void) appendCString: (const char *) cString;
- (void) appendString: (NSString *) string;
- (void) appendFormat: (NSString *) format, ...;
- (void) appendPDFStringWithBytes: (const void *) bytes
                           length: (NSUInteger) length;

- (O2PDFObject *) referenceForFont: (O2Font *) font size: (O2Float) size;
- (void) setReference: (O2PDFObject *) reference
              forFont: (O2Font *) font
                 size: (O2Float) size;
- (O2PDFObject *) referenceForObject: (O2PDFObject *) object;

- (void) encodePDFObject: (O2PDFObject *) object;
- (O2PDFObject *) encodeIndirectPDFObject: (O2PDFObject *) object;

// links and named destinations on the current page (PDF 1.3, sections 8.2.1
// and 8.4.5); the point and rect are in user space
- (void) setURL: (NSURL *) url forRect: (O2Rect) rect;
- (void) addDestinationWithName: (NSString *) name atPoint: (O2Point) point;
- (void) setDestinationWithName: (NSString *) name forRect: (O2Rect) rect;

// Tagged content (PDF 1.4, sections 9.5 and 9.6): what is drawn between the two calls belongs to a structure
// element of that type, a child of the open tag. The text entries (ActualText, Alt, T and Lang) are strings.
// Outside a page both do nothing; the end of a page ends its open tags.
- (void) beginTag: (const char *) type textEntries: (NSDictionary *) entries;
- (void) endTag;

@end
