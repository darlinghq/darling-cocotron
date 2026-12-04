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

typedef NSString *NSFontCollectionName NS_TYPED_EXTENSIBLE_ENUM;
typedef NSString *NSFontCollectionMatchingOptionKey NS_TYPED_ENUM;
typedef NSString *NSFontCollectionUserInfoKey NS_TYPED_ENUM;
typedef NSString *NSFontCollectionActionTypeKey NS_TYPED_ENUM;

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
+ (nullable NSFontCollection *) fontCollectionWithLocale: (NSLocale *) locale;

+ (BOOL) showFontCollection: (NSFontCollection *) collection
                   withName: (NSFontCollectionName) name
                 visibility: (NSFontCollectionVisibility) visibility
                      error: (NSError **) error;
+ (BOOL) hideFontCollectionWithName: (NSFontCollectionName) name
                         visibility: (NSFontCollectionVisibility) visibility
                              error: (NSError **) error;
+ (BOOL) renameFontCollectionWithName: (NSFontCollectionName) oldName
                           visibility: (NSFontCollectionVisibility) visibility
                               toName: (NSFontCollectionName) name
                                error: (NSError **) error;

+ (nullable NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name;
+ (nullable NSFontCollection *) fontCollectionWithName: (NSFontCollectionName) name
                                            visibility: (NSFontCollectionVisibility) visibility;

// The names of the collections shown, in any visibility, and the all-fonts collection.
@property(class, readonly, copy) NSArray<NSFontCollectionName> *allFontCollectionNames;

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
+ (nullable NSMutableFontCollection *) fontCollectionWithLocale: (NSLocale *) locale;
+ (nullable NSMutableFontCollection *) fontCollectionWithName: (NSFontCollectionName) name;
+ (nullable NSMutableFontCollection *) fontCollectionWithName: (NSFontCollectionName) name
                                                   visibility: (NSFontCollectionVisibility) visibility;

@property(nullable, copy) NSArray<NSFontDescriptor *> *queryDescriptors;
@property(nullable, copy) NSArray<NSFontDescriptor *> *exclusionDescriptors;

- (void) addQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors;
- (void) removeQueryForDescriptors: (NSArray<NSFontDescriptor *> *) descriptors;

@end

// Keys of the matchingDescriptorsWithOptions: and matchingDescriptorsForFamily:options: dictionaries.
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionIncludeDisabledFontsOption;
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionRemoveDuplicatesOption;
APPKIT_EXPORT NSFontCollectionMatchingOptionKey const NSFontCollectionDisallowAutoActivationOption;

// The names of the standard collections.
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionAllFonts;
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionUser;
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionFavorites;
APPKIT_EXPORT NSFontCollectionName const NSFontCollectionRecentlyUsed;

// Posted when a collection is shown, hidden or renamed; the user info has these keys.
APPKIT_EXPORT NSNotificationName const NSFontCollectionDidChangeNotification;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionActionKey;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionNameKey;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionOldNameKey;
APPKIT_EXPORT NSFontCollectionUserInfoKey const NSFontCollectionVisibilityKey;
APPKIT_EXPORT NSFontCollectionActionTypeKey const NSFontCollectionWasShown;
APPKIT_EXPORT NSFontCollectionActionTypeKey const NSFontCollectionWasHidden;
APPKIT_EXPORT NSFontCollectionActionTypeKey const NSFontCollectionWasRenamed;

NS_ASSUME_NONNULL_END
