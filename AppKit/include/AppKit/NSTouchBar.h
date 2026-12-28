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

@class NSMutableDictionary;

typedef NSString *NSTouchBarCustomizationIdentifier;

@interface NSTouchBar : NSObject <NSCoding> {
    id<NSTouchBarDelegate> _delegate;
    NSArray *_defaultItemIdentifiers;
    NSMutableDictionary *_items;
    NSString *_customizationIdentifier;
    NSArray *_customizationAllowedItemIdentifiers;
    NSArray *_customizationRequiredItemIdentifiers;
    NS_LEGACY_IVAR_PAD(_NSTouchBarReserved, 24)
}

@property(assign) id<NSTouchBarDelegate> delegate;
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
