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

#import <AppKit/NSView.h>

@class NSWindow;

// The tab bar of one window: the tabs of its group, the selected one lighter.
// The tab under the pointer has a close button. A plus button follows the tabs when a new tab can be made.
// The group is read from the window each time, so none is held here.
@interface _NSWindowTabStripView : NSView {
    // Only compared with a member of the group, never messaged.
    NSWindow *_pressedClose;
    // Decided before drawing, not in it: it runs application code and moves the tabs.
    BOOL _showsPlus;
    BOOL _pressedPlus;
    // By the rectangle of the tab.
    NSDictionary *_toolTips;
    // The point, not the tab under it, so that it stays right as tabs and the bar move.
    NSPoint _pointer;
    BOOL _pointerInside;
}
- (void) _tabsDidChange;
- (void) _titlesDidChange;
- (void) _forgetPointer;
@end
