/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import <AppKit/NSEvent.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>

@class NSAppearance, NSFont, NSView;

// The appearance a menu is drawn in: the nearest menu up the supermenu chain that has one set, else the
// application's (see the NSAppearanceCustomization documentation).
NSAppearance *_NSMenuDrawingAppearance(NSMenu *menu);

// Posted by a menu when -setTitle: changes its title, for the menu bar, which shows the title of an item's submenu.
extern NSString *const _NSMenuDidChangeTitleNotification;

// The item a view was last set as the view of, or shown as the view of; nil for any other view.
NSMenuItem *_NSMenuItemOfView(NSView *view);
void _NSMenuItemSetViewOwner(NSView *view, NSMenuItem *item);

@interface NSMenu (Private)

// Asks for padding at one edge of the menu. Menus have no edge padding
// here, so it does nothing.
- (void) _setHasPadding: (BOOL) hasPadding onEdge: (NSInteger) edge;

// The items the menu shows: those that are not hidden, with each alternate
// (-[NSMenuItem isAlternate]) folded into the item right before it when the
// two have the same key equivalent, letter case aside. Of each such group only
// one item is shown: the one for the modifier keys held in `flags`, else the
// first.
- (NSArray *) _shownItemsWithModifierFlags: (NSEventModifierFlags) flags;
// The items that take turns in a row: those with alternates, and the alternates. Hidden ones are left out.
- (NSArray *) _itemsWithAlternates;

// The font set with -setFont:, or nil while the menu has none and its items are drawn in the default menu font
// (the getter answers with the menu font of the default size then).
- (NSFont *) _explicitFont;

// The delegate's -menuNeedsUpdate: for this menu, then the validation of its own items (not of its submenus'
// items, which are brought up to date when they are shown): what happens to a menu that is about to be shown.
- (void) _updateWithoutSubmenus;

// Shows the menu and tracks it: what -popUpMenuPositioningItem:atLocation:inView: does, but the chosen item is returned
// and its action is not sent. A `cellHeight` above 0 is for the menu of a pop-up cell with its top left corner at the
// point: the item (the first one for nil) lies over the middle of the cell, and is highlighted until the pointer moves.
- (NSMenuItem *) _trackPositioningItem: (NSMenuItem *) item
                         atScreenPoint: (NSPoint) screenPoint
                            cellHeight: (CGFloat) cellHeight
                                inView: (NSView *) view;

// The view the menu is being presented from while a pop-up presentation is active: the view of
// +popUpContextMenu:withEvent:forView: or of -popUpMenuPositioningItem:atLocation:inView:. nil when the menu is not
// being presented, when it was presented without a view, and for a menu bar menu.
- (NSView *) _presentingView;

@end

@interface NSMenuItem (Private)

// Set by the menu view that tracks the item.
- (void) _setHighlighted: (BOOL) highlighted;

// Sent by SwiftUI to its NSMenuItem subclass while it sizes a Picker pop-up. GUESS (not confirmed on a Mac): marks the
// item as an alternate even when its key equivalent modifiers differ from those of the item it alternates with.
// The flag is stored (NO until set); menus here do not swap alternates by modifiers, so nothing reads it.
- (BOOL) _isAlternateDespiteNonmatchingModifiers;
- (void) _setIsAlternateDespiteNonmatchingModifiers: (BOOL) flag;

@end

@interface NSMenu (MenuTrackingState)
- (NSRect) _confinementRectOnScreen: (NSScreen *) screen;
- (void) _setTrackingHighlight: (NSMenuItem *) item;
- (void) _setAttachedMenu: (NSMenu *) menu;
@end

@interface NSMenuItem (MenuDrawingState)
- (NSString *) _menuSubtitle;
// The shortcut the user has chosen, or nil.
- (NSString *) _userKeyEquivalentWithModifierMask: (NSUInteger *) mask;
// The image, or what stands for the color of an item in a palette.
- (NSImage *) _menuImage;
- (void) _setPaletteColor: (NSColor *) color templateImage: (NSImage *) image;
- (void) _copyPaletteColorFrom: (NSMenuItem *) item;
@end
