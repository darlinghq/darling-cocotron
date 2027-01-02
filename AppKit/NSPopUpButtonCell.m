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

#import <AppKit/DarlingMenuPresenter.h>
#import <AppKit/NSEvent.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSGraphicsStyle.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenu+Private.h>
#import <AppKit/NSMenuView.h>
#import <AppKit/NSPopUpButtonCell.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSPopUpWindow.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSKeyedArchiver.h>
#import <Foundation/NSNotification.h>
#import <objc/runtime.h>
#import "NSAccessibilityServer.h"

NSNotificationName NSPopUpButtonCellWillPopUpNotification =
        @"NSPopUpButtonCellWillPopUpNotification";

@interface NSButtonCell (AquaToolbarBezel)
- (NSRect) _aquaBezelArtworkRectForFrame: (NSRect) frame inView: (NSView *) controlView;
@end

@interface NSButtonCell (AttributedTitleHelper)
- (BOOL) _hasPlainTextTitle;
- (NSAttributedString *) _attributedTitleForString: (NSString *) title;
@end

@interface NSPopUpButton (CellHeldBindings)
- (void) _writeCellHeldSelectionBindings;
@end

@interface NSPopUpButtonCell (UserChoice)
- (void) _userChangedSelectionFrom: (NSInteger) previous inView: (NSView *) view;
@end

extern id _NSMenuTrackingBegin(NSMenu *menu);
extern void _NSMenuTrackingEnd(id session);

@implementation NSPopUpButtonCell

- (instancetype) init {
    return [self initTextCell: @"" pullsDown: NO];
}

- (instancetype) initTextCell: (NSString *) string {
    return [self initTextCell: string pullsDown: NO];
}

// Writes the keys -initWithCoder: reads; as on macOS, a flag that is off and the first edge are left out.
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];

    [coder encodeObject: _menu forKey: @"NSMenu"];
    [coder encodeObject: [self selectedItem] forKey: @"NSMenuItem"];
    [coder encodeInt: (int) _selectedIndex forKey: @"NSSelectedIndex"];
    [coder encodeInt: (int) NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition forKey: @"NSArrowPosition"];
    if (NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge != 0)
        [coder encodeInt: (int) NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge forKey: @"NSPreferredEdge"];
    if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown)
        [coder encodeBool: YES forKey: @"NSPullDown"];
    if (NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu)
        [coder encodeBool: YES forKey: @"NSUsesItemFromMenu"];
    if (NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem)
        [coder encodeBool: YES forKey: @"NSAltersState"];
}

// An item of a pop-up's menu that has no action of its own, or the pop-up
// action, is performed by the cell. Items with another action, and items with a
// submenu, stay as they are. Black-box observation of NSPopUpButtonCell on
// macOS 26.7.3 (items given with -setMenu:, or added to the menu afterwards).
// Test: appkit-popup-item-targets.
- (void) _adoptItem: (NSMenuItem *) item {
    SEL action = [item action];
    if (![item hasSubmenu] && (action == NULL || action == @selector(_popUpItemAction:))) {
        [item setAction: @selector(_popUpItemAction:)];
        [item setTarget: self];
    }
}

// A pop-up without a selection selects its first item when its menu is given one, and keeps its selected item when
// one is inserted before it; a pull-down has no such selection. Black-box observation of NSPopUpButtonCell on macOS
// 26.7.3. Test: appkit-popup-selects-added-item.
- (void) _menuDidAddItem: (NSNotification *) note {
    NSInteger index = [[[note userInfo] objectForKey: @"NSMenuItemIndex"] integerValue];
    [self _adoptItem: [_menu itemAtIndex: index]];

    if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown)
        return;
    if (_selectedIndex < 0) {
        _selectedIndex = 0;
        [self _setStateOfItemAtIndex: 0 to: NSControlStateValueOn];
        [self synchronizeTitleAndSelectedItem];
    } else if (index <= _selectedIndex && [_menu numberOfItems] > _selectedIndex + 1) {
        _selectedIndex++;
    }
}

// Takes over the items the menu has now and the ones it is given later.
- (void) _adoptMenu {
    if (_menu == nil)
        return;
    for (NSMenuItem *item in [_menu itemArray])
        [self _adoptItem: item];
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_menuDidAddItem:)
                                                 name: NSMenuDidAddItemNotification
                                               object: _menu];
}

- (void) _leaveMenu {
    if (_menu != nil)
        [[NSNotificationCenter defaultCenter] removeObserver: self
                                                        name: NSMenuDidAddItemNotification
                                                      object: _menu];
}

- initWithCoder: (NSCoder *) coder {
    self = [super initWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown = [coder decodeBoolForKey: @"NSPullDown"];
        _menu = [[coder decodeObjectForKey: @"NSMenu"] retain];
        [self _adoptMenu];
        // The key is left out for index 0, also by a pop-up that has no items and so no selection.
        _selectedIndex = [_menu numberOfItems] > 0 ? [coder decodeIntForKey: @"NSSelectedIndex"] : -1;
        NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition = [coder decodeIntForKey: @"NSArrowPosition"];
        NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge = [coder decodeIntForKey: @"NSPreferredEdge"];
        NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu = [coder decodeBoolForKey: @"NSUsesItemFromMenu"];
        // Written only when set (macOS 26.7.3, black-box).
        NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem = [coder decodeBoolForKey: @"NSAltersState"];

        [self synchronizeTitleAndSelectedItem];
    } else {
        int flags, selectedIndex;
        [coder decodeValuesOfObjCTypes: "i@i", &flags, &_menu, &selectedIndex];
        _selectedIndex = selectedIndex;

        // The flag word, in Mac archives: bit 31 pulls down, bits 28-29 the preferred edge,
        // bit 27 uses the item from the menu, bit 26 alters the state of the selected
        // item and bits 24-25 the arrow position.
        NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown = (flags >> 31) & 1;
        NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge = (flags >> 28) & 3;
        NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu = (flags >> 27) & 1;
        NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem = (flags >> 26) & 1;
        NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition = (flags >> 24) & 3;

        // We can't call synchronizeTitleAndSelectedItem, as the _menu may not be finished decoding and we can't access the items
        NS_EXTRA(NSPopUpButtonCell, self)->_syncTitleNeeded = YES;
    }
    return self;
}

- copyWithZone: (NSZone *) zone {
    NSPopUpButtonCell *copy = [super copyWithZone: zone];

    NS_EXTRA_COPY(NSPopUpButtonCell, copy, self);
    NS_EXTRA(NSPopUpButtonCell, copy)->_delegate = nil;
    objc_storeWeak(&NS_EXTRA(NSPopUpButtonCell, copy)->_delegate, [self delegate]);
    copy->_menu = [_menu copy];
    [copy _adoptMenu];

    return copy;
}

- initTextCell: (NSString *) string pullsDown: (BOOL) pullDown {
    self = [super initTextCell: string ?: @""];
    if (self == nil)
        return nil;
    _menu = [[NSMenu alloc] initWithTitle: string ?: @""];
    // The title becomes the first item; an empty title adds none.
    if ([string length] > 0) {
        [_menu addItemWithTitle: string action: [self action] keyEquivalent: @""];
        _selectedIndex = 0;
    } else {
        _selectedIndex = -1;
    }
    [self _adoptMenu];
    NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition = NSPopUpArrowAtCenter;
    NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge = NSMaxYEdge;
    NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown = pullDown;
    NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem = YES;
    NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu = YES;
    NS_EXTRA(NSPopUpButtonCell, self)->_matchMenuItemImageSizeToPopUp = NO;
    // QUIRK: the title of a new pop-up or pull-down button is left aligned (a plain button's is centered). Not
    // documented. Evidence: black-box observation on macOS 10.14.4 (tier 2): -alignment is 0 and the rendered title
    // starts at the title area's left edge. Test: tests/appkit-popup-title-rect.m (test_quirk_popup_title_left_aligned)
    [self setAlignment: NSTextAlignmentLeft];
    // QUIRK: a new pop-up or pull-down button has the rounded bezel style. Not documented. Evidence:
    // black-box observation on macOS 10.14.4 (tier 2): -bezelStyle of a new NSPopUpButton is 1
    // (NSRoundedBezelStyle). Test: appkit-popup-aqua.m
    NS_EXTRA(NSButtonCell, self)->_bezelStyle = NSRoundedBezelStyle;
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSPopUpButtonCell, self))
        objc_storeWeak(&NS_EXTRA(NSPopUpButtonCell, self)->_delegate, nil);
    [self _leaveMenu];
    [_menu release];
    NS_EXTRA_FREE(NSPopUpButtonCell, self);
    [super dealloc];
}

- (BOOL) isOpaque {
    return NO;
}

- (BOOL) pullsDown {
    return NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown;
}

- (NSMenu *) menu {
    return _menu;
}

- (BOOL) usesItemFromMenu {
    return NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu;
}

- (void) setUsesItemFromMenu: (BOOL) flag {
    NSAttributedString *oldAttr = [[self attributedTitle] retain];
    NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu = flag;
    [self _synchronizeTitleWithDisplayedItemFromOldAttributedTitle: oldAttr];
    [oldAttr release];
}

- (void) setMenuItem: (NSMenuItem *) item {
    NSAttributedString *oldAttr = [[self attributedTitle] retain];
    [super setMenuItem: item];
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu)
        [self _synchronizeTitleWithDisplayedItemFromOldAttributedTitle: oldAttr];
    [oldAttr release];
}

- (BOOL) _hasPlainTextTitle {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu) {
        NSMenuItem *item = [super menuItem];
        return item == nil || [item attributedTitle] == nil;
    }
    return [super _hasPlainTextTitle];
}

- (NSString *) title {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu) {
        NSMenuItem *item = [super menuItem];
        if (item == nil)
            return @"";
        return [item attributedTitle] != nil ? [[item attributedTitle] string] : ([item title] ?: @"");
    }
    return [super title];
}

- (NSAttributedString *) attributedTitle {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu) {
        NSMenuItem *item = [super menuItem];
        if (item == nil)
            return [self _attributedTitleForString: @""];
        NSAttributedString *attr = [item attributedTitle];
        return attr != nil ? attr : [self _attributedTitleForString: [item title] ?: @""];
    }
    return [super attributedTitle];
}

// The cell's menu item is the item it shows.
- (NSMenuItem *) menuItem {
    return [self _displayedItem];
}

// The item whose title and image the button shows: the selected item of a
// pop-up menu or the first item of a pull-down menu, or, when the cell does
// not use an item from its menu, the cell's own menu item (none by default).
- (NSMenuItem *) _displayedItem {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu)
        return [super menuItem];

    NSArray *itemArray = [_menu itemArray];

    // A pop-up with no selection shows no title (title "" at index -1, macOS 26.1, tier 2, Mac probe P39).
    if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown) {
        if ([itemArray count] > 0)
            return [itemArray objectAtIndex: 0];
    } else if (_selectedIndex >= 0 && _selectedIndex < [itemArray count]) {
        return [itemArray objectAtIndex: _selectedIndex];
    }
    return nil;
}

- (BOOL) autoenablesItems {
    return NS_EXTRA(NSPopUpButtonCell, self)->_autoenablesItems;
}

- (NSPopUpArrowPosition) arrowPosition {
    return NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition;
}

- (NSRectEdge) preferredEdge {
    return NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge;
}

- (NSArray *) itemArray {
    return [_menu itemArray];
}

- (NSInteger) numberOfItems {
    return [_menu numberOfItems];
}

- (NSMenuItem *) itemAtIndex: (NSInteger) index {
    return [_menu itemAtIndex: index];
}

- (NSMenuItem *) itemWithTitle: (NSString *) title {
    return [_menu itemWithTitle: title];
}

- (NSMenuItem *) lastItem {
    if ([_menu numberOfItems] == 0)
        return nil;

    return [_menu itemAtIndex: [_menu numberOfItems] - 1];
}

- (NSInteger) indexOfItem: (NSMenuItem *) item {
    return [_menu indexOfItem: item];
}

- (NSInteger) indexOfItemWithTitle: (NSString *) title {
    return [_menu indexOfItemWithTitle: title];
}

- (NSInteger) indexOfItemWithTag: (NSInteger) tag {
    return [_menu indexOfItemWithTag: tag];
}

- (NSInteger) indexOfItemWithRepresentedObject: object {
    return [_menu indexOfItemWithRepresentedObject: object];
}

- (NSInteger) indexOfItemWithTarget: target andAction: (SEL) action {
    return [_menu indexOfItemWithTarget: target andAction: action];
}

- (NSMenuItem *) selectedItem {
    if (_selectedIndex < 0)
        return nil;

    if (_selectedIndex >= [_menu numberOfItems]) {
        return nil;
    }

    return [_menu itemAtIndex: _selectedIndex];
}

- (NSString *) titleOfSelectedItem {
    return [[self selectedItem] title];
}

- (NSInteger) indexOfSelectedItem {
    return _selectedIndex;
}

- (void) setPullsDown: (BOOL) flag {
    NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown = flag;
}

- (void) setMenu: (NSMenu *) menu {
    menu = [menu retain];
    [self _leaveMenu];
    [_menu release];
    _menu = menu;
    [self _adoptMenu];

    if ([_menu numberOfItems] > 0)
        _selectedIndex = 0;
    else
        _selectedIndex = -1;

    [self synchronizeTitleAndSelectedItem];
}

- (void) setAutoenablesItems: (BOOL) value {
    NS_EXTRA(NSPopUpButtonCell, self)->_autoenablesItems = value ? YES : NO;
}

- (void) setArrowPosition: (NSPopUpArrowPosition) position {
    NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition = position;
}

- (void) setPreferredEdge: (NSRectEdge) edge {
    NS_EXTRA(NSPopUpButtonCell, self)->_preferredEdge = edge;
}

// Appends an item for the title without looking for an earlier item of the
// same title. The first item of an empty menu becomes the selected one.
- (NSMenuItem *) _appendItemWithTitle: (NSString *) title {
    NSMenuItem *item = [_menu addItemWithTitle: title
                                        action: @selector(_popUpItemAction:)
                                 keyEquivalent: @""];
    [item setTarget: self];

    if (_selectedIndex < 0) {
        _selectedIndex = 0;
        [self _setStateOfItemAtIndex: 0 to: NSControlStateValueOn];
    }
    return item;
}

- (void) _addItemWithTitle: (NSString *) title {

    // QUIRK: an item with an empty title never replaces an earlier one: only titled items are
    // de-duplicated, so adding @"" to a pop-up that holds a separator or an empty-titled item
    // keeps both. Not documented. Evidence: black-box observation of NSPopUpButtonCell on
    // macOS 26.7.3 and 10.14.4 (tier 2): [A]+A has 1 item, []+@"" 2, [A,@"",B]+@"" 4.
    // Test: appkit-nsmenuitem-title-never-nil (quirk: empty titles are not de-duplicated)
    NSMenuItem *duplicate = [title length] > 0 ? [_menu itemWithTitle: title] : nil;
    if (duplicate != nil) {
        // don't allow items with duplicate titles by default
        [_menu removeItem: duplicate];
    }

    [self _appendItemWithTitle: title];
}

- (void) addItemWithTitle: (NSString *) title {
    [self _addItemWithTitle: title];
    [self synchronizeTitleAndSelectedItem];
}

- (void) addItemsWithTitles: (NSArray *) titles {
    NSInteger i, count = [titles count];

    for (i = 0; i < count; i++)
        [self _addItemWithTitle: [titles objectAtIndex: i]];

    [self synchronizeTitleAndSelectedItem];
}

- (void) removeAllItems {
    [_menu removeAllItems];
    _selectedIndex = -1;
    [self synchronizeTitleAndSelectedItem];
}

- (void) removeItemAtIndex: (NSInteger) index {
    [_menu removeItemAtIndex: index];

    if (_selectedIndex >= [_menu numberOfItems]) {
        // Don't know what to select anymore...
        _selectedIndex = -1;
    }
    [self synchronizeTitleAndSelectedItem];
}

- (void) removeItemWithTitle: (NSString *) title {
    NSInteger index = [self indexOfItemWithTitle: title];
    [self removeItemAtIndex: index];
}

- (void) insertItemWithTitle: (NSString *) title atIndex: (NSInteger) index {
    [_menu insertItemWithTitle: title
                        action: @selector(_popUpItemAction:)
                 keyEquivalent: @""
                       atIndex: index];
    NSMenuItem *check = [_menu itemAtIndex: index];
    [check setTarget: self];

    [self synchronizeTitleAndSelectedItem];
}

- (void) selectItem: (NSMenuItem *) item {

    NSInteger selectedIndex = _selectedIndex, previousIndex = _selectedIndex;
    if (item == nil)
        selectedIndex = -1;
    else {
        NSInteger check = [[_menu itemArray] indexOfObjectIdenticalTo: item];

        selectedIndex = (check == NSNotFound) ? -1 : check;
    }

    if (selectedIndex != _selectedIndex) {
        [self willChangeValueForKey: @"selectedItem"];
        [self _setStateOfItemAtIndex: _selectedIndex to: NSControlStateValueOff];
        _selectedIndex = selectedIndex;
        [self didChangeValueForKey: @"selectedItem"];
    }
    [self _setStateOfItemAtIndex: _selectedIndex to: NSControlStateValueOn];
    // Synchronize the displayed title directly rather than invoking
    // -synchronizeTitleAndSelectedItem, because subclasses (e.g. MAToolKit's
    // MAPopUpButtonCell) override -synchronizeTitleAndSelectedItem to call
    // -selectItem:, which would otherwise infinitely recurse.
    NSAttributedString *oldAttr = [[self attributedTitle] retain];
    [self _synchronizeTitleWithDisplayedItemFromOldAttributedTitle: oldAttr];
    [oldAttr release];
    if (_selectedIndex != previousIndex)
        _NSAccessibilityCellValueChanged(self);
}

// An index that names no item selects nothing and raises nothing, while -itemAtIndex: raises for it. A table gives its
// pop-up data cell an index from the data source before the delegate fills the menu.
// Observed on macOS 26.7.3 and 10.14.4 (tier 2): [1 item] selectItemAtIndex: 1 and -1 and [0 items]
// selectItemAtIndex: 0 raise nothing and leave the index -1, whereas -itemAtIndex: 1 and -1 raise
// NSInternalInconsistencyException.
// Test: appkit-popup-cell-index-beyond-items
- (void) selectItemAtIndex: (NSInteger) index {
    NSMenuItem *item = (index < 0 || index >= [_menu numberOfItems]) ? nil : [self itemAtIndex: index];

    [self selectItem: item];
}

// The object value of a pop-up cell is the index of its selected item (-1 for none). Setting it
// selects that index for a number, or for a string by the integer value of the string (a title is
// not looked up), and selects nothing for nil, an index beyond the items or one below 0. The numeric
// and string accessors do not follow the index: they say whether an item is selected (1 or 0, "1" or
// "0"), and -setIntValue: and -setStringValue: do nothing (observed only with no selection; with a selection
// they and the other value setters, which still select through -setObjectValue:, were not observed). Not documented. Evidence:
// black-box observation of NSPopUpButtonCell and NSPopUpButton on macOS 26.1 (tier 2, Mac probes P35
// and P39): 3 items, fresh: index 0, objectValue 0, intValue 1; selected 1 or 2: intValue/integerValue/
// doubleValue 1, stringValue "1"; no selection: objectValue -1, those 0 and "0"; setObjectValue: @2 -> 2,
// @9 -> -1, @"item1" and @"nothing" -> 0, nil -> -1; with no selection, setIntValue:1 and
// setStringValue:@"item2" leave index -1. Not observed: floatValue (taken to be doubleValue), strings of
// digits, the other value setters.
// Test: appkit-popup-cell-set-object-value
- (void) setObjectValue: (id<NSCopying>) value {
    NSInteger index = -1;

    // NSButtonCell's initializers set the object value (the state) before the pop-up cell has its menu.
    if (_menu == nil)
        return;

    if ([(id) value isKindOfClass: [NSNumber class]] || [(id) value isKindOfClass: [NSString class]]) {
        index = [(id) value integerValue];
    }
    [self selectItemAtIndex: index];
}

- (id) objectValue {
    return [NSNumber numberWithInteger: [self indexOfSelectedItem]];
}

- (int) _hasSelectedItem {
    return _menu != nil && [self indexOfSelectedItem] >= 0;
}

- (int) intValue {
    return [self _hasSelectedItem];
}

- (NSInteger) integerValue {
    return [self _hasSelectedItem];
}

- (float) floatValue {
    return [self _hasSelectedItem];
}

- (double) doubleValue {
    return [self _hasSelectedItem];
}

- (NSString *) stringValue {
    return [self _hasSelectedItem] ? @"1" : @"0";
}

- (void) setIntValue: (int) value {
}

- (void) setStringValue: (NSString *) value {
}

// The state of the cell follows the selection: 1 with a selected item, 0 without, and setting it or stepping it to the
// next one changes nothing (an NSPopUpButton toggles the state of its cell after a selection, which must not select
// again). A button cell would derive the state from the object value, which here is the selected index. Not documented.
// Evidence: black-box observation of NSPopUpButtonCell and NSPopUpButton on macOS 26.7.3 and 10.14.4 (tier 2): 3 items,
// fresh: state 1; selectItemAtIndex: 2: state 1; selectItemAtIndex: -1: state 0; with item 0 selected, setState: 0 and
// setState: 1 both leave state 1 and index 0; toggling the state of a button's cell leaves its index.
// Test: appkit-popup-cell-set-object-value
- (NSControlStateValue) state {
    return [self _hasSelectedItem];
}

- (void) setState: (NSControlStateValue) value {
}

- (void) setNextState {
}

// QUIRK: a title that only matches a separator item (an empty title) selects nothing: the index
// of the selected item becomes -1. Not documented. Evidence: black-box observation of
// NSPopUpButtonCell on macOS 26.7.3 and 10.14.4 (tier 2), [A, separator] with @"".
// Test: appkit-nsmenuitem-title-never-nil (quirk: selecting the title of a separator)
- (void) selectItemWithTitle: (NSString *) title {
    NSInteger index = [self indexOfItemWithTitle: title];

    if (index >= 0 && [[self itemAtIndex: index] isSeparatorItem])
        index = -1;
    [self selectItemAtIndex: index];
}

- (BOOL) selectItemWithTag: (NSInteger) tag {
    NSInteger index = [self indexOfItemWithTag: tag];

    if (index < 0)
        return NO;

    [self selectItemAtIndex: index];
    return YES;
}

- (NSString *) itemTitleAtIndex: (NSInteger) index {
    return [[self itemAtIndex: index] title];
}

- (NSArray *) itemTitles {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *array = [self itemArray];
    NSInteger i, count = [array count];

    for (i = 0; i < count; i++)
        [result addObject: [[array objectAtIndex: i] title]];

    return result;
}

- (BOOL) altersStateOfSelectedItem {
    return NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem;
}

// As on macOS 26.7.3 (black-box): turning it off clears the state of every item, turning it on
// sets the selected item's state and leaves the others alone.
- (void) setAltersStateOfSelectedItem: (BOOL) flag {
    NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem = flag;
    if (flag)
        [self _setStateOfItemAtIndex: _selectedIndex to: NSControlStateValueOn];
    else
        for (NSMenuItem *item in [_menu itemArray])
            [item setState: NSControlStateValueOff];
}

// With altersStateOfSelectedItem, the item a pop-up menu selects is turned on and the one it
// selected before is turned off (macOS 26.7.3, black-box). A pull-down menu's items keep their
// states.
- (void) _setStateOfItemAtIndex: (NSInteger) index to: (NSControlStateValue) state {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_altersStateOfSelectedItem || NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown)
        return;
    if (index >= 0 && index < [_menu numberOfItems])
        [[_menu itemAtIndex: index] setState: state];
}

- (void) _synchronizeTitleWithDisplayedItemFromOldAttributedTitle: (NSAttributedString *) oldAttr {
    NSMenuItem *item = [self _displayedItem];
    // With no items the title is the empty string rather than nil.
    if (item != nil && [item attributedTitle] != nil)
        [super setAttributedTitle: [item attributedTitle]];
    else
        [super setTitle: item != nil ? ([item title] ?: @"") : @""];
    // The size of a pop-up button follows the title it shows.
    if (![oldAttr isEqualToAttributedString: [self attributedTitle]])
        [[self controlView] invalidateIntrinsicContentSize];
    // For a redraw of the control
    if ([[self controlView] respondsToSelector: @selector(updateCell:)])
        [(NSControl *) [self controlView] updateCell: self];
}

- (void) synchronizeTitleAndSelectedItem {
    NSAttributedString *oldAttr = [[self attributedTitle] retain];
    [self _synchronizeTitleWithDisplayedItemFromOldAttributedTitle: oldAttr];
    [oldAttr release];
}

- (NSImage *) arrowImage {
    if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown)
        return [NSImage imageNamed: @"NSPopUpButtonCellPullDown"];
    else
        return [NSImage imageNamed: @"NSPopUpButtonCellPopUp"];
}

- (NSRect) _arrowRectForRect: (NSRect) frame {
    NSRect result;
    // For no arrow or no arrow image, return a zero-sized
    // rect positioned on the right edge of the frame.
    result.origin.x = NSMaxX(frame);
    result.origin.y = NSMaxY(frame);
    result.size.width = 0;
    result.size.height = frame.size.height;

    if (NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition != NSPopUpNoArrow) {
        NSImage *arrowImage =
                (NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition != NSPopUpNoArrow) ? [self arrowImage] : NULL;

        if (arrowImage != nil) {

            // Scale down the arrows so they look proportional to the control
            // size
            CGFloat sizeFactor = 0;

            switch ([self controlSize]) {
            case NSRegularControlSize:
            case NSControlSizeLarge:
                sizeFactor = 0;
                break;
            case NSSmallControlSize:
                sizeFactor = 1;
                break;
            case NSMiniControlSize:
                sizeFactor = 2;
                break;
            }
            NSRect otherFrame = frame;
            NSSize arrowSize = [arrowImage size];
            otherFrame.origin.x += otherFrame.size.width -
                                   (arrowSize.width + (4 - sizeFactor));
            otherFrame.origin.y +=
                    (otherFrame.size.height - arrowSize.height) / 2;
            otherFrame.size = arrowSize;

            result = NSInsetRect(otherFrame, sizeFactor, sizeFactor);
        }
    }
    return result;
}

// QUIRK: the title area of a bordered pop-up or pull-down button with an arrow starts a fixed distance from the left
// edge and leaves a fixed width at the right for the bezel's arrows, which is why a pop-up button sized to its widest
// title (see -cellSize) shows that title in full. The distances depend on the type and the control size (left, then
// total width taken, at the regular, small and mini sizes): pop-up 11/32, 11/31, 11/32; pull-down 12/34, 11/33, 10/31.
// Not documented. Evidence: black-box observation on macOS 10.14.4 (tier 2) of -titleRectForBounds: with bounds 60 and
// 200 points wide, and of the ink of a rendered title.
// Test: tests/appkit-popup-title-rect.m (test_quirk_popup_title_rect)
static void popUpTitleInsets(BOOL pullsDown, NSControlSize size, CGFloat *left, CGFloat *taken) {
    switch (size) {
    case NSSmallControlSize:
        *left = 11;
        *taken = pullsDown ? 33 : 31;
        break;
    case NSMiniControlSize:
        *left = pullsDown ? 10 : 11;
        *taken = pullsDown ? 31 : 32;
        break;
    default:
        *left = pullsDown ? 12 : 11;
        *taken = pullsDown ? 34 : 32;
        break;
    }
}

// QUIRK: with the textured rounded bezel style the title area starts 7 points from the left edge and leaves 23
// points (pop-up) or 24 (pull-down) at the right for the chevrons, 22 for a small pop-up. Not documented. Evidence:
// black-box observation of -titleRectForBounds: with 100 point bounds on macOS 10.14.4 (tier 2), probe
// mac-probes/aqua-toolbar.m of the research notes. Test: appkit-toolbar-controls-aqua.m (test_quirk_textured_popup)
static void texturedPopUpTitleInsets(BOOL pullsDown, NSControlSize size, CGFloat *left, CGFloat *taken) {
    *left = 7;
    *taken = pullsDown ? 24 : (size == NSSmallControlSize ? 22 : 23);
}

- (NSRect) titleRectForBounds: (NSRect) rect {
    rect = [super titleRectForBounds: rect];
    if (NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition != NSPopUpNoArrow) {
        if ([self isBordered]) {
            CGFloat left, taken;

            if (NS_EXTRA(NSButtonCell, self)->_bezelStyle == NSTexturedRoundedBezelStyle)
                texturedPopUpTitleInsets(NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown, [self controlSize], &left,
                                         &taken);
            else
                popUpTitleInsets(NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown, [self controlSize], &left, &taken);
            rect.origin.x += left;
            rect.size.width = MAX(0, rect.size.width - taken);
            return rect;
        }
        // Don't use the room used by the arrow, with some margin
        NSRect arrowRect = [self _arrowRectForRect: rect];
        rect.size.width = NSMinX(arrowRect) - NSMinX(rect) - 5.;
    }
    return rect;
}

// QUIRK: a title that is a little too wide for its area is drawn with tighter spacing (here: squeezed horizontally) before it
// is shortened with an ellipsis: the overflow is taken up as long as it is at most 4% of the text's width. Not
// documented for this cell (the documented NSParagraphStyle property allowsDefaultTighteningForTruncation names the
// idea, not the limit). Evidence: black-box observation on macOS 10.14.4 (tier 2) of the rendered ink of a 13 and an
// 11 point title in areas 2 to 6 points narrower than the text: it narrows by the overflow up to about 4 points of
// 104 and 89, and loses a character from about 6 and 5 points on.
// Test: tests/appkit-popup-title-rect.m (test_quirk_popup_title_tightened)
- (NSRect) drawTitle: (NSAttributedString *) title withFrame: (NSRect) titleRect inView: (NSView *) controlView {
    CGFloat width = ceil([title size].width);
    CGFloat excess = width - titleRect.size.width;

    if (excess > 0 && excess <= width * 0.04) {
        // The text is squeezed horizontally into the area (its letters and the spaces between them).
        CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
        NSRect wide = titleRect;
        NSRect result;

        wide.size.width = width;
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, titleRect.origin.x, 0);
        CGContextScaleCTM(context, titleRect.size.width / width, 1);
        CGContextTranslateCTM(context, -titleRect.origin.x, 0);
        result = [super drawTitle: title withFrame: wide inView: controlView];
        CGContextRestoreGState(context);
        return result;
    }
    return [super drawTitle: title withFrame: titleRect inView: controlView];
}

// The border and background of a pop-up button cell is its bezel (with the arrows of the styles that have them), and
// the whole cell is that and then the interior, so a subclass overriding the step is called once, before the bezel.
// Observed on macOS 26.7.3 and 10.14.4 (x86_64 and i386), probe p767.m of batch 12a in mac-probes/cristim: for a
// bordered pop-up button cell the step draws the pixels of the bezel and calls it once.
- (void) drawBorderAndBackgroundWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    [self drawBezelWithFrame: cellFrame inView: controlView];
}

- (void) drawWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    _controlView = controlView;

    if ([self isTransparent])
        return;

    [self drawBorderAndBackgroundWithFrame: cellFrame inView: controlView];
    [self drawInteriorWithFrame: cellFrame inView: controlView];
}

- (void) drawBezelWithFrame: (NSRect) frame inView: (NSView *) controlView {

    [super drawBezelWithFrame: frame inView: controlView];

    // Now draw the arrow, unless the bezel included it
    if ([self isBordered] && NS_EXTRA(NSButtonCell, self)->_bezelStyle == NSRoundedBezelStyle)
        return;
    if ([self isBordered] && NS_EXTRA(NSButtonCell, self)->_bezelStyle == NSTexturedRoundedBezelStyle) {
        if (NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition == NSPopUpNoArrow)
            return;

        // the chevrons are drawn by the style, on the bezel's artwork, for a view that is not flipped
        NSRect art = [self _aquaBezelArtworkRectForFrame: frame inView: controlView];
        CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

        CGContextSaveGState(context);
        if ([controlView isFlipped]) {
            CGContextTranslateCTM(context, 0, 2 * art.origin.y + art.size.height);
            CGContextScaleCTM(context, 1, -1);
        }
        [[controlView graphicsStyle] drawTexturedPopUpArrowsInRect: art
                                                         pullsDown: NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown
                                                           enabled: [self isEnabled]
                                                       controlSize: [self controlSize]];
        CGContextRestoreGState(context);
        return;
    }
    if (NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition != NSPopUpNoArrow) {
        NSImage *arrowImage =
                (NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition != NSPopUpNoArrow) ? [self arrowImage] : NULL;

        CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];

        CGContextSaveGState(context);
        if ([controlView isFlipped]) {
            CGContextTranslateCTM(context, 0, 2 * frame.origin.y + frame.size.height);
            CGContextScaleCTM(context, 1, -1);
        }
        BOOL drawn = [[controlView graphicsStyle] drawPopUpArrowsInRect: frame
                                                              pullsDown: NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown
                                                                enabled: [self isEnabled]
                                                            controlSize: [self controlSize]];
        CGContextRestoreGState(context);
        if (drawn || arrowImage == NULL)
            return;

        NSRect arrowFrame = [self _arrowRectForRect: frame];
        [[controlView graphicsStyle] drawPopUpArrowImage: arrowImage inRect: arrowFrame enabled: [self isEnabled]];
    }
}

// QUIRK: a pop-up button (not a pull-down) is as wide as its widest item, not as the item that is
// shown, so that the selection changing does not resize it: the widest title plus a fixed amount
// for the bezel and the arrows, rounded up. The amount depends on the control size. Not documented.
// Evidence: black-box observation on macOS 10.14.4 (tier 2) of the intrinsic width with titles of
// 156, 135 and 113 points at the three control sizes, probe mac-probes/ua5-intrinsic.m of the
// Darling research notes; 26.7.3 differs and is not followed.
// Test: tests/appkit-popup-stepper-intrinsic-size.m (test_quirk_popup_widest_item_width)
- (CGFloat) _widestItemWidthForPopUp {
    NSFont *font = [self font];
    NSDictionary *attributes = font != nil ? [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName] : nil;
    CGFloat widest = 0;

    for (NSMenuItem *item in [self itemArray]) {
        NSString *title = [item title];

        if (![item isSeparatorItem])
            widest = MAX(widest, [title sizeWithAttributes: attributes].width);
    }
    return widest;
}

- (NSSize) cellSize {
    NSSize result = [super cellSize];

    BOOL usesMenu = NS_EXTRA(NSPopUpButtonCell, self)->_usesItemFromMenu;
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown &&
        (usesMenu ? [[self itemArray] count] > 0 : [self menuItem] != nil)) {
        CGFloat extra = 32;

        if ([self controlSize] == NSSmallControlSize)
            extra = 28;
        else if ([self controlSize] == NSMiniControlSize)
            extra = 33;
        CGFloat contentWidth;
        if (usesMenu) {
            contentWidth = [self _widestItemWidthForPopUp];
        } else {
            NSMenuItem *item = [self menuItem];
            NSAttributedString *attr = [item attributedTitle];
            if (attr != nil) {
                contentWidth = [attr size].width;
            } else {
                NSFont *font = [self font];
                NSDictionary *attributes = font != nil ? [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName] : nil;
                contentWidth = [[item title] sizeWithAttributes: attributes].width;
            }
            NSImage *image = [item image];
            if (image != nil)
                contentWidth += [image size].width + 4;
        }
        CGFloat fitted = ceil(contentWidth + extra);

        result.width = MAX(result.width, fitted);
    } else if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown &&
               NS_EXTRA(NSPopUpButtonCell, self)->_arrowPosition != NSPopUpNoArrow) {
        if ([self isBordered]) {
            CGFloat left, taken;

            if (NS_EXTRA(NSButtonCell, self)->_bezelStyle == NSTexturedRoundedBezelStyle)
                texturedPopUpTitleInsets(YES, [self controlSize], &left, &taken);
            else
                popUpTitleInsets(YES, [self controlSize], &left, &taken);
            NSAttributedString *title = [self attributedTitle];
            CGFloat titleWidth = title != nil ? [title size].width : 0;
            NSImage *image = [self image];
            CGFloat imageWidth = image != nil ? [image size].width + 4 : 0;

            result.width = MAX(result.width, ceil(titleWidth + imageWidth + taken));
        } else {
            NSImage *arrowImage = [self arrowImage];
            if (arrowImage != nil) {
                CGFloat sizeFactor = 0;
                if ([self controlSize] == NSSmallControlSize)
                    sizeFactor = 1;
                else if ([self controlSize] == NSMiniControlSize)
                    sizeFactor = 2;
                result.width = ceil(result.width + [arrowImage size].width + (4 - sizeFactor) + 5.0);
            }
        }
    }

    switch ([self controlSize]) {

    case NSRegularControlSize:
    case NSControlSizeLarge:
        result.height = 22;
        break;

    case NSSmallControlSize:
        result.height = 19;
        break;

    case NSMiniControlSize:
        result.height = 15;
        break;
    }

    return result;
}

- (void) setTitle: (NSString *) title {

    if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown) {
        // Doc.s for pulls down behavior are not correct, it just sets the title
        // to the argument and doesn't affect the selection
        [super setTitle: title];
    } else {
        // A pop-up with no items gets none from its title, and an empty title adds none either: it deselects
        // unless an item has that title. Black-box observation on macOS 26.7.3 and 10.14.4.
        // Test: appkit-popup-set-title
        if ([_menu numberOfItems] == 0)
            return;

        if ([title length] > 0 && [_menu itemWithTitle: title] == nil)
            [self addItemWithTitle: title];

        [self selectItemWithTitle: title ?: @""];
    }
}

// From Cocoa doc :
// This method has no effect.
// The image displayed in a pop up button is taken from the selected menu item
// (in the case of a pop up menu) or from the first menu item (in the case of a
// pull-down menu).
- (void) setImage: (NSImage *) image {
}

- (NSImage *) image {
    return [[self _displayedItem] image];
}

- (NSCellImagePosition) imagePosition {
    // It seems Cocoa popup buttons never ignore the image - they are drawn at
    // Left position if set to None
    NSCellImagePosition imagePosition = [super imagePosition];
    return imagePosition == NSNoImage ? NSImageLeft : imagePosition;
}

- (NSInteger) tag {
    return [[self selectedItem] tag];
}

// Lets another process show the menu (see DarlingMenuPresenter.h). Returns the index of the chosen item, or NSNotFound
// for none and for an item of a submenu, which is returned separately: it is not one the button can show.
- (NSInteger) _trackWithPresenterAtScreenPoint: (NSPoint) origin
                                      cellSize: (NSSize) size
                                        inView: (NSView *) controlView
                                         event: (NSEvent *) event
                                   submenuItem: (NSMenuItem **) submenuItem
{
    BOOL pullsDown = NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown;
    NSMenu *menu = [[_menu retain] autorelease];
    NSFont *font = [[[menu _explicitFont] retain] autorelease];
    id session = _NSMenuTrackingBegin(menu);

    if (pullsDown)
        size.height = 0;
    else
        origin.y += size.height;
    if ([self font] != nil)
        [menu setFont: [self font]];
    NSMenuItem *item = [[[DarlingGetMenuPresenter() trackMenu: menu positioningItem: pullsDown ? nil : [self selectedItem]
            atScreenPoint: origin cellSize: size inView: controlView event: event
            skipFirstItem: pullsDown trackingSession: session] retain] autorelease];
    [menu setFont: font];
    _NSMenuTrackingEnd(session);

    NSInteger index = item != nil ? [menu indexOfItem: item] : -1;
    if (index >= 0)
        return index;
    *submenuItem = item;
    return NSNotFound;
}

- (BOOL) trackMouse: (NSEvent *) event
              inRect: (NSRect) cellFrame
              ofView: (NSView *) controlView
        untilMouseUp: (BOOL) flag
{
    // The menu drops from the cell's frame, which need not be the whole view (a cell in a table or matrix): a
    // pull-down's below its bottom edge, a pop-up's with the selected item over it. NSPopUpWindow is given the
    // cell's bottom left corner, whichever way up the view is.
    NSPoint origin = [controlView convertRect: cellFrame toView: nil].origin;
    origin = [[controlView window] convertBaseToScreen: origin];

    // The delegate calls are optional, and go to the menu itself, not to the copy shown for a pull-down: the
    // update (-menuNeedsUpdate: once, then the validation of the items), the tracking notification and
    // -menuWillOpen:, in the order macOS makes them; after the tracking come -menuDidClose: and the end
    // notification. The list of items does not open submenus, so a submenu's delegate is not asked: macOS
    // updates and opens a submenu of a pop-up, which is not implemented here.
    // QUIRK: a pop-up (not pull-down) button's menu is updated before NSMenuDidBeginTrackingNotification is
    // posted, a pull-down's after it. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: appkit-popupbuttoncell-menu-delegate (test_quirk_pop_up_updates_before_begin_notification)
    BOOL pullsDown = NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    if (pullsDown) {
        [center postNotificationName: NSMenuDidBeginTrackingNotification object: _menu];
        [_menu _updateWithoutSubmenus];
    } else {
        [_menu _updateWithoutSubmenus];
        [center postNotificationName: NSMenuDidBeginTrackingNotification object: _menu];
    }
    if ([[_menu delegate] respondsToSelector: @selector(menuWillOpen:)])
        [[_menu delegate] menuWillOpen: _menu];
    NSMenuItem *submenuItem = nil;
    NSPopUpWindow *window = nil;
    NSInteger itemIndex;
    if (DarlingGetMenuPresenter() != nil) {
        itemIndex = [self _trackWithPresenterAtScreenPoint: origin cellSize: cellFrame.size inView: controlView
                                                     event: event submenuItem: &submenuItem];
    } else {
        NSMenu *menu = _menu;
        if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown && [_menu numberOfItems]) {
            // Don't display the first item for pullDowns controls
            menu = [[_menu copy] autorelease];
            [menu removeItemAtIndex: 0];
        }

        window = [[NSPopUpWindow alloc]
                initWithFrame: NSMakeRect(origin.x, origin.y, cellFrame.size.width,
                                          cellFrame.size.height)];
        [window setPullsDown: NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown];
        [window setMenu: menu];
        if ([self font] != nil)
            [window setFont: [self font]];

        if (NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown)
            [window selectItemAtIndex: -1]; // No initial selection for pullsDown
        else
            [window selectItemAtIndex: _selectedIndex];

        itemIndex = [window runTrackingWithEvent: event];
        if (itemIndex != NSNotFound && pullsDown)
            itemIndex++; // the title was left out of the copy
    }
    NSInteger previous = _selectedIndex;

    if (itemIndex != NSNotFound) {
        // We can be embedded in controls other than a PopUpButton - so don't
        // assume selectItemAtIndex: is available
        if ([controlView respondsToSelector: @selector(selectItemAtIndex:)]) {
            [(id) controlView selectItemAtIndex: itemIndex];
        }
        _selectedIndex = itemIndex;
    }
    [window close]; // release when closed=YES
    if ([[_menu delegate] respondsToSelector: @selector(menuDidClose:)])
        [[_menu delegate] menuDidClose: _menu];
    [center postNotificationName: NSMenuDidEndTrackingNotification object: _menu];
    // Only once the menu is closed: the model's setter can raise.
    if (itemIndex != NSNotFound)
        [self _userChangedSelectionFrom: previous inView: controlView];
    if (submenuItem != nil)
        [[submenuItem menu] performActionForItemAtIndex: [[submenuItem menu] indexOfItem: submenuItem]];

    return itemIndex != NSNotFound;
}

// Gets the cell ready to show its menu, without showing it
// (https://developer.apple.com/documentation/appkit/nspopupbuttoncell/attachpopup(withframe:in:)).
- (void) attachPopUpWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

    [self setControlView: controlView];
    NS_EXTRA(NSPopUpButtonCell, self)->_attached = YES;
    [self setHighlighted: YES];
    [controlView setNeedsDisplayInRect: cellFrame];
    [center postNotificationName: NSPopUpButtonCellWillPopUpNotification object: self];
    if ([controlView isKindOfClass: [NSPopUpButton class]])
        [center postNotificationName: NSPopUpButtonWillPopUpNotification object: controlView];
}

- (void) dismissPopUp {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_attached)
        return;
    NS_EXTRA(NSPopUpButtonCell, self)->_attached = NO;
    [_menu cancelTrackingWithoutAnimation];
    [self setHighlighted: NO];
    [[self controlView] setNeedsDisplay: YES];
}

// Shows the menu of a cell that need not belong to a control, tracks it, and sends the action of the chosen item, else
// the cell's.
- (void) performClickWithFrame: (NSRect) cellFrame inView: (NSView *) controlView {
    if (!NS_EXTRA(NSPopUpButtonCell, self)->_attached)
        [self attachPopUpWithFrame: cellFrame inView: controlView];

    NSMenu *menu = [[_menu retain] autorelease];
    BOOL pullsDown = NS_EXTRA(NSPopUpButtonCell, self)->_pullsDown;
    // The first item of a pull-down is its title.
    NSMenuItem *title = pullsDown && [menu numberOfItems] > 0 ? [[[menu itemAtIndex: 0] retain] autorelease] : nil;
    BOOL titleHidden = [title isHidden];
    NSFont *font = [[[menu _explicitFont] retain] autorelease];
    CGFloat minimumWidth = [menu minimumWidth];
    NSRect frame = [controlView convertRect: cellFrame toView: nil];

    frame.origin = [[controlView window] convertBaseToScreen: frame.origin];
    [title setHidden: YES];
    if ([self font] != nil)
        [menu setFont: [self font]];
    [menu setMinimumWidth: MAX(minimumWidth, NSWidth(frame))];

    [[self retain] autorelease];
    NSMenuItem *chosen = [menu _trackPositioningItem: pullsDown ? nil : [self selectedItem]
                                           atScreenPoint: NSMakePoint(NSMinX(frame), pullsDown ? NSMinY(frame) : NSMaxY(frame))
                                              cellHeight: pullsDown ? 0 : NSHeight(frame)
                                                  inView: controlView];

    [menu setMinimumWidth: minimumWidth];
    [menu setFont: font];
    [title setHidden: titleHidden];
    [self dismissPopUp];
    if (chosen == nil)
        return;

    if ([menu indexOfItem: chosen] >= 0) {
        NSInteger previous = _selectedIndex;

        // The button of this cell selects, to redraw and to invalidate its size. For any other control view
        // the cell's own selection follows the choice.
        if ([controlView respondsToSelector: @selector(selectItemAtIndex:)] &&
            [controlView respondsToSelector: @selector(cell)] && [(NSControl *) controlView cell] == self)
            [(id) controlView selectItemAtIndex: [menu indexOfItem: chosen]];
        else
            [self selectItem: chosen];
        [self _userChangedSelectionFrom: previous inView: controlView];
    }
    if ([chosen action] != NULL)
        [NSApp sendAction: [chosen action] to: [chosen target] ?: [self target] from: chosen];
    else
        [NSApp sendAction: [self action] to: [self target] from: controlView];
}

// Bindings held by this cell are written only for the button that shows it.
// Limitation: macOS 26 also writes them when the cell is shown in another view, or is in no control (hosted run
// 53110315322).
- (void) _userChangedSelectionFrom: (NSInteger) previous inView: (NSView *) view {
    if (_selectedIndex != previous && [view isKindOfClass: [NSPopUpButton class]] && [(NSControl *) view cell] == self)
        [(NSPopUpButton *) view _writeCellHeldSelectionBindings];
}

- (void) moveUp: sender {
    NSInteger index = [self indexOfSelectedItem];

    if (index > 0) {
        [self selectItemAtIndex: index - 1];
        [self _userChangedSelectionFrom: index inView: [self controlView]];
    }
}

- (void) moveDown: sender {
    NSInteger index = [self indexOfSelectedItem];

    if (index < [self numberOfItems] - 1) {
        [self selectItemAtIndex: index + 1];
        [self _userChangedSelectionFrom: index inView: [self controlView]];
    }
}

/* That's the action the menu items are connected to in nibs */
- (void) _popUpItemAction: (id) sender {
    NSInteger itemIndex = [_menu indexOfItem: sender];
    if (itemIndex >= 0) {
        NSInteger previous = _selectedIndex;

        [self selectItemAtIndex: itemIndex];
        [self _userChangedSelectionFrom: previous inView: _controlView];
    }
    [NSApp sendAction: [self action] to: [self target] from: _controlView];
}

- (void) setControlView: (NSView *) view {
    [super setControlView: view];

    // Is this hacky? We need to a way to sync the title after _menu is fully initialized
    if (NS_EXTRA(NSPopUpButtonCell, self)->_syncTitleNeeded) {
        [self synchronizeTitleAndSelectedItem];
        NS_EXTRA(NSPopUpButtonCell, self)->_syncTitleNeeded = NO;

    }
}

- (id) delegate {
    return objc_loadWeak(&NS_EXTRA(NSPopUpButtonCell, self)->_delegate);
}

- (void) setDelegate: (id) delegate {
    objc_storeWeak(&NS_EXTRA(NSPopUpButtonCell, self)->_delegate, delegate);
}

// Not in the public NSPopUpButtonCell documentation (GUESS: stored BOOL flag defaulting to NO).
// SwiftUI's AppKitPopUpAdaptor sets it when creating a popup button cell (for example in Settings).
- (BOOL) matchMenuItemImageSizeToPopUp {
    return NS_EXTRA(NSPopUpButtonCell, self)->_matchMenuItemImageSizeToPopUp;
}

- (void) setMatchMenuItemImageSizeToPopUp: (BOOL) flag {
    NS_EXTRA(NSPopUpButtonCell, self)->_matchMenuItemImageSizeToPopUp = flag ? YES : NO;
}

@end
