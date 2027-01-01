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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>

@class NSLayoutManager, NSFont, NSColor;

NS_ASSUME_NONNULL_BEGIN

// NSUInteger-wide option set with the public values: attributes are bit 0 and
// characters bit 1, so a mask built by an application matches ours.
typedef NS_OPTIONS(NSUInteger, NSTextStorageEditActions) {
    NSTextStorageEditedAttributes = (1 << 0),
    NSTextStorageEditedCharacters = (1 << 1),
};

APPKIT_EXPORT NSString *const NSTextStorageWillProcessEditingNotification;
APPKIT_EXPORT NSString *const NSTextStorageDidProcessEditingNotification;

// Legacy ObjC ABI (i386): instance size must stay 0x1c, Apple's; the ivars
// before the extras sit in the same words on every ABI. Add new state to the
// extra struct, never as an ivar.
@interface NSTextStorage : NSMutableAttributedString <NSCoding> {
    id _delegate;
    NSMutableArray *_layoutManagers;
    NSInteger _changeInLength;
    NSUInteger _editedMask;
    int _beginEditing;
    NS_EXTRA_IVARS_BEGIN(NSTextStorage)
        NSRange _editedRange;
    NS_EXTRA_IVARS_END(NSTextStorage)
}

- (null_unspecified id) delegate;
- (null_unspecified NSArray *) layoutManagers;

- (NSInteger) changeInLength;
- (NSTextStorageEditActions) editedMask;
- (NSRange) editedRange;

- (void) setDelegate: (null_unspecified id) delegate;
- (void) addLayoutManager: (null_unspecified NSLayoutManager *) layoutManager;
- (void) removeLayoutManager: (null_unspecified NSLayoutManager *) layoutManager;

- (void) processEditing;

- (void) edited: (NSTextStorageEditActions) editedMask
                 range: (NSRange) range
        changeInLength: (NSInteger) delta;

// The first character's font and color (scripting properties); setting one
// gives it to every character.
@property(nullable, copy) NSFont *font;
@property(nullable, copy) NSColor *foregroundColor;

// The attribute runs, each as a text storage that reads and edits through to its stretch of this storage (a scripting
// property). Setting it has no effect (observed on macOS 26.7.3 and Mac OS X 10.14.4).
@property(copy) NSArray<NSTextStorage *> *attributeRuns;

// The paragraphs, words and UTF-16 units, each as a text storage of its own like an attribute run. Setting them has no
// effect.
@property(copy) NSArray<NSTextStorage *> *paragraphs;
@property(copy) NSArray<NSTextStorage *> *words;
@property(copy) NSArray<NSTextStorage *> *characters;

@end

@protocol NSTextStorageDelegate <NSObject>
@optional
- (void) textStorage: (NSTextStorage *) textStorage
    willProcessEditing: (NSTextStorageEditActions) editedMask
                 range: (NSRange) editedRange
        changeInLength: (NSInteger) delta;
- (void) textStorage: (NSTextStorage *) textStorage
    didProcessEditing: (NSTextStorageEditActions) editedMask
                range: (NSRange) editedRange
       changeInLength: (NSInteger) delta;
@end

// The notification forms, which predate the protocol methods, are an informal protocol.
@interface NSObject (NSTextStorageDelegate)
- (void) textStorageWillProcessEditing: (NSNotification *) note;
- (void) textStorageDidProcessEditing: (NSNotification *) note;
@end

NS_ASSUME_NONNULL_END
