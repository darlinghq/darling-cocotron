// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Darling Developers
// What a split view item, the wrapper of its view and its accessories call on each other.

#import <AppKit/NSSplitViewItem.h>
#import <AppKit/NSSplitViewItemAccessoryViewController.h>
#import <AppKit/NSView.h>

// The wrapper of one view: the view is pinned to its four edges, and follows its frame.
@interface NSSplitViewItemHostView : NSView {
    NSSplitViewItem *_item;
    NSView *_content;
    NSLayoutConstraint *_topPin;
    NSLayoutConstraint *_bottomPin;
}
- (void) setItem: (NSSplitViewItem *) item; // not retained
- (void) hostView: (NSView *) view;
- (NSView *) hostedView;
- (void) tile; // places the item's accessories and gives its view the rest
@end

API_AVAILABLE(macos(26.0))
@interface NSSplitViewItem (Accessories)
- (NSArray *) _accessoriesAtTop: (BOOL) top;
- (void) _removeAccessory: (NSSplitViewItemAccessoryViewController *) accessory;
- (void) _tileAccessories;
- (void) _releaseAccessories;
@end

API_AVAILABLE(macos(26.0))
@interface NSSplitViewItemAccessoryViewController (SplitViewItem)
- (void) _attachToItem: (NSSplitViewItem *) item;
- (void) _detach;
- (NSSplitViewItem *) _splitViewItem;
- (NSView *) _containerView;
- (CGFloat) _accessoryHeight;
@end
