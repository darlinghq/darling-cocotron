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

// NSTabViewController: a view controller that shows its child view controllers as the tabs of an NSTabView. The two
// segmented control styles put a segmented control above or below the tab view in the controller's view; a tab view
// that the program provides keeps showing its own tabs. Known gaps: the toolbar style gives no toolbar yet, and a
// tab's label that changes after the control was laid out is not copied to its segment until the control is next updated.
// The values observed on macOS 26.7.3 (tier 2) and pinned by tests/appkit-tabviewcontroller.m: the default tab style
// is the segmented control on top, the default transition options are NSViewControllerTransitionAllowUserInteraction,
// the title propagation is on, the tab view that the controller makes for itself has no tabs and no border, the
// controller's view is a plain view holding the tab view, and the first tab added is selected. On macOS 26.1
// (tabsvc-10-structure-out.txt:11-13) that view is 500 x 500 and also holds the segmented control.
// The error cases and the title were observed on macOS 26.1 (tier 2, black-box probes tabsvc-11, -12 and -14, run
// headless; not yet repeated on 26.7.3): a nil item, an index outside 0...count, an item without a view controller, an
// item whose view controller is not a child of the controller, and a selected index outside -1...count-1 all raise
// NSInternalInconsistencyException; adding an item twice, or a second item for a view controller that already has
// one, is ignored; the selected index -1 deselects while the view is not loaded (tabsvc-11) and leaves the selection
// as it was once it is (macOS 26.1, t1b-out.txt:3: index 0, tab view selection and title unchanged); the title that follows the selected tab is not stored (it is the
// own title when one was set, else the selected child's title while propagation is on, else nil).

#import <AppKit/NSTabViewController.h>
#import <AppKit/NSTabViewItem.h>
#import <AppKit/NSView.h>
#import <AppKit/NSSegmentedControl.h>

enum { TabFlagNoPropagation = 1, TabFlagInsertingItem = 2 };

// The controller's own state; on the legacy ABI it lives in the extras struct (see the header).
#define EX NS_EXTRA(NSTabViewController, self)

static void tabViewControllerRequire(BOOL condition, NSString *description) {
    if (!condition)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Invalid parameter not satisfying: %@", description];
}

@implementation NSTabViewController

- (instancetype) initWithNibName: (NSString *) name bundle: (NSBundle *) bundle {
    if ((self = [super initWithNibName: name bundle: bundle]) == nil)
        return nil;
    EX->_tabStyle = NSTabViewControllerTabStyleSegmentedControlOnTop;
    EX->_transitionOptions = NSViewControllerTransitionAllowUserInteraction;
    EX->_tabViewItems = [[NSMutableArray alloc] init];
    return self;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    if (NS_EXTRA_ALLOCATED(NSTabViewController, self)) {
        [EX->_segmentedControl setTarget: nil];
        [EX->_segmentedControl release];
        if ([EX->_tabView delegate] == self)
            [EX->_tabView setDelegate: nil];
        [EX->_tabView release];
        [EX->_tabViewItems release];
    }
    NS_EXTRA_FREE(NSTabViewController, self);
    [super dealloc];
}

- (NSTabViewControllerTabStyle) tabStyle {
    return EX->_tabStyle;
}

- (void) setTabStyle: (NSTabViewControllerTabStyle) style {
    EX->_tabStyle = style;
    [self _updateContainer];
}

- (NSViewControllerTransitionOptions) transitionOptions {
    return EX->_transitionOptions;
}

- (void) setTransitionOptions: (NSViewControllerTransitionOptions) options {
    EX->_transitionOptions = options;
}

// The tab view's will/didSelect delegate callbacks post this change, so the setter must not post it a second time.
// Not covered: NSTabView clears the selection without a callback when the last remaining item is removed, and inserting
// or removing an item before the selection shifts the index; neither posts a change yet.
+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    if ([key isEqualToString: @"selectedTabViewItemIndex"])
        return NO;
    return [super automaticallyNotifiesObserversForKey: key];
}

// The title follows the selection and the propagation flag, so observers of title hear about both.
+ (NSSet *) keyPathsForValuesAffectingTitle {
    return [NSSet setWithObjects: @"selectedTabViewItemIndex", @"canPropagateSelectedChildViewControllerTitle", nil];
}

- (NSString *) title {
    NSString *own = [super title];

    if (own != nil || (EX->_flags & TabFlagNoPropagation))
        return own;
    return [[[self _selectedItem] viewController] title];
}

// The tab view's selection, only when it is one of the controller's items: a tab view given to setTabView: may select
// an item of its own, which the controller does not report (tabsvc-15-tabview-out.txt:29: title (null)).
- (NSTabViewItem *) _selectedItem {
    NSTabViewItem *selected = [EX->_tabView selectedTabViewItem];

    return selected != nil && [EX->_tabViewItems indexOfObjectIdenticalTo: selected] != NSNotFound ? selected : nil;
}

- (BOOL) canPropagateSelectedChildViewControllerTitle {
    return !(EX->_flags & TabFlagNoPropagation);
}

- (void) setCanPropagateSelectedChildViewControllerTitle: (BOOL) propagate {
    if (propagate)
        EX->_flags &= ~TabFlagNoPropagation;
    else
        EX->_flags |= TabFlagNoPropagation;
}

- (NSTabView *) tabView {
    if (EX->_tabView == nil) {
        EX->_tabView = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)];
        [EX->_tabView setTabViewType: NSNoTabsNoBorder];
        [EX->_tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [EX->_tabView setDelegate: self];
    }
    return EX->_tabView;
}

// macOS 26.1 (tabsvc-15-tabview-out.txt, tabsvc-18-delegate-out.txt, black-box): the tab view can be assigned only
// while the view is not loaded and the controller has no tab view yet (adding an item makes one, tabsvc-15-tabview.m:20-22).
// Both refusals raise NSInternalInconsistencyException and change nothing; with the view loaded the new tab view, the
// one in use and nil are all refused (tabsvc-15-tabview-out.txt:5, :19, :24); nil with the view unloaded was not probed
// (:34; tabsvc-18-delegate-out.txt:52). The
// accepted assignment moves no items: the controller's items and children stay as they were and the new tab view keeps
// its own, whose view controllers get no parent (tabsvc-15-tabview-out.txt:29-32).
// Not probed and so not pinned: what -tabView and the new tab view's delegate are after an accepted assignment (this
// sets the controller as delegate so that selection reaches it), and an accepted nil.
- (void) setTabView: (NSTabView *) tabView {
    if ([self isViewLoaded])
        [NSException raise: NSInternalInconsistencyException
                    format: @"the tabView can only be assigned before the view is loaded"];
    if (EX->_tabView != nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"A TabView managed by a TabViewController cannot have its delegate modified"];
    EX->_tabView = [tabView retain];
    [EX->_tabView setDelegate: self];
}

// macOS 26.1 (tabsvc-10-structure-out.txt:10-14, :17-18): the view is a plain NSView of 500 x 500 that holds the tab view
// and, in the two segmented control styles, the control.
- (void) loadView {
    NSView *container = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)] autorelease];

    [container setPostsFrameChangedNotifications: YES];
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_containerFrameChanged:)
                                                 name: NSViewFrameDidChangeNotification
                                               object: container];
    [self setView: container];
    [self _updateContainer];
}

// Relayout on a frame change is Darling's choice; macOS 26.1 laid out only on a layout pass (tabsvc-16-segmented-out.txt:5).
// Gap: the observer stays on the view loadView made; a view the program later sets with -setView: is not observed.
- (void) _containerFrameChanged: (NSNotification *) note {
    [self _updateContainer];
}

// The segmented control of a style that has one: present even with no items (tabsvc-16-segmented-out.txt:4-5), absent
// in the toolbar and unspecified styles (tabsvc-16-segmented-out.txt:67).
- (void) _updateContainer {
    if (![self isViewLoaded])
        return;
    NSView *container = [self view];
    NSTabView *tabView = [self tabView];
    NSTabViewControllerTabStyle style = EX->_tabStyle;
    BOOL onTop = style == NSTabViewControllerTabStyleSegmentedControlOnTop;
    BOOL wantControl = onTop || style == NSTabViewControllerTabStyleSegmentedControlOnBottom;
    NSSegmentedControl *control = EX->_segmentedControl;

    if (wantControl && control == nil) {
        control = [[NSSegmentedControl alloc] initWithFrame: NSZeroRect];
        [control setTarget: self];
        [control setAction: @selector(_changeSelectedSegment:)];
        // tabsvc-10-structure-out.txt:13 (autoresizing=2)
        [control setAutoresizingMask: NSViewWidthSizable];
        EX->_segmentedControl = control;
    } else if (!wantControl && control != nil) {
        [control setTarget: nil];
        [control removeFromSuperview];
        [control release];
        control = EX->_segmentedControl = nil;
    }
    if ([tabView superview] != container)
        [container addSubview: tabView];
    [tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    if (control != nil && [control superview] != container)
        [container addSubview: control];

    NSRect bounds = [container bounds];
    if (control == nil) {
        [tabView setFrame: bounds];
        return;
    }

    NSArray *items = [tabView tabViewItems];
    NSTabViewItem *selected = [tabView selectedTabViewItem];
    [control setSegmentCount: [items count]];
    for (NSUInteger i = 0; i < [items count]; i++)
        [control setLabel: [[items objectAtIndex: i] label] ?: @"" forSegment: i];
    [control setSelectedSegment: selected != nil ? [tabView indexOfTabViewItem: selected] : -1];

    // Probed frames (tabsvc-10-structure-out.txt:13, :16, :52, :76 and tabsvc-16-segmented-out.txt:10, :45, :53, :60,
    // :84): 24 high with items and 0 x 0 without, 3 from the container's edge, centred (a half point rounds up), and
    // the tab view takes the rest minus 3 on each side of the control.
    CGFloat height = [items count] > 0 ? 24 : 0, width = 0;
    if (height > 0) {
        [control sizeToFit];
        width = [control frame].size.width;
    }
    CGFloat x = floor(NSMidX(bounds) - width / 2 + 0.5);
    CGFloat y = onTop ? NSMaxY(bounds) - 3 - height : NSMinY(bounds) + 3;
    [control setFrame: NSMakeRect(x, y, width, height)];
    CGFloat reserved = height + 6;
    [tabView setFrame: NSMakeRect(NSMinX(bounds), onTop ? NSMinY(bounds) : NSMinY(bounds) + reserved,
                                  NSWidth(bounds), NSHeight(bounds) - reserved)];
}

// A click on a segment selects the tab; the control then shows the selection the delegate allowed
// (tabsvc-16-segmented-out.txt:25-43).
- (void) _changeSelectedSegment: (NSSegmentedControl *) sender {
    NSInteger index = [sender selectedSegment];

    if (index >= 0 && index < (NSInteger) [EX->_tabViewItems count])
        [[self tabView] selectTabViewItemAtIndex: index];
    [self _updateContainer];
}

- (NSArray *) tabViewItems {
    return [[EX->_tabViewItems copy] autorelease];
}

// macOS 26.1: the selected item stays selected when it is in the new list (tabsvc-12-items-out.txt:67-69: [B, A] over
// A, B, O with A selected leaves A selected, index 1); with an empty list the delegate is asked about the selected item
// only, never about a neighbour that would take over (tabsvc-18-delegate-out.txt:45-47: Z, A, B, D with B selected asks
// 'B' and not 'D'). Removing the selected item last gives no neighbour to ask. Not reproduced: the delegate is asked
// 'B' twice there and Darling asks it once or not at all; no single rule that also yields the count was found.
// Also unreproduced: with the selected item in the new list the list is re-added, so NSTabView selects its first item and
// the old selection is then restored, and a delegate is asked about both; tabsvc-12-items-out.txt:67-69 does not log the delegate.
- (void) setTabViewItems: (NSArray *) items {
    NSArray *current = [EX->_tabViewItems copy];
    NSTabViewItem *selected = [[self _selectedItem] retain];

    for (NSTabViewItem *item in current)
        if (item != selected)
            [self removeTabViewItem: item];
    if (selected != nil)
        [self removeTabViewItem: selected];
    [current release];
    for (NSTabViewItem *item in items)
        [self addTabViewItem: item];
    if (selected != nil && [EX->_tabViewItems indexOfObjectIdenticalTo: selected] != NSNotFound)
        [[self tabView] selectTabViewItem: selected];
    [selected release];
}

// Tab label changes reach the segment (macOS 26.1, tabsvc-16-segmented-out.txt:44-51, which laid out afterwards;
// whether the layout pass was needed was not probed, this updates at once).
- (void) _tabViewItemLabelDidChange: (NSTabViewItem *) item {
    [self _updateContainer];
}

- (void) addTabViewItem: (NSTabViewItem *) item {
    [self insertTabViewItem: item atIndex: [EX->_tabViewItems count]];
}

- (void) insertTabViewItem: (NSTabViewItem *) item atIndex: (NSInteger) index {
    tabViewControllerRequire(item != nil, @"tabViewItem != nil");
    tabViewControllerRequire(index >= 0 && index <= (NSInteger) [EX->_tabViewItems count],
                             @"index <= [[_privateData tabViewItems] count] && index >= 0");
    tabViewControllerRequire([item viewController] != nil, @"[tabViewItem viewController] != nil");
    if ([self tabViewItemForViewController: [item viewController]] != nil)
        return;
    // -insertChildViewController:atIndex: makes an item for every child that has none; this one has its item.
    EX->_flags |= TabFlagInsertingItem;
    @try {
        [self insertChildViewController: [item viewController] atIndex: index];
    } @finally {
        EX->_flags &= ~TabFlagInsertingItem;
    }
    [EX->_tabViewItems insertObject: item atIndex: index];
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
    if (EX->_flags & TabFlagInsertingItem) {
        [super insertChildViewController: child atIndex: index];
        return;
    }
    if ([child parentViewController] == self)
        return;
    [super insertChildViewController: child atIndex: index];
    NSTabViewItem *item = [NSTabViewItem tabViewItemWithViewController: child];
    [EX->_tabViewItems insertObject: item atIndex: index];
    [[self tabView] insertTabViewItem: item atIndex: index];
}

- (void) removeChildViewControllerAtIndex: (NSInteger) index {
    tabViewControllerRequire(index >= 0 && index < (NSInteger) [[self childViewControllers] count],
                             @"index < [[self childViewControllers] count] && index >= 0");
    NSTabViewItem *item = [[self tabViewItemForViewController: [[self childViewControllers] objectAtIndex: index]] retain];

    // macOS 26.1, view not loaded (probe tabsvc-13:37-40): removing the selected first of several items selects the
    // last one, where the tab view would select the second. Every other removal follows the tab view's rule, previous
    // else next, which fits the loaded data points (t2c-out.txt:4 and :6, tests/appkit-tab-view-controller.m test_remove)
    // and tabsvc-11:94-97.
    if (item != nil && item == [EX->_tabView selectedTabViewItem] && index == 0 && [EX->_tabViewItems count] > 1 &&
        ![self isViewLoaded])
        [EX->_tabView selectTabViewItem: [EX->_tabViewItems lastObject]];
    [super removeChildViewControllerAtIndex: index];
    if (item != nil) {
        [EX->_tabViewItems removeObjectIdenticalTo: item];
        [[self tabView] removeTabViewItem: item];
    }
    [item release];
}

- (void) removeTabViewItem: (NSTabViewItem *) item {
    tabViewControllerRequire(item != nil, @"tabViewItem != nil");
    tabViewControllerRequire([[item viewController] parentViewController] == self,
                             @"[[tabViewItem viewController] parentViewController] == self");
    if ([EX->_tabViewItems indexOfObjectIdenticalTo: item] == NSNotFound)
        return;
    [[item viewController] removeFromParentViewController];
}

- (NSTabViewItem *) tabViewItemForViewController: (NSViewController *) viewController {
    for (NSTabViewItem *item in EX->_tabViewItems)
        if ([item viewController] == viewController)
            return item;
    return nil;
}

- (NSInteger) selectedTabViewItemIndex {
    [self tabView];
    NSTabViewItem *selected = [self _selectedItem];

    return selected != nil ? [EX->_tabView indexOfTabViewItem: selected] : -1;
}

- (void) setSelectedTabViewItemIndex: (NSInteger) index {
    NSInteger count = [EX->_tabViewItems count];

    if (index < -1 || index >= count)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Selected index (%ld) is outside of the valid bounds (0 - %ld)", (long) index,
                            (long) count];
    if (index < 0 && [self isViewLoaded])
        return;
    [[self tabView] selectTabViewItem: index < 0 ? nil : [EX->_tabViewItems objectAtIndex: index]];
}

#pragma mark NSTabViewDelegate

- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    return YES;
}

- (void) tabView: (NSTabView *) tabView willSelectTabViewItem: (NSTabViewItem *) item {
    [self willChangeValueForKey: @"selectedTabViewItemIndex"];
}

- (void) tabView: (NSTabView *) tabView didSelectTabViewItem: (NSTabViewItem *) item {
    [self didChangeValueForKey: @"selectedTabViewItemIndex"];
    [self _updateContainer];
}

- (void) tabViewDidChangeNumberOfTabViewItems: (NSTabView *) tabView {
    [self _updateContainer];
}

@end
