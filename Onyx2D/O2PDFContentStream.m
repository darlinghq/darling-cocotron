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
#import <Foundation/NSString.h>
#import <Onyx2D/O2PDFArray.h>
#import <Onyx2D/O2PDFContentStream.h>
#import <Onyx2D/O2PDFDictionary.h>
#import <Onyx2D/O2PDFPage.h>

// A chain of forms that each draw the next one twice is exponential in its length, so the depth alone does not bound
// the work: the forms drawn from inside a form are counted too. Those the page draws itself are in proportion to its size.
// Much more than maxNestedForms and a hostile file holds up the program for long.
static const NSUInteger maxFormDepth = 32;
static const NSUInteger maxNestedForms = 100000;

@implementation O2PDFContentStream

- initWithStreams: (NSArray *) streams
        resources: (O2PDFDictionary *) resources
           parent: (O2PDFContentStream *) parent
{
    _streams = [streams retain];
    _resources = [resources retain];
    _parent = [parent retain];
    _document = [[parent document] retain];
    return self;
}

- initWithPage: (O2PDFPage *) page {
    O2PDFDictionary *dictionary = [page dictionary];
    O2PDFDictionary *resources;
    O2PDFObject *inherited;
    O2PDFObject *contents;
    NSMutableArray *streams = [NSMutableArray array];

    // a page takes Resources from its ancestors (PDF 32000-1 7.7.3.4)
    if (!O2PDFGetPageObjectForKey(page, "Resources", &inherited) ||
        ![inherited checkForType: kO2PDFObjectTypeDictionary value: &resources])
        resources = nil;
    if (![dictionary getObjectForKey: "Contents" value: &contents])
        contents = nil;
    else if ([contents objectType] == kO2PDFObjectTypeArray) {
        O2PDFArray *array = (O2PDFArray *) contents;
        int i, count = [array count];

        // An element that is not a stream once resolved (a reference to a missing or
        // unreadable object reads as null, PDF 32000-1 7.3.9) is left out.
        for (i = 0; i < count; i++) {
            O2PDFObject *element = [[array objectAtIndex: i] realObject];

            if ([element objectType] == kO2PDFObjectTypeStream)
                [streams addObject: element];
        }
    } else if ([contents objectType] == kO2PDFObjectTypeStream)
        [streams addObject: contents];
    else {
        NSLog(@"contents is not an array or stream, got %@", contents);
    }

    [self initWithStreams: streams resources: resources parent: nil];
    _document = [[page document] retain];
    return self;
}

- initWithStream: (O2PDFStream *) stream
        resources: (O2PDFDictionary *) resources
           parent: (O2PDFContentStream *) parent
{
    NSArray *array = [NSArray arrayWithObject: stream];

    return [self initWithStreams: array resources: resources parent: parent];
}

- (void) dealloc {
    [_streams release];
    [_resources release];
    [_parent release];
    [_document release];
    [super dealloc];
}

- (NSArray *) streams {
    return _streams;
}

- (O2PDFDocument *) document {
    return _document;
}

- (id) resourceForCategory: (const char *) category name: (const char *) name {
    O2PDFObject *result;
    O2PDFDictionary *sub;

    if ([_resources getDictionaryForKey: category value: &sub])
        if ([sub getObjectForKey: name value: &result])
            return result;

    return [_parent resourceForCategory: category name: name];
}

- (BOOL) mayDrawForm: (O2PDFStream *) form {
    O2PDFContentStream *page = self;
    NSUInteger depth = 0;

    for (O2PDFContentStream *stream = self; stream != nil; stream = stream->_parent) {
        if ([stream->_streams indexOfObjectIdenticalTo: form] != NSNotFound)
            return NO;
        page = stream;
        depth++;
    }
    // depth counts the page's own stream
    if (depth > maxFormDepth)
        return NO;
    if (depth == 1 || page->_nestedForms++ < maxNestedForms)
        return YES;
    if (page->_nestedForms == maxNestedForms + 1)
        NSLog(@"PDF page draws more than %lu forms inside forms, the rest of them are left out",
              (unsigned long) maxNestedForms);
    return NO;
}

- (void) saveState {
    _savedStates++;
}

- (BOOL) restoreState {
    if (_savedStates == 0)
        return NO;
    _savedStates--;
    return YES;
}

@end
