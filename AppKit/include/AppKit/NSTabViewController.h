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

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, NSTabViewControllerTabStyle) {
    NSTabViewControllerTabStyleSegmentedControlOnTop = 0,
    NSTabViewControllerTabStyleSegmentedControlOnBottom,
    NSTabViewControllerTabStyleToolbar,
    NSTabViewControllerTabStyleUnspecified = -1,
};

// Legacy ObjC ABI (i386): instance size must stay Apple's; new state goes to the extra struct.
@interface NSTabViewController : NSViewController <NSTabViewDelegate, NSToolbarDelegate> {
    NS_LEGACY_IVAR_PAD(_NSTabViewControllerReserved, 8)
    NS_EXTRA_IVARS_BEGIN(NSTabViewController)
        NSTabView *_tabView;
        NSView *_segmentedControl; // an NSSegmentedControl, in the styles that have one
        NSToolbar *_toolbar;       // the toolbar of the toolbar style, once the view is in a window
        NSTabViewControllerTabStyle _tabStyle;
        NSViewControllerTransitionOptions _transitionOptions;
        BOOL _transitionOptionsSet;     // the zeroed struct has to read as the default
        BOOL _titlePropagationDisabled; // likewise
    NS_EXTRA_IVARS_END(NSTabViewController)
}

@property NSTabViewControllerTabStyle tabStyle;
// The controller's view is a container holding the tab view (which draws no tabs) and, in the segmented control
// styles, a segmented control. The tab view is made on demand unless one was set; the controller is its delegate.
@property(retain) NSTabView *tabView;
// Stored only: the switch between two child views is not animated.
@property NSViewControllerTransitionOptions transitionOptions;
// When YES (the default) the controller's title follows the selected child's title; setting NO clears the title.
@property BOOL canPropagateSelectedChildViewControllerTitle;
// Item view controllers are the controller's childViewControllers.
@property(copy) NSArray<NSTabViewItem *> *tabViewItems;
@property NSInteger selectedTabViewItemIndex;

- (void) addTabViewItem: (NSTabViewItem *) tabViewItem;
- (void) insertTabViewItem: (NSTabViewItem *) tabViewItem atIndex: (NSInteger) index;
- (void) removeTabViewItem: (NSTabViewItem *) tabViewItem;
- (nullable NSTabViewItem *) tabViewItemForViewController: (NSViewController *) viewController;

@end

NS_ASSUME_NONNULL_END
