// SPDX-License-Identifier: MIT
// The classes of NSCoreDataAdditions.h (the ppc slice leaves this file out).
#import "NSPropertyDescription-Private.h"
#import <CoreData/NSCoreDataAdditions.h>
#import <CoreData/CoreData.h>
#import "NSBatchRequests-Private.h"

// GUESS: the archive keys; macOS's are not documented.
@implementation NSCompositeAttributeDescription
@synthesize elements = _elements;
- (id) copyWithZone: (NSZone *) zone {
    NSCompositeAttributeDescription *copy = [super copyWithZone: zone];
    if (_elements != nil)
        copy->_elements = [[NSArray alloc] initWithArray: _elements copyItems: YES];
    return copy;
}
// macOS 26.7.3 takes attributes only. The elements of a sub-entity's copy do not follow later changes of the source
// there, so there is no -_takeValuesFrom: for them.
- (void) setElements: (NSArray *) elements {
    for (id element in elements)
        if (![element isKindOfClass: [NSAttributeDescription class]])
            [NSException raise: NSInvalidArgumentException format: @"Unsupported attribute type for composite."];
    elements = [elements copy];
    [_elements release];
    _elements = elements;
}
- initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        id elements = [coder decodeObjectForKey: @"NSCompositeElements"];
        BOOL attributes = [elements isKindOfClass: [NSArray class]];
        if (attributes)
            for (id element in elements)
                attributes = attributes && [element isKindOfClass: [NSAttributeDescription class]];
        if (attributes)
            _elements = [elements copy];
    }
    return self;
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeObject: _elements forKey: @"NSCompositeElements"];
}
- (void) dealloc {
    [_elements release];
    [super dealloc];
}
@end

@implementation NSDerivedAttributeDescription
@synthesize derivationExpression = _derivationExpression;
- (id) copyWithZone: (NSZone *) zone {
    NSDerivedAttributeDescription *copy = [super copyWithZone: zone];
    copy.derivationExpression = _derivationExpression;
    return copy;
}
- (void)_takeValuesFrom:(NSPropertyDescription *)property {
    [super _takeValuesFrom: property];
    self.derivationExpression = [(NSDerivedAttributeDescription *) property derivationExpression];
}
- initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        id expression = [coder decodeObjectForKey: @"NSDerivationExpression"];
        if ([expression isKindOfClass: [NSExpression class]])
            _derivationExpression = [expression retain];
    }
    return self;
}
- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    [coder encodeObject: _derivationExpression forKey: @"NSDerivationExpression"];
}
- (void) dealloc {
    [_derivationExpression release];
    [super dealloc];
}
@end

// MARK: requests and results

@interface NSPersistentStoreAsynchronousResult ()
@property(nonatomic, retain) NSManagedObjectContext *managedObjectContext;
@property(nonatomic, copy) NSError *operationError;
@property(nonatomic, retain) NSProgress *progress;
@end
@implementation NSPersistentStoreAsynchronousResult
@synthesize managedObjectContext = _managedObjectContext;
@synthesize operationError = _operationError;
@synthesize progress = _progress;
- (void) dealloc {
    [_managedObjectContext release];
    [_operationError release];
    [_progress release];
    [super dealloc];
}
- (void) cancel {}
@end

@interface NSAsynchronousFetchResult ()
@property(nonatomic, retain) NSAsynchronousFetchRequest *fetchRequest;
@property(nonatomic, copy) NSArray *finalResult;
@end
@implementation NSAsynchronousFetchResult
@synthesize fetchRequest = _fetchRequest;
@synthesize finalResult = _finalResult;
- (void) dealloc {
    [_fetchRequest release];
    [_finalResult release];
    [super dealloc];
}
@end

@interface NSAsynchronousFetchRequest ()
@property(nonatomic, retain) NSFetchRequest *fetchRequest;
@property(nonatomic, copy) void (^completionBlock)(NSAsynchronousFetchResult *);
@end
@implementation NSAsynchronousFetchRequest
@synthesize fetchRequest = _fetchRequest;
#if __BLOCKS__
@synthesize completionBlock = _completionBlock;
#endif
@synthesize estimatedResultCount = _estimatedResultCount;
- (void) dealloc {
    [_fetchRequest release];
    [_completionBlock release];
    [super dealloc];
}
- (instancetype) initWithFetchRequest: (NSFetchRequest *) request completionBlock: (void (^)(NSAsynchronousFetchResult *)) blk {
    self = [super init];
    _fetchRequest = [request retain];
    _completionBlock = [blk copy];
    return self;
}
- (NSPersistentStoreRequestType) requestType { return NSFetchRequestType; }
- (void) _wasUsedWithModel: (NSManagedObjectModel *) model { [_fetchRequest _wasUsedWithModel: model]; }

- (NSAsynchronousFetchResult *) _unfinishedResultInContext: (NSManagedObjectContext *) context {
    NSAsynchronousFetchResult *result = [[[NSAsynchronousFetchResult alloc] init] autorelease];

    [result setFetchRequest: self];
    [result setManagedObjectContext: context];
    return result;
}

- (NSAsynchronousFetchResult *) _executeInContext: (NSManagedObjectContext *) context error: (NSError **) error {
    if ([_fetchRequest _entityIfKnown] == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"a fetch for an entity the model does not have: %@", [_fetchRequest entityName]];
    NSAsynchronousFetchResult *result = [self _unfinishedResultInContext: context];
#if __BLOCKS__
    void (^work)(void) = ^{
        NSError *failure = nil;
        NSArray *found = [context executeFetchRequest: _fetchRequest error: &failure];

        [result setFinalResult: found];
        if (found == nil)
            [result setOperationError: failure];
        if (_completionBlock != nil)
            _completionBlock(result);
    };

    if ([context concurrencyType] == NSConfinementConcurrencyType)
        work();
    else
        [context performBlock: work];
#endif
    return result;
}

+ (NSAsynchronousFetchResult *) _resultOfFetch: (NSFetchRequest *) fetch
                                     inContext: (NSManagedObjectContext *) context
                                         error: (NSError **) error {
    NSArray *found = [context executeFetchRequest: fetch error: error];

    if (found == nil)
        return nil;
    NSAsynchronousFetchRequest *request = [[[self alloc] init] autorelease];
    [request setFetchRequest: fetch];
    NSAsynchronousFetchResult *result = [request _unfinishedResultInContext: context];
    [result setFinalResult: found];
    return result;
}
@end

@interface NSSaveChangesRequest ()
@property(nonatomic, copy) NSSet *insertedObjects;
@property(nonatomic, copy) NSSet *updatedObjects;
@property(nonatomic, copy) NSSet *deletedObjects;
@property(nonatomic, copy) NSSet *lockedObjects;
@end
@implementation NSSaveChangesRequest
@synthesize insertedObjects = _insertedObjects;
@synthesize updatedObjects = _updatedObjects;
@synthesize deletedObjects = _deletedObjects;
@synthesize lockedObjects = _lockedObjects;
- (void) dealloc {
    [_insertedObjects release];
    [_updatedObjects release];
    [_deletedObjects release];
    [_lockedObjects release];
    [super dealloc];
}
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
@synthesize result = _result;
@synthesize resultType = _resultType;
- (void) dealloc {
    [_result release];
    [super dealloc];
}
@end

@interface NSPersistentHistoryChangeRequest ()
@end
@implementation NSPersistentHistoryChangeRequest
@synthesize resultType = _resultType;
@synthesize token = _token;
- (void) dealloc {
    [_token release];
    [_date release];
    [super dealloc];
}
// GUESS: the result types a fetch and a delete start with.
+ (instancetype) _requestAfterDate: (NSDate *) date token: (NSPersistentHistoryToken *) token
                        resultType: (NSPersistentHistoryResultType) resultType {
    NSPersistentHistoryChangeRequest *r = [[[self alloc] init] autorelease];
    r->_date = [date copy];
    r->_token = [token copy];
    r->_resultType = resultType;
    return r;
}
+ (instancetype) fetchHistoryAfterDate: (NSDate *) date {
    return [self _requestAfterDate: date token: nil resultType: NSPersistentHistoryResultTypeTransactionsAndChanges];
}
+ (instancetype) fetchHistoryAfterToken: (NSPersistentHistoryToken *) token {
    return [self _requestAfterDate: nil token: token resultType: NSPersistentHistoryResultTypeTransactionsAndChanges];
}
+ (instancetype) fetchHistoryAfterTransaction: (NSPersistentHistoryTransaction *) transaction {
    return [self fetchHistoryAfterToken: [transaction token]];
}
+ (instancetype) deleteHistoryBeforeDate: (NSDate *) date {
    return [self _requestAfterDate: date token: nil resultType: NSPersistentHistoryResultTypeStatusOnly];
}
+ (instancetype) deleteHistoryBeforeToken: (NSPersistentHistoryToken *) token {
    return [self _requestAfterDate: nil token: token resultType: NSPersistentHistoryResultTypeStatusOnly];
}
- (NSPersistentHistoryToken *) token { return _token; }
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
@synthesize constraint = _constraint;
@synthesize databaseObject = _databaseObject;
@synthesize databaseSnapshot = _databaseSnapshot;
@synthesize conflictingObjects = _conflictingObjects;
@synthesize conflictingSnapshots = _conflictingSnapshots;
- (void) dealloc {
    [_constraint release];
    [_databaseObject release];
    [_databaseSnapshot release];
    [_conflictingObjects release];
    [_conflictingSnapshots release];
    [super dealloc];
}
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

