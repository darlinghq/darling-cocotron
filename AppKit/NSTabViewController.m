/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/NSSegmentedControl.h>
#import <AppKit/NSTabView.h>
#import <AppKit/NSTabViewController.h>
#import <AppKit/NSTabViewItem.h>
#import <AppKit/NSToolbar.h>
#import <AppKit/NSToolbarItem.h>
#import <AppKit/NSWindow.h>

// A tab view controller is the delegate of one NSTabView (which draws no tabs) inside a container view, and keeps it in step
// with its child view controllers: a tab view item carrying a view controller is that controller's item (the controller is a
// child of this one), the tab view holds the items and the selection, and the selected item's view is the one shown.
// The tab style adds a segmented control above or below the tab view, or a toolbar in the window.
//
// QUIRK comments cite the Mac probe P23 (macOS 26.1: ui-dev/runs/p23-tabviewcontroller/p23-out.txt), the only evidence for
// what the public documentation does not state. Not observed and chosen here: the container's layout, the segmented control's
// look, the toolbar a window gets.
@implementation NSTabViewController

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(NSTabViewController, self)) {
        NSTabView *tabView = NS_EXTRA(NSTabViewController, self)->_tabView;
        if ([tabView delegate] == self)
            [tabView setDelegate: nil];
        [tabView release];
        [(NSSegmentedControl *) NS_EXTRA(NSTabViewController, self)->_segmentedControl setTarget: nil];
        [NS_EXTRA(NSTabViewController, self)->_segmentedControl release];
        NSToolbar *toolbar = NS_EXTRA(NSTabViewController, self)->_toolbar;
        if ([toolbar delegate] == self)
            [toolbar setDelegate: nil];
        [toolbar release];
    }
    NS_EXTRA_FREE(NSTabViewController, self);
    [super dealloc];
}

// QUIRK (P23): a fresh controller has style SegmentedControlOnTop (0), transition options AllowUserInteraction (4096) and
// propagates the selected child's title; the zeroed extras read as the first only, so the other two are kept inverted.
- (NSTabViewControllerTabStyle) tabStyle {
    return NS_EXTRA(NSTabViewController, self)->_tabStyle;
}

- (void) setTabStyle: (NSTabViewControllerTabStyle) style {
    NS_EXTRA(NSTabViewController, self)->_tabStyle = style;
    [self _updateContainer];
}

- (NSViewControllerTransitionOptions) transitionOptions {
    return NS_EXTRA(NSTabViewController, self)->_transitionOptionsSet
                   ? NS_EXTRA(NSTabViewController, self)->_transitionOptions
                   : NSViewControllerTransitionAllowUserInteraction;
}

- (void) setTransitionOptions: (NSViewControllerTransitionOptions) options {
    NS_EXTRA(NSTabViewController, self)->_transitionOptions = options;
    NS_EXTRA(NSTabViewController, self)->_transitionOptionsSet = YES;
}

- (BOOL) canPropagateSelectedChildViewControllerTitle {
    return !NS_EXTRA(NSTabViewController, self)->_titlePropagationDisabled;
}

// QUIRK (P23): after setting NO the controller's title, which was the selected child's, was nil. Whether macOS clears a
// propagated title or restores an own one is not known; a title that is not the selected child's is left alone here.
- (void) setCanPropagateSelectedChildViewControllerTitle: (BOOL) flag {
    BOOL wasOn = [self canPropagateSelectedChildViewControllerTitle];
    NS_EXTRA(NSTabViewController, self)->_titlePropagationDisabled = !flag;
    NSString *selectedTitle = [[[[self tabView] selectedTabViewItem] viewController] title];
    if (wasOn && !flag && [[self title] isEqual: selectedTitle])
        [self setTitle: nil];
}

- (NSTabView *) tabView {
    if (NS_EXTRA(NSTabViewController, self)->_tabView == nil) {
        // QUIRK (P23): the tab view of a controller draws no tabs (type 6, NSTabViewTypeNoTabsNoBorder) in every style.
        NSTabView *tabView = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)];
        [tabView setTabViewType: NSTabViewTypeNoTabsNoBorder];
        [tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [tabView setDelegate: self];
        NS_EXTRA(NSTabViewController, self)->_tabView = tabView;
    }
    return NS_EXTRA(NSTabViewController, self)->_tabView;
}

// Items of the replaced tab view move to the new one, and every item the new one holds has its controller as a child.
- (void) setTabView: (NSTabView *) newTabView {
    if (newTabView == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[%@ %@] needs a tab view", [self class], NSStringFromSelector(_cmd)];
    NSTabView *oldTabView = NS_EXTRA(NSTabViewController, self)->_tabView;
    if (newTabView == oldTabView)
        return;

    NSArray *items = [[[oldTabView tabViewItems] copy] autorelease];
    NS_EXTRA(NSTabViewController, self)->_tabView = [newTabView retain];
    [newTabView setDelegate: self];
    for (NSTabViewItem *item in items) {
        [item retain];
        [oldTabView removeTabViewItem: item];
        [newTabView addTabViewItem: item];
        [item release];
    }
    NSArray *all = [newTabView tabViewItems];
    for (NSUInteger i = 0; i < [all count]; i++) {
        NSViewController *controller = [[all objectAtIndex: i] viewController];
        if (controller != nil && [controller parentViewController] != self)
            [super insertChildViewController: controller atIndex: [self _childIndexForItemIndex: i]];
    }
    if ([oldTabView delegate] == self)
        [oldTabView setDelegate: nil];
    if ([oldTabView superview] != nil) {
        [[oldTabView superview] replaceSubview: oldTabView with: newTabView];
        [newTabView setFrame: [[newTabView superview] bounds]];
    }
    [oldTabView release];
    [self _updateContainer];
}

// QUIRK (P23): the view is a container, not the tab view, that holds the tab view and, in the two segmented control styles, an
// NSSegmentedControl; it is 500 x 500 until laid out.
- (void) loadView {
    NSView *container = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)] autorelease];
    [container addSubview: [self tabView]];
    [self setView: container];
    [self _updateContainer];
}

// Adds or removes the segmented control for the style and lays the container out (control at the top or bottom, centred, the tab
// view in the rest).
- (void) _updateContainer {
    if (![self isViewLoaded])
        return;
    NSView *container = [self view];
    NSTabViewControllerTabStyle style = [self tabStyle];
    BOOL wantControl = style == NSTabViewControllerTabStyleSegmentedControlOnTop ||
                       style == NSTabViewControllerTabStyleSegmentedControlOnBottom;
    NSSegmentedControl *control = (NSSegmentedControl *) NS_EXTRA(NSTabViewController, self)->_segmentedControl;
    if (wantControl && control == nil) {
        control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)];
        [control setTarget: self];
        [control setAction: @selector(_selectTabForSegmentedControl:)];
        NS_EXTRA(NSTabViewController, self)->_segmentedControl = control;
        [container addSubview: control];
    } else if (!wantControl && control != nil) {
        [control removeFromSuperview];
        [control release];
        control = nil;
        NS_EXTRA(NSTabViewController, self)->_segmentedControl = nil;
    }
    if (![[self tabView] isDescendantOf: container])
        [container addSubview: [self tabView]];

    NSRect bounds = [container bounds];
    NSRect tabFrame = bounds;
    if (control != nil) {
        [self _syncSegmentedControl];
        return;
    }
    [[self tabView] setFrame: tabFrame];
}

// Fits the segmented control to its labels and puts it, centred, at the top or bottom of the container with the tab view in
// the rest.
- (void) _layoutSegmentedControl {
    NSSegmentedControl *control = (NSSegmentedControl *) NS_EXTRA(NSTabViewController, self)->_segmentedControl;
    NSRect bounds = [[self view] bounds], tabFrame = bounds;
    [control sizeToFit];
    NSSize size = [control frame].size;
    BOOL onTop = [self tabStyle] == NSTabViewControllerTabStyleSegmentedControlOnTop;
    CGFloat y = onTop ? NSMaxY(bounds) - size.height : NSMinY(bounds);
    [control setFrame: NSMakeRect(NSMidX(bounds) - size.width / 2, y, size.width, size.height)];
    [control setAutoresizingMask: NSViewMinXMargin | NSViewMaxXMargin | (onTop ? NSViewMinYMargin : NSViewMaxYMargin)];
    tabFrame.size.height -= size.height;
    if (!onTop)
        tabFrame.origin.y += size.height;
    [[self tabView] setFrame: tabFrame];
}

- (void) _syncSegmentedControl {
    NSSegmentedControl *control = (NSSegmentedControl *) NS_EXTRA(NSTabViewController, self)->_segmentedControl;
    if (control == nil)
        return;
    NSArray *items = [[self tabView] tabViewItems];
    [control setSegmentCount: [items count]];
    for (NSUInteger i = 0; i < [items count]; i++)
        [control setLabel: [[items objectAtIndex: i] label] ?: @"" forSegment: i];
    [control setSelectedSegment: [self selectedTabViewItemIndex]];
    if ([self isViewLoaded])
        [self _layoutSegmentedControl];
}

- (void) _selectTabForSegmentedControl: (NSSegmentedControl *) sender {
    NSInteger index = [sender selectedSegment];
    if (index >= 0 && index < [[self tabView] numberOfTabViewItems])
        [[self tabView] selectTabViewItemAtIndex: index];
}

- (NSArray *) tabViewItems {
    return [[[[self tabView] tabViewItems] copy] autorelease];
}

- (void) setTabViewItems: (NSArray *) items {
    items = [[items copy] autorelease];
    for (NSTabViewItem *item in [self tabViewItems])
        [self removeTabViewItem: item];
    for (NSTabViewItem *item in items)
        [self addTabViewItem: item];
}

// QUIRK (P23): -1 with no selection; setting -1 changed nothing; an index outside the items raised
// NSInternalInconsistencyException.
- (NSInteger) selectedTabViewItemIndex {
    NSTabViewItem *selected = [[self tabView] selectedTabViewItem];
    return selected == nil ? -1 : [[self tabView] indexOfTabViewItem: selected];
}

- (void) setSelectedTabViewItemIndex: (NSInteger) index {
    if (index == -1)
        return;
    NSInteger count = [[self tabView] numberOfTabViewItems];
    if (index < 0 || index >= count)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Selected index (%ld) is outside of the valid bounds (0 - %ld)", (long) index, (long) count];
    [[self tabView] selectTabViewItemAtIndex: index];
}

- (void) addTabViewItem: (NSTabViewItem *) item {
    [self insertTabViewItem: item atIndex: [[self tabView] numberOfTabViewItems]];
}

// The child controller index of the item at an item index: children are the controllers of the items before it.
- (NSInteger) _childIndexForItemIndex: (NSInteger) index {
    NSArray *items = [[self tabView] tabViewItems];
    NSInteger childIndex = 0;
    for (NSInteger i = 0; i < index; i++)
        if ([[[items objectAtIndex: i] viewController] parentViewController] == self)
            childIndex++;
    return childIndex;
}

// The item index at which a child controller inserted at a child index gets its item: before the item of the controller it
// pushes up, else at the end.
- (NSInteger) _itemIndexForChildIndex: (NSInteger) index {
    NSArray *children = [self childViewControllers];
    if (index < (NSInteger) [children count]) {
        NSTabViewItem *next = [self tabViewItemForViewController: [children objectAtIndex: index]];
        if (next != nil)
            return [[self tabView] indexOfTabViewItem: next];
    }
    return [[self tabView] numberOfTabViewItems];
}

// QUIRK (P23): items added with a controller and no identifier had string identifiers that were their addresses.
- (void) insertTabViewItem: (NSTabViewItem *) item atIndex: (NSInteger) index {
    if (item == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[%@ %@] needs an item", [self class], NSStringFromSelector(_cmd)];
    if (index < 0 || index > [[self tabView] numberOfTabViewItems])
        [NSException raise: NSRangeException
                    format: @"-[%@ %@] index %ld is out of range", [self class], NSStringFromSelector(_cmd), (long) index];
    if ([[self tabView] indexOfTabViewItem: item] != NSNotFound)
        [NSException raise: NSInternalInconsistencyException
                    format: @"-[%@ %@] %@ is already an item of this controller", [self class], NSStringFromSelector(_cmd), item];
    if ([item identifier] == nil)
        [item setIdentifier: [NSString stringWithFormat: @"%p", item]];
    NSViewController *controller = [item viewController];
    if (controller != nil) {
        // The controller is a child already, of an item this one replaces: that item goes first.
        NSTabViewItem *previous = [[[self tabViewItemForViewController: controller] retain] autorelease];
        if (previous != nil) {
            [self removeTabViewItem: previous];
            index = MIN(index, [[self tabView] numberOfTabViewItems]);
        } else if ([controller parentViewController] == self) {
            [controller removeFromParentViewController];
        }
        [super insertChildViewController: controller atIndex: [self _childIndexForItemIndex: index]];
    }
    [[self tabView] insertTabViewItem: item atIndex: index];
}

// QUIRK (P23): removing an item whose controller is not a child raised NSInternalInconsistencyException.
- (void) removeTabViewItem: (NSTabViewItem *) item {
    NSViewController *controller = [[[item viewController] retain] autorelease];
    BOOL member = [[self tabView] indexOfTabViewItem: item] != NSNotFound;
    if (!member || (controller != nil && [controller parentViewController] != self))
        [NSException raise: NSInternalInconsistencyException
                    format: @"Invalid parameter not satisfying: [[tabViewItem viewController] parentViewController] == self"];
    [[self tabView] removeTabViewItem: item];
    if (controller != nil)
        [controller removeFromParentViewController];
}

- (NSTabViewItem *) tabViewItemForViewController: (NSViewController *) controller {
    for (NSTabViewItem *item in [[self tabView] tabViewItems])
        if ([item viewController] == controller)
            return item;
    return nil;
}

// QUIRK (P23): a child controller added on its own got a tab view item, labelled with its title, after the other items; removing
// the child removed the item. A controller that already is a child moves to its new place with its item.
- (void) insertChildViewController: (NSViewController *) child atIndex: (NSInteger) index {
    if ([child parentViewController] == self) {
        NSTabViewItem *item = [[[self tabViewItemForViewController: child] retain] autorelease];
        if (item != nil)
            [self removeTabViewItem: item];
        else
            [child removeFromParentViewController];
        index = MIN(index, (NSInteger) [[self childViewControllers] count]);
    }
    NSInteger itemIndex = [self _itemIndexForChildIndex: index];
    [super insertChildViewController: child atIndex: index];
    NSTabViewItem *item = [NSTabViewItem tabViewItemWithViewController: child];
    [item setIdentifier: [NSString stringWithFormat: @"%p", item]];
    [[self tabView] insertTabViewItem: item atIndex: itemIndex];
}

- (void) removeChildViewControllerAtIndex: (NSInteger) index {
    NSViewController *child = nil;
    if (index >= 0 && index < (NSInteger) [[self childViewControllers] count])
        child = [[self childViewControllers] objectAtIndex: index];
    NSTabViewItem *item = child ? [self tabViewItemForViewController: child] : nil;
    [super removeChildViewControllerAtIndex: index];
    if (item != nil)
        [[self tabView] removeTabViewItem: item];
}

- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    return YES;
}

- (void) tabView: (NSTabView *) tabView willSelectTabViewItem: (NSTabViewItem *) item {
}

- (void) tabView: (NSTabView *) tabView didSelectTabViewItem: (NSTabViewItem *) item {
    NSString *title = [[item viewController] title];
    if ([self canPropagateSelectedChildViewControllerTitle] && title != nil)
        [self setTitle: title];
    [self _syncSegmentedControl];
    NSToolbar *toolbar = NS_EXTRA(NSTabViewController, self)->_toolbar;
    if (toolbar != nil && item != nil)
        [toolbar setSelectedItemIdentifier: [self _toolbarIdentifierForItem: item]];
}

- (void) tabViewDidChangeNumberOfTabViewItems: (NSTabView *) tabView {
    [self _syncSegmentedControl];
}

// Toolbar tabs: one selectable item per tab view item, identified by the item's identifier when that is a string. In the toolbar
// style a window that shows the view gets a toolbar with these items unless it has one.
- (NSString *) _toolbarIdentifierForItem: (NSTabViewItem *) item {
    id identifier = [item identifier];
    if ([identifier isKindOfClass: [NSString class]] && [identifier length] > 0)
        return identifier;
    return [NSString stringWithFormat: @"%p", item];
}

- (NSArray *) toolbarSelectableItemIdentifiers: (NSToolbar *) toolbar {
    NSMutableArray *identifiers = [NSMutableArray array];
    for (NSTabViewItem *item in [[self tabView] tabViewItems])
        [identifiers addObject: [self _toolbarIdentifierForItem: item]];
    return identifiers;
}

- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarSelectableItemIdentifiers: toolbar];
}

- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarSelectableItemIdentifiers: toolbar];
}

- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
      itemForItemIdentifier: (NSString *) identifier
  willBeInsertedIntoToolbar: (BOOL) flag {
    for (NSTabViewItem *item in [[self tabView] tabViewItems]) {
        if ([[self _toolbarIdentifierForItem: item] isEqual: identifier]) {
            NSToolbarItem *toolbarItem = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
            [toolbarItem setLabel: [item label] ?: @""];
            [toolbarItem setTarget: self];
            [toolbarItem setAction: @selector(_selectTabForToolbarItem:)];
            return toolbarItem;
        }
    }
    return nil;
}

- (void) _selectTabForToolbarItem: (NSToolbarItem *) sender {
    for (NSTabViewItem *item in [[self tabView] tabViewItems])
        if ([[self _toolbarIdentifierForItem: item] isEqual: [sender itemIdentifier]]) {
            [[self tabView] selectTabViewItem: item];
            return;
        }
}

- (void) viewWillAppear {
    [super viewWillAppear];
    NSWindow *window = [[self view] window];
    if ([self tabStyle] == NSTabViewControllerTabStyleToolbar && window != nil && [window toolbar] == nil) {
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"NSTabViewControllerToolbar"];
        [toolbar setDelegate: self];
        NS_EXTRA(NSTabViewController, self)->_toolbar = toolbar;
        [window setToolbar: toolbar];
        NSTabViewItem *selected = [[self tabView] selectedTabViewItem];
        if (selected != nil)
            [toolbar setSelectedItemIdentifier: [self _toolbarIdentifierForItem: selected]];
    }
}

@end
