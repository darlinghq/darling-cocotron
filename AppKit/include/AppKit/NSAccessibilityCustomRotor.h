/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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
#import <AppKit/NSAccessibilityConstants.h>
#import <AppKit/NSAccessibilityProtocols.h>
#import <Foundation/Foundation.h>

@class NSAccessibilityCustomRotor, NSAccessibilityCustomRotorItemResult, NSAccessibilityCustomRotorSearchParameters;
@protocol NSAccessibilityCustomRotorItemSearchDelegate;

typedef NS_ENUM(NSInteger, NSAccessibilityCustomRotorSearchDirection) {
    NSAccessibilityCustomRotorSearchDirectionPrevious,
    NSAccessibilityCustomRotorSearchDirectionNext,
};

typedef NS_ENUM(NSInteger, NSAccessibilityCustomRotorType) {
    NSAccessibilityCustomRotorTypeCustom = 0,
    NSAccessibilityCustomRotorTypeAny = 1,
    NSAccessibilityCustomRotorTypeAnnotation,
    NSAccessibilityCustomRotorTypeBoldText,
    NSAccessibilityCustomRotorTypeHeading,
    NSAccessibilityCustomRotorTypeHeadingLevel1,
    NSAccessibilityCustomRotorTypeHeadingLevel2,
    NSAccessibilityCustomRotorTypeHeadingLevel3,
    NSAccessibilityCustomRotorTypeHeadingLevel4,
    NSAccessibilityCustomRotorTypeHeadingLevel5,
    NSAccessibilityCustomRotorTypeHeadingLevel6,
    NSAccessibilityCustomRotorTypeImage,
    NSAccessibilityCustomRotorTypeItalicText,
    NSAccessibilityCustomRotorTypeLandmark,
    NSAccessibilityCustomRotorTypeLink,
    NSAccessibilityCustomRotorTypeList,
    NSAccessibilityCustomRotorTypeMisspelledWord,
    NSAccessibilityCustomRotorTypeTable,
    NSAccessibilityCustomRotorTypeTextField,
    NSAccessibilityCustomRotorTypeUnderlinedText,
    NSAccessibilityCustomRotorTypeVisitedLink,
    NSAccessibilityCustomRotorTypeAudiograph,
};

// A rotor an assistive technology offers to move through the items of an element (macOS 10.13). Without an
// accessibility server here nothing asks the rotor; it keeps what it was configured with.
@interface NSAccessibilityCustomRotor : NSObject {
    NSAccessibilityCustomRotorType _type;
    NSString *_label;
    id<NSAccessibilityCustomRotorItemSearchDelegate> _itemSearchDelegate;
    id<NSAccessibilityElementLoading> _itemLoadingDelegate;
}
- (instancetype) initWithLabel: (NSString *) label
            itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate;
- (instancetype) initWithRotorType: (NSAccessibilityCustomRotorType) rotorType
                itemSearchDelegate: (id<NSAccessibilityCustomRotorItemSearchDelegate>) itemSearchDelegate;
@property NSAccessibilityCustomRotorType type;
@property(copy) NSString *label;
@property(weak) id<NSAccessibilityCustomRotorItemSearchDelegate> itemSearchDelegate;
@property(weak) id<NSAccessibilityElementLoading> itemLoadingDelegate;
@end

@interface NSAccessibilityCustomRotorSearchParameters : NSObject {
    NSAccessibilityCustomRotorItemResult *_currentItem;
    NSAccessibilityCustomRotorSearchDirection _searchDirection;
    NSString *_filterString;
}
@property(retain) NSAccessibilityCustomRotorItemResult *currentItem;
@property NSAccessibilityCustomRotorSearchDirection searchDirection;
@property(copy) NSString *filterString;
@end

@interface NSAccessibilityCustomRotorItemResult : NSObject {
    id<NSAccessibilityElement> _targetElement;
    NSAccessibilityLoadingToken _itemLoadingToken;
    NSRange _targetRange;
    NSString *_customLabel;
}
+ (instancetype) new NS_UNAVAILABLE;
- (instancetype) init NS_UNAVAILABLE;
- (instancetype) initWithTargetElement: (id<NSAccessibilityElement>) targetElement NS_DESIGNATED_INITIALIZER;
- (instancetype) initWithItemLoadingToken: (NSAccessibilityLoadingToken) itemLoadingToken
                              customLabel: (NSString *) customLabel NS_DESIGNATED_INITIALIZER;
@property(weak, readonly) id<NSAccessibilityElement> targetElement;
@property(retain, readonly) NSAccessibilityLoadingToken itemLoadingToken;
@property NSRange targetRange;
@property(copy) NSString *customLabel;
@end

@protocol NSAccessibilityCustomRotorItemSearchDelegate <NSObject>
@required
- (NSAccessibilityCustomRotorItemResult *) rotor: (NSAccessibilityCustomRotor *) rotor
                       resultForSearchParameters: (NSAccessibilityCustomRotorSearchParameters *) searchParameters;
@end
