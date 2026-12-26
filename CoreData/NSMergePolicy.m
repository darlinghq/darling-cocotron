#import <CoreData/CoreDataErrors.h>
#import <CoreData/NSManagedObjectContext.h>
#import <CoreData/NSMergeConflict.h>
#import <CoreData/NSMergePolicy.h>
#import "NSManagedObjectContext-Private.h"
#import "NSMergePolicy-Private.h"

NSError *_DarlingMergeError(NSInteger code, NSArray *conflicts) {
    return [NSError errorWithDomain: NSCocoaErrorDomain code: code
                           userInfo: [NSDictionary dictionaryWithObject: conflicts forKey: NSPersistentStoreSaveConflictsErrorKey]];
}

id NSErrorMergePolicy = nil;
id NSMergeByPropertyStoreTrumpMergePolicy = nil;
id NSMergeByPropertyObjectTrumpMergePolicy = nil;
id NSOverwriteMergePolicy = nil;
id NSRollbackMergePolicy = nil;

@implementation NSMergePolicy

+ (void)initialize {
    if (self == [NSMergePolicy class]) {
        NSErrorMergePolicy = [[self alloc] initWithMergeType:NSErrorMergePolicyType];
        NSMergeByPropertyStoreTrumpMergePolicy = [[self alloc] initWithMergeType:NSMergeByPropertyStoreTrumpMergePolicyType];
        NSMergeByPropertyObjectTrumpMergePolicy = [[self alloc] initWithMergeType:NSMergeByPropertyObjectTrumpMergePolicyType];
        NSOverwriteMergePolicy = [[self alloc] initWithMergeType:NSOverwriteMergePolicyType];
        NSRollbackMergePolicy = [[self alloc] initWithMergeType:NSRollbackMergePolicyType];
    }
}

+ (NSMergePolicy *)errorMergePolicy {
    return NSErrorMergePolicy;
}

+ (NSMergePolicy *)rollbackMergePolicy {
    return NSRollbackMergePolicy;
}

+ (NSMergePolicy *)overwriteMergePolicy {
    return NSOverwriteMergePolicy;
}

+ (NSMergePolicy *)mergeByPropertyObjectTrumpMergePolicy {
    return NSMergeByPropertyObjectTrumpMergePolicy;
}

+ (NSMergePolicy *)mergeByPropertyStoreTrumpMergePolicy {
    return NSMergeByPropertyStoreTrumpMergePolicy;
}

- (instancetype)init {
    return [self initWithMergeType:NSErrorMergePolicyType];
}

- (instancetype)initWithMergeType:(NSMergePolicyType)ty {
    self = [super init];
    if (self == nil) {
        return nil;
    }
    _mergeType = ty;
    return self;
}

- (NSMergePolicyType)mergeType {
    return _mergeType;
}

- (BOOL)resolveConflicts:(NSArray *)list error:(NSError **)error {
    return [self resolveOptimisticLockingVersionConflicts: list error: error];
}

- (BOOL)resolveOptimisticLockingVersionConflicts:(NSArray *)list error:(NSError **)error {
    if (_mergeType == NSErrorMergePolicyType || _mergeType > NSRollbackMergePolicyType) {
        if (error != NULL)
            *error = _DarlingMergeError(NSManagedObjectMergeError, list);
        return NO;
    }
    NSMutableSet *contexts = [NSMutableSet set];

    for (NSMergeConflict *conflict in list) {
        NSManagedObjectContext *context = [[conflict sourceObject] managedObjectContext];

        if (context != nil)
            [contexts addObject: context];
    }
    for (NSManagedObjectContext *context in contexts)
        [context _settleConflicts: list mergeType: _mergeType];
    return YES;
}

// No store of ours enforces uniqueness constraints, so no save has such conflicts to hand over.
- (BOOL)resolveConstraintConflicts:(NSArray *)list error:(NSError **)error {
    if ([list count] == 0)
        return YES;
    if (error != NULL)
        *error = _DarlingMergeError(NSManagedObjectConstraintMergeError, list);
    return NO;
}

@end
