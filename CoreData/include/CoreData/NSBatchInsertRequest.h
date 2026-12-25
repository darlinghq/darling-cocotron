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

#import <CoreData/NSPersistentStoreRequest.h>

@class NSArray, NSDictionary, NSEntityDescription, NSManagedObject, NSString;

typedef NS_ENUM(NSUInteger, NSBatchInsertRequestResultType) {
    NSBatchInsertRequestResultTypeStatusOnly = 0,
    NSBatchInsertRequestResultTypeObjectIDs = 1,
    NSBatchInsertRequestResultTypeCount = 2,
};

// Describes the insertion of many objects of one entity, given as dictionaries or by a handler that fills
// one dictionary or managed object at a time and returns YES when there are no more.
@interface NSBatchInsertRequest : NSPersistentStoreRequest {
    NSString *_entityName;
    NSEntityDescription *_entity;
    NSArray *_objectsToInsert;
#if __BLOCKS__
    BOOL (^_dictionaryHandler)(NSMutableDictionary *);
    BOOL (^_managedObjectHandler)(NSManagedObject *);
#endif /* __BLOCKS__ */
    NSBatchInsertRequestResultType _resultType;
}

+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName objects: (NSArray *) objects;
- (instancetype) initWithEntityName: (NSString *) entityName objects: (NSArray *) objects;
- (instancetype) initWithEntity: (NSEntityDescription *) entity objects: (NSArray *) objects;
#if __BLOCKS__
+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName
                                dictionaryHandler: (BOOL (^)(NSMutableDictionary *)) handler;
+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName
                             managedObjectHandler: (BOOL (^)(NSManagedObject *)) handler;
- (instancetype) initWithEntityName: (NSString *) entityName
                  dictionaryHandler: (BOOL (^)(NSMutableDictionary *)) handler;
- (instancetype) initWithEntity: (NSEntityDescription *) entity
              dictionaryHandler: (BOOL (^)(NSMutableDictionary *)) handler;
- (instancetype) initWithEntityName: (NSString *) entityName
               managedObjectHandler: (BOOL (^)(NSManagedObject *)) handler;
- (instancetype) initWithEntity: (NSEntityDescription *) entity
           managedObjectHandler: (BOOL (^)(NSManagedObject *)) handler;
#endif /* __BLOCKS__ */

@property(nonatomic, readonly, copy) NSString *entityName;
@property(nonatomic, readonly, retain) NSEntityDescription *entity;
@property(nonatomic, copy) NSArray *objectsToInsert;
#if __BLOCKS__
@property(nonatomic, copy) BOOL (^dictionaryHandler)(NSMutableDictionary *);
@property(nonatomic, copy) BOOL (^managedObjectHandler)(NSManagedObject *);
#endif /* __BLOCKS__ */
@property(nonatomic) NSBatchInsertRequestResultType resultType;

@end

@interface NSBatchInsertResult : NSPersistentStoreResult {
    id _result;
    NSBatchInsertRequestResultType _resultType;
}

@property(readonly, retain) id result;
@property(readonly) NSBatchInsertRequestResultType resultType;

@end
