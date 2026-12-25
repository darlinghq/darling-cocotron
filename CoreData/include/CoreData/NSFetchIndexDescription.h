/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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
#import <Foundation/NSObjCRuntime.h>

@class NSArray, NSEntityDescription, NSPredicate, NSPropertyDescription, NSString;

typedef NS_ENUM(NSUInteger, NSFetchIndexElementType) {
    NSFetchIndexElementTypeBinary = 0,
    NSFetchIndexElementTypeRTree = 1,
};

// One property (or expression) of a fetch index.
@interface NSFetchIndexElementDescription : NSObject <NSCoding, NSCopying> {
    NSPropertyDescription *_property;
    NSString *_propertyName; // of a decoded element, until its entity binds the property
    NSFetchIndexElementType _collationType;
    BOOL _ascending;
}

- (instancetype) initWithProperty: (NSPropertyDescription *) property
                    collationType: (NSFetchIndexElementType) collationType;

@property(nonatomic, readonly, retain) NSPropertyDescription *property;
@property(nonatomic, readonly) NSString *propertyName;
@property(nonatomic) NSFetchIndexElementType collationType;
@property(nonatomic, getter=isAscending) BOOL ascending;

@end

// An index of an entity, which speeds up fetches in stores that support it.
@interface NSFetchIndexDescription : NSObject <NSCoding, NSCopying> {
    NSString *_name;
    NSArray *_elements;
    NSPredicate *_partialIndexPredicate;
}

- (instancetype) initWithName: (NSString *) name elements: (NSArray *) elements;

@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSArray *elements;
@property(nonatomic, readonly) NSEntityDescription *entity;
@property(nonatomic, copy) NSPredicate *partialIndexPredicate;

@end
