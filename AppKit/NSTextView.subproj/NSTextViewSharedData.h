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

#import <Foundation/NSObject.h>

@class NSColor, NSParagraphStyle, NSDictionary, NSTextView;

@interface NSTextViewSharedData : NSObject <NSCoding> {
    NSColor *_backgroundColor;
    NSParagraphStyle *_defaultParagraphStyle;
    unsigned _flags;
    NSColor *_insertionColor;
    NSDictionary *_linkAttributes;
    NSDictionary *_markedAttributes;
    NSDictionary *_selectedAttributes;
    unsigned _moreFlags;
    BOOL _automaticTextCompletionDisabled;
    BOOL _hasMoreFlags;
    int _finderStyle;
    unsigned _writingToolsFlags;
    NSDictionary *_textHighlightAttributes;
}

// The settings of view, to be archived. macOS 27.3 wrote which bit is which.
- (instancetype) initWithTextView: (NSTextView *) view;

- (NSColor *) backgroundColor;
- (NSColor *) insertionColor;

- (NSParagraphStyle *) defaultParagraphStyle;

- (BOOL) drawsBackground;
- (BOOL) isEditable;
- (BOOL) isSelectable;
- (BOOL) isRichText;
- (BOOL) allowsUndo;

// The archived flag words and the other archived settings; NSTextView applies
// them.
- (unsigned) flags;
- (unsigned) moreFlags;
- (BOOL) hasMoreFlags;
- (BOOL) automaticTextCompletionDisabled;
- (int) finderStyle;
- (unsigned) writingToolsFlags;
- (NSDictionary *) textHighlightAttributes;
- (NSDictionary *) linkAttributes;
- (NSDictionary *) markedAttributes;
- (NSDictionary *) selectedAttributes;

@end
