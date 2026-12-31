#import <CoreData/NSAtomicStore.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObjectContext.h>
#import <CoreData/NSMergePolicy.h>

@class NSAtomicStoreCacheNode, NSPersistentStoreCoordinator;

@class NSPropertyDescription;

@interface NSFetchRequest (DarlingRows)
- (NSArray *) _dictionaryRowsForObjects: (NSArray *) objects;
@end

enum { DarlingVersionUnread = -2 };

@interface NSAtomicStore (DarlingVersions)
// 0 when the object is not in the store, DarlingVersionUnread when the store could not tell
- (long long) _versionForObjectID: (NSManagedObjectID *) objectID;
@end

@interface NSManagedObjectContext (private)
// the context whose performBlock: or performBlockAndWait: block this thread is running
+ (NSManagedObjectContext *) _contextOfCurrentBlock;
- (void) _settleConflicts: (NSArray *) conflicts mergeType: (NSMergePolicyType) type;
- (NSAtomicStoreCacheNode *) _cacheNodeForObjectID:
        (NSManagedObjectID *) objectID;
- (void) _registerObject: (NSManagedObject *) object;
- (NSPersistentStoreCoordinator *) _coordinator;
- (id) _storableIDs: (id) value;
- (NSUInteger) _eventGeneration;
// YES while the observers of an event's changes run: what they change belongs to the next event
- (BOOL) _isReportingChanges;
// an unmodeled property of object changed, and its class wants that to count
- (void) _noteUnmodeledChange: (NSManagedObject *) object;
// YES while the context records undo steps of changes, which then need the values from before
- (BOOL) _wantsValuesBeforeChanges;
- (void) _object: (NSManagedObject *) object didChangeProperty: (NSPropertyDescription *) property from: (id) old;
- (NSDictionary *) _storableChangesOf: (NSManagedObject *) object;
- (void) _performSync: (void (*)(void *context)) function context: (void *) context;
- (void) _sendAwakeFromFetch: (NSManagedObject *) object;
- (void) _refreshRefetched: (NSManagedObject *) object;
- (BOOL) _hasPendingChangesOfEntities: (NSSet *) entities;
// for a child context: the values without the relationships of unread, which it asks for on first use
- (NSDictionary *) _snapshotForObjectID: (NSManagedObjectID *) objectID unread: (NSSet **) unread;
- (id) _relatedIDsForKey: (NSString *) key ofObjectID: (NSManagedObjectID *) objectID;
- (void) _markDeleted: (NSManagedObject *) object;
- (void) _deleteGoneObject: (NSManagedObject *) object;
- (BOOL) _isPendingObject: (NSManagedObject *) object;
// a fetch is matching and sorting objects, which is no use of a fault
- (BOOL) _isReadingInternally;
- (BOOL) _isDeleting: (NSManagedObject *) object; // a deleteObject: under way has reached it
- (void) _adoptChangesInserted: (NSSet *) inserted updated: (NSSet *) updated deleted: (NSSet *) deleted;
// as -executeRequest:error:, leaving a request made from an entity name without its entity
- (id) _executeRequest: (NSPersistentStoreRequest *) request error: (NSError **) error;
- (NSArray *) _executeObjectFetchRequest: (NSFetchRequest *) fetchRequest error: (NSError **) error;
- (NSArray *) _matchesOfFetchRequest: (NSFetchRequest *) fetchRequest objectIDs: (BOOL) ids error: (NSError **) error;
@end
