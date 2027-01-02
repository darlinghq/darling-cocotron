/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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
#import <AppKit/NSApplication.h>
#import <AppKit/NSController.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSObject+BindingSupport.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSPopUpButtonCell.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSNull.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSSet.h>
#import "NSKeyValueBinding/NSKVOBinder.h"

NSString *const NSPopUpButtonWillPopUpNotification =
        @"NSPopUpButtonWillPopUpNotification";

@interface NSPopUpButtonCell (BindingItems)
- (NSMenuItem *) _appendItemWithTitle: (NSString *) title;
@end

static void *NSPopUpContentBinderCollectionContext = &NSPopUpContentBinderCollectionContext;
static void *NSPopUpContentBinderElementContext = &NSPopUpContentBinderElementContext;

static NSArray *popUpElementsOfCollection(id value) {
    if ([value isKindOfClass: [NSArray class]])
        return value;
    if ([value isKindOfClass: [NSSet class]])
        return [value allObjects];
    if ([value isKindOfClass: [NSOrderedSet class]])
        return [value array];
    return nil;
}

// Collection-aware binder for NSPopUpButton/NSPopUpButtonCell content* bindings.
// Foundation raises NSInvalidArgumentException when addObserver:forKeyPath: traverses
// an NSArray directly (observed on macOS 26.1, P20 Part B b2). Split the key path at
// the collection boundary, observe the collection path on the destination, and
// observe the remaining path on a retained snapshot of the current elements.
@interface _NSPopUpContentBinder : _NSKVOBinder {
    NSString *_observedCollectionKeyPath;
    NSString *_observedElementKeyPath;
    NSMutableArray *_observedElements;
}
@end

@implementation _NSPopUpContentBinder

- (void) _resolveCollectionKeyPath: (NSString **) outCollectionPath
                    elementKeyPath: (NSString **) outElementPath
                          elements: (NSArray **) outElements
{
    *outCollectionPath = nil;
    *outElementPath = nil;
    *outElements = nil;

    if (_destination == nil || [_keyPath length] == 0)
        return;

    NSArray *destElements = popUpElementsOfCollection(_destination);
    if (destElements != nil) {
        if (![_keyPath isEqualToString: @"self"] && ![_keyPath hasPrefix: @"@"]) {
            *outElementPath = _keyPath;
            *outElements = destElements;
        }
        return;
    }

    NSArray *components = [_keyPath componentsSeparatedByString: @"."];
    NSUInteger count = [components count];
    id current = _destination;

    for (NSUInteger i = 0; i < count; i++) {
        NSString *part = [components objectAtIndex: i];

        if ([part hasPrefix: @"@"]) {
            if (i > 0)
                *outCollectionPath = [[components subarrayWithRange: NSMakeRange(0, i)]
                        componentsJoinedByString: @"."];
            return;
        }
        if (i == count - 1) {
            *outCollectionPath = _keyPath;
            return;
        }

        id next = nil;
        @try {
            next = [current valueForKey: part];
        } @catch (id ex) {
            next = nil;
        }

        if (next == nil || next == [NSNull null] || next == NSMultipleValuesMarker ||
            next == NSNoSelectionMarker || next == NSNotApplicableMarker) {
            *outCollectionPath = [[components subarrayWithRange: NSMakeRange(0, i + 1)]
                    componentsJoinedByString: @"."];
            return;
        }

        NSArray *elems = popUpElementsOfCollection(next);
        if (elems != nil) {
            *outCollectionPath = [[components subarrayWithRange: NSMakeRange(0, i + 1)]
                    componentsJoinedByString: @"."];
            NSString *rest = [[components subarrayWithRange: NSMakeRange(i + 1, count - i - 1)]
                    componentsJoinedByString: @"."];
            if ([rest length] > 0 && ![rest isEqualToString: @"self"] && ![rest hasPrefix: @"@"]) {
                *outElementPath = rest;
                *outElements = elems;
            }
            return;
        }

        current = next;
    }
}

- (void) _stopObservingElements {
    NSMutableArray *elements = _observedElements;
    NSString *elementKeyPath = _observedElementKeyPath;
    _observedElements = nil;
    _observedElementKeyPath = nil;

    if (elements != nil && elementKeyPath != nil) {
        for (NSUInteger i = [elements count]; i > 0; i--) {
            id elem = [elements objectAtIndex: i - 1];
            @try {
                [elem removeObserver: self
                          forKeyPath: elementKeyPath
                             context: NSPopUpContentBinderElementContext];
            } @catch (id ex) {
                NSLog(@"%@", ex);
            }
        }
    }
    [elements release];
    [elementKeyPath release];
}

- (void) _startObservingElements: (NSArray *) elements keyPath: (NSString *) elementKeyPath {
    [self _stopObservingElements];
    if ([elements count] == 0 || [elementKeyPath length] == 0)
        return;

    _observedElements = [[NSMutableArray alloc] initWithCapacity: [elements count]];
    _observedElementKeyPath = [elementKeyPath copy];
    for (id elem in elements) {
        if (popUpElementsOfCollection(elem) != nil)
            continue;
        @try {
            [elem addObserver: self
                   forKeyPath: _observedElementKeyPath
                      options: 0
                      context: NSPopUpContentBinderElementContext];
            [_observedElements addObject: elem];
        } @catch (id ex) {
            NSLog(@"%@", ex);
        }
    }
    if ([_observedElements count] == 0) {
        [_observedElements release];
        _observedElements = nil;
        [_observedElementKeyPath release];
        _observedElementKeyPath = nil;
    }
}

- (void) startObservingChanges {
    if (_isObserving)
        return;

    NSString *collectionPath = nil;
    NSString *elementPath = nil;
    NSArray *elements = nil;
    [self _resolveCollectionKeyPath: &collectionPath
                     elementKeyPath: &elementPath
                           elements: &elements];

    _isObserving = YES;
    if (collectionPath != nil) {
        @try {
            [_destination addObserver: self
                           forKeyPath: collectionPath
                              options: 0
                              context: NSPopUpContentBinderCollectionContext];
            _observedCollectionKeyPath = [collectionPath copy];
        } @catch (id ex) {
            NSLog(@"%@", ex);
        }
    }
    [self _startObservingElements: elements keyPath: elementPath];
}

- (void) stopObservingChanges {
    if (!_isObserving)
        return;

    _isObserving = NO;
    [self _stopObservingElements];
    if (_observedCollectionKeyPath != nil) {
        @try {
            [_destination removeObserver: self
                              forKeyPath: _observedCollectionKeyPath
                                 context: NSPopUpContentBinderCollectionContext];
        } @catch (id ex) {
            NSLog(@"%@", ex);
        }
        [_observedCollectionKeyPath release];
        _observedCollectionKeyPath = nil;
    }
}

- (void) observeValueForKeyPath: (NSString *) kp
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    if (context == NSPopUpContentBinderCollectionContext) {
        if (!_isObserving)
            return;

        NSNumber *kind = [change objectForKey: NSKeyValueChangeKindKey];
        BOOL inPlace = (kind != nil && [kind unsignedIntegerValue] != NSKeyValueChangeSetting);

        NSString *newCollectionPath = nil;
        NSString *newElementPath = nil;
        NSArray *newElements = nil;
        [self _resolveCollectionKeyPath: &newCollectionPath
                         elementKeyPath: &newElementPath
                               elements: &newElements];

        [self _stopObservingElements];
        if (newCollectionPath != nil && ![newCollectionPath isEqualToString: _observedCollectionKeyPath]) {
            NSString *oldCollectionPath = _observedCollectionKeyPath;
            BOOL added = NO;
            @try {
                [_destination addObserver: self
                               forKeyPath: newCollectionPath
                                  options: 0
                                  context: NSPopUpContentBinderCollectionContext];
                added = YES;
            } @catch (id ex) {
                NSLog(@"%@", ex);
            }
            if (added) {
                _observedCollectionKeyPath = [newCollectionPath copy];
                if (oldCollectionPath != nil) {
                    @try {
                        [_destination removeObserver: self
                                          forKeyPath: oldCollectionPath
                                             context: NSPopUpContentBinderCollectionContext];
                    } @catch (id ex) {
                        NSLog(@"%@", ex);
                    }
                    [oldCollectionPath release];
                }
            }
        }
        [self _startObservingElements: newElements keyPath: newElementPath];
        [self writeDestinationToSourceAfterChangeInPlace: inPlace];
    } else if (context == NSPopUpContentBinderElementContext) {
        if (!_isObserving)
            return;
        [self writeDestinationToSourceAfterChangeInPlace: YES];
    } else {
        [super observeValueForKeyPath: kp
                             ofObject: object
                               change: change
                              context: context];
    }
}

- (void) dealloc {
    [self stopObservingChanges];
    [_observedCollectionKeyPath release];
    [_observedElementKeyPath release];
    [_observedElements release];
    [super dealloc];
}

@end

static BOOL popUpIsContentBinding(id binding) {
    return [binding isEqualToString: NSContentBinding] ||
           [binding isEqualToString: NSContentValuesBinding] ||
           [binding isEqualToString: NSContentObjectsBinding];
}

static NSString *const NSPopUpButtonBindingObservationContext =
        @"NSPopUpButtonBindingObservationContext";

// QUIRK: -setSizingBehavior: is sent by SwiftUI's popup button adaptor but is in no public header. The name
// is from runtime observation and the semantics are inferred: how the button sizes itself. It is stored for
// the getter only; Darling sizes the button the one way. Test: tests/appkit-popup-button-sizing-behavior.m
@interface NSPopUpButton ()
@property NSInteger sizingBehavior;
@end

@implementation NSPopUpButton

NS_EXTRA_SYNTHESIZE_ASSIGN(NSPopUpButton, sizingBehavior, _sizingBehavior, NSInteger, sizingBehavior, setSizingBehavior:)

+ (Class) cellClass {
    Class registered = [self _registeredCellClassUpTo: [NSPopUpButton class]];
    return registered != Nil ? registered : [NSPopUpButtonCell class];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];

    if (![coder allowsKeyedCoding]) {
        NSInteger version = [coder versionForClassName: @"NSPopUpButton"];

        // Versions up to 24 archive a selector and an object, and 24 one byte more;
        // from 25 on nothing follows the control. Their meaning is unknown (nothing
        // observable changes with them).
        if (version <= 24) {
            SEL unknownSelector;
            [coder decodeValuesOfObjCTypes: ":", &unknownSelector];
            [coder decodeObject];
        }
        if (version == 24) {
            char unknownByte;
            [coder decodeValuesOfObjCTypes: "c", &unknownByte];
        }
    }
    return self;
}

// The designated initializer: -initWithFrame: (and so -init and a custom view
// in a nib) makes a pop-up list through it, so a subclass that sets itself up
// in its override of it is set up either way (as on macOS 10.14.4 and
// 26.7.3). Test: tests/appkit-popup-button-designated-init.m
- initWithFrame: (NSRect) frame pullsDown: (BOOL) pullsDown {
    [super initWithFrame: frame];
    [self setPullsDown: pullsDown];
    return self;
}

- initWithFrame: (NSRect) frame {
    return [self initWithFrame: frame pullsDown: NO];
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPopUpButton, self)) {
        if (NS_EXTRA(NSPopUpButton, self)->_observerAdded) {
            NS_DURING
            [self removeObserver: self forKeyPath: @"cell.selectedItem"];
            [self removeObserver: self forKeyPath: @"cell.menu.itemArray"];
            NS_HANDLER
            NS_ENDHANDLER
        }
        [NS_EXTRA(NSPopUpButton, self)->_unmatchedItem release];
        [NS_EXTRA(NSPopUpButton, self)->_unmatchedObject release];
        [NS_EXTRA(NSPopUpButton, self)->_selectionBindings release];
    }
    NS_EXTRA_FREE(NSPopUpButton, self);
    [super dealloc];
}

- (BOOL) pullsDown {
    return [_cell pullsDown];
}

- (NSMenu *) menu {
    return [_cell menu];
}

- (BOOL) autoenablesItems {
    return [_cell autoenablesItems];
}

- (NSRectEdge) preferredEdge {
    return [_cell preferredEdge];
}

- (NSArray *) itemArray {
    return [_cell itemArray];
}

- (NSInteger) numberOfItems {
    return [_cell numberOfItems];
}

- (NSMenuItem *) itemAtIndex: (NSInteger) index {
    return [_cell itemAtIndex: index];
}

- (NSMenuItem *) itemWithTitle: (NSString *) title {
    return [_cell itemWithTitle: title];
}

- (NSMenuItem *) lastItem {
    return [_cell lastItem];
}

- (NSInteger) indexOfItem: (NSMenuItem *) item {
    return [_cell indexOfItem: item];
}

- (NSInteger) indexOfItemWithTitle: (NSString *) title {
    return [_cell indexOfItemWithTitle: title];
}

- (NSInteger) indexOfItemWithTag: (NSInteger) tag {
    return [_cell indexOfItemWithTag: tag];
}

- (NSInteger) indexOfItemWithRepresentedObject: object {
    return [_cell indexOfItemWithRepresentedObject: object];
}

- (NSInteger) indexOfItemWithTarget: target andAction: (SEL) action {
    return [_cell indexOfItemWithTarget: target andAction: action];
}

- (NSMenuItem *) selectedItem {
    return [_cell selectedItem];
}

- (NSString *) titleOfSelectedItem {
    return [_cell titleOfSelectedItem];
}

// -1 without a selection (macOS 26.7.3, black-box observation)
- (NSInteger) selectedTag {
    NSMenuItem *item = [self selectedItem];

    return item != nil ? [item tag] : -1;
}

- (NSInteger) indexOfSelectedItem {
    return [_cell indexOfSelectedItem];
}

- (void) setPullsDown: (BOOL) flag {
    [_cell setPullsDown: flag];
    [self setNeedsDisplay: YES];
}

- (void) setMenu: (NSMenu *) menu {
    [_cell setMenu: menu];
    [self setNeedsDisplay: YES];
}

- (void) setAutoenablesItems: (BOOL) value {
    [_cell setAutoenablesItems: value];
}

- (void) setPreferredEdge: (NSRectEdge) edge {
    [_cell setPreferredEdge: edge];
}

- (void) addItemWithTitle: (NSString *) title {
    [_cell addItemWithTitle: title];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) addItemsWithTitles: (NSArray *) titles {
    [_cell addItemsWithTitles: titles];
    [self setNeedsDisplay: YES];
}

- (void) removeAllItems {
    [_cell removeAllItems];
    [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) removeItemAtIndex: (NSInteger) index {
    [_cell removeItemAtIndex: index];
    [self setNeedsDisplay: YES];
}

- (void) removeItemWithTitle: (NSString *) title {
    [_cell removeItemWithTitle: title];
    [self setNeedsDisplay: YES];
}

- (void) insertItemWithTitle: (NSString *) title atIndex: (NSInteger) index {
    [_cell insertItemWithTitle: title atIndex: index];
    [self setNeedsDisplay: YES];
}

- (void) selectItem: (NSMenuItem *) item {
    [_cell selectItem: item];
    [self setNeedsDisplay: YES];
}

- (void) selectItemAtIndex: (NSInteger) index {
    NSInteger previous = [self indexOfSelectedItem];

    [_cell selectItemAtIndex: index];
    // The title that is shown changes with the selection, and so does the intrinsic size; selecting
    // what is selected already changes nothing
    if ([self indexOfSelectedItem] != previous)
        [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (void) selectItemWithTitle: (NSString *) title {
    NSInteger previous = [self indexOfSelectedItem];

    [_cell selectItemWithTitle: title];
    if ([self indexOfSelectedItem] != previous)
        [self invalidateIntrinsicContentSize];
    [self setNeedsDisplay: YES];
}

- (BOOL) selectItemWithTag: (NSInteger) tag {
    [self setNeedsDisplay: YES];
    return [_cell selectItemWithTag: tag];
}

- (NSString *) itemTitleAtIndex: (NSInteger) index {
    return [_cell itemTitleAtIndex: index];
}

- (NSArray *) itemTitles {
    return [_cell itemTitles];
}

- (void) setTitle: (NSString *) title {
    if ([self pullsDown]) {
        // The title gets stored in the zero index item in the menu - it made
        // sense to Apple at some point...
        // QUIRK: assigning a title to a pull-down button whose menu has no
        // items neither raises nor creates the title item: the item count
        // stays 0 and the title stays empty. Not documented. Evidence:
        // black-box observation on macOS 27 (tier 2).
        // Test: tests/empty-pulldown-runtime.m
        if ([_cell numberOfItems] == 0)
            return;
        [[_cell itemAtIndex: 0] setTitle: title];
        [self synchronizeTitleAndSelectedItem];
    } else {
        [super setTitle: title];
    }
}

- (void) synchronizeTitleAndSelectedItem {
    [_cell synchronizeTitleAndSelectedItem];
    [self setNeedsDisplay: YES];
}

- (void) performClick: sender {
    if (![self isEnabled])
        return;

    if ([_cell trackMouse: [NSApp currentEvent]
                      inRect: [self bounds]
                      ofView: self
                untilMouseUp: NO]) {
        NSMenuItem *item = [self selectedItem];
        SEL action = [item action];
        id target = [item target];

        if (action != NULL) {
            // The item has an explicit action - so it's going to be the sender
            sender = item;
        }

        [_cell setState: ![_cell state]];
        [self setNeedsDisplay: YES];

        if (action == NULL) {
            action = [self action];
            target = [self target];
        } else if (target == nil) {
            target = [self target];
        }

        [NSApp sendAction: action to: target from: sender];
    }
}

- (void) mouseDown: (NSEvent *) event {
    if (![self isEnabled])
        return;

#if 1
    [self performClick: self];
#else
    if ([_cell trackMouse: event
                      inRect: [self bounds]
                      ofView: self
                untilMouseUp: NO]) {
        NSMenuItem *item = [self selectedItem];
        SEL action = [item action];
        id target = [item target];

        [_cell setState: ![_cell state]];
        [self setNeedsDisplay: YES];

        if (action == NULL) {
            action = [self action];
            target = [self target];
        } else if (target == nil) {
            target = [self target];
        }

        [self sendAction: action to: target];
    }
#endif
}

- (void) keyDown: (NSEvent *) event {
    [self interpretKeyEvents: [NSArray arrayWithObject: event]];
}

// this gets us arrow keys to select items in the menu w/o popping it up.
- (void) moveUp: (id) sender {
    [_cell moveUp: sender];
    [self setNeedsDisplay: YES];
}

- (void) moveDown: (id) sender {
    [_cell moveDown: sender];
    [self setNeedsDisplay: YES];
}

- (void) insertNewline: (id) sender {
    // Return opens the menu, the same as clicking the button.
    if ([self isEnabled])
        [self performClick: self];
}

+ (instancetype) popUpButtonWithMenu: (NSMenu *) menu target: (id) target action: (SEL) action {
    NSPopUpButton *button = [[[self alloc] initWithFrame: NSZeroRect pullsDown: NO] autorelease];
    [button setMenu: menu];
    [button setTarget: target];
    [button setAction: action];
    [button sizeToFit];
    return button;
}

+ (instancetype) pullDownButtonWithTitle: (NSString *) title image: (NSImage *) image menu: (NSMenu *) menu {
    NSPopUpButton *button = [[[self alloc] initWithFrame: NSZeroRect pullsDown: YES] autorelease];
    [button setMenu: menu];
    // The button shows an item of its own, and every item of the menu is in the list.
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: title != nil ? title : @"" action: NULL keyEquivalent: @""] autorelease];
    [item setImage: image];
    [button setUsesItemFromMenu: NO];
    [(NSPopUpButtonCell *) [button cell] setMenuItem: item];
    if (image != nil)
        [button setImagePosition: [title length] == 0 ? NSImageOnly : NSImageLeft];
    [button sizeToFit];
    return button;
}

+ (instancetype) pullDownButtonWithTitle: (NSString *) title menu: (NSMenu *) menu {
    return [self pullDownButtonWithTitle: title image: nil menu: menu];
}

+ (instancetype) pullDownButtonWithImage: (NSImage *) image menu: (NSMenu *) menu {
    return [self pullDownButtonWithTitle: @"" image: image menu: menu];
}

- (BOOL) altersStateOfSelectedItem {
    return [(NSPopUpButtonCell *) [self cell] altersStateOfSelectedItem];
}

- (void) setAltersStateOfSelectedItem: (BOOL) flag {
    [(NSPopUpButtonCell *) [self cell] setAltersStateOfSelectedItem: flag];
}

- (BOOL) usesItemFromMenu {
    return [(NSPopUpButtonCell *) [self cell] usesItemFromMenu];
}

- (void) setUsesItemFromMenu: (BOOL) flag {
    [(NSPopUpButtonCell *) [self cell] setUsesItemFromMenu: flag];
    [self setNeedsDisplay: YES];
}

@end

@implementation NSPopUpButton (BindingSupport)

+ (Class) _binderClassForBinding: (id) binding {
    if (popUpIsContentBinding(binding))
        return [_NSPopUpContentBinder class];
    return [super _binderClassForBinding: binding];
}

// The binder of a popup binding, wherever it is held: a nib binds the popup bindings on the button's cell (a
// DVTPopUpButtonCell in Xcode's case) and the cell hands them on to the button's own item and selection code.
// QUIRK: the popup bindings can be made on the NSPopUpButtonCell: the binding is held by the cell (the button's
// infoForBinding: is nil) and builds the button's items and selection; a programmatic selection does not write
// back to the model. Not documented. Evidence: black-box observation on macOS 26.1 (cl-probes X7).
// QUIRK: a selection binding held by the cell is not written back to the model by a programmatic selection plus
// -sendAction:to:, nor by the cell's own -selectItemAtIndex:, while the same binding held by the button is. Not
// documented. Evidence: black-box observation on macOS 26.1 (cl-probes X8, paths b, b2 and c).
// Test: appkit-popup-button-cell-bindings (test_quirk_a_send_action_does_not_write_a_cell_held_selection_back)
// A choice by the user is written back for either holder (see -_writeCellHeldSelectionBindings): Cocoa Bindings
// updates the model when the user changes a value in the view, and not when code does.
// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaBindings/Concepts/HowDoBindingsWork.html
// https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaBindings/Concepts/Troubleshooting.html
// Test: appkit-popup-button-cell-bindings
- (id) _popUpBinderForBinding: (NSString *) name {
    id binder = [self _binderForBinding: name];

    return binder != nil ? binder : [_cell _binderForBinding: name];
}

// A bound value that is not an array (a single string, or the placeholder the
// binder substitutes for "no selection") must not be handed on as a
// collection: it counts as a one-item list. nil is no items.
static NSArray *popUpBindingArray(id value) {
    if (value == nil)
        return [NSArray array];
    NSArray *elements = popUpElementsOfCollection(value);
    if (elements != nil)
        return elements;
    return [NSArray arrayWithObject: value];
}

// Item titles are strings. A member that is not one is shown by its
// description (the content binding reference gives that for content objects).
static NSString *popUpItemTitle(id value) {
    if ([value isKindOfClass: [NSString class]])
        return value;
    return [value respondsToSelector: @selector(description)] ? [value description] : @"";
}

// The array another content binding currently supplies, or nil when that
// binding is not made.
- (NSArray *) _popUpArrayOfBinding: (NSString *) name {
    id binder = [self _popUpBinderForBinding: name];

    if (binder == nil)
        return nil;
    return popUpBindingArray([[binder destination] valueForKeyPath: [binder keyPath]]);
}

// After the items are rebuilt the cell selects the first one without telling observers. The selection the
// model holds is put back through the selection binding that was made first; the binder's own write to its
// source does not write the value back to the model.
// QUIRK: when several selection bindings (selectedObject, selectedValue, selectedTag, selectedIndex) are
// bound, a change of the content applies the one bound first, while binding the next one applies its own value
// at once (so the one bound last wins until then). Not documented. Evidence: black-box observation on macOS
// 26.7.3 and 10.14.4 (tier 2), four disagreeing bindings made in two opposite orders and then a content change.
// Test: appkit-popup-button-content-bindings (test_quirk_first_bound_selection_wins_on_content_change)
// QUIRK: where the button and the cell both hold that binding, a change of the content the cell holds applies the
// cell's, else the button's. Not documented. Evidence: black-box observation on macOS 26 (x86_64, hosted run
// 53096173495): with the two bindings on two models, a content change showed the value of the side whose content
// changed, and wrote and announced nothing.
// Test: appkit-popup-cell-binding-no-echo
- (void) _reapplyBoundSelection {
    for (NSString *name in NS_EXTRA(NSPopUpButton, self)->_selectionBindings) {
        id binder = NS_EXTRA(NSPopUpButton, self)->_applyingCellContent ? [_cell _binderForBinding: name] : nil;

        if (binder == nil)
            binder = [self _popUpBinderForBinding: name];

        if ([binder respondsToSelector: @selector(syncUp)]) {
            [binder performSelector: @selector(syncUp)];
            return;
        }
    }
}

// The button announces its own selection keys, so the bindings it holds are written through that. The cell announces
// none of them (key-value coding reads its selectedIndex from the instance variable, and cannot read the other
// three): what it holds is written here, only for a choice by the user. A model that already has the value (the
// button held the same binding and wrote it) is not written again.
// Limitation: choosing the item that is already selected writes nothing, also when code selected it and the model
// still has another value. What macOS does then was not observed.
- (void) _writeCellHeldSelectionBindings {
    NSMutableArray *binders = [NSMutableArray array];
    NSMutableArray *values = [NSMutableArray array];

    // The item made for an unmatched selection goes when another item is chosen. With bindings held by the cell
    // only, nothing observes the selection to remove it.
    NSMenuItem *chosen = [_cell selectedItem];
    NSMenuItem *unmatched = NS_EXTRA(NSPopUpButton, self)->_unmatchedItem;

    if (unmatched != nil && chosen != unmatched) {
        [self _removeUnmatchedItem];
        // The removal moves the index of an item that was added after it
        [_cell selectItem: chosen];
    }

    // All values are read before any is written: a write can change the selection.
    for (NSString *name in NS_EXTRA(NSPopUpButton, self)->_selectionBindings) {
        _NSBinder *binder = [_cell _binderForBinding: name];

        if (binder == nil || ![binder allowsReverseTransformation])
            continue;
        id value = [binder reverseTransformedObject: [self valueForKey: name]];

        [binders addObject: binder];
        [values addObject: value != nil ? value : [NSNull null]];
    }
    for (NSUInteger i = 0; i < [binders count]; i++) {
        _NSBinder *binder = [binders objectAtIndex: i];
        id value = [values objectAtIndex: i];

        // An earlier write can have unbound this one
        if ([_cell _binderForBinding: [binder binding]] != binder)
            continue;
        if (value == [NSNull null])
            value = nil;
        id current = [[binder destination] valueForKeyPath: [binder keyPath]];

        if (current != value && ![current isEqual: value])
            [binder writeValueToDestination: value];
    }
}

// The three content bindings describe one list of items, so each of them
// rebuilds it from its own new value and what the other two supply. content is
// the list of objects, one item each; contentValues are the titles (else the
// descriptions of the content objects); contentObjects are the objects that
// selectedObject answers in place of the content objects (see -_selectedObject); when their key path starts with the
// content key path they are also what the items stand for (the QUIRK below).
// https://developer.apple.com/library/archive/documentation/Cocoa/Reference/CocoaBindingsRef/BindingsText/NSPopUpButton.html
// Observed on macOS 26.7.3 and 10.14.4 (with a contentObjects that is not bound through the content key path): an item
// stands for its content object as its representedObject, and each content object gets an item of its own even when
// two descriptions are equal. contentObjects is documented as
// available only with content bound (macOS raises when it is bound alone, which is not reproduced); with neither
// content nor contentValues there is nothing to build items from, so nothing changes.
// QUIRK: contentValues is honoured next to content only when its key path starts with the content key path
// (content arrangedObjects, contentValues arrangedObjects.name); any other contentValues is ignored and the
// titles are the descriptions of the content objects (macOS logs "Binding contentValues ... ignored: Key path
// ... needs to have the content key path ... as prefix"). Not documented. Evidence: black-box observation on
// macOS 26.7.3 (tier 2): content "items" with contentValues "values" gave the descriptions, an array controller's
// arrangedObjects with arrangedObjects.name gave the names. Test: appkit-popup-button-content-bindings
// (test_quirk_content_values_need_the_content_key_path_as_prefix).
// QUIRK: when the key path of contentObjects starts with the content key path, the items stand for its values:
// each item's representedObject is the contentObjects entry and a bound selectedObject is matched against those
// (not against the content objects). Not documented. Evidence: black-box observation on macOS 26.1 (arm64, tier 2,
// probe p27): content "items", contentObjects "items.value", contentValues "items.title", selectedObject "objc"
// gave "titles=(Swift, "Objective-C") representedObjects=(swift, objc) selectedIndex=1" (no extra item); after
// the array was replaced by Swift, C, C++ (no "objc") "titles=(Swift, C, "C++", objc) representedObjects=(swift, c,
// cpp, nil) selectedIndex=3"; after a Rust item was added the extra item stayed last; setting the model
// value to "c" removed it.
// The same shape on macOS 26.7.3 and 10.14.4 (tier 2): content "items", contentObjects "items.value", contentValues
// "items.title", selectedObject "objc" gave the same titles, represented objects and selected indexes, with a model
// array and with an array controller's arrangedObjects and arrangedObjects.value; a contentObjects bound to a key path
// that does not start with the content key path ("values", a separate array) left the items standing for the content
// objects and gave the extra item "objc" at once, so the key path prefix is what separates the two.
// Test: appkit-popup-button-content-bindings
// (test_quirk_content_objects_with_the_content_key_path_as_prefix_are_what_the_items_stand_for).
// Limitation: the other two bindings are read from their destination, so a
// value transformer or null placeholder on them is not applied.
// Whether the binding named, if there is one, may describe the items of the content binding: its key path starts
// with the content key path.
- (BOOL) _binding: (NSString *) name fitsContent: (id) contentBinder {
    id binder = [self _popUpBinderForBinding: name];

    if (binder == nil || contentBinder == nil)
        return YES;
    return [[binder keyPath] hasPrefix: [[contentBinder keyPath] stringByAppendingString: @"."]];
}

// QUIRK: when the selection binding made first is selectedIndex or selectedTag, the items stand for their
// indexes: each item's representedObject is its index as a number, not its content object, so a later
// selectedObject binding matches none of the items and gets an item of its own. The items already there when
// that binding is made change too. Not documented. Evidence: black-box observation on macOS 26.7.3 and Mac OS X
// 10.14.4 (x86_64, i386; identical, tier 2; probes 641 and popup2.m): "641.22 selectedIndex bound ... reps=[0|1|2]",
// "641.25 selectedTag bound ... reps=[0|1|2]", the four selection bindings made index first (641.27 "...
// reps=[0|1|2|nil|nil] ... n=5", 641.29 after a content change "reps=[0|1|2|3]") against object first (641.26
// and 641.28, "reps=[a|b|c|nil]" and "reps=[a|b|c|d]"), selectedValue alone keeping the content objects
// (641.20), and the same index representedObjects for items built from contentValues alone, whether the
// selection binding or the content binding is made first (popup2.m). A selection binding made after another
// does not change them back. What macOS does for items that no binding built was not observed.
// Test: appkit-popup-button-content-bindings (test_quirk_index_bindings_make_items_stand_for_indexes)
static BOOL itemsStandForIndexes(NSPopUpButton *button) {
    NSString *first = [NS_EXTRA(NSPopUpButton, button)->_selectionBindings firstObject];

    return [first isEqualToString: NSSelectedIndexBinding] || [first isEqualToString: NSSelectedTagBinding];
}

- (void) _applyItemsFromContent: (NSArray *) content
                       values: (NSArray *) values
                      objects: (NSArray *) objects
{
    NSUInteger i;
    id contentBinder = [self _popUpBinderForBinding: @"content"];

    if (content != nil && ![self _binding: @"contentValues" fitsContent: contentBinder])
        values = nil;
    if (content != nil && ![self _binding: @"contentObjects" fitsContent: contentBinder])
        objects = nil;
    NSUInteger count = content != nil ? [content count] : [values count];

    if (content == nil && values == nil)
        return;

    [self _removeUnmatchedItem];
    [_cell removeAllItems];
    for (i = 0; i < count; i++) {
        NSString *title = @"";
        id represented = nil;

        if (values != nil && i < [values count])
            title = popUpItemTitle([values objectAtIndex: i]);
        else if (content != nil && i < [content count])
            title = popUpItemTitle([content objectAtIndex: i]);

        // Observed on macOS 26.7.3 and 10.14.4: a contentObjects whose key path does not start with the content
        // key path does not change what an item stands for; with no content bound the title is the object.
        if (itemsStandForIndexes(self))
            represented = [NSNumber numberWithUnsignedInteger: i];
        else if (content != nil && objects != nil && i < [objects count])
            represented = [objects objectAtIndex: i];
        else if (content != nil && i < [content count])
            represented = [content objectAtIndex: i];
        else
            represented = title;

        NSMenuItem *item = [_cell _appendItemWithTitle: title];

        [item setRepresentedObject: represented];
        // QUIRK: an item built from the content bindings gets its index as its tag, so a bound selectedTag of 1
        // selects the second item. Not documented. Evidence: black-box observation on macOS 26.7.3 and Mac OS X 10.14.4 (identical, tier 2) and on 26.1 (arm64), probe
        // 641: "content=[a,b,c] only -> ... tags=[0|1|2]", the same with contentValues only (641.3, where
        // contentObjects was bound without content, which raised, so contentValues was the only item source) and
        // for a pull-down (641.35), and "641.25 selectedTag bound, model.tag=1, content=[a,b,c] -> ...
        // tags=[0|1|2] selIndex=1 selTitle=b". The tag of the item added for an unmatched selection is not set
        // here: it was 0 in 641.20 (selectedValue) and -1 in 641.26 (four selection bindings), two scenarios.
        // Test: appkit-popup-button-content-bindings (test_quirk_bound_items_are_tagged_by_index)
        [item setTag: i];
    }
    [self synchronizeTitleAndSelectedItem];
    [self _reapplyBoundSelection];
}

- (id) _contentValues {
    return [self valueForKeyPath: @"itemArray.title"];
}

- (void) _setApplyingCellContent: (BOOL) flag {
    NS_EXTRA(NSPopUpButton, self)->_applyingCellContent = flag;
}

- (void) _setContentValues: (id) values {
    [self _applyItemsFromContent: [self _popUpArrayOfBinding: @"content"]
                        values: popUpBindingArray(values)
                       objects: [self _popUpArrayOfBinding: @"contentObjects"]];
}

- (id) _contentObjects {
    return [self valueForKeyPath: @"itemArray.representedObject"];
}

- (void) _setContentObjects: (id) objects {
    [self _applyItemsFromContent: [self _popUpArrayOfBinding: @"content"]
                        values: [self _popUpArrayOfBinding: @"contentValues"]
                       objects: popUpBindingArray(objects)];
}

- (id) _content {
    return [self valueForKeyPath: @"itemArray.representedObject"];
}

- (void) _setContent: (id) content {
    [self _applyItemsFromContent: popUpBindingArray(content)
                        values: [self _popUpArrayOfBinding: @"contentValues"]
                       objects: [self _popUpArrayOfBinding: @"contentObjects"]];
}

// QUIRK: a bound selectedObject or selectedValue that matches none of the items makes the pop-up button append
// one more item for it, titled with the value ("No Value" for nil), and select that. The item is not part of the
// content: it goes when the value matches an item again, when another item is chosen or when the content is
// rebuilt. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): content
// [x,y,z] with a selection of "c" gave the items x y z c with c selected, nil gave "No Value", and the item went
// when the selection came back to "y".
// Test: appkit-popup-button-content-bindings (test_quirk_unmatched_selection_gets_an_item)
- (void) _removeUnmatchedItem {
    NSMenuItem *item = NS_EXTRA(NSPopUpButton, self)->_unmatchedItem;

    if (item == nil)
        return;
    NS_EXTRA(NSPopUpButton, self)->_unmatchedItem = nil;
    [NS_EXTRA(NSPopUpButton, self)->_unmatchedObject release];
    NS_EXTRA(NSPopUpButton, self)->_unmatchedObject = nil;
    NSInteger unmatchedIndex = [self indexOfItem: item];

    if (unmatchedIndex >= 0)
        [self removeItemAtIndex: unmatchedIndex];
    [item release];
}

- (void) _selectUnmatchedItemTitled: (NSString *) title forObject: (id) object {
    NSMenuItem *item = [_cell _appendItemWithTitle: title];

    NS_EXTRA(NSPopUpButton, self)->_unmatchedItem = [item retain];
    NS_EXTRA(NSPopUpButton, self)->_unmatchedObject = [object retain];
    [self selectItem: item];
}

// The object the selected item stands for: its content object, or the matching contentObjects entry when that is
// bound; for the item of an unmatched selection, the object it was made for. A model value is matched against
// what the items stand for: the content objects, or the contentObjects when their key path extends the content key
// path (observed on macOS 26.7.3 and 10.14.4 for the first, 26.1 for the second).
- (id) _selectedObject {
    NSMenuItem *item = [_cell selectedItem];

    if (item != nil && item == NS_EXTRA(NSPopUpButton, self)->_unmatchedItem)
        return NS_EXTRA(NSPopUpButton, self)->_unmatchedObject;

    // GUESS: the reference says selectedObject answers the contentObjects entry for the chosen item when that
    // binding is made; what macOS answers was not observed (with a contentObjects key path that does not extend the
    // content key path, selecting a model value that is a contentObjects entry did not select the item there, see
    // -_applySelectedObject:).
    NSArray *objects = [self _popUpArrayOfBinding: @"contentObjects"];
    NSInteger index = [_cell indexOfSelectedItem];

    if (objects != nil && index >= 0 && (NSUInteger) index < [objects count])
        return [objects objectAtIndex: index];
    return [item representedObject];
}

- (void) _applySelectedObject: (id) object {
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth++;
    [self _removeUnmatchedItem];
    NSInteger index = object != nil ? [_cell indexOfItemWithRepresentedObject: object] : -1;

    if (index >= 0)
        [_cell selectItemAtIndex: index];
    else
        [self _selectUnmatchedItemTitled: object != nil ? popUpItemTitle(object) : @"No Value" forObject: object];
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth--;
}

- (NSInteger) _selectedTag {
    return [[_cell selectedItem] tag];
}

- (void) _applySelectedTag: (NSInteger) tag {
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth++;
    int index = [_cell indexOfItemWithTag: tag];

    if (index >= 0)
        [_cell selectItemAtIndex: index];
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth--;
}

- (NSUInteger) _selectedIndex {
    return [self indexOfSelectedItem];
}

- (void) _applySelectedIndex: (NSUInteger) idx {
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth++;
    [self selectItemAtIndex: idx];
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth--;
}

- (id) _selectedValue {
    return [self titleOfSelectedItem];
}

- (void) _applySelectedValue: (id) value {
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth++;
    if (value && ![value isKindOfClass: [NSString class]]) {
        // Cocoa actually accepts non string values
        value = [NSString stringWithFormat: @"%@", value];
    }
    [self _removeUnmatchedItem];
    if (value != nil && [self indexOfItemWithTitle: value] >= 0)
        [self selectItemWithTitle: value];
    else
        [self _selectUnmatchedItemTitled: value != nil ? value : @"No Value" forObject: nil];
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth--;
}

// What a binding does to the items or the selection is not a choice made in the pop-up button: the other
// selection bindings are not told of it, so they do not write their own view of the selection to the model.
// QUIRK: with several selection bindings, applying one model value changes the selection without writing to the
// model through the others. Not documented. Evidence: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2):
// four selection bindings with disagreeing model values wrote nothing to the model while they were bound and when
// the content changed.
// Test: appkit-popup-button-content-bindings (test_quirk_first_bound_selection_wins_on_content_change)
- (void) _setItemsFromContent: (NSArray *) content
                       values: (NSArray *) values
                      objects: (NSArray *) objects
{
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth++;
    [self _applyItemsFromContent: content values: values objects: objects];
    NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth--;
}

- (void) _setSelectedObject: (id) object {
    [self _applySelectedObject: object];
}

- (void) _setSelectedTag: (NSInteger) tag {
    [self _applySelectedTag: tag];
}

- (void) _setSelectedIndex: (NSUInteger) idx {
    [self _applySelectedIndex: idx];
}

- (void) _setSelectedValue: (id) value {
    [self _applySelectedValue: value];
}

// A selection binding made on the button or its cell joins the order in which they were made.
- (void) _noteBinding: (NSString *) binding {
    if ([binding isEqualToString: NSSelectedObjectBinding] || [binding isEqualToString: NSSelectedValueBinding] ||
        [binding isEqualToString: NSSelectedTagBinding] || [binding isEqualToString: NSSelectedIndexBinding]) {
        NSMutableArray *order = NS_EXTRA(NSPopUpButton, self)->_selectionBindings;

        if (order == nil)
            order = NS_EXTRA(NSPopUpButton, self)->_selectionBindings = [[NSMutableArray alloc] init];
        [order removeObject: binding];
        [order addObject: binding];
        if ([order count] == 1 && itemsStandForIndexes(self) &&
            ([self _popUpBinderForBinding: @"content"] != nil || [self _popUpBinderForBinding: @"contentValues"] != nil)) {
            NSMenuItem *unmatched = NS_EXTRA(NSPopUpButton, self)->_unmatchedItem;
            NSInteger index = 0;

            for (NSMenuItem *item in [self itemArray]) {
                if (item != unmatched)
                    [item setRepresentedObject: [NSNumber numberWithInteger: index]];
                index++;
            }
        }
    }
}

- (void) bind: (NSString *) binding
           toObject: (id) observable
        withKeyPath: (NSString *) keyPath
            options: (NSDictionary *) options
{
    // No need to observe the same thing many times when we have several
    // bindings
    if (!NS_EXTRA(NSPopUpButton, self)->_observerAdded) {
        NS_EXTRA(NSPopUpButton, self)->_observerAdded = YES;
        [self addObserver: self
                forKeyPath: @"cell.menu.itemArray"
                   options: NSKeyValueObservingOptionPrior
                   context: NSPopUpButtonBindingObservationContext];

        [self addObserver: self
                forKeyPath: @"cell.selectedItem"
                   options: NSKeyValueObservingOptionPrior
                   context: NSPopUpButtonBindingObservationContext];
    }
    [super bind: binding
               toObject: observable
            withKeyPath: keyPath
                options: options];

    [self _noteBinding: binding];
}

- (void) unbind: (NSString *) binding {
    [super unbind: binding];
    [self _noteUnbinding: binding];
}

// The name stays in the order while the button or its cell still holds the binding.
- (void) _noteUnbinding: (NSString *) binding {
    if ([self _popUpBinderForBinding: binding] != nil)
        return;
    [NS_EXTRA(NSPopUpButton, self)->_selectionBindings removeObject: binding];
}

- (void) observeValueForKeyPath: (NSString *) keyPath
                       ofObject: (id) object
                         change: (NSDictionary *) change
                        context: (void *) context
{
    if (context == NSPopUpButtonBindingObservationContext) {
        if ([keyPath isEqualToString: @"cell.selectedItem"] && NS_EXTRA(NSPopUpButton, self)->_boundChangeDepth > 0) {
            // A binding is applying the selection: the other bindings are not told (see
            // -_setItemsFromContent:values:objects:).
        } else if ([keyPath isEqualToString: @"cell.selectedItem"]) {
            if ([[change objectForKey: NSKeyValueChangeNotificationIsPriorKey]
                        boolValue]) {
                [self willChangeValueForKey: @"selectedIndex"];
                [self willChangeValueForKey: @"selectedValue"];
                [self willChangeValueForKey: @"selectedObject"];
                [self willChangeValueForKey: @"selectedTag"];

            } else {
                [self didChangeValueForKey: @"selectedObject"];
                [self didChangeValueForKey: @"selectedValue"];
                [self didChangeValueForKey: @"selectedIndex"];
                [self didChangeValueForKey: @"selectedTag"];
                // The item made for an unmatched selection goes when another item is chosen.
                if (NS_EXTRA(NSPopUpButton, self)->_unmatchedItem != nil &&
                    [_cell selectedItem] != NS_EXTRA(NSPopUpButton, self)->_unmatchedItem)
                    [self _removeUnmatchedItem];
            }
        } else {
            if ([[change objectForKey: NSKeyValueChangeNotificationIsPriorKey]
                        boolValue]) {
                [self willChangeValueForKey: @"contentValues"];
            } else {
                [self didChangeValueForKey: @"contentValues"];
            }
        }
    } else {
        [super observeValueForKeyPath: keyPath
                             ofObject: object
                               change: change
                              context: context];
    }
}
@end

// The cell side of the popup bindings: the cell holds the binder and applies each value through the button
// that shows it. A cell that is in no pop-up button has nothing to apply them to, and a cell bound before it is
// put into a pop-up button (no control view yet) is not re-synced by a later -setCell:.
// Test: appkit-popup-button-cell-bindings
@implementation NSPopUpButtonCell (BindingSupport)

+ (Class) _binderClassForBinding: (id) binding {
    if (popUpIsContentBinding(binding))
        return [_NSPopUpContentBinder class];
    return [super _binderClassForBinding: binding];
}

static NSArray *popUpCellBindings(void) {
    static NSArray *names;

    if (names == nil)
        names = [[NSArray alloc] initWithObjects: NSContentBinding, NSContentValuesBinding, NSContentObjectsBinding,
                                                  NSSelectedIndexBinding, NSSelectedValueBinding,
                                                  NSSelectedObjectBinding, NSSelectedTagBinding, nil];
    return names;
}

- (NSPopUpButton *) _popUpButton {
    id view = [self controlView];

    return [view isKindOfClass: [NSPopUpButton class]] ? view : nil;
}

// QUIRK: the cell exposes the popup bindings and the bindings of its own state. Not documented. Evidence:
// black-box observation on macOS 26.1 (cl-probes X7): 18 names, among them editable and the state images that
// the button does not list. Test: appkit-popup-button-cell-bindings (test_exposed_bindings_of_the_cell)
- (NSArray *) exposedBindings {
    return [popUpCellBindings() arrayByAddingObjectsFromArray: [NSArray arrayWithObjects: @"enabled", @"editable",
            @"font", @"fontName", @"fontSize", @"fontBold", @"fontItalic", @"fontFamilyName", @"onStateImage",
            @"offStateImage", @"mixedStateImage", nil]];
}

- (void) bind: (NSString *) binding
           toObject: (id) observable
        withKeyPath: (NSString *) keyPath
            options: (NSDictionary *) options
{
    [super bind: binding toObject: observable withKeyPath: keyPath options: options];
    if ([popUpCellBindings() containsObject: binding])
        [[self _popUpButton] _noteBinding: binding];
}

- (void) unbind: (NSString *) binding {
    BOOL held = [self _binderForBinding: binding] != nil;

    [super unbind: binding];
    if (held)
        [[self _popUpButton] _noteUnbinding: binding];
}

// What the binder sets on its source (a key with no getter: the cell does not answer -valueForKey: for them).
- (void) _setContent: (id) content {
    NSPopUpButton *button = [self _popUpButton];

    [button _setApplyingCellContent: YES];
    [button _setContent: content];
    [button _setApplyingCellContent: NO];
}

- (void) _setContentValues: (id) values {
    NSPopUpButton *button = [self _popUpButton];

    [button _setApplyingCellContent: YES];
    [button _setContentValues: values];
    [button _setApplyingCellContent: NO];
}

- (void) _setContentObjects: (id) objects {
    NSPopUpButton *button = [self _popUpButton];

    [button _setApplyingCellContent: YES];
    [button _setContentObjects: objects];
    [button _setApplyingCellContent: NO];
}

// Key-value observing wraps a _setSelected...: setter of the button while anything observes that key of the button, a
// binding of the button or any other observer, so the cell's bindings apply through -_applySelected...: instead. Through
// the setter their value would be announced as a change of the button's key, and the button's binder would write it into
// its model.
- (void) _setSelectedIndex: (NSUInteger) idx {
    [[self _popUpButton] _applySelectedIndex: idx];
}

- (void) _setSelectedValue: (id) value {
    [[self _popUpButton] _applySelectedValue: value];
}

- (void) _setSelectedObject: (id) object {
    [[self _popUpButton] _applySelectedObject: object];
}

- (void) _setSelectedTag: (NSInteger) tag {
    [[self _popUpButton] _applySelectedTag: tag];
}

@end
