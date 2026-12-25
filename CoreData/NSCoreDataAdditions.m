// SPDX-License-Identifier: MIT
// The classes of NSCoreDataAdditions.h (the ppc slice leaves this file out).
#import "NSPropertyDescription-Private.h"
#import <CoreData/NSCoreDataAdditions.h>
#import <CoreData/CoreData.h>

// GUESS: the archive keys; macOS's are not documented.
@implementation NSCompositeAttributeDescription
@synthesize elements = _elements;
- (id) copyWithZone: (NSZone *) zone {
    NSCompositeAttributeDescription *copy = [super copyWithZone: zone];
    if (_elements != nil)
        copy->_elements = [[NSArray alloc] initWithArray: _elements copyItems: YES];
    return copy;
}
- (void)_takeValuesFrom:(NSPropertyDescription *)property {
    [super _takeValuesFrom: property];
    // As with the sub-entity's properties, an existing copy is updated in place: a caller may point at it.
    NSArray *sources = [(NSCompositeAttributeDescription *) property elements];
    NSMutableArray *elements = sources != nil ? [NSMutableArray array] : nil;
    for (NSAttributeDescription *source in sources) {
        NSAttributeDescription *mine = nil;
        for (NSAttributeDescription *element in _elements)
            if ([[element name] isEqual: [source name]] && [element isMemberOfClass: [source class]])
                mine = element;
        if (mine == nil)
            mine = [[source copy] autorelease];
        [mine _takeValuesFrom: source];
        [elements addObject: mine];
    }
    [_elements autorelease];
    _elements = [elements copy];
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

