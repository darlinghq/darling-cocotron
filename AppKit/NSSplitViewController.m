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

#import <AppKit/NSClipView.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSUserInterfaceValidation.h>
#import <AppKit/NSStoryboard-Private.h>
#import <AppKit/NSSplitView.h>
#import <AppKit/NSSplitViewController.h>
#import <AppKit/NSSplitViewItem.h>
#import "NSSplitViewItemInternal.h"
#import <objc/runtime.h>
#include <float.h>
#include <math.h>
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
- (BOOL) _collapsesFromWindowResize;
@end

static const char sidebarMinimumKey;
static const char applyingLimitsKey;
static const char autoCollapsingKey;
static const char keepsLastDividerKey;

// Called above its definition. The compiler of the PowerPC slice does not look ahead in the implementation and would
// take the result for an object.
@interface NSSplitViewController (AutoCollapseForward)
- (CGFloat) _visibleMinimumLengthForSplitView: (NSSplitView *) splitView;
@end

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
        if ([coder containsValueForKey: @"NSSplitViewControllerMinimumThicknessForInlineDividers"])
            [self setMinimumThicknessForInlineSidebars: [coder decodeDoubleForKey: @"NSSplitViewControllerMinimumThicknessForInlineDividers"]];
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

- (CGFloat) minimumThicknessForInlineSidebars {
    NSNumber *minimum = objc_getAssociatedObject(self, &sidebarMinimumKey);
    return minimum != nil ? [minimum doubleValue] : NSSplitViewControllerAutomaticDimension;
}

- (void) setMinimumThicknessForInlineSidebars: (CGFloat) minimum {
    objc_setAssociatedObject(self, &sidebarMinimumKey, [NSNumber numberWithDouble: minimum], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [_splitView setNeedsUpdateConstraints: YES];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding])
        [coder encodeDouble: [self minimumThicknessForInlineSidebars] forKey: @"NSSplitViewControllerMinimumThicknessForInlineDividers"];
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
        // Its divider is thin (macOS 26.1, probe P1). Test: appkit-splitviewcontroller-divider-style.
        [_splitView setVertical: YES];
        [_splitView setDividerStyle: NSSplitViewDividerStyleThin];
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

// A double click on a divider collapses nothing (observed on macOS 10.14.4, 26.7.3 and 27.3, for collapsible items too;
// test: tests/appkit-layout-controls-api.m).
- (BOOL) splitView: (NSSplitView *) splitView shouldCollapseSubview: (NSView *) subview
        forDoubleClickOnDividerAtIndex: (NSInteger) index {
    return NO;
}

// The items that can collapse do so when the divider is dragged past their minimum (NSSplitView); an item's canCollapse
// says which.
- (BOOL) splitView: (NSSplitView *) splitView canCollapseSubview: (NSView *) subview {
    if ([objc_getAssociatedObject(self, &applyingLimitsKey) boolValue])
        return NO;
    return [[self _itemOfSubview: subview] canCollapse];
}

// In constraint-based layout, enforce each visible item's minimumThickness and maximumThickness at
// NSLayoutPriorityDragThatCannotResizeWindow (490): above proportional sharing (400) and holding
// priorities (250-261), yet below NSLayoutPriorityWindowSizeStayPut (500) so item limits never
// force-resize a floating window instead of letting collapsible panes yield.
- (void) _splitView: (NSSplitView *) splitView
        addItemLimitConstraintsTo: (NSMutableArray *) constraints
        forVisibleSubviews: (NSArray *) visible
        lengthAttribute: (NSLayoutAttribute) length {
    if (splitView != _splitView)
        return;
    for (NSView *subview in visible) {
        NSSplitViewItem *item = [self _itemOfSubview: subview];
        if (item == nil)
            continue;
        CGFloat minT = [item minimumThickness];
        CGFloat maxT = [item maximumThickness];
        BOOL hasMin = isfinite(minT) && minT >= 0;
        BOOL hasMax = isfinite(maxT) && maxT >= 0;
        if (hasMin && hasMax && maxT < minT)
            maxT = minT;
        if (hasMin) {
            NSLayoutConstraint *c = [NSLayoutConstraint constraintWithItem: subview
                                                                 attribute: length
                                                                 relatedBy: NSLayoutRelationGreaterThanOrEqual
                                                                    toItem: nil
                                                                 attribute: NSLayoutAttributeNotAnAttribute
                                                                multiplier: 1
                                                                  constant: minT];
            [c setPriority: NSLayoutPriorityDragThatCannotResizeWindow];
            [constraints addObject: c];
        }
        if (hasMax) {
            NSLayoutConstraint *c = [NSLayoutConstraint constraintWithItem: subview
                                                                 attribute: length
                                                                 relatedBy: NSLayoutRelationLessThanOrEqual
                                                                    toItem: nil
                                                                 attribute: NSLayoutAttributeNotAnAttribute
                                                                multiplier: 1
                                                                  constant: maxT];
            [c setPriority: NSLayoutPriorityDragThatCannotResizeWindow];
            [constraints addObject: c];
        }
    }
}

static int autoCollapsePriorityRank(NSSplitViewItem *item) {
    switch ([item behavior]) {
    case NSSplitViewItemBehaviorInspector:
        return 0;
    case NSSplitViewItemBehaviorSidebar:
        return 1;
    case NSSplitViewItemBehaviorContentList:
        return 2;
    default:
        return 3;
    }
}

static CGFloat directRequiredMinimumLength(NSView *view, BOOL vertical) {
    if (view == nil)
        return 0;
    NSLayoutAttribute attr = vertical ? NSLayoutAttributeWidth : NSLayoutAttributeHeight;
    CGFloat minLen = 0;
    for (NSLayoutConstraint *c in [view constraints]) {
        if (![c isActive] || [c priority] < NSLayoutPriorityRequired)
            continue;
        if ([c firstItem] == view && [c secondItem] == nil && [c firstAttribute] == attr &&
            ([c relation] == NSLayoutRelationGreaterThanOrEqual || [c relation] == NSLayoutRelationEqual)) {
            CGFloat val = [c constant];
            if (isfinite(val) && val > minLen)
                minLen = val;
        }
    }
    return minLen;
}

- (CGFloat) _dividerOverheadForSplitView: (NSSplitView *) splitView
                                arranged: (NSArray *) arranged
                            visibleCount: (NSUInteger) visibleCount
                           lastCollapsed: (BOOL) lastCollapsed {
    if (visibleCount == 0)
        return 0;
    CGFloat divider = [splitView dividerThickness];
    CGFloat total = visibleCount > 1 ? divider * (visibleCount - 1) : 0;
    // Account for a kept thin last divider gap (NSSplitView -updateConstraints startGap/endGap).
    if ([arranged count] >= 2 && [splitView dividerStyle] == NSSplitViewDividerStyleThin && ![self hidesLastDivider]) {
        if (lastCollapsed || visibleCount == 1)
            total += divider;
    }
    return total;
}

// Minimum length an item requires along the split axis without running the solver inside -layout:
// the largest of its explicit minimumThickness, direct Required width/height constraints on its
// wrapper or hosted view, and (for a nested same-axis NSSplitViewController) its visible minimum.
- (CGFloat) _minimumLengthForSubview: (NSView *) subview inSplitView: (NSSplitView *) splitView {
    BOOL vertical = [splitView isVertical];
    NSSplitViewItem *item = [self _itemOfSubview: subview];
    CGFloat result = 0;
    if (item != nil) {
        CGFloat minT = [item minimumThickness];
        if (isfinite(minT) && minT >= 0 && minT > result)
            result = minT;
        NSViewController *vc = [item viewController];
        if ([vc isKindOfClass: [NSSplitViewController class]]) {
            NSSplitViewController *childSVC = (NSSplitViewController *) vc;
            if (childSVC != self && [childSVC isViewLoaded] && [[childSVC splitView] isVertical] == vertical) {
                CGFloat nestedMin = [childSVC _visibleMinimumLengthForSplitView: [childSVC splitView]];
                if (isfinite(nestedMin) && nestedMin > result)
                    result = nestedMin;
            }
        }
    }
    CGFloat hostMin = directRequiredMinimumLength(subview, vertical);
    if (hostMin > result)
        result = hostMin;
    if ([subview isKindOfClass: [NSSplitViewItemHostView class]]) {
        CGFloat contentMin = directRequiredMinimumLength([(NSSplitViewItemHostView *) subview hostedView], vertical);
        if (contentMin > result)
            result = contentMin;
    }
    return result;
}

- (CGFloat) _visibleMinimumLengthForSplitView: (NSSplitView *) splitView {
    NSArray *arranged = [splitView arrangedSubviews];
    NSUInteger visibleCount = 0;
    CGFloat total = 0;
    for (NSView *subview in arranged) {
        if (![splitView isSubviewCollapsed: subview]) {
            total += [self _minimumLengthForSubview: subview inSplitView: splitView];
            visibleCount++;
        }
    }
    BOOL lastCollapsed = [arranged count] > 0 && [splitView isSubviewCollapsed: [arranged lastObject]];
    total += [self _dividerOverheadForSplitView: splitView
                                       arranged: arranged
                                   visibleCount: visibleCount
                                  lastCollapsed: lastCollapsed];
    return total;
}

// Automatically collapse collapsible items when a constraint-based split view is narrower than the
// combined minimum thickness of its visible items, and restore auto-collapsed items when room returns.
- (void) _splitViewDidLayoutWithConstraints: (NSSplitView *) splitView {
    if (splitView != _splitView || [_splitViewItems count] < 2)
        return;
    if ([objc_getAssociatedObject(self, &autoCollapsingKey) boolValue])
        return;
    // Wait for an ancestor split view that just collapsed/expanded a sibling before deciding here.
    for (NSView *anc = [splitView superview]; anc != nil; anc = [anc superview]) {
        if ([anc isKindOfClass: [NSSplitView class]] && [anc needsUpdateConstraints])
            return;
    }

    BOOL vertical = [splitView isVertical];
    CGFloat available = vertical ? NSWidth([splitView bounds]) : NSHeight([splitView bounds]);
    if (available <= 0.5)
        return;
    // A split view pinned to its controller container at 749 can exceed the container when required
    // child constraints overflow; measure against the container width so collapsible panes yield.
    NSView *superview = [splitView superview];
    if (superview != nil && ![superview isKindOfClass: [NSClipView class]]) {
        CGFloat supLen = vertical ? NSWidth([superview bounds]) : NSHeight([superview bounds]);
        // Not sized yet (the window's first layout): the split view's own width says nothing about the room.
        if (supLen <= 0.5)
            return;
        if (supLen < available)
            available = supLen;
    }

    NSArray *arranged = [splitView arrangedSubviews];
    NSUInteger visibleCount = 0;
    for (NSView *subview in arranged)
        if (![splitView isSubviewCollapsed: subview])
            visibleCount++;
    CGFloat sidebarMinimum = [self minimumThicknessForInlineSidebars];
    CGFloat visibleMinTotal = [self _visibleMinimumLengthForSplitView: splitView];

    objc_setAssociatedObject(self, &autoCollapsingKey, [NSNumber numberWithBool: YES], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        // A sidebar can leave the inline layout while it has too little room.
        if (sidebarMinimum >= 0 && available < sidebarMinimum && visibleCount > 1) {
            for (NSSplitViewItem *item in _splitViewItems) {
                if (visibleCount <= 1)
                    break;
                NSView *host = [item _existingHostView];
                if (host != nil && [arranged indexOfObjectIdenticalTo: host] != NSNotFound &&
                    [item behavior] == NSSplitViewItemBehaviorSidebar && [item _collapsesFromWindowResize] &&
                    ![splitView isSubviewCollapsed: host]) {
                    [item _setAutoCollapsedState: YES];
                    --visibleCount;
                    visibleMinTotal = [self _visibleMinimumLengthForSplitView: splitView];
                }
            }
        }
        if (visibleMinTotal > available + 0.5 && visibleCount > 1) {
            while (visibleMinTotal > available + 0.5 && visibleCount > 1) {
                NSSplitViewItem *victim = nil;
                int victimRank = 99;
                for (NSSplitViewItem *item in _splitViewItems) {
                    NSView *host = [item _existingHostView];
                    if (host == nil || [arranged indexOfObjectIdenticalTo: host] == NSNotFound)
                        continue;
                    if (![item _collapsesFromWindowResize] || [splitView isSubviewCollapsed: host])
                        continue;
                    int rank = autoCollapsePriorityRank(item);
                    // Prefer lower rank (inspector/sidebar first), breaking ties toward trailing edge.
                    if (victim == nil || rank <= victimRank) {
                        victim = item;
                        victimRank = rank;
                    }
                }
                if (victim == nil)
                    break;
                [victim _setAutoCollapsedState: YES];
                visibleCount--;
                visibleMinTotal = [self _visibleMinimumLengthForSplitView: splitView];
            }
        } else {
            // Restore auto-collapsed items in reverse priority order as space permits.
            BOOL restored;
            do {
                restored = NO;
                NSSplitViewItem *candidate = nil;
                int candidateRank = -1;
                for (NSSplitViewItem *item in _splitViewItems) {
                    NSView *host = [item _existingHostView];
                    if (host == nil || [arranged indexOfObjectIdenticalTo: host] == NSNotFound)
                        continue;
                    if (![item _isAutoCollapsed] || ![splitView isSubviewCollapsed: host])
                        continue;
                    if ([item behavior] == NSSplitViewItemBehaviorSidebar && available < sidebarMinimum)
                        continue;
                    CGFloat itemMin = [self _minimumLengthForSubview: host inSplitView: splitView];
                    NSView *last = [arranged lastObject];
                    BOOL oldLastCollapsed = last != nil && [splitView isSubviewCollapsed: last];
                    BOOL newLastCollapsed = last != nil && last != host && [splitView isSubviewCollapsed: last];
                    CGFloat oldDiv = [self _dividerOverheadForSplitView: splitView
                                                               arranged: arranged
                                                           visibleCount: visibleCount
                                                          lastCollapsed: oldLastCollapsed];
                    CGFloat newDiv = [self _dividerOverheadForSplitView: splitView
                                                               arranged: arranged
                                                           visibleCount: visibleCount + 1
                                                          lastCollapsed: newLastCollapsed];
                    CGFloat needed = (visibleMinTotal - oldDiv) + itemMin + newDiv;
                    if (needed > available + 0.5)
                        continue;
                    int rank = autoCollapsePriorityRank(item);
                    if (candidate == nil || rank > candidateRank) {
                        candidate = item;
                        candidateRank = rank;
                    }
                }
                if (candidate != nil) {
                    [candidate _setAutoCollapsedState: NO];
                    visibleCount++;
                    visibleMinTotal = [self _visibleMinimumLengthForSplitView: splitView];
                    restored = YES;
                }
            } while (restored);
        }
    } @finally {
        objc_setAssociatedObject(self, &autoCollapsingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// Collapses the first sidebar item, or brings it back.
- (void) toggleSidebar: (id) sender {
    for (NSSplitViewItem *item in _splitViewItems)
        if ([item behavior] == NSSplitViewItemBehaviorSidebar) {
            [item setCollapsed: ![item isCollapsed]];
            return;
        }
}

- (NSSplitViewItem *) _itemWithBehavior: (NSSplitViewItemBehavior) behavior {
    for (NSSplitViewItem *item in _splitViewItems)
        if ([item behavior] == behavior)
            return item;
    return nil;
}

- (void) toggleInspector: (id) sender {
    NSSplitViewItem *inspector = [self _itemWithBehavior: NSSplitViewItemBehaviorInspector];
    [inspector setCollapsed: ![inspector isCollapsed]];
}

// QUIRK: every other item is valid, also one without an action, and a menu item for the sidebar is titled after what it
// will do. Not documented. Evidence: black-box observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-layout-controls-api.m
- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item {
    SEL action = [item action];
    if (action == NULL)
        return YES;
    if (sel_isEqual(action, @selector(toggleSidebar:))) {
        NSSplitViewItem *sidebar = [self _itemWithBehavior: NSSplitViewItemBehaviorSidebar];
        if (sidebar != nil && [(id) item isKindOfClass: [NSMenuItem class]])
            [(NSMenuItem *) item setTitle: [sidebar isCollapsed]
                    ? NSLocalizedStringFromTableInBundle(@"Show Sidebar", nil, [NSBundle bundleForClass: [NSSplitViewController class]], nil)
                    : NSLocalizedStringFromTableInBundle(@"Hide Sidebar", nil, [NSBundle bundleForClass: [NSSplitViewController class]], nil)];
        return [sidebar canCollapse];
    }
    if (sel_isEqual(action, @selector(toggleInspector:)))
        return [[self _itemWithBehavior: NSSplitViewItemBehaviorInspector] canCollapse];
    return YES;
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
    [item _clearAutoCollapsed];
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
