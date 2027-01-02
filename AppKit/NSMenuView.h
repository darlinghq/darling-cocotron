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

#import <AppKit/AppKit.h>
#import <AppKit/AppKitIvarLayout.h>

@class _NSMenuTrackingSession;

// Legacy ObjC ABI (i386): instance size must stay 0x9c, Apple's; an
// application's subclass is laid out right after it. New state goes to a
// side structure, never to a larger ivar block.
@interface NSMenuView : NSView {
    NSUInteger _selectedItemIndex;
    NSMutableArray *_visibleArray;
    NS_LEGACY_IVAR_PAD(_NSMenuViewReserved1, 68)
}

- (NSUInteger) itemIndexAtPoint: (NSPoint) point;
- (NSUInteger) selectedItemIndex;
- (void) setSelectedItemIndex: (NSUInteger) itemIndex;

- (NSArray *) itemArray;
- (NSArray *) visibleItemArray;
- (NSMenuItem *) itemAtSelectedIndex;

- (NSMenuView *) viewAtSelectedIndexPositionOnScreen: (NSScreen *) screen;

// Private: marks the one item that is highlighted, nil for none.
- (void) _highlightItem: (NSMenuItem *) highlighted;

// Private: the items' views. Only NSSubmenuView has any.
- (void) _layoutItemViews;
- (void) _removeItemViews;
- (NSView *) _itemViewAtPoint: (NSPoint) point;
// Whether the item is shown as its view here, which the menu bar never does.
- (BOOL) _showsViewOfItem: (NSMenuItem *) item;

- (NSMenuItem *) trackForEvent: (NSEvent *) event;
- (NSMenuItem *) _trackForEvent: (NSEvent *) event
                        session: (_NSMenuTrackingSession *) session
                    contextView: (NSView *) contextView
                          event: (NSEvent *) contextEvent;

@end
