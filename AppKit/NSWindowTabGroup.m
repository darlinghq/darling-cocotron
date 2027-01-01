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

#import <AppKit/NSWindowTabGroup.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>
#import <Foundation/NSLegacyIvarAccess.h>

@implementation NSWindowTabGroup

- (instancetype) _initWithWindow: (NSWindow *) window {
    if ((self = [super init]) != nil) {
        NS_EXTRA(NSWindowTabGroup, self)->_window = window;
        NS_EXTRA(NSWindowTabGroup, self)->_identifier = [[window tabbingIdentifier] copy];
    }
    return self;
}

- (void) dealloc {
    [NS_EXTRA(NSWindowTabGroup, self)->_identifier release];
    NS_EXTRA_FREE(NSWindowTabGroup, self);
    [super dealloc];
}

- (void) _windowWillDeallocate {
    NS_EXTRA(NSWindowTabGroup, self)->_window = nil;
}

- (NSWindowTabbingIdentifier) identifier {
    return NS_EXTRA(NSWindowTabGroup, self)->_identifier;
}

- (NSArray<NSWindow *> *) windows {
    return NS_EXTRA(NSWindowTabGroup, self)->_window != nil ? [NSArray arrayWithObject: NS_EXTRA(NSWindowTabGroup, self)->_window] : [NSArray array];
}

- (BOOL) isOverviewVisible {
    return NS_EXTRA(NSWindowTabGroup, self)->_overviewVisible;
}

// There is no tab overview to show; the value is kept for callers to read.
- (void) setOverviewVisible: (BOOL) visible {
    NS_EXTRA(NSWindowTabGroup, self)->_overviewVisible = visible;
}

- (BOOL) isTabBarVisible {
    return NO;
}

- (NSWindow *) selectedWindow {
    return NS_EXTRA(NSWindowTabGroup, self)->_window;
}

// The group's only window is always the selected one.
- (void) setSelectedWindow: (NSWindow *) window {
}

- (void) addWindow: (NSWindow *) window {
}

- (void) insertWindow: (NSWindow *) window atIndex: (NSInteger) index {
}

- (void) removeWindow: (NSWindow *) window {
}

@end
