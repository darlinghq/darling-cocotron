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

#import <AppKit/AppKitExport.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/Foundation.h>

typedef NSString *NSTouchBarItemIdentifier NS_EXTENSIBLE_STRING_ENUM;

typedef float NSTouchBarItemPriority NS_TYPED_EXTENSIBLE_ENUM;

static const NSTouchBarItemPriority NSTouchBarItemPriorityHigh = 1000;
static const NSTouchBarItemPriority NSTouchBarItemPriorityNormal = 0;
static const NSTouchBarItemPriority NSTouchBarItemPriorityLow = -1000;

typedef CGFloat NSSliderAccessoryWidth NS_TYPED_EXTENSIBLE_ENUM;

APPKIT_EXPORT const NSSliderAccessoryWidth NSSliderAccessoryWidthDefault;
APPKIT_EXPORT const NSSliderAccessoryWidth NSSliderAccessoryWidthWide;

APPKIT_EXPORT NSTouchBarItemIdentifier const
        NSTouchBarItemIdentifierFixedSpaceLarge;
APPKIT_EXPORT NSTouchBarItemIdentifier const
        NSTouchBarItemIdentifierFixedSpaceSmall;
APPKIT_EXPORT NSTouchBarItemIdentifier const
        NSTouchBarItemIdentifierFlexibleSpace;
APPKIT_EXPORT NSTouchBarItemIdentifier const
        NSTouchBarItemIdentifierOtherItemsProxy;
APPKIT_EXPORT NSTouchBarItemIdentifier const
        NSTouchBarItemIdentifierCandidateList;
APPKIT_EXPORT NSTouchBarItemIdentifier const
        NSTouchBarItemIdentifierCharacterPicker;

@class NSView, NSViewController;

@interface NSTouchBarItem : NSObject <NSCoding> {
    NSTouchBarItemIdentifier _identifier;
    NS_LEGACY_IVAR_PAD(_NSTouchBarItemReserved, 24)
    NS_EXTRA_IVARS_BEGIN(NSTouchBarItem)
        NSTouchBarItemPriority _visibilityPriority;
    NS_EXTRA_IVARS_END(NSTouchBarItem)
}

- (instancetype) initWithIdentifier: (NSTouchBarItemIdentifier) identifier;
@property(readonly, copy) NSTouchBarItemIdentifier identifier;
@property NSTouchBarItemPriority visibilityPriority;
@property(readonly, copy) NSString *customizationLabel;
@property(readonly, getter=isVisible) BOOL visible;
@property(nullable, readonly, strong) NSView *view;
@property(nullable, readonly, strong) NSViewController *viewController;

@end
