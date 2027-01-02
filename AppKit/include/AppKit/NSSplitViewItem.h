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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSWindow.h>

@class NSSplitViewItemAccessoryViewController, NSView, NSViewController;

typedef NS_ENUM(NSInteger, NSSplitViewItemBehavior) {
    NSSplitViewItemBehaviorDefault,
    NSSplitViewItemBehaviorSidebar,
    NSSplitViewItemBehaviorContentList,
    NSSplitViewItemBehaviorInspector,
};

typedef NS_ENUM(NSInteger, NSSplitViewItemCollapseBehavior) {
    NSSplitViewItemCollapseBehaviorDefault,
    NSSplitViewItemCollapseBehaviorPreferResizingSplitViewWithFixedSiblings,
    NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView,
    NSSplitViewItemCollapseBehaviorUseConstraints,
};

// The value of a sizing property that sets no limit (-1 on macOS).
APPKIT_EXPORT const CGFloat NSSplitViewItemUnspecifiedDimension;

@interface NSSplitViewItem : NSObject <NSCoding> {
    NS_LEGACY_IVAR_PAD(_NSSplitViewItemReserved, 4)
    NS_EXTRA_IVARS_BEGIN(NSSplitViewItem)
    NSViewController *_viewController;
    NSSplitViewItemBehavior _behavior;
    BOOL _collapsed;
    BOOL _canCollapse;
    NSLayoutPriority _holdingPriority;
    CGFloat _minimumThickness;
    CGFloat _automaticMaximumThickness;
    CGFloat _preferredThicknessFraction;
    int _collapseFromWindowResize; // 1 or -1 once it was set, 0 before
    CGFloat _maximumThickness;
    NSSplitViewItemCollapseBehavior _collapseBehavior;
    BOOL _springLoaded;
    BOOL _allowsFullHeightLayout;
    NSTitlebarSeparatorStyle _titlebarSeparatorStyle;
    BOOL _automaticallyAdjustsSafeAreaInsets;
    NSView *_hostView;
    NSMutableArray *_topAccessories;
    NSMutableArray *_bottomAccessories;
    BOOL _hasBaseVibrancyEffect;
    BOOL _autoCollapsed;
    BOOL _applyingAutoCollapse;
    NS_EXTRA_IVARS_END(NSSplitViewItem)
}

+ (instancetype) splitViewItemWithViewController: (NSViewController *) viewController;
// A collapsible item whose holding priority is NSLayoutPriorityDefaultLow + 10.
+ (instancetype) sidebarWithViewController: (NSViewController *) viewController;
+ (instancetype) contentListWithViewController: (NSViewController *) viewController;
// A collapsible item whose thickness is fixed at 270 (the documented macOS 14
// inspector size) and whose holding priority is NSLayoutPriorityDefaultLow + 11.
+ (instancetype) inspectorWithViewController: (NSViewController *) viewController;

@property(readonly) NSSplitViewItemBehavior behavior;

@property(retain) NSViewController *viewController;
// The item's own state. The item's view sits in a wrapper view that is the arranged subview of the split view
// (the controller adds the wrapper, not the view). Collapsing hides that wrapper and the split view lays out
// without it; the item's view itself is not hidden, and hiding the item's view does not collapse the item.
@property(getter=isCollapsed) BOOL collapsed;
@property BOOL canCollapse;
@property NSLayoutPriority holdingPriority;

// Both limits default to NSSplitViewItemUnspecifiedDimension (270 for an inspector,
// a minimum of 140 for a sidebar and of 200 for a content list); assigning
// NSSplitViewItemUnspecifiedDimension stores it, which sets no limit.
@property CGFloat automaticMaximumThickness API_AVAILABLE(macos(10.11));
@property CGFloat preferredThicknessFraction API_AVAILABLE(macos(10.11));
@property BOOL canCollapseFromWindowResize API_AVAILABLE(macos(10.14));
@property CGFloat minimumThickness;
@property CGFloat maximumThickness;
@property NSSplitViewItemCollapseBehavior collapseBehavior;
@property(getter=isSpringLoaded) BOOL springLoaded;
// Default YES.
@property BOOL allowsFullHeightLayout;
// Default NSTitlebarSeparatorStyleAutomatic.
@property NSTitlebarSeparatorStyle titlebarSeparatorStyle;
// Default NO.
@property BOOL automaticallyAdjustsSafeAreaInsets;

// Accessory views above and below the item's view (macOS 26). Here they take their height from the item and the item's
// view gets the rest. macOS 26.7.3 lets the view extend under them and gives it safe area insets instead.
@property(nonatomic, copy) NSArray<NSSplitViewItemAccessoryViewController *> *topAlignedAccessoryViewControllers API_AVAILABLE(macos(26.0));
@property(nonatomic, copy) NSArray<NSSplitViewItemAccessoryViewController *> *bottomAlignedAccessoryViewControllers API_AVAILABLE(macos(26.0));
- (void) addTopAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) viewController API_AVAILABLE(macos(26.0));
- (void) insertTopAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) viewController
                                         atIndex: (NSInteger) index API_AVAILABLE(macos(26.0));
- (void) removeTopAlignedAccessoryViewControllerAtIndex: (NSInteger) index API_AVAILABLE(macos(26.0));
- (void) addBottomAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) viewController API_AVAILABLE(macos(26.0));
- (void) insertBottomAlignedAccessoryViewController: (NSSplitViewItemAccessoryViewController *) viewController
                                            atIndex: (NSInteger) index API_AVAILABLE(macos(26.0));
- (void) removeBottomAlignedAccessoryViewControllerAtIndex: (NSInteger) index API_AVAILABLE(macos(26.0));

// Changes apply immediately; there are no animations.
- (instancetype) animator;
- (BOOL) isAnimating;

@end
