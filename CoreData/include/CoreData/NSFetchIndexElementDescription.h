// SPDX-License-Identifier: MIT
#import <Foundation/NSObject.h>
#import <Foundation/NSObjCRuntime.h>

@class NSString, NSPropertyDescription, NSFetchIndexDescription;

typedef NS_ENUM(NSUInteger, NSFetchIndexElementType) {
    NSFetchIndexElementTypeBinary = 0,
    NSFetchIndexElementTypeRTree = 1
};

// One column of an index of an entity; a compiled model records it with the index.
@interface NSFetchIndexElementDescription : NSObject <NSCoding, NSCopying> {
    NSString *_propertyName;
    NSPropertyDescription *_property;
    NSFetchIndexElementType _collationType;
    BOOL _ascending;
    NSFetchIndexDescription *_indexDescription;
}

- (instancetype) initWithProperty: (NSPropertyDescription *) property
                    collationType: (NSFetchIndexElementType) collationType;

@property (readonly, copy) NSString *propertyName;
@property (readonly, strong) NSPropertyDescription *property;
@property NSFetchIndexElementType collationType;
@property (getter=isAscending) BOOL ascending;
@property (readonly, assign) NSFetchIndexDescription *indexDescription;

@end
