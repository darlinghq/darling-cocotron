/*
 This file is part of Darling.

 Copyright (C) 2024 Darling developers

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

@class NSFontDescriptor;

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, NSFontCollectionVisibility) {
    NSFontCollectionVisibilityProcess = (1UL << 0),
    NSFontCollectionVisibilityUser = (1UL << 1),
    NSFontCollectionVisibilityComputer = (1UL << 2),
};

typedef NSString *NSFontCollectionMatchingOptionKey NS_TYPED_ENUM;

// A set of fonts described by query descriptors, minus the fonts that exclusion descriptors match.
// Without query descriptors (+fontCollectionWithAllAvailableDescriptors) every installed font is
// in the collection. Built on CTFontCollection.
// Apple's header declares no instance variables, so on the legacy (i386) ABI the state is kept in
// side storage and the instance layout stays that of an NSObject.
#define _NS_SIDE_NSFontCollection 0, 1,
@interface NSFontCollection: NSObject <NSSecureCoding, NSCopying, NSMutableCopying> {
    NS_EXTRA_IVARS_BEGIN(NSFontCollection)
        id _collection;
    NS_SIDE_IVARS_END(NSFontCollection)
}

+ (NSFontCollection *) fontCollectionWithDescriptors: (NSArray<NSFontDescriptor *> *) queryDescriptors;
+ (NSFontCollection *) fontCollectionWithAllAvailableDescriptors;

@property(nullable, readonly, copy) NSArray<NSFontDescriptor *> *queryDescriptors;
@property(nullable, readonly, copy) NSArray<NSFontDescriptor *> *exclusionDescriptors;
@property(nullable, readonly, copy) NSArray<NSFontDescriptor *> *matchingDescriptors;

- (nullable NSArray<NSFontDescriptor *> *) matchingDescriptorsWithOptions:
        (nullable NSDictionary<NSFontCollectionMatchingOptionKey, id> *) options;
- (nullable NSArray<NSFontDescriptor *> *) matchingDescriptorsForFamily: (NSString *) family;
- (nullable NSArray<NSFontDescriptor *> *) matchingDescriptorsForFamily: (NSString *) family
                                                                options: (nullable NSDictionary<NSFontCollectionMatchingOptionKey, id> *) options;

@end

@interface NSMutableFontCollection: NSFontCollection

+ (NSMutableFontCollection *) fontCollectionWithDescriptors: (NSArray<NSFontDescriptor *> *) queryDescriptors;
+ (NSMutableFontCollection *) fontCollectionWithAllAvailableDescriptors;

@property(nullable, copy) NSArray<NSFontDescriptor *> *queryDescriptors;
@property(nullable, copy) NSArray<NSFontDescriptor *> *exclusionDescriptors;

- (void) addQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors;
- (void) removeQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors;

@end

// Keys of the matchingDescriptorsWithOptions: and matchingDescriptorsForFamily:options: dictionaries.
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionIncludeDisabledFontsOption;
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionRemoveDuplicatesOption;
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionDisallowAutoActivationOption;

APPKIT_EXPORT NSNotificationName const NSFontCollectionDidChangeNotification;
APPKIT_EXPORT NSString *const NSFontCollectionUser;

NS_ASSUME_NONNULL_END
