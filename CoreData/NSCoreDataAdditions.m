// SPDX-License-Identifier: MIT
// The classes of NSCoreDataAdditions.h (the ppc slice leaves this file out).
#import <CoreData/NSCoreDataAdditions.h>
#import <CoreData/CoreData.h>

@implementation NSCompositeAttributeDescription
@synthesize elements = _elements;
- (void) dealloc {
    [_elements release];
    [super dealloc];
}
@end

@implementation NSDerivedAttributeDescription
@synthesize derivationExpression = _derivationExpression;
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
