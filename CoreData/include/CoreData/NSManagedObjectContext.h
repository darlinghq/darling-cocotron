/* Copyright(c)2008 Dan Knapp

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files(the "Software"), to deal in the
Software without restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the
Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <CoreData/CoreDataExports.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSLock.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>
#import <dispatch/dispatch.h>

@class NSSet, NSMutableSet, NSNotification, NSUndoManager, NSMapTable;
@class NSManagedObject, NSManagedObjectID, NSFetchRequest, NSPersistentStore, NSPropertyDescription,
        NSPersistentStoreCoordinator, NSPersistentStoreRequest;

COREDATA_EXPORT NSString *const NSManagedObjectContextObjectsDidChangeNotification;
COREDATA_EXPORT NSString *const NSManagedObjectContextWillSaveNotification;
COREDATA_EXPORT NSString *const NSManagedObjectContextDidSaveNotification;
COREDATA_EXPORT NSString *const NSManagedObjectContextObjectsDidChangeNotification;
COREDATA_EXPORT NSString *const NSManagedObjectContextDidSaveObjectIDsNotification;
COREDATA_EXPORT NSString *const NSManagedObjectContextDidMergeChangesObjectIDsNotification;

COREDATA_EXPORT NSString *const NSInsertedObjectsKey;
COREDATA_EXPORT NSString *const NSUpdatedObjectsKey;
COREDATA_EXPORT NSString *const NSDeletedObjectsKey;
COREDATA_EXPORT NSString *const NSRefreshedObjectsKey;
COREDATA_EXPORT NSString *const NSInvalidatedObjectsKey;
COREDATA_EXPORT NSString *const NSInvalidatedAllObjectsKey;

COREDATA_EXPORT NSString *const NSInsertedObjectIDsKey;
COREDATA_EXPORT NSString *const NSUpdatedObjectIDsKey;
COREDATA_EXPORT NSString *const NSDeletedObjectIDsKey;
COREDATA_EXPORT NSString *const NSRefreshedObjectIDsKey;
COREDATA_EXPORT NSString *const NSInvalidatedObjectIDsKey;

COREDATA_EXPORT NSString *const NSPersistentStoreSaveConflictsErrorKey;

typedef NS_ENUM(NSUInteger, NSManagedObjectContextConcurrencyType) {
    NSConfinementConcurrencyType = 0,
    NSPrivateQueueConcurrencyType = 1,
    NSMainQueueConcurrencyType = 2
};

// A generation of the store contents a context can be pinned to. Darling's stores have no generations: there is
// only the current one, and a context always reads the latest contents.
@interface NSQueryGenerationToken : NSObject <NSCopying, NSSecureCoding>
+ (NSQueryGenerationToken *) currentQueryGenerationToken;
@end

@interface NSManagedObjectContext : NSObject <NSLocking> {
    NSLock *_lock;
    NSManagedObjectContextConcurrencyType _concurrencyType;
    dispatch_queue_t _contextQueue;
    NSPersistentStoreCoordinator *_storeCoordinator;
    NSUndoManager *_undoManager;
    id _undoTarget;
    BOOL _retainsRegisteredObjects;
    BOOL _propagatesDeletesAtEndOfEvent;
    NSTimeInterval _stalenessInterval;
    id _mergePolicy;

    NSMutableSet *_registeredObjects;

    NSMutableSet *_insertedObjects;
    NSMutableSet *_updatedObjects;
    NSMutableSet *_deletedObjects;
    NSMutableSet *_pendingInserted, *_pendingUpdated, *_pendingDeleted, *_pendingRefreshed;
    NSManagedObjectContext *_parentContext;
    NSString *_name;

    NSMapTable *_objectIdToObject;

    BOOL _hasChanges;
    BOOL _automaticallyMergesChangesFromParent, _mergingChanges;

    //
    BOOL _requestedProcessPendingChanges;

    NSMutableDictionary *_userInfo;
    NSString *_transactionAuthor;
    NSQueryGenerationToken *_queryGenerationToken;
    BOOL _shouldDeleteInaccessibleFaults;
    // The state of its own. An i386 or ppc subclass is compiled with the size of Apple's class, so the instance must
    // not grow beyond it.
    struct _NSManagedObjectContextState *_state;
}

- (instancetype)initWithConcurrencyType:(NSManagedObjectContextConcurrencyType)type;
@property(readonly) NSManagedObjectContextConcurrencyType concurrencyType;
#if __BLOCKS__
- (void)performBlock:(void (^)(void))block;
- (void)performBlockAndWait:(void (^)(void))block;
#endif /* __BLOCKS__ */

- (NSPersistentStoreCoordinator *) persistentStoreCoordinator;
- (NSUndoManager *) undoManager;
- (BOOL) retainsRegisteredObjects;
- (BOOL) propagatesDeletesAtEndOfEvent;
- (NSTimeInterval) stalenessInterval;
- (id) mergePolicy;
@property(nonatomic) BOOL automaticallyMergesChangesFromParent;
// The context that saves of this context are pushed to; nil for a context that works on a coordinator.
@property(nullable, nonatomic, retain) NSManagedObjectContext *parentContext;
@property(nullable, nonatomic, copy) NSString *name;
// A dictionary for the application's own use.
@property(nonatomic, readonly, retain) NSMutableDictionary *userInfo;
// Recorded with the changes of a save in the persistent history; there is no persistent history yet.
@property(nullable, copy) NSString *transactionAuthor;
@property(nonatomic) BOOL shouldDeleteInaccessibleFaults;
// Asked when a fault whose row is gone is first used: YES deletes the object and empties it, NO makes the use
// raise NSObjectInaccessibleException. The base class returns shouldDeleteInaccessibleFaults.
- (BOOL) shouldHandleInaccessibleFault: (NSManagedObject *) fault
                           forObjectID: (NSManagedObjectID *) objectID
                   triggeredByProperty: (nullable NSPropertyDescription *) property;
// The query generation the context reads from: nil when the context is not pinned.
@property(nullable, nonatomic, readonly, retain) NSQueryGenerationToken *queryGenerationToken;
- (BOOL) setQueryGenerationFromToken: (NSQueryGenerationToken *) generation error: (NSError **) error;

- (void) refreshAllObjects;
- (id) existingObjectWithID: (NSManagedObjectID *) objectID error: (NSError **) error;
+ (void) mergeChangesFromRemoteContextSave: (NSDictionary *) changeNotificationData
                              intoContexts: (NSArray *) contexts;

- (void) setPersistentStoreCoordinator: (NSPersistentStoreCoordinator *) value;
- (void) setUndoManager: (NSUndoManager *) value;
- (void) setRetainsRegisteredObjects: (BOOL) value;
- (void) setPropagatesDeletesAtEndOfEvent: (BOOL) value;
- (void) setStalenessInterval: (NSTimeInterval) value;
- (void) setMergePolicy: (id) value;

- (NSSet *) registeredObjects;
- (NSSet *) insertedObjects;
- (NSSet *) updatedObjects;
- (NSSet *) deletedObjects;

- (BOOL) hasChanges;

- (void) lock;
- (void) unlock;
- (BOOL) tryLock;

- (void) undo;
- (void) redo;
- (void) reset;
- (void) rollback;

- (NSManagedObject *) objectRegisteredForID: (NSManagedObjectID *) objectID;

- (NSManagedObject *) objectWithID: (NSManagedObjectID *) objectID;

// nil with *error set when the fetch fails.
- (NSArray *) executeFetchRequest: (NSFetchRequest *) request
                            error: (NSError **) error NS_SWIFT_NAME(fetch(_:));
// NSNotFound with *error set when the count fails; Swift sees it as throwing, keyed on the error
// being set rather than on the (otherwise always valid) count.
- (NSUInteger) countForFetchRequest: (NSFetchRequest *) request
                              error: (NSError **) error NS_SWIFT_NAME(count(for:))
        __attribute__((swift_error(nonnull_error)));

// Runs an NSBatchUpdateRequest or NSBatchDeleteRequest and returns its result object. Other
// request kinds are not supported: nil is returned with NSPersistentStoreOperationError.
- (id) executeRequest: (NSPersistentStoreRequest *) request
                error: (NSError **) error;

- (void) insertObject: (NSManagedObject *) object;
- (void) deleteObject: (NSManagedObject *) object;

- (void) assignObject: object toPersistentStore: (NSPersistentStore *) store;

- (void) detectConflictsForObject: (NSManagedObject *) object;

- (void) refreshObject: (NSManagedObject *) object mergeChanges: (BOOL) flag;

- (void) processPendingChanges;

- (BOOL) obtainPermanentIDsForObjects: (NSArray *) objects
                                error: (NSError **) error;
- (BOOL) save: (NSError **) error;
- (void) mergeChangesFromContextDidSaveNotification:
        (NSNotification *) notification;

- (BOOL) commitEditing;
- (void) commitEditingWithDelegate: (id) delegate
                 didCommitSelector: (SEL) didCommitSelector
                       contextInfo: (void *) contextInfo;
- (void) discardEditing;
- (void) objectDidBeginEditing: (id) editor;
- (void) objectDidEndEditing: (id) editor;

@end
