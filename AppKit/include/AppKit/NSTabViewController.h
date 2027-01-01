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
#import <AppKit/NSTabView.h>
#import <AppKit/NSToolbar.h>

@class NSTabViewItem;
@class NSSegmentedControl;

typedef NS_ENUM(NSInteger, NSTabViewControllerTabStyle) {
    NSTabViewControllerTabStyleSegmentedControlOnTop = 0,
    NSTabViewControllerTabStyleSegmentedControlOnBottom,
    NSTabViewControllerTabStyleToolbar,
    NSTabViewControllerTabStyleUnspecified = -1,
};

@interface NSTabViewController : NSViewController <NSTabViewDelegate, NSToolbarDelegate> {
    NS_LEGACY_IVAR_PAD(_NSTabViewControllerReserved, 8)
    NS_EXTRA_IVARS_BEGIN(NSTabViewController)
        NSTabView *_tabView;
        NSMutableArray *_tabViewItems;
        NSTabViewControllerTabStyle _tabStyle;
        NSViewControllerTransitionOptions _transitionOptions;
        NSInteger _flags;
        NSSegmentedControl *_segmentedControl;
        NSView *_container;
        NSToolbar *_toolbar;
    NS_EXTRA_IVARS_END(NSTabViewController)
}

@property NSTabViewControllerTabStyle tabStyle;
// The tab view the controller manages. It is created when asked for and not set: a tab view with no tabs and no
// border. The controller is the tab view's delegate. The controller's view is a plain view that holds the tab view.
@property(retain) NSTabView *tabView;
@property NSViewControllerTransitionOptions transitionOptions;
// Whether the controller's title follows the title of the selected tab's view controller.
@property BOOL canPropagateSelectedChildViewControllerTitle;
// Each item's view controller is a child view controller of this controller, in the same order.
@property(copy) NSArray<NSTabViewItem *> *tabViewItems;
@property NSInteger selectedTabViewItemIndex;

- (void) addTabViewItem: (NSTabViewItem *) tabViewItem;
- (void) insertTabViewItem: (NSTabViewItem *) tabViewItem atIndex: (NSInteger) index;
- (void) removeTabViewItem: (NSTabViewItem *) tabViewItem;
- (nullable NSTabViewItem *) tabViewItemForViewController: (NSViewController *) viewController;

// The toolbar that the controller gives its window in the toolbar style. A subclass can add items; it calls super.
- (nullable NSToolbarItem *) toolbar: (NSToolbar *) toolbar
               itemForItemIdentifier: (NSToolbarItemIdentifier) itemIdentifier
           willBeInsertedIntoToolbar: (BOOL) flag;
- (NSArray<NSToolbarItemIdentifier> *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar;
- (NSArray<NSToolbarItemIdentifier> *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar;
- (NSArray<NSToolbarItemIdentifier> *) toolbarSelectableItemIdentifiers: (NSToolbar *) toolbar;

@end
