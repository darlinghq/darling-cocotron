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

#import <AppKit/NSTabViewController.h>
#import <AppKit/NSTabViewItem.h>
#import <AppKit/NSView.h>

enum { TabFlagNoPropagation = 1 };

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
    if (item == nil)
        return;
    if (index < 0 || index > (NSInteger) [_tabViewItems count])
        [NSException raise: NSRangeException
                    format: @"-[NSTabViewController insertTabViewItem:atIndex:]: index %ld is out of range",
                            (long) index];
    [_tabViewItems insertObject: item atIndex: index];
    if ([item viewController] != nil)
        [self insertChildViewController: [item viewController] atIndex: index];
    [[self tabView] insertTabViewItem: item atIndex: index];
}

- (void) removeTabViewItem: (NSTabViewItem *) item {
    NSUInteger index = [_tabViewItems indexOfObjectIdenticalTo: item];

    if (index == NSNotFound)
        return;
    [item retain];
    [_tabViewItems removeObjectAtIndex: index];
    if ([item viewController] != nil && [[item viewController] parentViewController] == self)
        [[item viewController] removeFromParentViewController];
    [[self tabView] removeTabViewItem: item];
    [item release];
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
    if (index >= 0 && index < (NSInteger) [_tabViewItems count])
        [[self tabView] selectTabViewItemAtIndex: index];
}

#pragma mark NSTabViewDelegate

- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    return YES;
}

- (void) tabView: (NSTabView *) tabView willSelectTabViewItem: (NSTabViewItem *) item {
}

- (void) tabView: (NSTabView *) tabView didSelectTabViewItem: (NSTabViewItem *) item {
    if ([self canPropagateSelectedChildViewControllerTitle] && [item viewController] != nil)
        [self setTitle: [[item viewController] title]];
}

- (void) tabViewDidChangeNumberOfTabViewItems: (NSTabView *) tabView {
}

@end
