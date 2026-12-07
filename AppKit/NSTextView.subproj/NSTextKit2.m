/*
 This file is part of Darling.

 Copyright (C) 2026 Darling developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// NSTextView's TextKit 2 accessors. TextKit 2 itself (NSTextRange, NSTextContentManager, NSTextContentStorage,
// NSTextLayoutManager) is in UIFoundation. A text view made with +textViewUsingTextLayoutManager: YES answers a content storage
// and a layout manager that work on the view's own text storage and text container, so a client written for TextKit 2 can
// ask the view for fragments, segments and viewport layout. The view itself still lays out and draws with its TextKit 1
// layout manager, which stays attached to the same storage and container; its layoutManager is not nil.

#import <AppKit/NSTextContentManager.h>
#import <AppKit/NSTextLayoutManager.h>
#import <AppKit/NSTextView.h>
#import <objc/runtime.h>

@interface NSTextLayoutManager (NSTextViewAdoption)
// Provided by UIFoundation: works for the view's own layout manager and container instead of making its own.
- (void) _adoptLayoutManager: (NSLayoutManager *) layoutManager textContainer: (NSTextContainer *) container;
@end

static const char textKit2RequestedKey;
static const char textContentStorageKey;
static const char textLayoutManagerKey;

@implementation NSTextView (NSTextKit2)

+ (instancetype) textViewUsingTextLayoutManager: (BOOL) usingTextLayoutManager {
    NSTextView *view = [[[self alloc] initWithFrame: NSZeroRect] autorelease];
    if (usingTextLayoutManager)
        objc_setAssociatedObject(view, &textKit2RequestedKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return view;
}

// The TextKit 2 objects of a view that asked for them, made on first use. nil for other views, and when UIFoundation cannot
// adopt the view's layout manager. They are the view's for good: when the view's container or text storage has been replaced
// since, the same objects are pointed at the new ones, so a client that holds them does not see the old container.
- (void) _makeTextKit2ObjectsIfNeeded {
    if (objc_getAssociatedObject(self, &textKit2RequestedKey) == nil)
        return;
    NSTextLayoutManager *layoutManager = objc_getAssociatedObject(self, &textLayoutManagerKey);
    NSTextContentStorage *contentStorage = objc_getAssociatedObject(self, &textContentStorageKey);
    if (layoutManager == nil) {
        layoutManager = [[[NSTextLayoutManager alloc] init] autorelease];
        if (![layoutManager respondsToSelector: @selector(_adoptLayoutManager:textContainer:)])
            return;
        contentStorage = [[[NSTextContentStorage alloc] init] autorelease];
        [layoutManager _adoptLayoutManager: [self layoutManager] textContainer: [self textContainer]];
        [contentStorage setTextStorage: [self textStorage]];
        [contentStorage addTextLayoutManager: layoutManager];
        objc_setAssociatedObject(self, &textContentStorageKey, contentStorage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textLayoutManagerKey, layoutManager, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if ([layoutManager textContainer] != [self textContainer])
        [layoutManager _adoptLayoutManager: [self layoutManager] textContainer: [self textContainer]];
    if ([contentStorage textStorage] != [self textStorage])
        [contentStorage setTextStorage: [self textStorage]];
}

// For -setTextContainer: (which -replaceTextContainer: calls): a view that has TextKit 2 objects points them at the new
// container now, instead of leaving them to the next accessor call. A container of another text storage (one another layout
// manager holds) leaves the view without TextKit 2 objects; the objects a client holds stay on the old container and
// storage. Observed on macOS 26.7.3 (black-box, a view made with +textViewUsingTextLayoutManager: YES, then
// -setTextContainer: with a container of another layout manager and text storage: textLayoutManager is nil afterwards).
// Test: tests/appkit-textview-text-layout-manager-replace-container.m
- (void) _updateTextKit2ObjectsForReplacedContainer {
    if (objc_getAssociatedObject(self, &textLayoutManagerKey) == nil)
        return;
    NSTextContentStorage *contentStorage = objc_getAssociatedObject(self, &textContentStorageKey);
    if ([contentStorage textStorage] != [self textStorage]) {
        objc_setAssociatedObject(self, &textLayoutManagerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textContentStorageKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, &textKit2RequestedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    [self _makeTextKit2ObjectsIfNeeded];
}

- (NSTextLayoutManager *) textLayoutManager {
    [self _makeTextKit2ObjectsIfNeeded];
    return objc_getAssociatedObject(self, &textLayoutManagerKey);
}

- (NSTextContentStorage *) textContentStorage {
    [self _makeTextKit2ObjectsIfNeeded];
    return objc_getAssociatedObject(self, &textContentStorageKey);
}

@end
