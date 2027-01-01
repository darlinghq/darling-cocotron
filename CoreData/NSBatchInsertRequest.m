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

#import <CoreData/NSBatchInsertRequest.h>
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSManagedObjectModel.h>
#import <Foundation/NSException.h>
#import "NSBatchRequests-Private.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>

@implementation NSBatchInsertRequest

@synthesize entityName = _entityName;
@synthesize objectsToInsert = _objectsToInsert;
#if __BLOCKS__
@synthesize dictionaryHandler = _dictionaryHandler;
@synthesize managedObjectHandler = _managedObjectHandler;
#endif /* __BLOCKS__ */
@synthesize resultType = _resultType;

+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName objects: (NSArray *) objects {
    return [[[self alloc] initWithEntityName: entityName objects: objects] autorelease];
}

- (instancetype) _initWithEntityName: (NSString *) entityName entity: (NSEntityDescription *) entity {
    if ((self = [super init]) != nil) {
        _entity = [entity retain];
        _entityName = [(entity != nil ? [entity name] : entityName) copy];
    }
    return self;
}

- (instancetype) initWithEntityName: (NSString *) entityName objects: (NSArray *) objects {
    if ((self = [self _initWithEntityName: entityName entity: nil]) != nil)
        _objectsToInsert = [objects copy];
    return self;
}

- (instancetype) initWithEntity: (NSEntityDescription *) entity objects: (NSArray *) objects {
    if ((self = [self _initWithEntityName: nil entity: entity]) != nil)
        _objectsToInsert = [objects copy];
    return self;
}

#if __BLOCKS__
+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName
                                dictionaryHandler: (BOOL (^)(NSMutableDictionary *)) handler {
    return [[[self alloc] initWithEntityName: entityName dictionaryHandler: handler] autorelease];
}

+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName
                             managedObjectHandler: (BOOL (^)(NSManagedObject *)) handler {
    return [[[self alloc] initWithEntityName: entityName managedObjectHandler: handler] autorelease];
}

- (instancetype) initWithEntityName: (NSString *) entityName
                  dictionaryHandler: (BOOL (^)(NSMutableDictionary *)) handler {
    if ((self = [self _initWithEntityName: entityName entity: nil]) != nil)
        _dictionaryHandler = [handler copy];
    return self;
}

- (instancetype) initWithEntity: (NSEntityDescription *) entity
              dictionaryHandler: (BOOL (^)(NSMutableDictionary *)) handler {
    if ((self = [self _initWithEntityName: nil entity: entity]) != nil)
        _dictionaryHandler = [handler copy];
    return self;
}

- (instancetype) initWithEntityName: (NSString *) entityName
               managedObjectHandler: (BOOL (^)(NSManagedObject *)) handler {
    if ((self = [self _initWithEntityName: entityName entity: nil]) != nil)
        _managedObjectHandler = [handler copy];
    return self;
}

- (instancetype) initWithEntity: (NSEntityDescription *) entity
           managedObjectHandler: (BOOL (^)(NSManagedObject *)) handler {
    if ((self = [self _initWithEntityName: nil entity: entity]) != nil)
        _managedObjectHandler = [handler copy];
    return self;
}

#endif /* __BLOCKS__ */
// QUIRK: -entity on a request created from an entity name raises NSObjectInaccessibleException until a context has
// executed the request. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/coredata-request-entity-after-use.m
- (NSEntityDescription *) entity {
    if (_entity == nil)
        [NSException raise: @"NSObjectInaccessibleException"
                    format: @"The entity of a batch insert made from the name %@ is unknown until a context executes it",
                            _entityName];
    return _entity;
}

- (NSEntityDescription *) _entityIfKnown {
    return _entity;
}

- (void) _wasUsedWithModel: (NSManagedObjectModel *) model {
    if (_entity == nil)
        _entity = [[[model entitiesByName] objectForKey: _entityName] retain];
}

- (NSPersistentStoreRequestType) requestType {
    return NSBatchInsertRequestType;
}

- (id) copyWithZone: (NSZone *) zone {
    NSBatchInsertRequest *copy = [super copyWithZone: zone];
    copy->_entityName = [_entityName copy];
    copy->_entity = [_entity retain];
    copy->_objectsToInsert = [_objectsToInsert copy];
#if __BLOCKS__
    copy->_dictionaryHandler = [_dictionaryHandler copy];
    copy->_managedObjectHandler = [_managedObjectHandler copy];
#endif /* __BLOCKS__ */
    copy->_resultType = _resultType;
    return copy;
}

- (void) dealloc {
    [_entityName release];
    [_entity release];
    [_objectsToInsert release];
#if __BLOCKS__
    [_dictionaryHandler release];
    [_managedObjectHandler release];
#endif /* __BLOCKS__ */
    [super dealloc];
}

@end

@implementation NSBatchInsertResult

@synthesize result = _result;
@synthesize resultType = _resultType;

- (instancetype) _initWithResult: (id) result type: (NSBatchInsertRequestResultType) type {
    if ((self = [super init]) != nil) {
        _result = [result retain];
        _resultType = type;
    }
    return self;
}

- (void) dealloc {
    [_result release];
    [super dealloc];
}

@end
