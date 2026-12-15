// SPDX-License-Identifier: MIT
// The classes of NSCoreDataAdditions.h. Properties use automatic synthesis (the ppc slice leaves this file out).
#import <CoreData/NSCoreDataAdditions.h>
#import <CoreData/CoreData.h>

@implementation NSExpressionDescription
@end

@implementation NSCompositeAttributeDescription
@end

@implementation NSDerivedAttributeDescription
@end

// MARK: requests and results

@interface NSPersistentStoreAsynchronousResult ()
@property(nonatomic, retain) NSManagedObjectContext *managedObjectContext;
@property(nonatomic, copy) NSError *operationError;
@property(nonatomic, retain) NSProgress *progress;
@end
@implementation NSPersistentStoreAsynchronousResult
- (void) cancel {}
@end

@interface NSAsynchronousFetchResult ()
@property(nonatomic, retain) NSAsynchronousFetchRequest *fetchRequest;
@property(nonatomic, copy) NSArray *finalResult;
@end
@implementation NSAsynchronousFetchResult
@end

@interface NSAsynchronousFetchRequest ()
@property(nonatomic, retain) NSFetchRequest *fetchRequest;
@property(nonatomic, copy) void (^completionBlock)(NSAsynchronousFetchResult *);
@end
@implementation NSAsynchronousFetchRequest
- (instancetype) initWithFetchRequest: (NSFetchRequest *) request completionBlock: (void (^)(NSAsynchronousFetchResult *)) blk {
    self = [super init];
    _fetchRequest = [request retain];
    _completionBlock = [blk copy];
    return self;
}
- (NSPersistentStoreRequestType) requestType { return NSFetchRequestType; }
@end

@interface NSBatchInsertRequest ()
@property(nonatomic, copy) NSString *entityName;
@property(nonatomic, retain) NSEntityDescription *entity;
@end
@implementation NSBatchInsertRequest
+ (instancetype) batchInsertRequestWithEntityName: (NSString *) entityName objects: (NSArray *) dictionaries {
    return [[[self alloc] initWithEntityName: entityName objects: dictionaries] autorelease];
}
- (instancetype) initWithEntityName: (NSString *) entityName objects: (NSArray *) dictionaries {
    self = [super init];
    _entityName = [entityName copy];
    _objectsToInsert = [dictionaries copy];
    return self;
}
- (instancetype) initWithEntity: (NSEntityDescription *) entity objects: (NSArray *) dictionaries {
    self = [self initWithEntityName: [entity name] objects: dictionaries];
    _entity = [entity retain];
    return self;
}
- (NSPersistentStoreRequestType) requestType { return NSBatchInsertRequestType; }
@end

@interface NSBatchInsertResult ()
@property(nonatomic, retain) id result;
@property(nonatomic) NSBatchInsertRequestResultType resultType;
@end
@implementation NSBatchInsertResult
@end

@interface NSSaveChangesRequest ()
@property(nonatomic, copy) NSSet *insertedObjects;
@property(nonatomic, copy) NSSet *updatedObjects;
@property(nonatomic, copy) NSSet *deletedObjects;
@property(nonatomic, copy) NSSet *lockedObjects;
@end
@implementation NSSaveChangesRequest
- (instancetype) initWithInsertedObjects: (NSSet *) i updatedObjects: (NSSet *) u deletedObjects: (NSSet *) d lockedObjects: (NSSet *) l {
    self = [super init];
    _insertedObjects = [i copy]; _updatedObjects = [u copy]; _deletedObjects = [d copy]; _lockedObjects = [l copy];
    return self;
}
- (NSPersistentStoreRequestType) requestType { return NSSaveRequestType; }
@end

// MARK: persistent history

@implementation NSPersistentHistoryToken
+ (BOOL) supportsSecureCoding { return YES; }
- (id) copyWithZone: (NSZone *) zone { return [self retain]; }
- (void) encodeWithCoder: (NSCoder *) coder {}
- (id) initWithCoder: (NSCoder *) coder { return [self init]; }
@end

@implementation NSPersistentHistoryChange
- (id) copyWithZone: (NSZone *) zone { return [self retain]; }
- (int64_t) changeID { return 0; }
- (NSManagedObjectID *) changedObjectID { return nil; }
- (NSPersistentHistoryChangeType) changeType { return NSPersistentHistoryChangeTypeInsert; }
- (NSPersistentHistoryTransaction *) transaction { return nil; }
- (NSDictionary *) tombstone { return nil; }
- (NSSet *) updatedProperties { return nil; }
@end

@implementation NSPersistentHistoryTransaction
- (id) copyWithZone: (NSZone *) zone { return [self retain]; }
- (NSDate *) timestamp { return nil; }
- (NSArray *) changes { return nil; }
- (int64_t) transactionNumber { return 0; }
- (NSString *) storeID { return nil; }
- (NSString *) bundleID { return nil; }
- (NSString *) processID { return nil; }
- (NSString *) contextName { return nil; }
- (NSString *) author { return nil; }
- (NSPersistentHistoryToken *) token { return nil; }
- (NSNotification *) objectIDNotification { return nil; }
@end

@interface NSPersistentHistoryResult ()
@property(nonatomic, retain) id result;
@property(nonatomic) NSPersistentHistoryResultType resultType;
@end
@implementation NSPersistentHistoryResult
@end

@interface NSPersistentHistoryChangeRequest () {
    NSPersistentHistoryToken *_token;
    NSDate *_date;
}
@end
@implementation NSPersistentHistoryChangeRequest
+ (instancetype) fetchHistoryAfterDate: (NSDate *) date {
    NSPersistentHistoryChangeRequest *r = [[[self alloc] init] autorelease];
    r->_date = [date copy];
    return r;
}
+ (instancetype) fetchHistoryAfterToken: (NSPersistentHistoryToken *) token {
    NSPersistentHistoryChangeRequest *r = [[[self alloc] init] autorelease];
    r->_token = [token copy];
    return r;
}
+ (instancetype) fetchHistoryAfterTransaction: (NSPersistentHistoryTransaction *) transaction {
    return [self fetchHistoryAfterToken: [transaction token]];
}
+ (instancetype) deleteHistoryBeforeDate: (NSDate *) date { return [self fetchHistoryAfterDate: date]; }
+ (instancetype) deleteHistoryBeforeToken: (NSPersistentHistoryToken *) token { return [self fetchHistoryAfterToken: token]; }
- (NSPersistentHistoryToken *) token { return _token; }
@end

@implementation NSQueryGenerationToken
+ (BOOL) supportsSecureCoding { return YES; }
+ (NSQueryGenerationToken *) currentQueryGenerationToken { return [[[self alloc] init] autorelease]; }
- (id) copyWithZone: (NSZone *) zone { return [self retain]; }
- (void) encodeWithCoder: (NSCoder *) coder {}
- (id) initWithCoder: (NSCoder *) coder { return [self init]; }
@end

// MARK: constraints

@interface NSConstraintConflict ()
@property(nonatomic, copy) NSArray *constraint;
@property(nonatomic, retain) NSManagedObject *databaseObject;
@property(nonatomic, copy) NSDictionary *databaseSnapshot;
@property(nonatomic, copy) NSArray *conflictingObjects;
@property(nonatomic, copy) NSArray *conflictingSnapshots;
@end
@implementation NSConstraintConflict
- (instancetype) initWithConstraint: (NSArray *) contraint databaseObject: (NSManagedObject *) databaseObject
                   databaseSnapshot: (NSDictionary *) databaseSnapshot conflictingObjects: (NSArray *) conflictingObjects
                 conflictingSnapshots: (NSArray *) conflictingSnapshots {
    self = [super init];
    _constraint = [contraint copy];
    _databaseObject = [databaseObject retain];
    _databaseSnapshot = [databaseSnapshot copy];
    _conflictingObjects = [conflictingObjects copy];
    _conflictingSnapshots = [conflictingSnapshots copy];
    return self;
}
- (NSDictionary *) constraintValues {
    // the values of the constraint's properties in the first conflicting object
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    NSManagedObject *first = [_conflictingObjects firstObject];
    for (NSString *key in _constraint) {
        id value = [first valueForKey: key];
        if (value)
            [values setObject: value forKey: key];
    }
    return values;
}
@end

