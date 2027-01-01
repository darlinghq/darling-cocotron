// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Darling Developers
// What a split view item, the wrapper of its view and its accessories call on each other.

#import <AppKit/NSSplitViewItem.h>
#import <AppKit/NSSplitViewItemAccessoryViewController.h>
#import <AppKit/NSView.h>

// NSView.m
@interface NSView (NSSplitViewItemAccessorySizing)
- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview;
- (void) _subtreeConstraintsDidChange;
@end

// The wrapper of one view: the view is pinned to its four edges, and follows its frame.
@interface NSSplitViewItemHostView : NSView {
    NSSplitViewItem *_item;
    NSView *_content;
    NSLayoutConstraint *_topPin;
    NSLayoutConstraint *_bottomPin;
    id _accessory; // the accessory view controller, not retained; nil for the wrapper of an item's view
    BOOL _bottomReleased;
}
- (void) setAccessory: (id) accessory;
// NO lets go of the bottom edge, so that a view with a required height fits a wrapper of height 0.
- (void) setBottomPinned: (BOOL) pinned;
- (void) setItem: (NSSplitViewItem *) item; // not retained
- (void) hostView: (NSView *) view;
- (NSView *) hostedView;
- (void) tile; // places the item's accessories and gives its view the rest
@end

// NSViewController.m
@interface NSViewController (SplitViewAccessoryParent)
- (void) _adoptAccessory: (NSViewController *) child;
- (void) _dropAccessory: (NSViewController *) child;
@end

@interface NSSplitViewItem (AutoCollapse)
- (BOOL) _isAutoCollapsed;
- (void) _setAutoCollapsedState: (BOOL) collapsed;
- (void) _clearAutoCollapsed;
@end

API_AVAILABLE(macos(26.0))
@interface NSSplitViewItem (Accessories)
- (NSArray *) _accessoriesAtTop: (BOOL) top;
- (void) _removeAccessory: (NSSplitViewItemAccessoryViewController *) accessory;
- (void) _tileAccessories;
- (void) _releaseAccessories;
- (BOOL) _measureAccessories; // YES when the height of one changed
@end

API_AVAILABLE(macos(26.0))
@interface NSSplitViewItemAccessoryViewController (SplitViewItem)
- (void) _attachToItem: (NSSplitViewItem *) item;
- (void) _detach;
- (NSSplitViewItem *) _splitViewItem;
- (NSView *) _containerView;
- (CGFloat) _accessoryHeight;
- (BOOL) _measure; // YES when the height changed
- (void) _setAccessoryParent: (NSViewController *) parent; // nil for none
@end
