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

#import <Foundation/NSObject.h>
#import <AppKit/AppKitIvarLayout.h>
#import <AppKit/NSTouchBarItem.h>

@protocol NSTouchBarDelegate;

@class NSMutableDictionary, NSSet;

typedef NSString *NSTouchBarCustomizationIdentifier;

#define _NS_SIDE_NSTouchBar 0, 1,
@interface NSTouchBar : NSObject <NSCoding> {
    id<NSTouchBarDelegate> _delegate;
    NSArray *_defaultItemIdentifiers;
    NSMutableDictionary *_items;
    NSString *_customizationIdentifier;
    NSArray *_customizationAllowedItemIdentifiers;
    NSArray *_customizationRequiredItemIdentifiers;
    NS_LEGACY_IVAR_PAD(_NSTouchBarReserved, 24)
    NS_EXTRA_IVARS_BEGIN(NSTouchBar)
        NSSet *_templateItems;
        NSTouchBarItemIdentifier _principalItemIdentifier;
        NSTouchBarItemIdentifier _escapeKeyReplacementItemIdentifier;
    NS_SIDE_IVARS_END(NSTouchBar)
}

@property(class, getter=isAutomaticCustomizeTouchBarMenuItemEnabled)
    BOOL automaticCustomizeTouchBarMenuItemEnabled;
@property(readonly, getter=isVisible) BOOL visible;
@property(copy) NSSet<NSTouchBarItem *> *templateItems;
@property(nullable, copy) NSTouchBarItemIdentifier principalItemIdentifier;
@property(nullable, copy) NSTouchBarItemIdentifier escapeKeyReplacementItemIdentifier;

@property(nullable, weak) id<NSTouchBarDelegate> delegate;
@property(copy) NSArray *defaultItemIdentifiers;
@property(copy) NSTouchBarCustomizationIdentifier customizationIdentifier;
@property(nonatomic, copy) NSArray *customizationAllowedItemIdentifiers;
@property(copy) NSArray *customizationRequiredItemIdentifiers;
@property(readonly, copy) NSArray *itemIdentifiers;

- (NSTouchBarItem *) itemForIdentifier: (NSTouchBarItemIdentifier) identifier;

@end

@protocol NSTouchBarDelegate <NSObject>
@optional
- (NSTouchBarItem *) touchBar: (NSTouchBar *) touchBar
        makeItemForIdentifier: (NSTouchBarItemIdentifier) identifier;
@end
