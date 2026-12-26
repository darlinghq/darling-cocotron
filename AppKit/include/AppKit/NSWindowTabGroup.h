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

#import <Foundation/NSObject.h>
#import <Foundation/NSLegacyIvarLayout.h>
#import <AppKit/NSWindow.h>

NS_ASSUME_NONNULL_BEGIN

// The windows shown as tabs of one window (macOS 10.13): an ordered list and
// the selected one. windows and selectedWindow are key-value observing
// compliant. Only the selected window of a shown group is on screen. With two or
// more windows each of them has a tab bar, and tabBarVisible is YES; a window
// alone has one while -toggleTabBar: has it shown.
@interface NSWindowTabGroup : NSObject {
    NS_EXTRA_IVARS_BEGIN(NSWindowTabGroup)
    // Neither is retained: every member window holds its group.
    NSMutableArray<NSWindow *> *_windows;
    NSWindow *_selectedWindow;
    NSWindowTabbingIdentifier _identifier;
    BOOL _overviewVisible;
    BOOL _shownAlone;
    NS_EXTRA_IVARS_END(NSWindowTabGroup)
}

@property(readonly, copy) NSWindowTabbingIdentifier identifier;
@property(readonly, copy) NSArray<NSWindow *> *windows;
@property(getter=isOverviewVisible) BOOL overviewVisible;
@property(readonly, getter=isTabBarVisible) BOOL tabBarVisible;
@property(nullable, assign) NSWindow *selectedWindow;

- (void) addWindow: (NSWindow *) window;
- (void) insertWindow: (NSWindow *) window atIndex: (NSInteger) index;
- (void) removeWindow: (NSWindow *) window;

@end

NS_ASSUME_NONNULL_END
