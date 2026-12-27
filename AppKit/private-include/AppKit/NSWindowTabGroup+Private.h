/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

#import <AppKit/NSWindowTab.h>
#import <AppKit/NSWindowTabGroup.h>

@interface NSWindowTabGroup (Private)

// A group for one window, named by the window's tabbing identifier. Windows
// retain their group; the group does not retain its windows.
- (instancetype) _initWithWindow: (NSWindow *) window;

// Called by the window as it goes away: it leaves the group. When it was the
// selected tab on screen, the next one takes its place there.
- (void) _windowWillDeallocate: (NSWindow *) window;

- (NSUInteger) _windowCount;

// Shows or hides the bar of a group of one window.
- (void) _toggleShownAlone;

// Gives every member the tab bar the group now calls for, and redraws it.
- (void) _layoutTabBars;
// For a title change, which may come from a member's -dealloc: retains no window.
- (void) _redrawTabBars;

// Takes the window out and shows the next tab if it was the selected one. With
// leaves, it gets a group of its own.
- (void) _removeWindowFromList: (NSWindow *) window givingItAGroup: (BOOL) leaves;

// Only the selected tab of a shown group is on screen; -isVisible of the others
// is left as it was. previous is the tab selected before the change, if any.
// With restack, the selected tab takes previous's place in the window order.
- (void) _showSelectedWindowInPlaceOf: (NSWindow *) previous restack: (BOOL) restack;

// Selects another tab of the group, notifying as -setSelectedWindow: does.
- (void) _selectWindow: (NSWindow *) window restack: (BOOL) restack;

@end

@interface NSWindowTab (Private)
// The window owns its tab, which does not retain it.
- (instancetype) _initWithWindow: (NSWindow *) window;
- (void) _windowWillDeallocate;
@end

@interface NSWindow (NSWindowTabGroupPrivate)

// Makes the group the window's own, retaining it and releasing the old one.
// Only the group calls this, as the window joins or leaves it.
- (void) _setTabGroup: (NSWindowTabGroup *) group;

// The group the window holds now, nil when none was made yet (-tabGroup makes one).
- (NSWindowTabGroup *) _tabGroupIfMade;

// What the tab bar takes from the window: zero when its group shows none.
- (CGFloat) _tabBarHeight;

// Adds, redraws or removes the window's tab bar.
- (void) _layoutTabBar;
- (void) _redrawTabBar;

// Places the attached sheet on the window and orders it front.
- (void) _setSheetOriginAndFront;

// Whether another tab of the window's group is the selected one.
- (BOOL) _isUnselectedTab;

// Selects another tab of the group and hands it the keyboard if this window has it.
- (void) _switchToTab: (NSWindow *) target;

// The shortcuts that switch tabs without a menu item; NO if event is none of them.
- (BOOL) _performTabKeyEquivalent: (NSEvent *) event;

// Takes the window off the screen without ordering it out.
- (void) _hideTab;

// Puts a visible window that is off the screen back on it.
- (void) _unhideTab;

// Shows this newly selected tab where previous was.
- (void) _showAsTabInPlaceOf: (NSWindow *) previous restack: (BOOL) restack;

// Becomes key or main if other, a tab leaving the screen, is.
- (void) _takeKeyAndMainFrom: (NSWindow *) other;

// Puts the window at the place in the window order of the window numbered
// number, which mapped says is on the screen and about to leave it.
- (void) _takeScreenPlaceOfWindowNumber: (NSInteger) number mapped: (BOOL) mapped;

// Whether the platform window is on the screen.
- (BOOL) _isMapped;

// Whether showing the window only swaps one tab of its group for another.
- (BOOL) _takesPlaceOfShownTab;

@end
