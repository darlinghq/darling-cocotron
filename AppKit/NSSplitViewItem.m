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

// AppKit is built for an older minimum than the macOS 26 of the accessory class, which it declares itself.
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

#import "NSSplitViewItemInternal.h"
#import <AppKit/NSSplitView.h>
#import <AppKit/NSSplitViewItem.h>
#import <AppKit/NSView.h>
#import <AppKit/NSViewController.h>
#import "NSStubForwarding-Private.h"
#include <math.h>

const CGFloat NSSplitViewItemUnspecifiedDimension = -1.0;

// The thickness limits an item starts with. The inspector's 270 is documented for macOS 14 and later;
// the others are the system standards observed on macOS 26.7.3 and Mac OS X 10.14.4 (identical where
// both have the item; black-box, probe splititem.m): a sidebar has a minimum of 140, a content list of 200,
// neither has a maximum.
static const CGFloat inspectorThickness = 270;

static CGFloat defaultMinimumThickness(NSSplitViewItemBehavior behavior) {
    switch (behavior) {
    case NSSplitViewItemBehaviorInspector:
        return inspectorThickness;
    case NSSplitViewItemBehaviorSidebar:
        return 140;
    case NSSplitViewItemBehaviorContentList:
        return 200;
    default:
        return NSSplitViewItemUnspecifiedDimension;
    }
}

static CGFloat defaultMaximumThickness(NSSplitViewItemBehavior behavior) {
    return behavior == NSSplitViewItemBehaviorInspector ? inspectorThickness
                                                        : NSSplitViewItemUnspecifiedDimension;
}

// QUIRK: the automatic maximum thickness and the preferred fraction of a new sidebar or content list, which the header says
// are unspecified. Evidence: black-box observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2).
// Test: tests/appkit-layout-controls-api.m
static void setAutomaticSizing(NSSplitViewItem *item, NSSplitViewItemBehavior behavior) {
    CGFloat maximum = NSSplitViewItemUnspecifiedDimension, fraction = NSSplitViewItemUnspecifiedDimension;
    if (behavior == NSSplitViewItemBehaviorSidebar) {
        maximum = 250;
        fraction = 0.15;
    } else if (behavior == NSSplitViewItemBehaviorContentList) {
        maximum = 576;
        fraction = 0.33;
    }
    [item setAutomaticMaximumThickness: maximum];
    [item setPreferredThicknessFraction: fraction];
}

// The view that holds the view of an item in the split view. On macOS the view of an item is not an arranged subview of the
// split view itself: it sits in a wrapper view, which is the arranged subview (observed on macOS 26.7.3 and Mac OS X 10.14.4,
// public API only; the wrapper is a constraint-based view that the item view is pinned to on all four edges, and the item
// view is constraint-based as well). Collapsing hides the wrapper. Test: tests/appkit-split-view-item-wrapper.m
@interface NSSplitView (NSSplitViewItemHoldingPrioritySupport)
- (void) _setHoldingPriority: (NSLayoutPriority) priority
                  forSubview: (NSView *) subview
            recordingLengths: (BOOL) recordLengths;
@end

@interface NSSplitViewItem ()
- (void) _hostViewDidSetHidden: (BOOL) hidden;
@end

@implementation NSSplitViewItemHostView

// Not retained: the item owns its wrapper.
- (void) setItem: (NSSplitViewItem *) item {
    _item = item;
}

// The item's collapsed state is that of its wrapper whoever hides it: the item itself, the split view when a divider is dragged
// past the minimum of the item, or the application (observed on macOS 26.7.3 and Mac OS X 10.14.4: after the application hid
// the wrapper the item reported itself collapsed).
- (void) setHidden: (BOOL) hidden {
    [super setHidden: hidden];
    [_item _hostViewDidSetHidden: [self isHidden]];
}

- (NSView *) hostedView {
    return [_content superview] == self ? _content : nil;
}

- (void) setAccessory: (id) accessory {
    _accessory = accessory;
}

- (void) setBottomPinned: (BOOL) pinned {
    if (_bottomPin == nil || pinned != _bottomReleased)
        return;
    _bottomReleased = !pinned;
    if (pinned)
        [self addConstraint: _bottomPin];
    else
        [self removeConstraint: _bottomPin];
}

// Something in an accessory that its height depends on changed: it is measured in the next constraint update, not in
// the middle of the change.
- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview {
    [super _subviewIntrinsicContentSizeDidChange: subview];
    if (_accessory != nil)
        [self setNeedsUpdateConstraints: YES];
}

- (void) _subtreeConstraintsDidChange {
    [super _subtreeConstraintsDidChange];
    if (_accessory != nil)
        [self setNeedsUpdateConstraints: YES];
}

- (void) updateConstraints {
    if ([_accessory _measure])
        [[_accessory _splitViewItem] _tileAccessories];
    [super updateConstraints];
}

- (void) _forgetContent {
    [_content release];
    [_topPin release];
    [_bottomPin release];
    _content = nil;
    _topPin = _bottomPin = nil;
    _bottomReleased = NO;
}

- (void) hostView: (NSView *) view {
    NSView *current = [self hostedView];

    if (current == view)
        return;
    [current removeFromSuperview];
    [self _forgetContent];
    if (view == nil)
        return;
    [view removeFromSuperview];
    [self addSubview: view];
    [view setFrame: [self bounds]];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    _content = [view retain];
    _topPin = [[NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeTop relatedBy: NSLayoutRelationEqual
                                               toItem: self attribute: NSLayoutAttributeTop multiplier: 1 constant: 0] retain];
    _bottomPin = [[NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeBottom relatedBy: NSLayoutRelationEqual
                                                  toItem: self attribute: NSLayoutAttributeBottom multiplier: 1 constant: 0] retain];
    [self addConstraints: [NSArray arrayWithObjects:
        [NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeLeading relatedBy: NSLayoutRelationEqual
                                        toItem: self attribute: NSLayoutAttributeLeading multiplier: 1 constant: 0],
        [NSLayoutConstraint constraintWithItem: view attribute: NSLayoutAttributeTrailing relatedBy: NSLayoutRelationEqual
                                        toItem: self attribute: NSLayoutAttributeTrailing multiplier: 1 constant: 0],
        _topPin, _bottomPin, nil]];
}

- (void) _place: (NSSplitViewItemAccessoryViewController *) accessory at: (NSRect) frame mask: (NSUInteger) mask {
    NSView *container = [accessory _containerView];

    [container setAutoresizingMask: mask];
    [container setHidden: [accessory isHidden]];
    if ([accessory isHidden])
        [(NSSplitViewItemHostView *) container setBottomPinned: NO];
    [container setFrame: frame];
    if (![accessory isHidden])
        [(NSSplitViewItemHostView *) container setBottomPinned: YES];
    if ([container superview] != self)
        [self addSubview: container];
}

// Recorded on macOS 26.7.3 (https://github.com/cristim/darling/actions/runs/51998759136): there are 9 points above and
// below each bar of height 0, 9 above a top bar of 40 too, and both lists run from top to bottom. GUESS: 9 below a
// taller bar, and around a taller bottom bar, inferred from these. What the points come from is not known.
static const CGFloat accessoryMargin = 9;

// The top accessories stack down from the top edge and the bottom ones end at the bottom edge. macOS keeps the item's
// view at its full size and gives it these amounts as safe area insets. Darling deliberately gives it what is left
// instead: NSScrollView does not follow safe area insets here, so content would disappear behind the bars.
// GUESS: a hidden accessory takes no points at all.
- (void) tile {
    NSRect bounds = [self bounds];
    CGFloat top = 0, bottom = 0;
    NSMutableArray *shown = [NSMutableArray array];

    for (NSSplitViewItemAccessoryViewController *accessory in [_item _accessoriesAtTop: YES]) {
        if ([shown indexOfObjectIdenticalTo: accessory] != NSNotFound)
            continue;
        [shown addObject: accessory];
        CGFloat height = [accessory isHidden] ? 0 : [accessory _accessoryHeight];
        CGFloat margin = [accessory isHidden] ? 0 : accessoryMargin;

        top += margin + height;
        [self _place: accessory at: NSMakeRect(NSMinX(bounds), NSMaxY(bounds) - top, NSWidth(bounds), height)
                mask: NSViewWidthSizable | NSViewMinYMargin];
        top += margin;
    }
    for (NSSplitViewItemAccessoryViewController *accessory in [[_item _accessoriesAtTop: NO] reverseObjectEnumerator]) {
        if ([shown indexOfObjectIdenticalTo: accessory] != NSNotFound)
            continue;
        [shown addObject: accessory];
        CGFloat height = [accessory isHidden] ? 0 : [accessory _accessoryHeight];
        CGFloat margin = [accessory isHidden] ? 0 : accessoryMargin;

        bottom += margin;
        [self _place: accessory at: NSMakeRect(NSMinX(bounds), NSMinY(bounds) + bottom, NSWidth(bounds), height)
                mask: NSViewWidthSizable | NSViewMaxYMargin];
        bottom += height + margin;
    }
    if ([_topPin constant] != top)
        [_topPin setConstant: top];
    if ([_bottomPin constant] != -bottom)
        [_bottomPin setConstant: -bottom];
    CGFloat height = MAX(0, NSHeight(bounds) - top - bottom);

    // A view that lost its bottom pin keeps its height, at the top.
    if (_bottomReleased) {
        height = NSHeight([[self hostedView] frame]);
        bottom = NSHeight(bounds) - height;
    }
    [[self hostedView] setFrame: NSMakeRect(NSMinX(bounds), NSMinY(bounds) + bottom, NSWidth(bounds), height)];
}

// A frame-based layout of the split view sets the frame of the wrapper without a layout pass: the views in it follow.
- (void) resizeSubviewsWithOldSize: (NSSize) oldSize {
    [self tile];
}

- (void) dealloc {
    [self _forgetContent];
    [super dealloc];
}

@end

@implementation NSSplitViewItem

// The wrapper of the item's view, made when the item's view controller has a view; nil before. It follows the view of the
// view controller when that is replaced.
- (NSView *) _hostView {
    NSViewController *viewController = NS_EXTRA(NSSplitViewItem, self)->_viewController;
    NSView *view = [viewController view];

    if (view == nil)
        return NS_EXTRA(NSSplitViewItem, self)->_hostView;
    if (NS_EXTRA(NSSplitViewItem, self)->_hostView == nil) {
        NSSplitViewItemHostView *host = [[NSSplitViewItemHostView alloc] initWithFrame: [view frame]];

        [host setTranslatesAutoresizingMaskIntoConstraints: NO];
        [host setItem: self];
        [host setHidden: NS_EXTRA(NSSplitViewItem, self)->_collapsed];
        NS_EXTRA(NSSplitViewItem, self)->_hostView = host;
    }
    [(NSSplitViewItemHostView *) NS_EXTRA(NSSplitViewItem, self)->_hostView hostView: view];
    [self _tileAccessories];
    return NS_EXTRA(NSSplitViewItem, self)->_hostView;
}

- (void) _hostViewDidSetHidden: (BOOL) hidden {
    NS_EXTRA(NSSplitViewItem, self)->_collapsed = hidden;
    if (NS_EXTRA(NSSplitViewItem, self)->_applyingAutoCollapse) {
        NS_EXTRA(NSSplitViewItem, self)->_applyingAutoCollapse = NO;
    } else {
        NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = NO;
    }
}

- (BOOL) _isAutoCollapsed {
    return NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed;
}

- (void) _clearAutoCollapsed {
    NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = NO;
}

- (void) _setAutoCollapsedState: (BOOL) collapsed {
    NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;
    if (host == nil)
        return;

    NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = collapsed;
    NS_EXTRA(NSSplitViewItem, self)->_collapsed = collapsed;
    if ([host isHidden] == collapsed)
        return;
    NS_EXTRA(NSSplitViewItem, self)->_applyingAutoCollapse = YES;
    @try {
        [host setHidden: collapsed];
    } @finally {
        NS_EXTRA(NSSplitViewItem, self)->_applyingAutoCollapse = NO;
    }
    if ([host isHidden] != collapsed) {
        NS_EXTRA(NSSplitViewItem, self)->_collapsed = [host isHidden];
        NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = NO;
    }
}

- (NSView *) _existingHostView {
    return NS_EXTRA(NSSplitViewItem, self)->_hostView;
}

- (BOOL) isCollapsed {
    return NS_EXTRA(NSSplitViewItem, self)->_collapsed;
}

// Collapsing hides the wrapper of the item's view (the arranged subview of the split view), never the item's view, and the
// split view that holds the wrapper lays out again without it. An item whose wrapper does not exist yet only records the state;
// the wrapper starts hidden when the split view controller makes it.
- (void) setCollapsed: (BOOL) collapsed {
    NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;

    NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = NO;
    NS_EXTRA(NSSplitViewItem, self)->_collapsed = collapsed;
    if (host == nil || [host isHidden] == collapsed)
        return;
    [host setHidden: collapsed]; // also records the state in the item, which is the same

    if ([[host superview] isKindOfClass: [NSSplitView class]])
        [(NSSplitView *) [host superview] adjustSubviews];
}

// GUESS: only stored. No public property of the item changes with it on macOS 26 (Tier 2, black-box),
// and what it draws is not observed. Test: tests/appkit-split-view-private-messages.m
- (BOOL) _hasBaseVibrancyEffect {
    return NS_EXTRA(NSSplitViewItem, self)->_hasBaseVibrancyEffect;
}

- (void) _setHasBaseVibrancyEffect: (BOOL) flag {
    NS_EXTRA(NSSplitViewItem, self)->_hasBaseVibrancyEffect = flag;
}

- (BOOL) canCollapse {
    return NS_EXTRA(NSSplitViewItem, self)->_canCollapse;
}

- (void) setCanCollapse: (BOOL) canCollapse {
    BOOL changed = NS_EXTRA(NSSplitViewItem, self)->_canCollapse != canCollapse;
    NS_EXTRA(NSSplitViewItem, self)->_canCollapse = canCollapse;
    if (NS_EXTRA(NSSplitViewItem, self)->_behavior == NSSplitViewItemBehaviorSidebar)
        NS_EXTRA(NSSplitViewItem, self)->_collapseFromWindowResize = canCollapse ? 1 : -1; // documented
    if (!canCollapse)
        NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = NO;
    if (changed) {
        NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;
        if ([[host superview] isKindOfClass: [NSSplitView class]]) {
            [(NSSplitView *) [host superview] setNeedsUpdateConstraints: YES];
            [(NSSplitView *) [host superview] setNeedsLayout: YES];
        }
    }
}

- (NSLayoutPriority) holdingPriority {
    return NS_EXTRA(NSSplitViewItem, self)->_holdingPriority;
}

- (void) setHoldingPriority: (NSLayoutPriority) holdingPriority {
    NS_EXTRA(NSSplitViewItem, self)->_holdingPriority = holdingPriority;
    NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;
    if ([[host superview] isKindOfClass: [NSSplitView class]]) {
        NSSplitView *splitView = (NSSplitView *) [host superview];
        NSUInteger visibleCount = 0;
        for (NSView *subview in [splitView arrangedSubviews])
            if (![splitView isSubviewCollapsed: subview])
                ++visibleCount;
        [splitView _setHoldingPriority: holdingPriority
                            forSubview: host
                      recordingLengths: visibleCount > 1];
    }
}

- (NSSplitViewItemBehavior) behavior {
    return NS_EXTRA(NSSplitViewItem, self)->_behavior;
}

// Not in the public NSSplitViewItem header (the property is declared readonly);
// SwiftUI's NavigationSplitViewController calls -setBehavior: directly.
- (void) setBehavior: (NSSplitViewItemBehavior) behavior {
    NS_EXTRA(NSSplitViewItem, self)->_behavior = behavior;
}

// The automatic maximum and the preferred fraction are for the sizes the split view picks by itself when the window enters
// full screen or a divider is clicked twice. Nothing here does that, so both are only stored.
- (CGFloat) automaticMaximumThickness {
    return NS_EXTRA(NSSplitViewItem, self)->_automaticMaximumThickness;
}

- (void) setAutomaticMaximumThickness: (CGFloat) thickness {
    NS_EXTRA(NSSplitViewItem, self)->_automaticMaximumThickness = thickness;
}

- (CGFloat) preferredThicknessFraction {
    return NS_EXTRA(NSSplitViewItem, self)->_preferredThicknessFraction;
}

- (void) setPreferredThicknessFraction: (CGFloat) fraction {
    NS_EXTRA(NSSplitViewItem, self)->_preferredThicknessFraction = fraction;
}

- (BOOL) canCollapseFromWindowResize {
    if (NS_EXTRA(NSSplitViewItem, self)->_collapseFromWindowResize != 0)
        return NS_EXTRA(NSSplitViewItem, self)->_collapseFromWindowResize > 0;
    return NS_EXTRA(NSSplitViewItem, self)->_behavior == NSSplitViewItemBehaviorSidebar;
}

- (void) setCanCollapseFromWindowResize: (BOOL) flag {
    NS_EXTRA(NSSplitViewItem, self)->_collapseFromWindowResize = flag ? 1 : -1;
    NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;
    if ([[host superview] isKindOfClass: [NSSplitView class]])
        [(NSSplitView *) [host superview] setNeedsLayout: YES];
}

// An item that was not told whether it can collapse from a window resize does so if it can collapse at all. macOS
// keeps the window wide enough for it instead (observed on 26.7.3 and 27.3), which the window does not do here.
- (BOOL) _collapsesFromWindowResize {
    int told = NS_EXTRA(NSSplitViewItem, self)->_collapseFromWindowResize;
    return told != 0 ? told > 0 : NS_EXTRA(NSSplitViewItem, self)->_canCollapse;
}

- (CGFloat) minimumThickness {
    return NS_EXTRA(NSSplitViewItem, self)->_minimumThickness;
}

- (void) setMinimumThickness: (CGFloat) minimumThickness {
    CGFloat previous = NS_EXTRA(NSSplitViewItem, self)->_minimumThickness;
    if (previous == minimumThickness || (isnan(previous) && isnan(minimumThickness)))
        return;
    NS_EXTRA(NSSplitViewItem, self)->_minimumThickness = minimumThickness;
    NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;
    if ([[host superview] isKindOfClass: [NSSplitView class]])
        [(NSSplitView *) [host superview] setNeedsUpdateConstraints: YES];
}

- (CGFloat) maximumThickness {
    return NS_EXTRA(NSSplitViewItem, self)->_maximumThickness;
}

- (void) setMaximumThickness: (CGFloat) maximumThickness {
    CGFloat previous = NS_EXTRA(NSSplitViewItem, self)->_maximumThickness;
    if (previous == maximumThickness || (isnan(previous) && isnan(maximumThickness)))
        return;
    NS_EXTRA(NSSplitViewItem, self)->_maximumThickness = maximumThickness;
    NSView *host = NS_EXTRA(NSSplitViewItem, self)->_hostView;
    if ([[host superview] isKindOfClass: [NSSplitView class]])
        [(NSSplitView *) [host superview] setNeedsUpdateConstraints: YES];
}

- (NSSplitViewItemCollapseBehavior) collapseBehavior {
    return NS_EXTRA(NSSplitViewItem, self)->_collapseBehavior;
}

- (void) setCollapseBehavior: (NSSplitViewItemCollapseBehavior) collapseBehavior {
    NS_EXTRA(NSSplitViewItem, self)->_collapseBehavior = collapseBehavior;
}

- (BOOL) isSpringLoaded {
    return NS_EXTRA(NSSplitViewItem, self)->_springLoaded;
}

- (void) setSpringLoaded: (BOOL) springLoaded {
    NS_EXTRA(NSSplitViewItem, self)->_springLoaded = springLoaded;
}

- (BOOL) allowsFullHeightLayout {
    return NS_EXTRA(NSSplitViewItem, self)->_allowsFullHeightLayout;
}

- (void) setAllowsFullHeightLayout: (BOOL) allowsFullHeightLayout {
    NS_EXTRA(NSSplitViewItem, self)->_allowsFullHeightLayout = allowsFullHeightLayout;
}

- (NSTitlebarSeparatorStyle) titlebarSeparatorStyle {
    return NS_EXTRA(NSSplitViewItem, self)->_titlebarSeparatorStyle;
}

- (void) setTitlebarSeparatorStyle: (NSTitlebarSeparatorStyle) titlebarSeparatorStyle {
    NS_EXTRA(NSSplitViewItem, self)->_titlebarSeparatorStyle = titlebarSeparatorStyle;
}

- (BOOL) automaticallyAdjustsSafeAreaInsets {
    return NS_EXTRA(NSSplitViewItem, self)->_automaticallyAdjustsSafeAreaInsets;
}

- (void) setAutomaticallyAdjustsSafeAreaInsets: (BOOL) automaticallyAdjustsSafeAreaInsets {
    NS_EXTRA(NSSplitViewItem, self)->_automaticallyAdjustsSafeAreaInsets = automaticallyAdjustsSafeAreaInsets;
}

- (BOOL) isAnimating {
    return NO;
}

+ (instancetype) splitViewItemWithViewController: (NSViewController *) viewController {
    NSSplitViewItem *item = [[[self alloc] init] autorelease];
    [item setViewController: viewController];
    return item;
}

+ (instancetype) sidebarWithViewController: (NSViewController *) viewController {
    NSSplitViewItem *item = [self splitViewItemWithViewController: viewController];
    NS_EXTRA(NSSplitViewItem, item)->_behavior = NSSplitViewItemBehaviorSidebar;
    NS_EXTRA(NSSplitViewItem, item)->_canCollapse = YES;
    NS_EXTRA(NSSplitViewItem, item)->_holdingPriority = NSLayoutPriorityDefaultLow + 10;
    NS_EXTRA(NSSplitViewItem, item)->_minimumThickness = defaultMinimumThickness(NSSplitViewItemBehaviorSidebar);
    setAutomaticSizing(item, NSSplitViewItemBehaviorSidebar);
    NS_EXTRA(NSSplitViewItem, item)->_springLoaded = YES;
    return item;
}

+ (instancetype) contentListWithViewController: (NSViewController *) viewController {
    NSSplitViewItem *item = [self splitViewItemWithViewController: viewController];
    NS_EXTRA(NSSplitViewItem, item)->_behavior = NSSplitViewItemBehaviorContentList;
    NS_EXTRA(NSSplitViewItem, item)->_holdingPriority = NSLayoutPriorityDefaultLow + 5;
    NS_EXTRA(NSSplitViewItem, item)->_minimumThickness = defaultMinimumThickness(NSSplitViewItemBehaviorContentList);
    setAutomaticSizing(item, NSSplitViewItemBehaviorContentList);
    return item;
}

+ (instancetype) inspectorWithViewController: (NSViewController *) viewController {
    NSSplitViewItem *item = [self splitViewItemWithViewController: viewController];
    NS_EXTRA(NSSplitViewItem, item)->_behavior = NSSplitViewItemBehaviorInspector;
    NS_EXTRA(NSSplitViewItem, item)->_canCollapse = YES;
    NS_EXTRA(NSSplitViewItem, item)->_holdingPriority = NSLayoutPriorityDefaultLow + 11;
    NS_EXTRA(NSSplitViewItem, item)->_minimumThickness = inspectorThickness;
    NS_EXTRA(NSSplitViewItem, item)->_maximumThickness = inspectorThickness;
    return item;
}

- (instancetype) init {
    if ((self = [super init])) {
        NS_EXTRA(NSSplitViewItem, self)->_holdingPriority = NSLayoutPriorityDefaultLow;
        NS_EXTRA(NSSplitViewItem, self)->_minimumThickness = NSSplitViewItemUnspecifiedDimension;
        NS_EXTRA(NSSplitViewItem, self)->_maximumThickness = NSSplitViewItemUnspecifiedDimension;
        NS_EXTRA(NSSplitViewItem, self)->_automaticMaximumThickness = NSSplitViewItemUnspecifiedDimension;
        NS_EXTRA(NSSplitViewItem, self)->_preferredThicknessFraction = NSSplitViewItemUnspecifiedDimension;
        NS_EXTRA(NSSplitViewItem, self)->_allowsFullHeightLayout = YES;
        NS_EXTRA(NSSplitViewItem, self)->_titlebarSeparatorStyle = NSTitlebarSeparatorStyleAutomatic;
        NS_EXTRA(NSSplitViewItem, self)->_automaticallyAdjustsSafeAreaInsets = NO;
    }
    return self;
}

// Key names follow GNUstep's NSSplitViewItem (libs-gui, LGPL-2.1+).
- (instancetype) initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@] requires a keyed coder", [self class],
                            NSStringFromSelector(_cmd)];
    if ((self = [self init]) == nil)
        return nil;

    [self setViewController: [coder decodeObjectForKey: @"NSSplitViewItemViewController"]];
    if ([coder containsValueForKey: @"NSHoldingPriority"])
        NS_EXTRA(NSSplitViewItem, self)->_holdingPriority = [coder decodeFloatForKey: @"NSHoldingPriority"];
    NS_EXTRA(NSSplitViewItem, self)->_collapsed = [coder decodeBoolForKey: @"NSCollapsed"];
    NS_EXTRA(NSSplitViewItem, self)->_behavior = [coder decodeIntegerForKey: @"NSBehavior"];
    // The keys of the two newer properties are those of macOS 26.7.3's keyed archive of an item.
    if ([coder containsValueForKey: @"NSSplitViewItemTitlebarSeparatorStyle"])
        NS_EXTRA(NSSplitViewItem, self)->_titlebarSeparatorStyle =
                (NSTitlebarSeparatorStyle)[coder decodeIntegerForKey: @"NSSplitViewItemTitlebarSeparatorStyle"];
    if ([coder containsValueForKey: @"NSSplitViewItemAutomaticallyAdjustsSafeAreaInsets"])
        NS_EXTRA(NSSplitViewItem, self)->_automaticallyAdjustsSafeAreaInsets =
                [coder decodeBoolForKey: @"NSSplitViewItemAutomaticallyAdjustsSafeAreaInsets"];
    // The limits of a decoded item start from those of its behavior; they are not decoded (their keys are
    // not documented).
    NSSplitViewItemBehavior behavior = NS_EXTRA(NSSplitViewItem, self)->_behavior;
    NS_EXTRA(NSSplitViewItem, self)->_minimumThickness = defaultMinimumThickness(behavior);
    NS_EXTRA(NSSplitViewItem, self)->_maximumThickness = defaultMaximumThickness(behavior);
    setAutomaticSizing(self, behavior);
    if ([coder containsValueForKey: @"NSSplitViewItemAutomaticMaximumThickness"])
        NS_EXTRA(NSSplitViewItem, self)->_automaticMaximumThickness =
                [coder decodeDoubleForKey: @"NSSplitViewItemAutomaticMaximumThickness"];
    if ([coder containsValueForKey: @"NSSplitViewItemPreferredThicknessFraction"])
        NS_EXTRA(NSSplitViewItem, self)->_preferredThicknessFraction =
                [coder decodeFloatForKey: @"NSSplitViewItemPreferredThicknessFraction"];
    if ([coder containsValueForKey: @"NSSplitViewItemCanCollapseFromWindowResize"] &&
        [coder decodeBoolForKey: @"NSSplitViewItemCanCollapseFromWindowResize"] != [self canCollapseFromWindowResize])
        [self setCanCollapseFromWindowResize: ![self canCollapseFromWindowResize]];
    NS_EXTRA(NSSplitViewItem, self)->_springLoaded = behavior == NSSplitViewItemBehaviorSidebar;
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException
                    format: @"-[%@ %@] requires a keyed coder", [self class],
                            NSStringFromSelector(_cmd)];
    [coder encodeDouble: [self automaticMaximumThickness] forKey: @"NSSplitViewItemAutomaticMaximumThickness"];
    [coder encodeFloat: [self preferredThicknessFraction] forKey: @"NSSplitViewItemPreferredThicknessFraction"];
    [coder encodeBool: [self canCollapseFromWindowResize] forKey: @"NSSplitViewItemCanCollapseFromWindowResize"];
    [coder encodeObject: NS_EXTRA(NSSplitViewItem, self)->_viewController
                 forKey: @"NSSplitViewItemViewController"];
    [coder encodeFloat: NS_EXTRA(NSSplitViewItem, self)->_holdingPriority
                forKey: @"NSHoldingPriority"];
    [coder encodeBool: NS_EXTRA(NSSplitViewItem, self)->_collapsed
               forKey: @"NSCollapsed"];
    [coder encodeInteger: NS_EXTRA(NSSplitViewItem, self)->_behavior
                  forKey: @"NSBehavior"];
    [coder encodeInteger: NS_EXTRA(NSSplitViewItem, self)->_titlebarSeparatorStyle
                  forKey: @"NSSplitViewItemTitlebarSeparatorStyle"];
    [coder encodeBool: NS_EXTRA(NSSplitViewItem, self)->_automaticallyAdjustsSafeAreaInsets
               forKey: @"NSSplitViewItemAutomaticallyAdjustsSafeAreaInsets"];
}

- (void) dealloc {
    [self _releaseAccessories];
    [(NSSplitViewItemHostView *) NS_EXTRA(NSSplitViewItem, self)->_hostView setItem: nil];
    [NS_EXTRA(NSSplitViewItem, self)->_hostView release];
    [NS_EXTRA(NSSplitViewItem, self)->_viewController release];
    NS_EXTRA_FREE(NSSplitViewItem, self);
    [super dealloc];
}

- (NSViewController *) viewController {
    return NS_EXTRA(NSSplitViewItem, self)->_viewController;
}

- (void) setViewController: (NSViewController *) viewController {
    viewController = [viewController retain];
    for (int top = 0; top < 2; top++)
        for (id accessory in [self _listAtTop: top])
            [accessory _setAccessoryParent: viewController];
    [NS_EXTRA(NSSplitViewItem, self)->_viewController release];
    NS_EXTRA(NSSplitViewItem, self)->_viewController = viewController;
    // The wrapper belongs to the view controller's view: a new view controller gets a new wrapper
    [NS_EXTRA(NSSplitViewItem, self)->_hostView removeFromSuperview];
    [(NSSplitViewItemHostView *) NS_EXTRA(NSSplitViewItem, self)->_hostView setItem: nil];
    [NS_EXTRA(NSSplitViewItem, self)->_hostView release];
    NS_EXTRA(NSSplitViewItem, self)->_hostView = nil;
    NS_EXTRA(NSSplitViewItem, self)->_autoCollapsed = NO;
}

// Not part of -tile: measuring a constraint based view is not for the middle of a layout pass.
- (void) _tileAccessories {
    [self _measureAccessories];
    [(NSSplitViewItemHostView *) NS_EXTRA(NSSplitViewItem, self)->_hostView tile];
}

- (NSMutableArray *) _listAtTop: (BOOL) top {
    NSMutableArray **list = top ? &NS_EXTRA(NSSplitViewItem, self)->_topAccessories
                                : &NS_EXTRA(NSSplitViewItem, self)->_bottomAccessories;

    if (*list == nil)
        *list = [[NSMutableArray alloc] init];
    return *list;
}

- (BOOL) _measureAccessories {
    BOOL changed = NO;

    for (int top = 0; top < 2; top++)
        for (NSSplitViewItemAccessoryViewController *accessory in [self _accessoriesAtTop: top]) // measuring runs app code
            changed |= [accessory _measure];
    return changed;
}

- (NSArray *) _accessoriesAtTop: (BOOL) top {
    return [NSArray arrayWithArray: [self _listAtTop: top]];
}

- (void) _removeAccessory: (NSSplitViewItemAccessoryViewController *) accessory {
    [accessory _detach];
    [[self _listAtTop: YES] removeObjectIdenticalTo: accessory];
    [[self _listAtTop: NO] removeObjectIdenticalTo: accessory];
    [self _tileAccessories];
}

- (void) _releaseAccessories {
    for (int top = 0; top < 2; top++) {
        [[self _listAtTop: top] makeObjectsPerformSelector: @selector(_detach)];
        [[self _listAtTop: top] release];
    }
    NS_EXTRA(NSSplitViewItem, self)->_topAccessories = nil;
    NS_EXTRA(NSSplitViewItem, self)->_bottomAccessories = nil;
}

// Entries of the list that are not this accessory: the indexes it can be moved to.
static NSInteger othersIn(NSArray *list, id accessory) {
    NSInteger count = 0;

    for (id each in list)
        count += each != accessory;
    return count;
}

// An index out of range raises NSRangeException (recorded on macOS 26.7.3, run 51998759136). GUESS: an accessory that is
// already attached moves, and nil raises NSInvalidArgumentException, as for an array.
- (void) _insertAccessory: (NSSplitViewItemAccessoryViewController *) accessory atIndex: (NSInteger) index top: (BOOL) top {
    NSMutableArray *list = [self _listAtTop: top];

    if (accessory == nil)
        [NSException raise: NSInvalidArgumentException format: @"-[%@ %@] nil accessory", [self class],
                            NSStringFromSelector(_cmd)];
    if (index < 0 || index > othersIn(list, accessory))
        [NSException raise: NSRangeException format: @"accessory index %ld out of bounds", (long) index];

    [[accessory retain] autorelease];
    [accessory view]; // loading may raise: before the accessory leaves where it is
    [[accessory _splitViewItem] _removeAccessory: accessory];
    [list insertObject: accessory atIndex: index];
    [accessory _attachToItem: self];
    [self _tileAccessories];
}

- (void) _removeAccessoryAtIndex: (NSInteger) index top: (BOOL) top {
    NSMutableArray *list = [self _listAtTop: top];

    if (index < 0 || index >= (NSInteger) [list count])
        [NSException raise: NSRangeException format: @"accessory index %ld out of bounds", (long) index];
    id accessory = [list objectAtIndex: index];

    // Another entry keeps a controller that is listed twice attached.
    if (othersIn(list, accessory) + 1 < (NSInteger) [list count]) {
        [list removeObjectAtIndex: index];
        [self _tileAccessories];
    } else {
        [self _removeAccessory: accessory];
    }
}

- (void) _setAccessories: (NSArray *) accessories top: (BOOL) top {
    NSMutableArray *wanted = [NSMutableArray array];

    // What can raise comes first, so that the old list survives it. A controller listed twice stays in the list twice
    // (recorded on macOS 26.7.3, run 51998759136); its one view is shown once. GUESS: the exception for another class.
    for (NSSplitViewItemAccessoryViewController *accessory in accessories) {
        if (![accessory isKindOfClass: [NSSplitViewItemAccessoryViewController class]])
            [NSException raise: NSInvalidArgumentException format: @"-[%@ %@] %@ is not an accessory", [self class],
                                NSStringFromSelector(_cmd), accessory];
        [accessory view];
        [wanted addObject: accessory];
    }
    while ([[self _listAtTop: top] count] > 0)
        [self _removeAccessory: [[self _listAtTop: top] lastObject]];
    NSMutableArray *list = [self _listAtTop: top];
    for (NSSplitViewItemAccessoryViewController *accessory in wanted) {
        if ([list indexOfObjectIdenticalTo: accessory] != NSNotFound) {
            [list addObject: accessory];
            continue;
        }
        [[accessory _splitViewItem] _removeAccessory: accessory];
        [list addObject: accessory];
        [accessory _attachToItem: self];
    }
    [self _tileAccessories];
}

- (NSArray *) topAlignedAccessoryViewControllers {
    return [self _accessoriesAtTop: YES];
}

- (void) setTopAlignedAccessoryViewControllers: (NSArray *) accessories {
    [self _setAccessories: accessories top: YES];
}

- (void) addTopAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) accessory {
    NSArray *list = [self _listAtTop: YES];

    [self _insertAccessory: accessory atIndex: othersIn(list, accessory) top: YES];
}

- (void) insertTopAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) accessory
                                         atIndex: (NSInteger) index {
    [self _insertAccessory: accessory atIndex: index top: YES];
}

- (void) removeTopAlignedAccessoryViewControllerAtIndex: (NSInteger) index {
    [self _removeAccessoryAtIndex: index top: YES];
}

- (NSArray *) bottomAlignedAccessoryViewControllers {
    return [self _accessoriesAtTop: NO];
}

- (void) setBottomAlignedAccessoryViewControllers: (NSArray *) accessories {
    [self _setAccessories: accessories top: NO];
}

- (void) addBottomAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) accessory {
    NSArray *list = [self _listAtTop: NO];

    [self _insertAccessory: accessory atIndex: othersIn(list, accessory) top: NO];
}

- (void) insertBottomAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) accessory
                                            atIndex: (NSInteger) index {
    [self _insertAccessory: accessory atIndex: index top: NO];
}

- (void) removeBottomAlignedAccessoryViewControllerAtIndex: (NSInteger) index {
    [self _removeAccessoryAtIndex: index top: NO];
}

- (instancetype) animator {
    return self;
}

NS_STUB_FORWARDING

@end
