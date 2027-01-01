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

#import <Foundation/NSObject.h>

@class O2PDFPage, O2PDFStream, O2PDFDictionary, O2PDFArray, NSArray,
        O2PDFObject, O2PDFDocument;

@interface O2PDFContentStream : NSObject {
    NSArray *_streams;
    O2PDFDictionary *_resources;
    O2PDFContentStream *_parent;
    O2PDFDocument *_document;
    NSUInteger _savedStates;
    NSUInteger _nestedForms; // counted on the page's stream
}

- initWithPage: (O2PDFPage *) page;
- initWithStream: (O2PDFStream *) stream
        resources: (O2PDFDictionary *) resources
           parent: (O2PDFContentStream *) parent;

- (NSArray *) streams;
// Of the page the stream, or a parent of it, was made from.
- (O2PDFDocument *) document;
- (id) resourceForCategory: (const char *) category name: (const char *) name;

- (BOOL) mayDrawForm: (O2PDFStream *) form;
// The q operators of this stream that no Q has answered yet. restoreState is NO when there is none.
- (void) saveState;
- (BOOL) restoreState;

@end
