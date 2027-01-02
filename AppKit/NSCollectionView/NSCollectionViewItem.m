/* Copyright (c) 2009 Christopher J. W. Lloyd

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
#import <AppKit/NSCollectionViewItem.h>
#import <AppKit/NSControl.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSView.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSTextView.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyedArchiver.h>
#import "../NSKeyValueBinding/NSBinder.h"

@interface NSObject (NSCollectionViewItemBinders)
- (NSArray *) _allUsedBinders;
@end

// The views of a tree, each before its subviews, so that two trees of the same shape pair up by index
static void addViews(NSView *view, NSMutableArray *views) {
    [views addObject: view];
    for (NSView *subview in [view subviews])
        addViews(subview, views);
}

// What stands in the copy for an object the prototype's views refer to: the new item for the prototype, the copy for
// one of its views, and the object itself for anything else
static id copyOf(id object, id prototype, id item, NSArray *views, NSArray *copies) {
    if (object == prototype)
        return item;
    NSUInteger index = [views indexOfObjectIdenticalTo: object];
    return index != NSNotFound ? [copies objectAtIndex: index] : object;
}

@interface NSCollectionViewItem (NSCollectionViewItemUnbinding)
- (void) _unbindView;
@end

@implementation NSCollectionViewItem

- (void) encodeWithCoder: (NSCoder *) coder {
    NSUnimplementedMethod();
}

- initWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
        self = [super initWithCoder: coder];
    } else {
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %s] is not implemented for coder %@",
                            [self class], sel_getName(_cmd), coder];
    }

    return self;
}

// A copy of the view, made by archiving it. Archives hold neither bindings nor the outlets of the item, and targets and
// delegates would drag the app's own objects in: those are carried over view by view. nil, with the reason, if the view
// can't be copied.
- (NSCollectionViewItem *) _newItemWithCopyOfViewInZone: (NSZone *) zone reason: (NSString **) reason {
    NSView *view = [self view];
    // A view with a superview would take its whole window into the archive
    if (view == nil || [view superview] != nil)
        return nil;

    NSMutableArray *views = [NSMutableArray array];
    addViews(view, views);
    // Their -encodeWithCoder: is empty, so the copy would be a blank view
    for (NSView *original in views)
        if ([original isKindOfClass: [NSTextView class]] || [original isKindOfClass: [NSTableView class]]) {
            *reason = [NSString stringWithFormat: @"%@ can't be archived", [original class]];
            return nil;
        }
    NSUInteger count = [views count];
    NSMutableArray *targets = [NSMutableArray arrayWithCapacity: count];
    NSMutableArray *delegates = [NSMutableArray arrayWithCapacity: count];
    for (NSView *original in views) {
        id target = [original isKindOfClass: [NSControl class]] ? [(NSControl *) original target] : nil;
        id delegate = [original isKindOfClass: [NSTextField class]] ? [(NSTextField *) original delegate] : nil;
        [targets addObject: target != nil ? target : (id) [NSNull null]];
        [delegates addObject: delegate != nil ? delegate : (id) [NSNull null]];
        if (target != nil)
            [(NSControl *) original setTarget: nil];
        if (delegate != nil)
            [(NSTextField *) original setDelegate: nil];
    }
    NSResponder *next = [view nextResponder];
    [view setNextResponder: nil];

    NSView *viewCopy = nil;
    @try {
        viewCopy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: view]];
    } @finally {
        [view setNextResponder: next];
        for (NSUInteger i = 0; i < count; i++) {
            if ([targets objectAtIndex: i] != [NSNull null])
                [(NSControl *) [views objectAtIndex: i] setTarget: [targets objectAtIndex: i]];
            if ([delegates objectAtIndex: i] != [NSNull null])
                [(NSTextField *) [views objectAtIndex: i] setDelegate: [delegates objectAtIndex: i]];
        }
    }

    NSMutableArray *copies = [NSMutableArray array];
    if (viewCopy != nil)
        addViews(viewCopy, copies);
    // Each view before its subviews, so the first difference names the class whose archive lost something
    for (NSUInteger i = 0; i < count; i++) {
        NSView *original = [views objectAtIndex: i];
        NSView *copy = i < [copies count] ? [copies objectAtIndex: i] : nil;
        if ([copy class] != [original class] || [[copy subviews] count] != [[original subviews] count]) {
            *reason = [NSString stringWithFormat: @"%@ does not survive archiving", [original class]];
            return nil;
        }
    }

    NSCollectionViewItem *item = [[[self class] allocWithZone: zone] initWithNibName: nil bundle: nil];
    BOOL complete = NO;
    @try {
        [item setView: viewCopy];
        for (NSUInteger i = 0; i < count; i++) {
            NSView *original = [views objectAtIndex: i];
            NSView *copy = [copies objectAtIndex: i];
            id target = [targets objectAtIndex: i];
            id delegate = [delegates objectAtIndex: i];
            if (target != [NSNull null])
                [(NSControl *) copy setTarget: copyOf(target, self, item, views, copies)];
            if (delegate != [NSNull null])
                [(NSTextField *) copy setDelegate: copyOf(delegate, self, item, views, copies)];
            for (_NSBinder *binder in [original _allUsedBinders])
                [copy bind: [binder binding]
                       toObject: copyOf([binder destination], self, item, views, copies)
                    withKeyPath: [binder keyPath]
                        options: [binder options]];
            if (original == (NSView *) [self imageView])
                [item setImageView: (NSImageView *) copy];
            if (original == (NSView *) [self textField])
                [item setTextField: (NSTextField *) copy];
        }
        complete = YES;
    } @finally {
        if (!complete) {
            [item _unbindView];
            [item release];
        }
    }
    return item;
}

// An item with a nib or its own -loadView makes a new view that way; any other gets a copy of this one's view
- copyWithZone: (NSZone *) zone {
    static BOOL logged = NO;
    NSCollectionViewItem *item = nil;
    NSString *reason = @"no view that can be copied";

    @try {
        if ([self nibName] != nil || [self methodForSelector: @selector(loadView)] !=
                                             [NSViewController instanceMethodForSelector: @selector(loadView)]) {
            item = [[[self class] allocWithZone: zone] initWithNibName: [self nibName] bundle: [self nibBundle]];
            if ([item view] == nil) {
                [item release];
                item = nil;
            }
        } else
            item = [self _newItemWithCopyOfViewInZone: zone reason: &reason];
    } @catch (NSException *exception) {
        [item release];
        item = nil;
        reason = [exception reason];
    }
    if (item == nil && !logged) {
        logged = YES;
        NSLog(@"%@ can't be copied: %@", [self class], reason);
    }
    return item;
}

// A binding retains what it observes, so an item its view is bound to is freed only once they are unbound
- (void) _unbindView {
    if (![self isViewLoaded])
        return;
    NSMutableArray *views = [NSMutableArray array];
    addViews([self view], views);
    for (NSView *view in views)
        for (_NSBinder *binder in [view _allUsedBinders])
            if ([binder destination] == self || [views indexOfObjectIdenticalTo: [binder destination]] != NSNotFound)
                [view unbind: [binder binding]];
}

- (NSCollectionView *) collectionView {
    return _collectionView;
}

- (BOOL) isSelected {
    return _isSelected;
}

- (void) setSelected: (BOOL) value {
    _isSelected = value;
}

- (NSCollectionViewItemHighlightState) highlightState {
    return (NSCollectionViewItemHighlightState) _highlightState;
}

- (void) setHighlightState: (NSCollectionViewItemHighlightState) state {
    _highlightState = (unsigned char) state;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSCollectionViewItem, self)) {
        [NS_EXTRA(NSCollectionViewItem, self)->_imageView release];
        [NS_EXTRA(NSCollectionViewItem, self)->_textField release];
    }
    NS_EXTRA_FREE(NSCollectionViewItem, self);
    [super dealloc];
}

- (NSImageView *) imageView {
    return NS_EXTRA(NSCollectionViewItem, self)->_imageView;
}

- (void) setImageView: (NSImageView *) view {
    [view retain];
    [NS_EXTRA(NSCollectionViewItem, self)->_imageView release];
    NS_EXTRA(NSCollectionViewItem, self)->_imageView = view;
}

- (NSTextField *) textField {
    return NS_EXTRA(NSCollectionViewItem, self)->_textField;
}

- (void) setTextField: (NSTextField *) field {
    [field retain];
    [NS_EXTRA(NSCollectionViewItem, self)->_textField release];
    NS_EXTRA(NSCollectionViewItem, self)->_textField = field;
}

// macOS 26.1 (probe P19 Part C): resets selection, highlight state, and representedObject.
// Test: tests/appkit-collectionview-item-prepare-for-reuse.m
- (void) prepareForReuse {
    [self setSelected: NO];
    [self setHighlightState: NSCollectionViewItemHighlightNone];
    [self setRepresentedObject: nil];
}

// Set by the collection view that shows the item; it doesn't retain the collection view
- (void) _setCollectionView: (NSCollectionView *) collectionView {
    _collectionView = collectionView;
}

@end

#import "../NSViewDraggingImage-Private.h"
#import <AppKit/NSImageView.h>
#import <AppKit/NSTextField.h>

@implementation NSCollectionViewItem (DraggingImage)

- (NSArray *) draggingImageComponents {
    NSMutableArray *components = [NSMutableArray arrayWithCapacity: 2];
    NSView *container = [self view];
    NSAddViewDraggingImageComponent(components, [self imageView], container, NSDraggingImageComponentIconKey);
    NSAddViewDraggingImageComponent(components, [self textField], container, NSDraggingImageComponentLabelKey);
    return components;
}

@end
