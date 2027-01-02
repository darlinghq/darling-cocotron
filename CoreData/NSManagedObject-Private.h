#import <CoreData/NSManagedObject.h>
#import <CoreData/NSMergePolicy.h>

@class NSAtomicStoreCacheNode;

@interface NSManagedObject (private)
- initWithObjectID: (NSManagedObjectID *) objectID
        managedObjectContext: (NSManagedObjectContext *) context;
- (void)_setInserted:(BOOL)inserted updated:(BOOL)updated deleted:(BOOL)deleted;
- (void)_didCommit;
- (void) _sendDidSaveInserted: (BOOL) inserted;
- (long long)_storeVersion;
- (void)_mergeCommittedValues;
- (void)_reloadCommittedValuesDiscardingChanges:(BOOL)discard;
- (void)_discardInsertedValues;
- (void)_dropChangedValuesEqualToCommitted;
- (void)_discardPendingValues;
- (NSDictionary *) _committedValues;
- (NSDictionary *) _valuesOfCacheNode: (NSAtomicStoreCacheNode *) node;
- (NSDictionary *) _valuesInStore;
- (NSDictionary *) _snapshotOfValues: (NSDictionary *) values;
- (NSDictionary *) _objectSnapshot;
- (void) _resolveWithMergeType: (NSMergePolicyType) type storedValues: (NSDictionary *) stored version: (long long) version;
// The values as kept: relationships as NSManagedObjectIDs or sets of them, nil as NSNull in _changedIDs. The public
// methods take and give managed objects.
- (NSDictionary *) _changedIDs;
- (id) _primitiveIDsForKey: (NSString *) key;
- (id) _usedIDsForKey: (NSString *) key; // as above, and its to-many set is no fault any more
- (void) _setOrderedObjects: (NSArray *) objects forKey: (NSString *) key kind: (NSKeyValueChange) kind
                    indexes: (NSIndexSet *) indexes;
- (NSSet *) _takeOrderBefore: (NSString *) key;
- (void) _setPrimitiveIDs: (id) value forKey: (NSString *) key;
- (void) _forgetOpenPairs;
- (NSMutableArray *) _droppedReferences; // [referrer, key] pairs, kept from the save that deleted this object
- (void) _setDroppedReferences: (NSMutableArray *) references;
- (void) _dropCommittedValues; // they are read again when next needed; changes stay
- (NSSet *) _unreadRelationships; // the ones whose committed value is not in use yet
- (NSSnapshotEventType) _takeSnapshotEvents;
// NO when flags were already waiting to be sent
- (BOOL) _addSnapshotEvents: (NSSnapshotEventType) flags;
- (BOOL) _wasSaved; // by -save:, of this context or of a child
- (BOOL) _isUnused; // a fault: not used since it was made from the store or refreshed
- (void) _setUnused: (BOOL) unused;
- (BOOL) _isRowGone;
- (void) _useForDeletion;
- (void) _darlingSendObjectWillChange; // of the Swift overlay, which may not be there
- (BOOL) _isRowFoundGone;
- (void) _dropFetchedValues; // what the fetched properties found
- (void) _detach; // no longer held by any context
- (void) _detachFromGoneContext: (NSManagedObjectContext *) context;
@end
