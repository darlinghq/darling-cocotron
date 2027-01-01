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

#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSSplitViewController.h>
#import <AppKit/NSSplitViewItem.h>
#import <objc/runtime.h>
#include <float.h>
#import "NSStubForwarding-Private.h"

// Value observed on macOS 26.1 (black-box probe of the public constants): -FLT_MAX stored as a double.
const CGFloat NSSplitViewControllerAutomaticDimension = -FLT_MAX;

@interface NSSplitView (NSSplitViewControllerSupport)
- (CGFloat) _leadingEdgeOfDividerAtIndex: (NSUInteger) index;
- (void) _getRoomStart: (CGFloat *) start
               length0: (CGFloat *) length0
               length1: (CGFloat *) length1
    aroundDividerAtIndex: (NSInteger) index;
- (void) _setHoldingPriority: (NSLayoutPriority) priority
                  forSubview: (NSView *) subview
            recordingLengths: (BOOL) recordLengths;
- (void) _setPosition: (CGFloat) position
     ofDividerAtIndex: (int) index
     recordingLengths: (BOOL) recordLengths;
@end

@interface NSSplitViewItem (NSSplitViewControllerSupport)
- (NSView *) _hostView;
- (NSView *) _existingHostView;
@end

static const char applyingLimitsKey;
static const char keepsLastDividerKey;

@implementation NSSplitViewController

// Key names follow GNUstep's NSSplitViewController (libs-gui, LGPL-2.1+).
- (instancetype) initWithCoder: (NSCoder *) coder {
#if __BLOCKS__
    id made = _NSStoryboardControllerFromCreator(self, [NSSplitViewController class], coder);
    if (made != nil)
        return made;
#endif
    if ((self = [super initWithCoder: coder]) == nil)
        return nil;

    if ([coder allowsKeyedCoding]) {
        [self setSplitView: [coder decodeObjectForKey: @"NSSplitView"]];
        [self setSplitViewItems: [coder decodeObjectForKey: @"NSSplitViewItems"]];
    }
    return self;
}

- (void) dealloc {
    if ([_splitView delegate] == self)
        [_splitView setDelegate: nil];
    [_splitView release];
    [_splitViewItems release];
    [super dealloc];
}

- (BOOL) _managesSplitView: (NSSplitView *) splitView {
    return _splitView == splitView;
}

- (NSSplitView *) splitView {
    if (_splitView == nil) {
        _splitView = [[NSSplitView alloc] initWithFrame: NSZeroRect];
        // The split view a controller makes for itself has vertical dividers (items side by side): observed on
        // Mac OS X 10.14.4 and macOS 26.7.3 (tier 2; probe cr1201c/probe1.m "split"), whether the split view is asked
        // for before or after the view loads. Test: appkit-splitviewcontroller-default-orientation.
        [_splitView setVertical: YES];
        [_splitView setDelegate: self];
    }
    return _splitView;
}

// The controller is the delegate of its split view (also of one that was set with -setSplitView:, whose delegate it replaces; observed
// on macOS 26.7.3 and Mac OS X 10.14.4), and applies the limits of the items:
// the divider after an item cannot move so that the item or its neighbour is thinner than its minimum or thicker than its
// maximum thickness. A limit that is NSSplitViewItemUnspecifiedDimension (-1) is no limit.
//
// The arranged subviews of the split view are the wrappers of the items' views (NSSplitViewItem), so an item is found by its wrapper.
- (NSSplitViewItem *) _itemOfSubview: (NSView *) view {
    for (NSSplitViewItem *item in _splitViewItems)
        if (view != nil && [item _existingHostView] == view)
            return item;
    return nil;
}

// The limits of an item hold for a collapsed one too: they decide how far the divider has to go before it comes back
// (NSSplitView). A collapsed neighbour takes no room, so its maximum does not limit the other item.
- (CGFloat) splitView: (NSSplitView *) splitView
        constrainMinCoordinate: (CGFloat) proposed
                   ofSubviewAt: (NSInteger) index {
    NSArray *subviews = [splitView subviews];

    if (index < 0 || index + 1 >= (NSInteger) [subviews count])
        return proposed;

    NSSplitViewItem *item = [self _itemOfSubview: [subviews objectAtIndex: index]];
    NSSplitViewItem *nextItem = [self _itemOfSubview: [subviews objectAtIndex: index + 1]];
    CGFloat start, length0, length1, result = proposed;

    [splitView _getRoomStart: &start length0: &length0 length1: &length1 aroundDividerAtIndex: index];
    if (item != nil && [item minimumThickness] >= 0)
        result = MAX(result, start + [item minimumThickness]);
    if (nextItem != nil && ![nextItem isCollapsed] && [nextItem maximumThickness] >= 0)
        result = MAX(result, start + length0 + length1 - [nextItem maximumThickness]);
    return result;
}

- (CGFloat) splitView: (NSSplitView *) splitView
        constrainMaxCoordinate: (CGFloat) proposed
                   ofSubviewAt: (NSInteger) index {
    NSArray *subviews = [splitView subviews];

    if (index < 0 || index + 1 >= (NSInteger) [subviews count])
        return proposed;

    NSSplitViewItem *item = [self _itemOfSubview: [subviews objectAtIndex: index]];
    NSSplitViewItem *nextItem = [self _itemOfSubview: [subviews objectAtIndex: index + 1]];
    CGFloat start, length0, length1, result = proposed;

    [splitView _getRoomStart: &start length0: &length0 length1: &length1 aroundDividerAtIndex: index];
    if (item != nil && [item maximumThickness] >= 0)
        result = MIN(result, start + [item maximumThickness]);
    if (nextItem != nil && [nextItem minimumThickness] >= 0)
        result = MIN(result, start + length0 + length1 - [nextItem minimumThickness]);
    return result;
}

// QUIRK: a thin divider may be hidden where no pane is left on one side of it, the last one only while
// hidesLastDivider (YES by default) is set; other divider styles are never hidden. Tier 2 (black-box),
// macOS 26. Test: tests/appkit-split-view-private-messages.m
- (BOOL) splitView: (NSSplitView *) splitView shouldHideDividerAtIndex: (int) index {
    if ([splitView dividerStyle] != NSSplitViewDividerStyleThin)
        return NO;
    return index + 2 < (int) [[splitView arrangedSubviews] count] || [self hidesLastDivider];
}

- (BOOL) hidesLastDivider {
    return ![objc_getAssociatedObject(self, &keepsLastDividerKey) boolValue];
}

- (void) setHidesLastDivider: (BOOL) flag {
    if (flag == [self hidesLastDivider])
        return;
    objc_setAssociatedObject(self, &keepsLastDividerKey, flag ? nil : [NSNumber numberWithBool: YES],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [_splitView adjustSubviews];
    [_splitView setNeedsUpdateConstraints: YES];
}

// The split view asks its delegate for an additional grabbable rectangle of a divider; the controller has none. Defined so that the
// catch-all stub forwarding at the end of this file does not answer (and log) it.
- (NSRect) splitView: (NSSplitView *) splitView additionalEffectiveRectOfDividerAtIndex: (NSInteger) index {
    return NSZeroRect;
}

// The controller keeps the grab rectangle the split view proposes. GUESS: what the macOS controller changes, if anything, is not
// observed. Defined so that a subclass calling super (an application does) gets a rectangle, not the catch-all stub forwarding below.
- (NSRect) splitView: (NSSplitView *) splitView
       effectiveRect: (NSRect) proposedEffectiveRect
        forDrawnRect: (NSRect) drawnRect
    ofDividerAtIndex: (NSInteger) index {
    return proposedEffectiveRect;
}

// A layout pass (a resize of the window, adding an item) splits the space between the items without looking at their limits, so
// once it is done every divider is put back where it is: setPosition:ofDividerAtIndex: clamps it to the limits above. The divider
// positions of items that are within their limits do not change. Twice, because moving a divider moves the space of its neighbour.
// On macOS the limits hold through resizes and divider moves (observed on macOS 26.7.3 and Mac OS X 10.14.4); layout there is
// constraint based, here it is done by the split view, so the controller reapplies the limits after each layout pass.
- (void) splitViewDidResizeSubviews: (NSNotification *) note {
    NSSplitView *splitView = [note object];

    if (splitView == nil || splitView != _splitView || [objc_getAssociatedObject(self, &applyingLimitsKey) boolValue])
        return;
    CGFloat boundsLength = [splitView isVertical] ? NSWidth([splitView bounds]) : NSHeight([splitView bounds]);
    if (boundsLength <= 0)
        return;

    NSArray *subviews = [splitView subviews];
    NSInteger pass, i;

    objc_setAssociatedObject(self, &applyingLimitsKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // A subview the split view collapsed (a divider dragged past its minimum) is a collapsed item: the wrapper tells its item
    // when it is hidden (NSSplitViewItem)
    // Putting the dividers back never collapses or expands an item (canCollapse is NO meanwhile), and does not overwrite
    // preferred lengths (clamping after a resize is not a user drag).
    for (pass = 0; pass < 2; pass++)
        for (i = 0; i + 1 < (NSInteger) [subviews count]; i++) {
            // A collapsed neighbour takes no room, so there is nothing to put back; and setPosition: would expand it
            if (![splitView isSubviewCollapsed: [subviews objectAtIndex: i]] &&
                ![splitView isSubviewCollapsed: [subviews objectAtIndex: i + 1]])
                [splitView _setPosition: [splitView _leadingEdgeOfDividerAtIndex: i]
                       ofDividerAtIndex: (int) i
                       recordingLengths: NO];
            subviews = [splitView subviews];
        }
    objc_setAssociatedObject(self, &applyingLimitsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The items that can collapse do so when the divider is dragged past their minimum (NSSplitView); an item's canCollapse
// says which.
- (BOOL) splitView: (NSSplitView *) splitView canCollapseSubview: (NSView *) subview {
    if ([objc_getAssociatedObject(self, &applyingLimitsKey) boolValue])
        return NO;
    return [[self _itemOfSubview: subview] canCollapse];
}

// Collapses the first sidebar item, or brings it back.
- (void) toggleSidebar: (id) sender {
    for (NSSplitViewItem *item in _splitViewItems)
        if ([item behavior] == NSSplitViewItemBehaviorSidebar) {
            [item setCollapsed: ![item isCollapsed]];
            return;
        }
}

- (void) setSplitView: (NSSplitView *) splitView {
    splitView = [splitView retain];
    if ([_splitView delegate] == self)
        [_splitView setDelegate: nil];
    NSSplitView *previous = _splitView;
    _splitView = splitView;
    [_splitView setDelegate: self];
    // A split view set after the view loaded replaces the one in the container (not when either is the view itself, which
    // -setView: can make). The replaced split view keeps tamic NO: no source says macOS restores it.
    if (_view != nil && previous != splitView && previous != _view && splitView != _view) {
        NSView *container = _view;
        for (NSLayoutConstraint *pin in [[[container constraints] copy] autorelease])
            if ([[pin identifier] hasPrefix: @"NSSplitViewController.SplitView."])
                [container removeConstraint: pin];
        [previous removeFromSuperview];
        [self _installSplitViewInContainer: container];
        for (NSUInteger i = 0; i < [_splitViewItems count]; i++)
            [self _addViewOfItemAtIndex: i];
    }
    [previous release];
}

- (NSArray *) splitViewItems {
    return _splitViewItems ? [[_splitViewItems copy] autorelease]
                           : [NSArray array];
}

- (void) setSplitViewItems: (NSArray *) items {
    items = [items copy];
    while ([_splitViewItems count] > 0)
        [self removeSplitViewItem: [_splitViewItems lastObject]];
    for (NSSplitViewItem *item in items)
        [self addSplitViewItem: item];
    [items release];
}

- (void) addSplitViewItem: (NSSplitViewItem *) item {
    [self insertSplitViewItem: item atIndex: [_splitViewItems count]];
}

// Attaches the wrapper of the item's view to the split view, after the wrapper of the previous item,
// and forwards the item's holdingPriority without clobbering existing preferred lengths.
// The wrapper of a collapsed item starts hidden.
- (void) _attachViewOfItemAtIndex: (NSUInteger) index {
    NSSplitView *splitView = [self splitView];
    NSSplitViewItem *item = [_splitViewItems objectAtIndex: index];
    NSView *view = [item _hostView];
    NSView *previous = index == 0 ? nil : [[_splitViewItems objectAtIndex: index - 1] _existingHostView];

    if (view == nil)
        return;
    [view removeFromSuperview];
    [view setHidden: [item isCollapsed]];
    [splitView addSubview: view
               positioned: previous ? NSWindowAbove : NSWindowBelow
               relativeTo: previous];
    [splitView _setHoldingPriority: [item holdingPriority]
                        forSubview: view
                  recordingLengths: NO];
}

- (void) _addViewOfItemAtIndex: (NSUInteger) index {
    [self _attachViewOfItemAtIndex: index];
    [[self splitView] adjustSubviews];
}

- (void) insertSplitViewItem: (NSSplitViewItem *) item
                     atIndex: (NSInteger) index
{
    NSViewController *viewController = [item viewController];

    if (viewController == nil || index < 0 ||
        index > (NSInteger) [_splitViewItems count])
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@] invalid item %@ or index %ld",
                            [self class], NSStringFromSelector(_cmd), item,
                            (long) index];
    // As for a child that is added again, which includes another item for the same controller.
    if ([self splitViewItemForViewController: viewController] != nil)
        return;

    [item retain];
    // Detach from a previous parent first, which may shift our own indices.
    if ([viewController parentViewController] != nil)
        [viewController removeFromParentViewController];
    if (index > (NSInteger) [_splitViewItems count])
        index = [_splitViewItems count];

    if (_splitViewItems == nil)
        _splitViewItems = [[NSMutableArray alloc] init];
    [_splitViewItems insertObject: item atIndex: index];
    [super insertChildViewController: viewController atIndex: index];
    if (_view != nil)
        [self _addViewOfItemAtIndex: index];
    [item release];
}

- (void) removeSplitViewItem: (NSSplitViewItem *) item {
    NSUInteger index = [_splitViewItems indexOfObjectIdenticalTo: item];

    if (index == NSNotFound)
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@] %@ is not an item of this controller",
                            [self class], NSStringFromSelector(_cmd), item];

    [item retain];
    if (_view != nil) {
        [[item _existingHostView] removeFromSuperview];
        [[self splitView] adjustSubviews];
    }
    [_splitViewItems removeObjectAtIndex: index];
    [super removeChildViewControllerAtIndex: index];
    [item release];
}

- (void) insertChildViewController: (NSViewController *) child
                           atIndex: (NSInteger) index
{
    // As the view controller of a split view item with accessories, this controller has those as children too, after
    // its own items.
    if (index > (NSInteger) [_splitViewItems count] && index <= (NSInteger) [[self childViewControllers] count])
        index = [_splitViewItems count];
    [self insertSplitViewItem:
                  [NSSplitViewItem splitViewItemWithViewController: child]
                      atIndex: index];
}

- (void) removeChildViewControllerAtIndex: (NSInteger) index {
    // An accessory removes itself from its split view item.
    if (index >= (NSInteger) [_splitViewItems count] && index < (NSInteger) [[self childViewControllers] count]) {
        [[[self childViewControllers] objectAtIndex: index] removeFromParentViewController];
        return;
    }
    [self removeSplitViewItem: [_splitViewItems objectAtIndex: index]];
}

- (NSSplitViewItem *) splitViewItemForViewController: (NSViewController *) viewController {
    for (NSSplitViewItem *item in _splitViewItems)
        if ([item viewController] == viewController)
            return item;
    return nil;
}

// The controller's view is a container with the split view inside it, pinned to the container's edges at priority 749, so a
// host that frames the controller's view (a view that takes -view of a split view controller) sizes the split view through
// those constraints, not through the split view's own frame. The container translates its autoresizing mask (mask 0); the split
// view does not.
// Evidence (tier 2): black-box observation on macOS 26.1: the split view's superview is a plain NSView that is the
// controller's -view, tamic YES, mask 0; four constraints owned by it, identifiers NSSplitViewController.SplitView.Leading,
// Trailing, Top and Bottom, priority 749, constant 0, tying the split view's edges to the container's (probe X26).
// Test: tests/appkit-splitviewcontroller-container.m
static NSString *const splitViewEdgeIdentifiers[4] = {
    @"NSSplitViewController.SplitView.Leading", @"NSSplitViewController.SplitView.Trailing",
    @"NSSplitViewController.SplitView.Top", @"NSSplitViewController.SplitView.Bottom"};

- (void) _installSplitViewInContainer: (NSView *) container {
    NSSplitView *splitView = [self splitView];
    NSLayoutAttribute edges[4] = {NSLayoutAttributeLeading, NSLayoutAttributeTrailing, NSLayoutAttributeTop, NSLayoutAttributeBottom};

    // The mask is what macOS 26.1 reports for the controller's split view (width | height sizable, probe X26); it matches the pins
    // while the split view starts at the container's frame (cocotron autoresizes subviews whatever tamic says). The container's first frame is the split view's frame here: macOS gives it a frame of its own
    // that X26 cannot tell from one inherited from the split view, so this is unverified.
    [splitView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [splitView setTranslatesAutoresizingMaskIntoConstraints: NO];
    [container addSubview: splitView];
    NSMutableArray *pins = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        // Trailing and bottom are written container-first, as the platform reports them.
        BOOL splitFirst = i == 0 || i == 2;
        NSLayoutConstraint *pin = [NSLayoutConstraint constraintWithItem: splitFirst ? (id) splitView : (id) container
                                                               attribute: edges[i] relatedBy: NSLayoutRelationEqual
                                                                  toItem: splitFirst ? (id) container : (id) splitView
                                                               attribute: edges[i] multiplier: 1 constant: 0];
        [pin setPriority: 749];
        [pin setIdentifier: splitViewEdgeIdentifiers[i]];
        [pins addObject: pin];
    }
    [container addConstraints: pins];
}

- (void) loadView {
    NSView *container = [[[NSView alloc] initWithFrame: [[self splitView] frame]] autorelease];

    [self _installSplitViewInContainer: container];
    [self setView: container];
    for (NSUInteger i = 0; i < [_splitViewItems count]; i++)
        [self _attachViewOfItemAtIndex: i];
    if ([_splitViewItems count] > 0)
        [[self splitView] adjustSubviews];
}

NS_STUB_FORWARDING

@end
