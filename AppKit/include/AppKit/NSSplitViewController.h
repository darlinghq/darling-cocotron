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
#import <AppKit/NSViewController.h>

@class NSSplitView, NSSplitViewItem;

APPKIT_EXPORT const CGFloat NSSplitViewControllerAutomaticDimension;

@protocol NSValidatedUserInterfaceItem;

@interface NSSplitViewController : NSViewController {
    NSSplitView *_splitView;
    NSMutableArray *_splitViewItems;
    NS_LEGACY_IVAR_PAD(_NSSplitViewControllerReserved, 4)
}

// The controller's view; a new NSSplitView unless one was set before the view
// loaded.
@property(retain) NSSplitView *splitView;
// Each item's view controller view becomes a subview of splitView once the
// controller's view is loaded. Item view controllers are the controller's
// childViewControllers, in the same order.
@property(copy) NSArray<NSSplitViewItem *> *splitViewItems;

- (void) addSplitViewItem: (NSSplitViewItem *) splitViewItem;
- (void) insertSplitViewItem: (NSSplitViewItem *) splitViewItem
                     atIndex: (NSInteger) index;
- (void) removeSplitViewItem: (NSSplitViewItem *) splitViewItem;
- (NSSplitViewItem *) splitViewItemForViewController: (NSViewController *) viewController;
// Collapses the first item whose behavior is NSSplitViewItemBehaviorSidebar, or brings it back.
@property CGFloat minimumThicknessForInlineSidebars API_AVAILABLE(macos(10.11));
- (IBAction) toggleInspector: (nullable id) sender API_AVAILABLE(macos(14.0));
- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item;
- (BOOL) splitView: (NSSplitView *) splitView shouldCollapseSubview: (NSView *) subview forDoubleClickOnDividerAtIndex: (NSInteger) index;

- (void) toggleSidebar: (id) sender;

// NSSplitViewDelegate: returns the proposed rectangle; a subclass may override it and call super.
- (NSRect) splitView: (NSSplitView *) splitView
       effectiveRect: (NSRect) proposedEffectiveRect
        forDrawnRect: (NSRect) drawnRect
    ofDividerAtIndex: (NSInteger) index;

@end
