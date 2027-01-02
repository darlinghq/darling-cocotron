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

- (instancetype) initWithTextView: (NSTextView *) view {
    if ((self = [super init]) != nil) {
        const struct {
            BOOL set;
            unsigned flag;
        } flags[] = {
            {[view isSelectable], 0x1},
            {[view isEditable], 0x2},
            {[view isRichText], 0x4},
            {[view importsGraphics], 0x8},
            {[view isFieldEditor], 0x10},
            {[view usesFontPanel], 0x20},
            {[view usesRuler], 0x40},
            {[view isContinuousSpellCheckingEnabled], 0x80},
            {[view drawsBackground], 0x100},
            {[view smartInsertDeleteEnabled], 0x200},
            {[view allowsUndo], 0x400},
            {[view usesFindPanel], 0x2000},
            {[view allowsDocumentBackgroundColorChange], 0x4000},
            {[view isGrammarCheckingEnabled], 0x8000},
            {[view allowsImageEditing], 0x10000},
            {[view isAutomaticQuoteSubstitutionEnabled], 0x20000},
            {[view isAutomaticLinkDetectionEnabled], 0x40000},
            {![view displaysLinkToolTips], 0x80000},
            {[view isRulerVisible], 0x100000},
            {([view enabledTextCheckingTypes] & 0x1) == 0, 0x200000},
            {[view isAutomaticDataDetectionEnabled], 0xC00000},
            {[view isAutomaticDashSubstitutionEnabled], 0x1000000},
            {[view isIncrementalSearchingEnabled], 0x40000000},
            {[view usesInspectorBar], 0x80000000},
        };
        for (size_t i = 0; i < sizeof(flags) / sizeof(*flags); i++)
            if (flags[i].set)
                _flags |= flags[i].flag;
        _hasMoreFlags = YES;
        _moreFlags = ([view usesRolloverButtonForSelection] ? 0x1 : 0) |
                     ([view allowsCharacterPickerTouchBarItem] ? 0 : 0x2) |
                     ((unsigned) [view inlinePredictionType] & 0x3) << 3;
        _writingToolsFlags = ((unsigned) [view allowedWritingToolsResultOptions] & 0xFF) |
                             ([view writingToolsBehavior] == NSWritingToolsBehaviorNone ? 0 : 0x100);
        _automaticTextCompletionDisabled = ![view isAutomaticTextCompletionEnabled];
        _finderStyle = [view usesFindBar] ? 2 : [view usesFindPanel] ? 1 : 0;
        _textHighlightAttributes = [[view textHighlightAttributes] copy];
        _backgroundColor = [[view backgroundColor] retain];
        _insertionColor = [[view insertionPointColor] retain];
        _defaultParagraphStyle = [[view defaultParagraphStyle] copy];
        _linkAttributes = [[view linkTextAttributes] copy];
        _markedAttributes = [[view markedTextAttributes] copy];
        _selectedAttributes = [[view selectedTextAttributes] copy];
    }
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
    [coder encodeInt: (int) _writingToolsFlags forKey: @"NSWritingToolsFlags"];
    [coder encodeBool: _automaticTextCompletionDisabled forKey: @"NSAutomaticTextCompletionDisabled"];
    [coder encodeInt: _finderStyle forKey: @"NSPreferredTextFinderStyle"];
    [coder encodeObject: _textHighlightAttributes forKey: @"NSTextHighlightAttributes"];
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
        _writingToolsFlags = [keyed decodeIntForKey: @"NSWritingToolsFlags"];
        _textHighlightAttributes = [[keyed decodeObjectForKey: @"NSTextHighlightAttributes"] retain];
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
    [_textHighlightAttributes release];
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

- (unsigned) writingToolsFlags {
    return _writingToolsFlags;
}

- (NSDictionary *) textHighlightAttributes {
    return _textHighlightAttributes;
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
