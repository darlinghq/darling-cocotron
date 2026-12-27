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

#import <AppKit/NSWindow-Private.h>
#import <AppKit/NSWindowTabGroup.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import <CoreFoundation/CFArray.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Foundation/NSLegacyIvarAccess.h>

@interface NSWindowTabGroup ()
- (NSWindow *) _neighbourOfWindowAtIndex: (NSUInteger) index;
- (BOOL) _hasWindow: (NSWindow *) window;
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
        NS_EXTRA(NSWindowTabGroup, self)->_windows = (NSMutableArray *) CFArrayCreateMutable(NULL, 0, NULL);
        [NS_EXTRA(NSWindowTabGroup, self)->_windows addObject: window];
        NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow = window;
        NS_EXTRA(NSWindowTabGroup, self)->_identifier = [[window tabbingIdentifier] copy];
    }
    return self;
}

- (void) dealloc {
    [NS_EXTRA(NSWindowTabGroup, self)->_windows release];
    [NS_EXTRA(NSWindowTabGroup, self)->_identifier release];
    NS_EXTRA_FREE(NSWindowTabGroup, self);
    [super dealloc];
}

- (NSWindowTabbingIdentifier) identifier {
    return NS_EXTRA(NSWindowTabGroup, self)->_identifier;
}

- (NSArray<NSWindow *> *) windows {
    return [NSArray arrayWithArray: NS_EXTRA(NSWindowTabGroup, self)->_windows];
}

- (BOOL) isOverviewVisible {
    return NS_EXTRA(NSWindowTabGroup, self)->_overviewVisible;
}

- (NSUInteger) _windowCount {
    return [NS_EXTRA(NSWindowTabGroup, self)->_windows count];
}

- (void) _showSelectedWindowInPlaceOf: (NSWindow *) previous restack: (BOOL) restack {
    NSWindow *selected = [[NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow retain] autorelease];

    [[self retain] autorelease];
    [[previous retain] autorelease];
    // A group none of whose tabs was on screen stays that way.
    if (selected != previous && [previous isVisible])
        [selected _showAsTabInPlaceOf: previous restack: restack];
    // A group that was empty: the window it takes may have been a hidden tab.
    if (previous == nil && [selected isVisible])
        [selected _unhideTab];
    // That ran application code, which may have selected yet another tab.
    if (![NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow isVisible])
        return;
    for (NSWindow *window in [self windows]) {
        if (window == NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow)
            continue;
        // A key window added as a tab that is not selected hands this on.
        [NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow _takeKeyAndMainFrom: window];
        // That may run application code, which may have moved the window elsewhere.
        if (window != NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow && [self _hasWindow: window])
            [window _hideTab];
    }
    // After the others, as macOS 15.8.3 reports the tab leaving first.
    [NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow _updateOcclusionState];
}

// Laying a window out runs application code, so the walk is over a copy and
// skips a window that has left the group meanwhile.
- (void) _layoutTabBars {
    [[self retain] autorelease];
    for (NSWindow *window in [self windows]) {
        if ([self _hasWindow: window])
            [window _layoutTabBar];
    }
}

- (void) _redrawTabBars {
    [[self retain] autorelease];
    CFArrayRef windows = (CFArrayRef) NS_EXTRA(NSWindowTabGroup, self)->_windows;

    for (CFIndex i = 0; i < CFArrayGetCount(windows); i++)
        [(NSWindow *) CFArrayGetValueAtIndex(windows, i) _redrawTabBar];
}

// There is no tab overview to show; the value is kept for callers to read.
- (void) setOverviewVisible: (BOOL) visible {
    NS_EXTRA(NSWindowTabGroup, self)->_overviewVisible = visible;
}

// YES while the group holds two or more windows. Evidence: black-box
// observation on macOS 26.1 (tier 2), tabs-04-group-api-out.txt:10 and :103.
// Also for a window alone whose bar was toggled on (macOS 15.8.3).
- (BOOL) isTabBarVisible {
    NSUInteger count = [self _windowCount];

    return count > 1 || (count == 1 && NS_EXTRA(NSWindowTabGroup, self)->_shownAlone);
}

- (void) _toggleShownAlone {
    NS_EXTRA(NSWindowTabGroup, self)->_shownAlone = !NS_EXTRA(NSWindowTabGroup, self)->_shownAlone;
    [self _layoutTabBars];
}

- (NSWindow *) selectedWindow {
    return NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow;
}

// Evidence: black-box observation on macOS 26.1 (tier 2), tabs-04-group-api-out.txt.
// Selecting another window of the group notifies twice, as two nested pairs
// (:45-48); selecting the selected window or nil changes nothing and notifies
// once (:52, :305-306); a window outside the group raises (:286). Divergence:
// macOS sends the prior notification before it raises (:285); this raises first.
- (void) setSelectedWindow: (NSWindow *) window {
    if (window == nil || window == NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow) {
        [self willChangeValueForKey: @"selectedWindow"];
        [self didChangeValueForKey: @"selectedWindow"];
        return;
    }
    if ([NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window] == NSNotFound)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[NSWindowTabGroup setSelectedWindow:]: the window is not in the group"];

    [self _selectWindow: window restack: YES];
}

- (void) _selectWindow: (NSWindow *) window restack: (BOOL) restack {
    NSWindow *previous = [[NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow retain] autorelease];

    [self willChangeValueForKey: @"selectedWindow"];
    [self willChangeValueForKey: @"selectedWindow"];
    NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow = window;
    [self didChangeValueForKey: @"selectedWindow"];
    [self didChangeValueForKey: @"selectedWindow"];
    [self _layoutTabBars];
    [self _showSelectedWindowInPlaceOf: previous restack: restack];
}

// A member goes to the end (tabs-04-group-api-out.txt:23-28).
- (void) addWindow: (NSWindow *) window {
    [self insertWindow: window atIndex: [NS_EXTRA(NSWindowTabGroup, self)->_windows count]];
}

// Evidence: black-box observation on macOS 26.1 (tier 2), tabs-04-group-api-out.txt
// unless noted. An index outside 0...count raises NSInternalInconsistencyException
// and changes nothing (:151, :170, :189, :266); the count includes a member being
// moved (:342-347). A member is moved: the index is the position it ends up at,
// at most count-1 (:29-34, :35-40). nil raises NSInvalidArgumentException (:209);
// macOS leaves the group half-changed there, this raises before any change.
// The selection stays on its window when a new window is inserted
// (tabs-02-add-out.txt:7-10) and an empty group selects it (tabs-04:122-125); a
// move keeps the selected position, so another window may become selected
// (tabs-03-twice-out.txt:35-41, :44-47, :62-65; tabs-04:23-34). None of these
// selection changes sends a selectedWindow notification (tabs-04:23-34, :122-125).
- (void) insertWindow: (NSWindow *) window atIndex: (NSInteger) index {
    if (window == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[NSWindowTabGroup insertWindow:atIndex:]: nil window"];
    if (index < 0 || (NSUInteger) index > [NS_EXTRA(NSWindowTabGroup, self)->_windows count])
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[NSWindowTabGroup insertWindow:atIndex:]: index %ld out of range", (long) index];

    if ([NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window] == NSNotFound)
        [[window _tabGroupIfMade] _removeWindowFromList: window givingItAGroup: NO];

    [self willChangeValueForKey: @"windows"];
    // Observers of either group may have changed both meanwhile. One that gave
    // the window to another group wins, so that it is never in two lists.
    if ([window _tabGroupIfMade] != self && [[window _tabGroupIfMade] _hasWindow: window]) {
        [self didChangeValueForKey: @"windows"];
        return;
    }

    NSUInteger current = [NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window];

    if ((NSUInteger) index > [NS_EXTRA(NSWindowTabGroup, self)->_windows count])
        index = [NS_EXTRA(NSWindowTabGroup, self)->_windows count];

    BOOL moves = (current != NSNotFound);
    NSUInteger selectedIndex = [NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow];

    if (moves && (NSUInteger) index > [NS_EXTRA(NSWindowTabGroup, self)->_windows count] - 1)
        index = [NS_EXTRA(NSWindowTabGroup, self)->_windows count] - 1;

    if (moves)
        [NS_EXTRA(NSWindowTabGroup, self)->_windows removeObjectAtIndex: current];
    [NS_EXTRA(NSWindowTabGroup, self)->_windows insertObject: window atIndex: index];
    // A new tab ends what was toggled: back at one window the bar is gone.
    if (!moves)
        NS_EXTRA(NSWindowTabGroup, self)->_shownAlone = NO;

    NSWindow *previous = [[NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow retain] autorelease];
    NSWindow *selected = previous;

    if (NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow == nil)
        selected = window;
    else if (moves)
        selected = [NS_EXTRA(NSWindowTabGroup, self)->_windows objectAtIndex: selectedIndex];
    NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow = selected;
    [window _setTabGroup: self];
    [self didChangeValueForKey: @"windows"];
    // All tabs share one frame. Measured on macOS 15.8.3 for a tab added through
    // -addTabbedWindow:ordered:, which takes the receiver's.
    if (!moves && [self _hasWindow: window] && window != NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow)
        [window setFrame: [NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow frame] display: YES];
    [self _layoutTabBars];
    [self _showSelectedWindowInPlaceOf: previous restack: YES];
}

// Evidence: black-box observation on macOS 26.1 (tier 2), tabs-04-group-api-out.txt.
// nil is ignored (:324-325); a window outside the group raises
// NSInternalInconsistencyException (:62).
- (void) removeWindow: (NSWindow *) window {
    if (window == nil)
        return;
    if ([NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window] == NSNotFound)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[NSWindowTabGroup removeWindow:]: the window is not in the group"];

    // Laying the window out runs application code, which may release it.
    [[window retain] autorelease];

    BOOL wasSelected = (NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow == window);

    [self _removeWindowFromList: window givingItAGroup: YES];
    // A tab that was visible but off the screen comes back, as a window alone.
    // An observer may have made it a tab of another group that is not selected.
    if (!wasSelected && [window isVisible] && ![window _isUnselectedTab])
        [window _unhideTab];
}

// The window is being destroyed: it leaves without key-value observing
// notifications (an observer asking for the old value would retain it) and is
// never passed to anything that retains it.
// Known gap: observers of windows and selectedWindow are not told. Closing a
// window, which notifies, is the supported way to leave a group.
- (void) _windowWillDeallocate: (NSWindow *) window {
    NSUInteger index = [NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window];

    if (index == NSNotFound)
        return;
    BOOL wasSelected = (NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow == window);

    if (wasSelected)
        NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow = [self _neighbourOfWindowAtIndex: index];
    [NS_EXTRA(NSWindowTabGroup, self)->_windows removeObjectAtIndex: index];
    NSWindow *next = [[NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow retain] autorelease];

    // A visible tab released without being closed leaves its place to the next.
    // Without a next one nothing is asked of the half destroyed window.
    if (wasSelected && next != nil && [window isVisible]) {
        [next setFrame: [window frame] display: YES];
        [next _takeScreenPlaceOfWindowNumber: [window windowNumber] mapped: [window _isMapped]];
        [next _updateOcclusionState];
    }
    // The dying window is off the list, so it is not laid out.
    [self _layoutTabBars];
}

- (BOOL) _hasWindow: (NSWindow *) window {
    return [NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window] != NSNotFound;
}

// Removing the selected window selects the one that takes its index, else the
// last: [A,B,D,C,E] without D selects C, without E selects C, [A,B,C] without A
// selects B (tabs-04-group-api-out.txt:65-97).
- (NSWindow *) _neighbourOfWindowAtIndex: (NSUInteger) index {
    NSUInteger count = [NS_EXTRA(NSWindowTabGroup, self)->_windows count];

    if (count < 2)
        return nil;
    return [NS_EXTRA(NSWindowTabGroup, self)->_windows objectAtIndex: index + 1 < count ? index + 1 : index - 1];
}

// Takes the window out of the list. The notifications nest as on macOS: windows,
// then selectedWindow, then the window's tabGroup (tabs-04-group-api-out.txt:69-74).
// A window that leaves for good gets a group of its own. macOS makes that group
// on first use (:104-114, the tabGroup change reads nil); Darling makes it here.
- (void) _removeWindowFromList: (NSWindow *) window givingItAGroup: (BOOL) leaves {
    NSUInteger index = [NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window];

    if (index == NSNotFound)
        return;

    // The window's reference to this group is its last one in some cases.
    [[self retain] autorelease];

    BOOL wasSelected = (NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow == window);
    NSWindow *neighbour = wasSelected ? [self _neighbourOfWindowAtIndex: index] : nil;

    // Removing the last window leaves no selection and sends no selectedWindow
    // notification (tabs-04:116-121).
    BOOL notifies = (neighbour != nil);

    [self willChangeValueForKey: @"windows"];
    if (notifies)
        [self willChangeValueForKey: @"selectedWindow"];
    // Observers heard of the change first and may have made it themselves.
    index = [NS_EXTRA(NSWindowTabGroup, self)->_windows indexOfObjectIdenticalTo: window];
    if (index == NSNotFound) {
        if (notifies)
            [self didChangeValueForKey: @"selectedWindow"];
        [self didChangeValueForKey: @"windows"];
        return;
    }
    wasSelected = (NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow == window);
    neighbour = wasSelected ? [self _neighbourOfWindowAtIndex: index] : nil;
    [NS_EXTRA(NSWindowTabGroup, self)->_windows removeObjectAtIndex: index];
    if (wasSelected)
        NS_EXTRA(NSWindowTabGroup, self)->_selectedWindow = neighbour;
    if (notifies)
        [self didChangeValueForKey: @"selectedWindow"];
    if (leaves) {
        NSWindowTabGroup *own = [[NSWindowTabGroup alloc] _initWithWindow: window];

        [window _setTabGroup: own];
        [own release];
    }
    [self didChangeValueForKey: @"windows"];
    // Laying out runs application code. Not autoreleased: this may run from the
    // window's own -dealloc.
    [window retain];
    [self _layoutTabBars];
    // Without a group of its own it joins another, which lays it out.
    if (leaves)
        [window _layoutTabBar];
    if (wasSelected)
        [self _showSelectedWindowInPlaceOf: window restack: YES];
    [window release];
}

@end
