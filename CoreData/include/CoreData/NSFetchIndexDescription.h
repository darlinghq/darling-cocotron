// SPDX-License-Identifier: MIT
#import <Foundation/NSObject.h>

@class NSArray, NSString, NSPredicate, NSEntityDescription, NSFetchIndexElementDescription;

// An index of an entity, as a compiled model records it.
@interface NSFetchIndexDescription : NSObject <NSCoding, NSCopying> {
    NSString *_name;
    NSArray *_elements;
    NSPredicate *_partialIndexPredicate;
    NSEntityDescription *_entity;
}

- (instancetype) initWithName: (NSString *) name
                     elements: (NSArray *) elements;

@property (copy) NSString *name;
@property (copy) NSArray *elements;
@property (readonly, assign) NSEntityDescription *entity;
@property (copy) NSPredicate *partialIndexPredicate;

@end
