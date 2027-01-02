/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSTouchBarItem.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSUserInterfaceLayoutDirection.h>

@class NSTouchBar, NSUserInterfaceCompressionOptions, NSStackView;

#define _NS_SIDE_NSGroupTouchBarItem 0, 1,

@interface NSGroupTouchBarItem : NSTouchBarItem {
    NSTouchBar *_groupTouchBar;
    NS_LEGACY_IVAR_PAD(_NSGroupTouchBarItemReserved, 20)
    NS_EXTRA_IVARS_BEGIN(NSGroupTouchBarItem)
        NSString *_customizationLabel;
        NSArray *_prioritizedCompressionOptions;
        CGFloat _preferredItemWidth;
        BOOL _prefersEqualWidths;
        NSUserInterfaceLayoutDirection _groupUserInterfaceLayoutDirection;
        NSStackView *_groupView;
    NS_SIDE_IVARS_END(NSGroupTouchBarItem)
}
+ (instancetype) groupItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                  items: (NSArray<NSTouchBarItem *> *) items;
+ (instancetype) groupItemWithIdentifier: (NSTouchBarItemIdentifier) identifier
                                  items: (NSArray<NSTouchBarItem *> *) items
              allowedCompressionOptions: (NSUserInterfaceCompressionOptions *) allowedCompressionOptions
    API_AVAILABLE(macos(10.13));
+ (instancetype) alertStyleGroupItemWithIdentifier: (NSTouchBarItemIdentifier) identifier;
@property(retain) NSTouchBar *groupTouchBar;
@property(copy) NSString *customizationLabel;
@property CGFloat preferredItemWidth;
@property BOOL prefersEqualWidths;
@property NSUserInterfaceLayoutDirection groupUserInterfaceLayoutDirection;
@property(copy) NSArray<NSUserInterfaceCompressionOptions *> *prioritizedCompressionOptions API_AVAILABLE(macos(10.13));
@property(readonly, copy) NSUserInterfaceCompressionOptions *effectiveCompressionOptions API_AVAILABLE(macos(10.13));
@end
