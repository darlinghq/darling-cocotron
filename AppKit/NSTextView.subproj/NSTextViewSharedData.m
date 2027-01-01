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

#import "NSTextViewSharedData.h"
#import <AppKit/NSColor.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSTextView.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSString.h>

@implementation NSTextViewSharedData

// The flag bits as the readers below and -[NSTextView _applySharedData:] take them.
- initWithTextView: (NSTextView *) view {
    _flags = ([view isSelectable] ? 0x1 : 0) | ([view isEditable] ? 0x2 : 0) | ([view isRichText] ? 0x4 : 0) |
             ([view importsGraphics] ? 0x8 : 0) | ([view usesFontPanel] ? 0x20 : 0) |
             ([view isContinuousSpellCheckingEnabled] ? 0x80 : 0) | ([view drawsBackground] ? 0x100 : 0) |
             ([view smartInsertDeleteEnabled] ? 0x200 : 0) | ([view allowsUndo] ? 0x400 : 0) |
             ([view usesFindPanel] ? 0x2000 : 0) | ([view allowsDocumentBackgroundColorChange] ? 0x4000 : 0) |
             ([view isGrammarCheckingEnabled] ? 0x8000 : 0) | ([view allowsImageEditing] ? 0x10000 : 0) |
             ([view isAutomaticQuoteSubstitutionEnabled] ? 0x20000 : 0) |
             ([view isAutomaticLinkDetectionEnabled] ? 0x40000 : 0) | ([view displaysLinkToolTips] ? 0 : 0x80000) |
             (([view enabledTextCheckingTypes] & 0x1) ? 0 : 0x200000) |
             ([view isAutomaticDataDetectionEnabled] ? 0x400000 : 0) |
             ([view isAutomaticDashSubstitutionEnabled] ? 0x1000000 : 0) |
             ([view isIncrementalSearchingEnabled] ? 0x40000000 : 0) | ([view usesInspectorBar] ? 0x80000000u : 0);
    _hasMoreFlags = YES;
    _moreFlags = ([view usesRolloverButtonForSelection] ? 0x1 : 0) |
                 ([view allowsCharacterPickerTouchBarItem] ? 0 : 0x2);
    _finderStyle = [view usesFindBar] ? 2 : 0;
    _automaticTextCompletionDisabled = ![view isAutomaticTextCompletionEnabled];
    _backgroundColor = [[view backgroundColor] retain];
    _insertionColor = [[view insertionPointColor] retain];
    _defaultParagraphStyle = [[view defaultParagraphStyle] retain];
    _linkAttributes = [[view linkTextAttributes] retain];
    _markedAttributes = [[view markedTextAttributes] retain];
    _selectedAttributes = [[view selectedTextAttributes] retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@", [self class], sel_getName(_cmd), coder];

    [coder encodeObject: _backgroundColor forKey: @"NSBackgroundColor"];
    [coder encodeObject: _defaultParagraphStyle forKey: @"NSDefaultParagraphStyle"];
    [coder encodeInt: (int) _flags forKey: @"NSFlags"];
    [coder encodeObject: _insertionColor forKey: @"NSInsertionColor"];
    [coder encodeObject: _linkAttributes forKey: @"NSLinkAttributes"];
    [coder encodeObject: _markedAttributes forKey: @"NSMarkedAttributes"];
    [coder encodeObject: _selectedAttributes forKey: @"NSSelectedAttributes"];
    if (_hasMoreFlags)
        [coder encodeInt: (int) _moreFlags forKey: @"NSMoreFlags"];
    [coder encodeBool: _automaticTextCompletionDisabled forKey: @"NSAutomaticTextCompletionDisabled"];
    [coder encodeInt: _finderStyle forKey: @"NSPreferredTextFinderStyle"];
}

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;

        _backgroundColor =
                [[keyed decodeObjectForKey: @"NSBackgroundColor"] retain];
        _defaultParagraphStyle =
                [[keyed decodeObjectForKey: @"NSDefaultParagraphStyle"] retain];
        _flags = [keyed decodeIntForKey: @"NSFlags"];
        _insertionColor =
                [[keyed decodeObjectForKey: @"NSInsertionColor"] retain];
        _linkAttributes =
                [[keyed decodeObjectForKey: @"NSLinkAttributes"] retain];
        _markedAttributes =
                [[keyed decodeObjectForKey: @"NSMarkedAttributes"] retain];
        _selectedAttributes =
                [[keyed decodeObjectForKey: @"NSSelectedAttributes"] retain];
        _hasMoreFlags = [keyed containsValueForKey: @"NSMoreFlags"];
        if (_hasMoreFlags)
            _moreFlags = [keyed decodeIntForKey: @"NSMoreFlags"];
        _automaticTextCompletionDisabled =
                [keyed decodeBoolForKey: @"NSAutomaticTextCompletionDisabled"];
        _finderStyle = [keyed decodeIntForKey: @"NSPreferredTextFinderStyle"];
    } else {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
    }

    return self;
}

- (void) dealloc {
    [_backgroundColor release];
    [_defaultParagraphStyle release];
    [_insertionColor release];
    [_linkAttributes release];
    [_markedAttributes release];
    [_selectedAttributes release];
    [super dealloc];
}

- (NSColor *) backgroundColor {
    return _backgroundColor;
}

- (NSColor *) insertionColor {
    return _insertionColor;
}

- (NSParagraphStyle *) defaultParagraphStyle {
    return _defaultParagraphStyle;
}

- (BOOL) drawsBackground {
    return (_flags & (1 << 8)) ? YES : NO;
}

- (BOOL) isEditable {
    return (_flags & 0x00000002) ? YES : NO;
}

- (BOOL) isSelectable {
    return (_flags & 0x00000001) ? YES : NO;
}

- (BOOL) isRichText {
    return (_flags & 0x00000004) ? YES : NO;
}

- (BOOL) allowsUndo {
    return (_flags & 0x00000400) ? YES : NO;
}

- (unsigned) flags {
    return _flags;
}

- (unsigned) moreFlags {
    return _moreFlags;
}

- (BOOL) hasMoreFlags {
    return _hasMoreFlags;
}

- (BOOL) automaticTextCompletionDisabled {
    return _automaticTextCompletionDisabled;
}

- (int) finderStyle {
    return _finderStyle;
}

- (NSDictionary *) linkAttributes {
    return _linkAttributes;
}

- (NSDictionary *) markedAttributes {
    return _markedAttributes;
}

- (NSDictionary *) selectedAttributes {
    return _selectedAttributes;
}

@end
