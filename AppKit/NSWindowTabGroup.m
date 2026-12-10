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
#import <CoreFoundation/CFArray.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>

@interface NSWindowTabGroup ()
- (void) _removeWindowFromList: (NSWindow *) window;
- (NSWindow *) _neighbourOfWindowAtIndex: (NSUInteger) index;
- (BOOL) _hasVisibleWindow;
- (void) _showSelectedWindowIfGroupWasVisible: (BOOL) groupWasVisible;
@end

@implementation NSWindowTabGroup

// windows and selectedWindow notify by hand around each change, so that a
// change that touches both is not announced twice.
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    if ([key isEqualToString: @"windows"] || [key isEqualToString: @"selectedWindow"])
        return NO;
    return [super automaticallyNotifiesObserversForKey: key];
}

- (instancetype) _initWithWindow: (NSWindow *) window {
    if ((self = [super init]) != nil) {
        // Not retaining: every window holds its group, so retaining the
        // windows here would keep them alive forever.
        _windows = (NSMutableArray *) CFArrayCreateMutable(NULL, 0, NULL);
        [_windows addObject: window];
        _selectedWindow = window;
        _identifier = [[window tabbingIdentifier] copy];
    }
    return self;
}

- (void) dealloc {
    [_windows release];
    [_identifier release];
    [super dealloc];
}

- (NSWindowTabbingIdentifier) identifier {
    return _identifier;
}

- (NSArray<NSWindow *> *) windows {
    return [NSArray arrayWithArray: _windows];
}

- (BOOL) isOverviewVisible {
    return _overviewVisible;
}

// There is no tab overview to show; the value is kept for callers to read.
- (void) setOverviewVisible: (BOOL) visible {
    _overviewVisible = visible;
}

- (BOOL) isTabBarVisible {
    return NO;
}

- (NSWindow *) selectedWindow {
    return _selectedWindow;
}

- (void) setSelectedWindow: (NSWindow *) window {
    if (window == _selectedWindow || [_windows indexOfObjectIdenticalTo: window] == NSNotFound)
        return;

    BOOL groupVisible = [self _hasVisibleWindow];

    [self willChangeValueForKey: @"selectedWindow"];
    _selectedWindow = window;
    [self didChangeValueForKey: @"selectedWindow"];
    [self _showSelectedWindowIfGroupWasVisible: groupVisible];
}

- (void) addWindow: (NSWindow *) window {
    NSUInteger count = [_windows count];

    // GUESS: adding a window the group already holds moves it to the end.
    if ([_windows indexOfObjectIdenticalTo: window] != NSNotFound)
        count--;
    [self insertWindow: window atIndex: count];
}

- (void) insertWindow: (NSWindow *) window atIndex: (NSInteger) index {
    if (window == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[NSWindowTabGroup insertWindow:atIndex:]: nil window"];

    NSUInteger current = [_windows indexOfObjectIdenticalTo: window];
    NSUInteger limit = [_windows count] - (current != NSNotFound ? 1 : 0);

    // GUESS: for a window the group already holds, the index counts the list without it.
    if (index < 0 || (NSUInteger) index > limit)
        [NSException raise: NSRangeException format: @"-[NSWindowTabGroup insertWindow:atIndex:]: index %ld out of range", (long) index];

    BOOL groupVisible = [self _hasVisibleWindow] || [window isVisible];

    if (current == NSNotFound) {
        [[window tabGroup] _removeWindowFromList: window];
        // The old group's observers may have changed this group meanwhile.
        current = [_windows indexOfObjectIdenticalTo: window];
        limit = [_windows count] - (current != NSNotFound ? 1 : 0);
        if ((NSUInteger) index > limit)
            index = limit;
    }

    BOOL selects = (_selectedWindow == nil);

    [self willChangeValueForKey: @"windows"];
    if (selects)
        [self willChangeValueForKey: @"selectedWindow"];
    if (current != NSNotFound)
        [_windows removeObjectAtIndex: current];
    [_windows insertObject: window atIndex: index];
    if (selects)
        _selectedWindow = window;
    [window _setTabGroup: self];
    if (selects)
        [self didChangeValueForKey: @"selectedWindow"];
    [self didChangeValueForKey: @"windows"];
    [self _showSelectedWindowIfGroupWasVisible: groupVisible];
}

- (void) removeWindow: (NSWindow *) window {
    if ([_windows indexOfObjectIdenticalTo: window] == NSNotFound)
        return;

    // The window's reference to this group is its last one in some cases.
    [[self retain] autorelease];
    [self _removeWindowFromList: window];

    NSWindowTabGroup *own = [[NSWindowTabGroup alloc] _initWithWindow: window];
    [window _setTabGroup: own];
    [own release];
}

// The window is being destroyed: it leaves without key-value observing
// notifications (an observer asking for the old value would retain it) and
// without touching the window system, and is never passed to anything that retains it.
// Known gap: observers of windows and selectedWindow are not told. Closing a
// window, which notifies, is the supported way to leave a group.
- (void) _windowWillDeallocate: (NSWindow *) window {
    NSUInteger index = [_windows indexOfObjectIdenticalTo: window];

    if (index == NSNotFound)
        return;
    if (_selectedWindow == window)
        _selectedWindow = [self _neighbourOfWindowAtIndex: index];
    [_windows removeObjectAtIndex: index];
}

// GUESS: the neighbour of a tab is the one that takes its place, else the one before it.
- (NSWindow *) _neighbourOfWindowAtIndex: (NSUInteger) index {
    NSUInteger count = [_windows count];

    if (count < 2)
        return nil;
    return [_windows objectAtIndex: index + 1 < count ? index + 1 : index - 1];
}

// Takes the window out of the list and, when it was the selected one, selects its neighbour.
- (void) _removeWindowFromList: (NSWindow *) window {
    NSUInteger index = [_windows indexOfObjectIdenticalTo: window];

    if (index == NSNotFound)
        return;

    BOOL groupVisible = [self _hasVisibleWindow];
    BOOL wasSelected = (_selectedWindow == window);
    NSWindow *neighbour = wasSelected ? [self _neighbourOfWindowAtIndex: index] : nil;

    [self willChangeValueForKey: @"windows"];
    if (wasSelected)
        [self willChangeValueForKey: @"selectedWindow"];
    [_windows removeObjectAtIndex: index];
    if (wasSelected) {
        _selectedWindow = neighbour;
        [self didChangeValueForKey: @"selectedWindow"];
    }
    [self didChangeValueForKey: @"windows"];
    [self _showSelectedWindowIfGroupWasVisible: groupVisible];
}

- (BOOL) _hasVisibleWindow {
    for (NSWindow *window in [NSArray arrayWithArray: _windows]) {
        if ([window isVisible])
            return YES;
    }
    return NO;
}

// The one place a tab group touches window visibility: of a group only the
// selected window is shown, and it is shown when the group was. A group left
// with one window shows that window. GUESS: the documentation says nothing
// about visibility; this matches the observed behaviour of tabbed windows,
// where the remaining tab stays on screen when another tab leaves or closes.
- (void) _showSelectedWindowIfGroupWasVisible: (BOOL) groupWasVisible {
    if ([_windows count] == 0)
        return;
    for (NSWindow *window in [NSArray arrayWithArray: _windows]) {
        if (window != _selectedWindow && [window isVisible])
            [window orderOut: nil];
    }
    if (groupWasVisible && ![_selectedWindow isVisible])
        [_selectedWindow orderFront: nil];
}

@end
