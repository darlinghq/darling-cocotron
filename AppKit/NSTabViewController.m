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

// NSTabViewController: a view controller that shows its child view controllers as the tabs of an NSTabView. Known
// gap: for the tab styles that show a segmented control or a toolbar the controller draws no control of its own; a
// tab view that the program provides keeps showing its own tabs.
// The values observed on macOS 26.7.3 (tier 2) and pinned by tests/appkit-tabviewcontroller.m: the default tab style
// is the segmented control on top, the default transition options are NSViewControllerTransitionAllowUserInteraction,
// the title propagation is on, the tab view that the controller makes for itself has no tabs and no border, the
// controller's view is a plain view holding the tab view, and the first tab added is selected.
// The error cases and the title were observed on macOS 26.1 (tier 2, black-box probes tabsvc-11, -12 and -14, run
// headless; not yet repeated on 26.7.3): a nil item, an index outside 0...count, an item without a view controller, an
// item whose view controller is not a child of the controller, and a selected index outside -1...count-1 all raise
// NSInternalInconsistencyException; adding an item twice, or a second item for a view controller that already has
// one, is ignored; the selected index -1 deselects while the view is not loaded (tabsvc-11) and leaves the selection
// as it was once it is (macOS 26.1, t1b-out.txt:1: index 0, tab view selection and title unchanged); the title that follows the selected tab is not stored (it is the
// own title when one was set, else the selected child's title while propagation is on, else nil).

#import <AppKit/NSTabViewController.h>
#import <AppKit/NSTabViewItem.h>
#import <AppKit/NSView.h>

enum { TabFlagNoPropagation = 1, TabFlagInsertingItem = 2 };

static void tabViewControllerRequire(BOOL condition, NSString *description) {
    if (!condition)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Invalid parameter not satisfying: %@", description];
}

@implementation NSTabViewController

- (instancetype) initWithNibName: (NSString *) name bundle: (NSBundle *) bundle {
    if ((self = [super initWithNibName: name bundle: bundle]) == nil)
        return nil;
    _tabStyle = NSTabViewControllerTabStyleSegmentedControlOnTop;
    _transitionOptions = NSViewControllerTransitionAllowUserInteraction;
    _tabViewItems = [[NSMutableArray alloc] init];
    return self;
}

- (void) dealloc {
    if ([_tabView delegate] == self)
        [_tabView setDelegate: nil];
    [_tabView release];
    [_tabViewItems release];
    [super dealloc];
}

- (NSTabViewControllerTabStyle) tabStyle {
    return _tabStyle;
}

- (void) setTabStyle: (NSTabViewControllerTabStyle) style {
    _tabStyle = style;
}

- (NSViewControllerTransitionOptions) transitionOptions {
    return _transitionOptions;
}

- (void) setTransitionOptions: (NSViewControllerTransitionOptions) options {
    _transitionOptions = options;
}

- (NSString *) title {
    NSString *own = [super title];

    if (own != nil || (_flags & TabFlagNoPropagation))
        return own;
    return [[[_tabView selectedTabViewItem] viewController] title];
}

- (BOOL) canPropagateSelectedChildViewControllerTitle {
    return !(_flags & TabFlagNoPropagation);
}

- (void) setCanPropagateSelectedChildViewControllerTitle: (BOOL) propagate {
    if (propagate)
        _flags &= ~TabFlagNoPropagation;
    else
        _flags |= TabFlagNoPropagation;
}

- (NSTabView *) tabView {
    if (_tabView == nil) {
        _tabView = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [_tabView setTabViewType: NSNoTabsNoBorder];
        [_tabView setDelegate: self];
    }
    return _tabView;
}

- (void) setTabView: (NSTabView *) tabView {
    if (tabView == _tabView)
        return;
    if ([_tabView delegate] == self)
        [_tabView setDelegate: nil];
    NSTabView *previous = _tabView;
    _tabView = [tabView retain];
    [_tabView setDelegate: self];
    [previous release];
    // The items the controller has go into the new tab view.
    for (NSTabViewItem *item in _tabViewItems)
        if ([_tabView indexOfTabViewItem: item] == NSNotFound)
            [_tabView addTabViewItem: item];
    if ([self isViewLoaded]) {
        [[self view] setSubviews: [NSArray array]];
        [_tabView setFrame: [[self view] bounds]];
        [_tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [[self view] addSubview: _tabView];
    }
}

- (void) loadView {
    NSView *container = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    NSTabView *tabView = [self tabView];

    [tabView setFrame: [container bounds]];
    [tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [container addSubview: tabView];
    [self setView: container];
}

- (NSArray *) tabViewItems {
    return [[_tabViewItems copy] autorelease];
}

- (void) setTabViewItems: (NSArray *) items {
    NSArray *current = [_tabViewItems copy];

    for (NSTabViewItem *item in current)
        [self removeTabViewItem: item];
    [current release];
    for (NSTabViewItem *item in items)
        [self addTabViewItem: item];
}

- (void) addTabViewItem: (NSTabViewItem *) item {
    [self insertTabViewItem: item atIndex: [_tabViewItems count]];
}

- (void) insertTabViewItem: (NSTabViewItem *) item atIndex: (NSInteger) index {
    tabViewControllerRequire(item != nil, @"tabViewItem != nil");
    tabViewControllerRequire(index >= 0 && index <= (NSInteger) [_tabViewItems count],
                             @"index <= [[_privateData tabViewItems] count] && index >= 0");
    tabViewControllerRequire([item viewController] != nil, @"[tabViewItem viewController] != nil");
    if ([self tabViewItemForViewController: [item viewController]] != nil)
        return;
    // -insertChildViewController:atIndex: makes an item for every child that has none; this one has its item.
    _flags |= TabFlagInsertingItem;
    @try {
        [self insertChildViewController: [item viewController] atIndex: index];
    } @finally {
        _flags &= ~TabFlagInsertingItem;
    }
    [_tabViewItems insertObject: item atIndex: index];
    [[self tabView] insertTabViewItem: item atIndex: index];
}

// Items and children are one list (every item has a view controller, and a controller has one item), so an item's
// index is its controller's index. On macOS 26.1 (probe tabsvc-13) a child added to the controller gets an item, and
// a child that leaves it (removeChildViewControllerAtIndex:, removeFromParentViewController, a move to another
// parent) takes its item along (tabsvc-12, "A's controller removed from its parent").
- (void) insertChildViewController: (NSViewController *) child atIndex: (NSInteger) index {
    tabViewControllerRequire(child != nil, @"childViewController != nil");
    tabViewControllerRequire(index >= 0 && index <= (NSInteger) [[self childViewControllers] count],
                             @"index <= [[self childViewControllers] count] && index >= 0");
    if (_flags & TabFlagInsertingItem) {
        [super insertChildViewController: child atIndex: index];
        return;
    }
    if ([child parentViewController] == self)
        return;
    [super insertChildViewController: child atIndex: index];
    NSTabViewItem *item = [NSTabViewItem tabViewItemWithViewController: child];
    [_tabViewItems insertObject: item atIndex: index];
    [[self tabView] insertTabViewItem: item atIndex: index];
}

- (void) removeChildViewControllerAtIndex: (NSInteger) index {
    tabViewControllerRequire(index >= 0 && index < (NSInteger) [[self childViewControllers] count],
                             @"index < [[self childViewControllers] count] && index >= 0");
    NSTabViewItem *item = [[self tabViewItemForViewController: [[self childViewControllers] objectAtIndex: index]] retain];

    // macOS 26.1, removing the selected item of several: with the view loaded the item that moves into its place is
    // selected, else the previous one (t2c-out.txt:4 and :6: index 0, "Mid" then "Beta"). With the view not loaded the
    // first item's removal selects the last one (tabsvc-13:37-40); a removed last item selects the previous one
    // (tabsvc-11:94-97), which is the tab view's own rule. The two cases really differ in the probes.
    if (item != nil && item == [_tabView selectedTabViewItem] && [_tabViewItems count] > 1) {
        NSUInteger count = [_tabViewItems count];

        if ([self isViewLoaded])
            [_tabView selectTabViewItem: [_tabViewItems objectAtIndex: index + 1 < (NSInteger) count ? index + 1 : index - 1]];
        else if (index == 0)
            [_tabView selectTabViewItem: [_tabViewItems lastObject]];
    }
    [super removeChildViewControllerAtIndex: index];
    if (item != nil) {
        [_tabViewItems removeObjectIdenticalTo: item];
        [[self tabView] removeTabViewItem: item];
    }
    [item release];
}

- (void) removeTabViewItem: (NSTabViewItem *) item {
    tabViewControllerRequire(item != nil, @"tabViewItem != nil");
    tabViewControllerRequire([[item viewController] parentViewController] == self,
                             @"[[tabViewItem viewController] parentViewController] == self");
    if ([_tabViewItems indexOfObjectIdenticalTo: item] == NSNotFound)
        return;
    [[item viewController] removeFromParentViewController];
}

- (NSTabViewItem *) tabViewItemForViewController: (NSViewController *) viewController {
    for (NSTabViewItem *item in _tabViewItems)
        if ([item viewController] == viewController)
            return item;
    return nil;
}

- (NSInteger) selectedTabViewItemIndex {
    NSTabViewItem *selected = [[self tabView] selectedTabViewItem];

    return selected != nil ? [_tabView indexOfTabViewItem: selected] : -1;
}

- (void) setSelectedTabViewItemIndex: (NSInteger) index {
    NSInteger count = [_tabViewItems count];

    if (index < -1 || index >= count)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Selected index (%ld) is outside of the valid bounds (0 - %ld)", (long) index,
                            (long) count];
    if (index < 0 && [self isViewLoaded])
        return;
    [[self tabView] selectTabViewItem: index < 0 ? nil : [_tabViewItems objectAtIndex: index]];
}

#pragma mark NSTabViewDelegate

- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    return YES;
}

- (void) tabView: (NSTabView *) tabView willSelectTabViewItem: (NSTabViewItem *) item {
}

- (void) tabView: (NSTabView *) tabView didSelectTabViewItem: (NSTabViewItem *) item {
}

- (void) tabViewDidChangeNumberOfTabViewItems: (NSTabView *) tabView {
}

@end
