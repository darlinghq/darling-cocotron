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

#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSView.h>

@class NSColor;

// Legacy ObjC ABI (i386): instance size must stay 0x84, Apple's; the ivars
// before the extras sit at Apple's offsets. Add new state to the extra
// struct, never as an ivar.
NS_ASSUME_NONNULL_BEGIN

@interface NSClipView : NSView {
    NSColor *_backgroundColor;
    NSView *_docView;
    NSRect _docRect;
    NS_LEGACY_IVAR_PAD(_NSClipViewReserved1, 16)
    NSCursor *_documentCursor;
    NS_LEGACY_IVAR_PAD(_NSClipViewReserved2, 4)
    NS_EXTRA_IVARS_BEGIN(NSClipView)
        BOOL _drawsBackground;
        BOOL _copiesOnScroll;
        BOOL _automaticallyAdjustsContentInsets;
        BOOL _syncingScrollView;
        NSEdgeInsets _contentInsets;
    NS_EXTRA_IVARS_END(NSClipView)
}

@property BOOL automaticallyAdjustsContentInsets;
@property NSEdgeInsets contentInsets;

- (BOOL) drawsBackground;
- (BOOL) copiesOnScroll;
- (NSColor *) backgroundColor;
- (nullable NSCursor *) documentCursor;
- (null_unspecified id) documentView;

- (void) setDrawsBackground: (BOOL) value;
- (void) setCopiesOnScroll: (BOOL) value;
- (void) setBackgroundColor: (NSColor *) color;
- (void) setDocumentCursor: (nullable NSCursor *) value;
- (void) setDocumentView: (nullable __kindof NSView *) view;

- (NSRect) documentRect;
- (NSRect) documentVisibleRect;

- (NSPoint) constrainScrollPoint: (NSPoint) point;
- (NSRect) constrainBoundsRect: (NSRect) proposedBounds;

- (void) viewBoundsChanged: (NSNotification *) note;
- (void) viewFrameChanged: (NSNotification *) note;

- (BOOL) autoscroll: (NSEvent *) event;
- (void) scrollToPoint: (NSPoint) point;

@end

NS_ASSUME_NONNULL_END
