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
#include <mach-o/dyld.h>
#include <mach-o/dyld_priv.h>
#import "NSEntityDescription-Private.h"
#import "NSSQLitePersistentStore.h"
#import <CoreData/NSMergePolicy.h>
#import <CoreData/NSMergeConflict.h>
#import "NSMergePolicy-Private.h"
#import <Foundation/NSComparisonPredicate.h>
#import <Foundation/NSCompoundPredicate.h>
#import <Foundation/NSExpression.h>
#import "NSManagedObject-Private.h"
#import "NSOrderedRelationship.h"
#import "NSFetchRows.h"
#import "NSSQLiteFetch.h"
#import "NSManagedObjectContext-Private.h"
#import "NSManagedObjectID-Private.h"
#import "NSPersistentStoreCoordinator-Private.h"
#import <CoreData/CoreDataErrors.h>
#import <CoreData/NSAtomicStore.h>
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSRelationshipDescription.h>
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSBatchDeleteRequest.h>
#import <CoreData/NSBatchUpdateRequest.h>
#import <CoreData/NSExpressionDescription.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSPersistentStoreRequest.h>
#import "NSBatchRequests-Private.h"
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectContext.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStore.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSUndoManager.h>

// QUIRK: several of these notification names and keys have string values that are not spelled
// like the symbol (for example the "inserted" key and the NSManagingContext...Notification
// names). Not documented: the headers declare only the symbols. Evidence: black-box observation
// of the exported constants on macOS 26.7.3 (tier 2); macOS 10.14.4 agrees for the notification
// names, the inserted and updated keys and the object-ID keys.
// Test: tests/coredata-context-notification-names.m
NSString *const NSManagedObjectContextWillSaveNotification =
        @"NSManagingContextWillSaveChangesNotification";
NSString *const NSManagedObjectContextDidSaveNotification =
        @"NSManagingContextDidSaveChangesNotification";
NSString *const NSManagedObjectContextObjectsDidChangeNotification =
        @"NSObjectsChangedInManagingContextNotification";
NSString *const NSManagedObjectContextDidSaveObjectIDsNotification =
        @"NSManagedObjectContextDidSaveObjectIDsNotification";
NSString *const NSManagedObjectContextDidMergeChangesObjectIDsNotification =
        @"NSManagedObjectContextDidMergeChangesObjectIDsNotification";

NSString *const NSInsertedObjectsKey = @"inserted";
NSString *const NSUpdatedObjectsKey = @"updated";
NSString *const NSDeletedObjectsKey = @"deleted";
NSString *const NSRefreshedObjectsKey = @"refreshed";
NSString *const NSInvalidatedObjectsKey = @"invalidated";
NSString *const NSInvalidatedAllObjectsKey = @"invalidatedAll";

NSString *const NSInsertedObjectIDsKey = @"inserted_objectIDs";
NSString *const NSUpdatedObjectIDsKey = @"updated_objectIDs";
NSString *const NSDeletedObjectIDsKey = @"deleted_objectIDs";
NSString *const NSRefreshedObjectIDsKey = @"refreshed_objectIDs";
NSString *const NSInvalidatedObjectIDsKey = @"invalidated_objectIDs";

@interface NSFetchRequest (DarlingEntityLookup)
- (NSEntityDescription *) _entityIfKnown;
@end

@interface NSAtomicStore (private)
- (void) _uniqueObjectID: (NSManagedObjectID *) objectID;
- (id) _stateOfObjectID: (NSManagedObjectID *) objectID;
- (void) _restoreState: (id) state ofObjectID: (NSManagedObjectID *) objectID;
@end

// The queues of the queue-based contexts (NSPrivateQueueConcurrencyType and NSMainQueueConcurrencyType) are
// dispatch queues, and their API takes Blocks. Without Blocks there are none: such a context works on the
// caller's thread like a confinement one.
#if __BLOCKS__
static char ContextQueueKey;
#endif /* __BLOCKS__ */


// The userInfo of the change and save notifications: only the kinds of change that occurred have a
// key.
//
// QUIRK: the keys of kinds without any object are absent rather than mapped to empty sets. macOS
// 10.14 differs for the save notification only (its inserted and updated keys are always present,
// possibly empty); the form of the change notification and of the later systems is followed.
// Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/coredata-child-context.m (the change notification's keys)
static NSDictionary *_DarlingChangeNotificationInfo(NSSet *inserted, NSSet *updated, NSSet *deleted, NSSet *refreshed) {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];

    if ([inserted count])
        [info setObject: [NSSet setWithSet: inserted] forKey: NSInsertedObjectsKey];
    if ([updated count])
        [info setObject: [NSSet setWithSet: updated] forKey: NSUpdatedObjectsKey];
    if ([deleted count])
        [info setObject: [NSSet setWithSet: deleted] forKey: NSDeletedObjectsKey];
    if ([refreshed count])
        [info setObject: [NSSet setWithSet: refreshed] forKey: NSRefreshedObjectsKey];
    return info;
}

// Evaluates fetch predicates in memory against managed objects, or the rows of a store. Stores that run fetches as
// SQL treat a comparison with a missing (nil) value as unknown, so a row whose value is nil
// matches neither the predicate nor its negation; that is reproduced here for SQLite stores.
//
// QUIRK: for SQLite stores a nil value compared with a non-nil value by ==, !=, <, <=, >, >=, IN
// or BETWEEN is neither true nor false (negations do not match either), while the string
// operators (BEGINSWITH, CONTAINS, LIKE, ...) simply do not match, so their negations do.
// Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/coredata-fetch-predicates.m (the nil-title and nil-writer cases)
typedef enum { DarlingPredicateFalse = 0, DarlingPredicateTrue = 1, DarlingPredicateUnknown = 2 } DarlingPredicateResult;

// Whether the value is an object that no row of the store of the object matched could be: it has a temporary ID, or
// belongs to another store.
static BOOL namesNoRow(id value, id object) {
    if ([value isKindOfClass: [NSManagedObject class]] || [value isKindOfClass: [DarlingRow class]])
        value = [value objectID];
    return [value isKindOfClass: [NSManagedObjectID class]]
            && ([value isTemporaryID] || [value persistentStore] != [[object objectID] persistentStore]);
}

static BOOL isNil(id value) {
    return value == nil || value == [NSNull null];
}

// The comparisons of a SQLite store that nil, or a collection, decides otherwise than evaluating the predicate does.
// QUIRK: observed with SQLite stores of macOS 10.14.4 and 26.7.3 through public fetches (tier 2): a missing value
// compared with a value is unknown, so that NOT of it matches nothing either; so is a value not found IN a collection
// that holds nil. Nothing is IN an empty collection, a missing value included. An object with a temporary ID, or of
// another store, is unequal to every row and to a missing relationship. macOS raises for <, <=, > and >= with nil;
// those are matched here, only a missing value being <= or >= nil. Test: coredata-fetch-nil.
static DarlingPredicateResult comparisonMatches(NSComparisonPredicate *comparison, id object) {
    NSPredicateOperatorType type = [comparison predicateOperatorType];
    NSExpression *leftExpression = [comparison leftExpression];
    id left = [leftExpression expressionValueWithObject: object context: nil];
    id right = [[comparison rightExpression] expressionValueWithObject: object context: nil];

    if (type == NSInPredicateOperatorType && ([right isKindOfClass: [NSArray class]] || [right isKindOfClass: [NSSet class]]
            || [right isKindOfClass: [NSOrderedSet class]])) {
        BOOL rows = NO, holdsNil = NO;

        for (id member in right) {
            if (isNil(member))
                holdsNil = YES;
            else if (!namesNoRow(member, object))
                rows = YES;
        }
        if (!rows && !holdsNil)
            return DarlingPredicateFalse;
        if (isNil(left))
            return DarlingPredicateUnknown;
        if ([comparison evaluateWithObject: object])
            return DarlingPredicateTrue;
        return holdsNil ? DarlingPredicateUnknown : DarlingPredicateFalse;
    }
    // a nil that the predicate spells out asks for a missing value
    if (isNil(left) && !isNil(right) && !namesNoRow(right, object)
            && !([leftExpression expressionType] == NSConstantValueExpressionType))
        return DarlingPredicateUnknown;
    return [comparison evaluateWithObject: object] ? DarlingPredicateTrue : DarlingPredicateFalse;
}

static DarlingPredicateResult _DarlingPredicateMatches(NSPredicate *predicate, id object, BOOL sqlNulls) {
    if (!sqlNulls)
        return [predicate evaluateWithObject: object] ? DarlingPredicateTrue : DarlingPredicateFalse;

    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        NSCompoundPredicate *compound = (NSCompoundPredicate *) predicate;
        NSCompoundPredicateType type = [compound compoundPredicateType];
        BOOL sawUnknown = NO;

        for (NSPredicate *sub in [compound subpredicates]) {
            DarlingPredicateResult result = _DarlingPredicateMatches(sub, object, sqlNulls);

            if (type == NSNotPredicateType) {
                if (result == DarlingPredicateUnknown)
                    return DarlingPredicateUnknown;
                return result == DarlingPredicateTrue ? DarlingPredicateFalse : DarlingPredicateTrue;
            }
            if (result == DarlingPredicateUnknown)
                sawUnknown = YES;
            else if (type == NSAndPredicateType && result == DarlingPredicateFalse)
                return DarlingPredicateFalse;
            else if (type == NSOrPredicateType && result == DarlingPredicateTrue)
                return DarlingPredicateTrue;
        }
        if (type == NSNotPredicateType)
            return DarlingPredicateTrue;
        if (sawUnknown)
            return DarlingPredicateUnknown;
        return type == NSAndPredicateType ? DarlingPredicateTrue : DarlingPredicateFalse;
    }

    if ([predicate isKindOfClass: [NSComparisonPredicate class]]) {
        NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;

        switch ([comparison predicateOperatorType]) {
        case NSEqualToPredicateOperatorType:
        case NSNotEqualToPredicateOperatorType:
        case NSLessThanPredicateOperatorType:
        case NSLessThanOrEqualToPredicateOperatorType:
        case NSGreaterThanPredicateOperatorType:
        case NSGreaterThanOrEqualToPredicateOperatorType:
        case NSInPredicateOperatorType:
        case NSBetweenPredicateOperatorType:
            if ([comparison comparisonPredicateModifier] == NSDirectPredicateModifier)
                return comparisonMatches(comparison, object);
            break;
        default:
            break;
        }
    }
    return [predicate evaluateWithObject: object] ? DarlingPredicateTrue : DarlingPredicateFalse;
}

// The target of the undo actions the context records. It is not the context: an undo manager that
// retains its targets (the tree's Foundation does today) would own a context that owns the
// manager, and one that keeps an unowned reference (the documented contract) would need the
// context to outlive its actions. This object carries no reference to the context, is owned by it,
// and is what the context removes its actions by, so no action can outlive it. The objects it
// acts on lead back to their context.
@interface DarlingContextUndoTarget : NSObject
- (void) undoChange: (NSDictionary *) change;
- (void) undoRelationship: (NSDictionary *) change;
- (void) undoInsert: (NSManagedObject *) object;
- (void) redoInsert: (NSManagedObject *) object;
- (void) undoDelete: (NSManagedObject *) object;
- (void) redoDelete: (NSManagedObject *) object;
@end

@interface NSManagedObjectContext (DarlingFetching)
- (void) _prefetchFor: (NSFetchRequest *) fetchRequest objects: (NSArray *) result;
- (void) _applyWindowOf: (NSFetchRequest *) fetchRequest to: (NSMutableArray *) result;
- (NSArray *) _rowMatchesOfFetchRequest: (NSFetchRequest *) fetchRequest entity: (NSEntityDescription *) requestedEntity
                                 stores: (NSArray *) affectedStores objectIDs: (BOOL) ids handled: (BOOL *) handled
                                  error: (NSError **) error;
@end

@interface NSManagedObjectContext (DarlingUndo)
- (void) _registerUndoWithSelector: (SEL) selector object: (id) object;
- (void) _undoInsertOfObject: (NSManagedObject *) object;
- (void) _deleteSavedInsertion: (NSManagedObject *) object;
- (NSSet *) _referrersOfDeletedObjects;
- (void) _noteSnapshotEvents: (NSSnapshotEventType) flags of: (NSManagedObject *) object;
- (void) _sendSnapshotEvents;
- (void) _prepareDeletionOf: (NSManagedObject *) object;
- (void) _deleteObject: (NSManagedObject *) object;
- (void) _prepareDeletionsFromElsewhere: (NSArray *) objects;
- (void) _takeBackDeletionOf: (NSManagedObject *) object;
- (void) _redoInsertOfObject: (NSManagedObject *) object;
- (void) _giveBack: (NSManagedObject *) object to: (NSManagedObject *) referrer forKey: (NSString *) key;
- (void) _insertObject: (NSManagedObject *) object;
- (void) _undoDeleteOfObject: (NSManagedObject *) object;
- (void) _redoDeleteOfObject: (NSManagedObject *) object;
- (void) _objectDidChangeThroughUndo: (NSManagedObject *) object;
- (void) _reportUpdatedByUndo: (NSSet *) objects;
@end

// A relationship value as a set of objects.
static NSMutableSet *relatedObjects(id value) {
    if (value == nil || value == [NSNull null])
        return [NSMutableSet set];
    return [value isKindOfClass: [NSSet class]] ? [NSMutableSet setWithSet: value] : [NSMutableSet setWithObject: value];
}

// Adds to what a relationship gained and lost the gains and losses of a later change.
static void mergeRelationshipChange(NSMutableSet *added, NSMutableSet *removed, NSSet *laterAdded, NSSet *laterRemoved) {
    for (id object in laterRemoved) {
        if ([added containsObject: object])
            [added removeObject: object];
        else
            [removed addObject: object];
    }
    for (id object in laterAdded) {
        if ([removed containsObject: object])
            [removed removeObject: object];
        else
            [added addObject: object];
    }
}

@implementation DarlingContextUndoTarget

- (void) undoChange: (NSDictionary *) change {
    id object = [change objectForKey: @"object"];
    id value = [change objectForKey: @"value"];

    [[object managedObjectContext] _noteSnapshotEvents: NSSnapshotEventUndoUpdate of: object];
    [object setValue: (value == [NSNull null] ? nil : value) forKey: [change objectForKey: @"key"]];
    [[object managedObjectContext] _objectDidChangeThroughUndo: object];
    // reported also when it equals the saved state again, as macOS 26.7.3 sends objectWillChange
    if ([[object managedObjectContext] objectRegisteredForID: [object objectID]] == object)
        [[object managedObjectContext] _reportUpdatedByUndo: [NSSet setWithObject: object]];
}

// An ordered relationship is taken back to what it held, in its order; each side has a record of its own.
- (void) undoOrder: (NSDictionary *) change {
    NSManagedObject *object = [change objectForKey: @"object"];
    NSManagedObjectContext *context = [object managedObjectContext];
    NSString *key = [change objectForKey: @"key"];
    NSMutableSet *members = DarlingMembers(YES);

    if ([context objectRegisteredForID: [object objectID]] != object)
        return;
    [context _noteSnapshotEvents: NSSnapshotEventUndoUpdate of: object];
    for (NSManagedObjectID *objectID in [change objectForKey: @"members"])
        if ([objectID isTemporaryID] == NO || [context objectRegisteredForID: objectID] != nil)
            [members addObject: objectID];
    [object willChangeValueForKey: key];
    [object _setPrimitiveIDs: members forKey: key];
    [object didChangeValueForKey: key];
    if (![[context undoManager] isRedoing])
        [context _objectDidChangeThroughUndo: object];
    [context _reportUpdatedByUndo: [NSSet setWithObject: object]];
}

// Undo and redo take back what one side of a relationship gained and lost, so what it got since by other means stays
// (macOS 26.7.3, after a merge). Every side has a record of its own, which records the step back. An object
// that is gone (its deletion saved, its insertion undone) is left out.
- (void) undoRelationship: (NSDictionary *) change {
    NSManagedObject *object = [change objectForKey: @"object"];
    NSManagedObjectContext *context = [object managedObjectContext];
    NSString *key = [change objectForKey: @"key"];
    NSSet *added = [change objectForKey: @"added"], *removed = [change objectForKey: @"removed"];
    BOOL toMany = [[[[object entity] relationshipsByName] objectForKey: key] isToMany];
    id current = [object _primitiveIDsForKey: key];
    NSMutableSet *ids = [NSMutableSet set];

    if ([context objectRegisteredForID: [object objectID]] != object)
        return;
    [context _noteSnapshotEvents: NSSnapshotEventUndoUpdate of: object];
    // A to-one side that changed gets its old object alone.
    if (toMany)
        [ids unionSet: current ?: [NSSet set]];
    else if (current != nil && [added count] == 0 && [removed count] == 0)
        [ids addObject: current];
    for (NSManagedObject *target in added)
        [ids removeObject: [target objectID]];
    // one still pending deletion comes back too: a later step of this undo may take its deletion back
    for (NSManagedObject *target in removed)
        if ([context objectRegisteredForID: [target objectID]] == target)
            [ids addObject: [target objectID]];
    [object willChangeValueForKey: key];
    [object _setPrimitiveIDs: (toMany ? (id) ids : [ids anyObject]) forKey: key];
    [object didChangeValueForKey: key];
    // a redo leaves the object updated, also when its value is the saved one (macOS 26.7.3, the same value set again)
    if (![[context undoManager] isRedoing])
        [context _objectDidChangeThroughUndo: object];
    // also reported when it equals the saved state again, as a fetched results controller has to see it
    [context _reportUpdatedByUndo: [NSSet setWithObject: object]];
}

- (void) undoInsert: (NSManagedObject *) object {
    [[object managedObjectContext] _noteSnapshotEvents: NSSnapshotEventUndoInsertion of: object];
    [[object managedObjectContext] _undoInsertOfObject: object];
}
- (void) redoInsert: (NSManagedObject *) object {
    [[object managedObjectContext] _noteSnapshotEvents: NSSnapshotEventUndoDeletion of: object];
    [[object managedObjectContext] _redoInsertOfObject: object];
}
- (void) undoDelete: (NSManagedObject *) object {
    [[object managedObjectContext] _noteSnapshotEvents: NSSnapshotEventUndoDeletion of: object];
    [[object managedObjectContext] _undoDeleteOfObject: object];
}
- (void) redoDelete: (NSManagedObject *) object {
    [[object managedObjectContext] _noteSnapshotEvents: NSSnapshotEventUndoInsertion of: object];
    [[object managedObjectContext] _redoDeleteOfObject: object];
}

@end

@interface NSManagedObjectContext (DarlingUnsaved)
- (void) _addUnsavedIDsTo: (NSMutableSet *) ids;
@end

// What a child context asks of its parent, on the parent's queue.
struct ParentFetch {
    NSManagedObjectContext *parent;
    NSFetchRequest *request;
    NSArray *ids; // retained; nil when the fetch failed
    NSError *error; // retained
    NSMutableSet *unsaved; // gets the IDs of what the parents have unsaved
};

struct UnsavedIDs {
    NSManagedObjectContext *context;
    NSMutableSet *ids;
};

static void addUnsavedIDs(void *argument) {
    struct UnsavedIDs *unsaved = argument;

    [unsaved->context _addUnsavedIDsTo: unsaved->ids];
}

struct PendingChanges {
    NSManagedObjectContext *context;
    NSSet *entities;
    BOOL found; // there or in a context above
};

static void findPendingChanges(void *argument) {
    struct PendingChanges *request = argument;

    if ([request->context _hasPendingChangesOfEntities: request->entities])
        request->found = YES;
}

static void fetchInParent(void *argument) {
    struct ParentFetch *fetch = argument;
    NSError *error = nil;
    NSArray *found = [fetch->parent executeFetchRequest: fetch->request error: &error];
    NSMutableArray *ids = [NSMutableArray array];

    for (NSManagedObject *object in found)
        [ids addObject: [object objectID]];
    fetch->ids = found != nil ? [ids retain] : nil;
    fetch->error = [error retain];
    [fetch->parent _addUnsavedIDsTo: fetch->unsaved];
}

struct ChildSave {
    NSManagedObjectContext *parent;
    NSSet *inserted;
    NSSet *updated;
    NSSet *deleted;
};

static void adoptChildSave(void *argument) {
    struct ChildSave *save = argument;
    [save->parent _adoptChangesInserted: save->inserted updated: save->updated deleted: save->deleted];
}

static BOOL sameChanges(NSMapTable *before, NSMapTable *after) {
    if ([before count] != [after count])
        return NO;
    for (id object in before)
        if (![[before objectForKey: object] isEqual: [after objectForKey: object]])
            return NO;
    return YES;
}

@interface NSManagedObject (DarlingInsert)
- (void) _wasInsertedInto: (NSManagedObjectContext *) context;
- (void) _becomeNewAgain;
@end

// The userInfo of the refusal of a batch delete of entity: a deny rule of its own, inherited or, when they are
// deleted with it, of a subentity. nil when there is none.
static NSDictionary *batchDeleteRefusal(NSEntityDescription *entity, BOOL subentities) {
    for (NSEntityDescription *each = entity; each != nil; each = [each superentity])
        for (NSRelationshipDescription *relationship in [[each relationshipsByName] allValues])
            if ([relationship deleteRule] == NSDenyDeleteRule)
                return [NSDictionary dictionaryWithObjectsAndKeys: @"A batch delete cannot honor this deny rule",
                        @"Reason", [NSString stringWithFormat: @"%@.%@", [entity name], [relationship name]],
                        @"Relationship", nil];
    for (NSEntityDescription *each in subentities ? [entity subentities] : nil) {
        NSDictionary *refusal = batchDeleteRefusal(each, YES);

        if (refusal != nil)
            return refusal;
    }
    return nil;
}

// What a batch update stores in a UUID attribute, as macOS does it; other types are not converted.
static id batchUUIDValue(id value, NSAttributeDescription *attribute, NSManagedObject *object) {
    if (value == [NSNull null]) {
        if (![attribute isOptional])
            [NSException raise: NSInvalidArgumentException
                        format: @"a batch update cannot set %@ to NSNull", [attribute name]];
        return nil;
    }
    if ([value isKindOfClass: [NSExpression class]])
        value = [value expressionValueWithObject: object context: nil];
    if (value == nil || [value isKindOfClass: [NSUUID class]])
        return value;
    NSUUID *uuid = [value isKindOfClass: [NSString class]] ? [[[NSUUID alloc] initWithUUIDString: value] autorelease] : nil;

    if (uuid == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"a UUID attribute takes an NSUUID or a valid UUID string; this %@ is neither",
                            [value class]];
    return uuid;
}

// A relationship value as kept, as a set; a set is the one kept, not a copy.
static NSSet *idSet(id value) {
    if (value == nil || value == [NSNull null])
        return [NSSet set];
    return [value isKindOfClass: [NSSet class]] ? value : [NSSet setWithObject: value];
}

static NSMutableSet *edgesFrom(NSMapTable *edges, NSManagedObjectID *objectID, NSString *key) {
    NSMutableDictionary *byKey = [edges objectForKey: objectID];
    NSMutableSet *ids = [byKey objectForKey: key];

    if (ids == nil) {
        if (byKey == nil) {
            byKey = [NSMutableDictionary dictionary];
            [edges setObject: byKey forKey: objectID];
        }
        ids = [NSMutableSet set];
        [byKey setObject: ids forKey: key];
    }
    return ids;
}

static void addEdge(NSMapTable *edges, NSManagedObjectID *from, NSRelationshipDescription *relationship,
                    NSManagedObjectID *to) {
    [edgesFrom(edges, from, [relationship name]) addObject: to];
    if ([relationship inverseRelationship] != nil)
        [edgesFrom(edges, to, [[relationship inverseRelationship] name]) addObject: from];
}

// Whether one of the conflicts is about a row that the merge policy, handed the versions by object ID, was not asked about.
static BOOL writtenSince(NSArray *conflicts, NSDictionary *handed) {
    for (NSMergeConflict *conflict in conflicts) {
        NSNumber *version = [handed objectForKey: [[conflict sourceObject] objectID]];

        if (version == nil || [version unsignedIntegerValue] != [conflict newVersionNumber])
            return YES;
    }
    return NO;
}

@interface NSManagedObjectContext (DarlingMerging)
- (BOOL) _isLost: (NSManagedObjectID *) objectID;
- (BOOL) _isPendingObject: (NSManagedObject *) object;
- (void) _setMergedIDs: (id) value forKey: (NSString *) key of: (NSManagedObject *) object;
@end

// The relationships of conflicting objects, edge by edge: what the store has, plus what this context added, minus what
// it removed, at either end. The policy decides only a to-one value that both contexts changed.
@interface DarlingRelationshipMerge : NSObject {
    NSManagedObjectContext *_context;
    NSMergePolicyType _type;
    BOOL _objectWins;
    NSMutableSet *_conflicting;
    NSMutableSet *_gone, *_restored, *_caughtUp;
    NSMapTable *_rows;               // stored values by object ID
    NSMapTable *_dead;
    NSMapTable *_added, *_removed;   // by this context
    NSMapTable *_on, *_off;          // decided
}
@end

@implementation DarlingRelationshipMerge

- (instancetype) initWithContext: (NSManagedObjectContext *) context type: (NSMergePolicyType) type {
    if ((self = [super init]) != nil) {
        _context = context;
        _type = type;
        _objectWins = type == NSMergeByPropertyObjectTrumpMergePolicyType || type == NSOverwriteMergePolicyType;
        _conflicting = [[NSMutableSet alloc] init];
        _gone = [[NSMutableSet alloc] init];
        _restored = [[NSMutableSet alloc] init];
        _caughtUp = [[NSMutableSet alloc] init];
        _rows = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _dead = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _added = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _removed = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _on = [[NSMapTable strongToStrongObjectsMapTable] retain];
        _off = [[NSMapTable strongToStrongObjectsMapTable] retain];
    }
    return self;
}

- (void) dealloc {
    [_conflicting release];
    [_gone release];
    [_restored release];
    [_caughtUp release];
    [_rows release];
    [_dead release];
    [_added release];
    [_removed release];
    [_on release];
    [_off release];
    [super dealloc];
}

- (void) addConflicting: (NSManagedObject *) object stored: (NSDictionary *) stored gone: (BOOL) gone
               restored: (BOOL) restored {
    [_conflicting addObject: object];
    [_rows setObject: stored ?: [NSDictionary dictionary] forKey: [object objectID]];
    if (gone)
        [_gone addObject: [object objectID]];
    if (restored)
        [_restored addObject: [object objectID]];
}

// A deletion that was taken back took its removals with it.
- (void) collectChangesOf: (NSSet *) objects {
    for (NSManagedObject *object in objects) {
        NSDictionary *changed = [object _changedIDs];
        NSDictionary *relationships = [[object entity] relationshipsByName];

        for (NSString *key in relationships) {
            id value = [changed objectForKey: key];

            if (value == nil)
                continue;
            NSRelationshipDescription *relationship = [relationships objectForKey: key];
            NSSet *read = idSet([[object _committedValues] objectForKey: key]);
            NSMutableSet *added = [NSMutableSet setWithSet: idSet(value)];
            NSMutableSet *removed = [NSMutableSet setWithSet: read];

            [added minusSet: read];
            [removed minusSet: idSet(value)];
            for (NSManagedObjectID *otherID in added)
                addEdge(_added, [object objectID], relationship, otherID);
            for (NSManagedObjectID *otherID in removed)
                if (![_restored containsObject: [object objectID]] && ![_restored containsObject: otherID])
                    addEdge(_removed, [object objectID], relationship, otherID);
        }
    }
}

- (BOOL) isDead: (NSManagedObjectID *) objectID {
    NSNumber *dead = [_dead objectForKey: objectID];

    if (dead == nil) {
        NSManagedObject *object = [_context objectRegisteredForID: objectID];

        dead = [NSNumber numberWithBool: [_gone containsObject: objectID]
                || ([object isDeleted] && ![_restored containsObject: objectID])
                || (![_conflicting containsObject: object] && [_context _isLost: objectID])];
        [_dead setObject: dead forKey: objectID];
    }
    return [dead boolValue];
}

- (NSSet *) stored: (NSManagedObjectID *) objectID key: (NSString *) key {
    NSDictionary *row = [_rows objectForKey: objectID];

    if (row == nil) {
        row = [objectID isTemporaryID] ? [NSDictionary dictionary]
                : [[_context objectWithID: objectID] _valuesInStore];
        [_rows setObject: row forKey: objectID];
    }
    return idSet([row objectForKey: key]);
}

- (NSSet *) read: (NSManagedObjectID *) objectID key: (NSString *) key {
    NSManagedObject *object = [_context objectWithID: objectID];

    [object _primitiveIDsForKey: key]; // a relationship not used yet is read now
    return idSet([[object _committedValues] objectForKey: key]);
}

// Adding what one end already listed changes nothing there, and macOS 26.7.3 then keeps what the store has now, except
// for a many-to-many relationship outside rollback, and under overwrite.
- (BOOL) isRepeated: (NSManagedObjectID *) from by: (NSRelationshipDescription *) relationship to: (NSManagedObjectID *) to {
    NSRelationshipDescription *inverse = [relationship inverseRelationship];

    if (_type == NSOverwriteMergePolicyType || [[self stored: from key: [relationship name]] containsObject: to]
            || ([relationship isToMany] && [inverse isToMany] && _type != NSRollbackMergePolicyType))
        return NO;
    return [[self read: from key: [relationship name]] containsObject: to]
            || (inverse != nil && [[self read: to key: [inverse name]] containsObject: from]);
}

- (BOOL) holds: (NSManagedObjectID *) from by: (NSRelationshipDescription *) relationship to: (NSManagedObjectID *) to {
    if ([self isDead: from] || [self isDead: to])
        return NO;
    NSRelationshipDescription *inverse = [relationship inverseRelationship];
    // the to-one ends of the edge
    NSManagedObjectID *ends[2] = {[relationship isToMany] ? nil : from, inverse != nil && ![inverse isToMany] ? to : nil};
    NSManagedObjectID *partners[2] = {to, from};
    NSRelationshipDescription *sides[2] = {relationship, inverse};
    BOOL added = [[[_added objectForKey: from] objectForKey: [relationship name]] containsObject: to];

    if (added && [self isRepeated: from by: relationship to: to])
        return NO;
    if (!added && ([[[_removed objectForKey: from] objectForKey: [relationship name]] containsObject: to]
                   || ![[self stored: from key: [relationship name]] containsObject: to]))
        return NO;
    for (int i = 0; i < 2; i++) {
        if (ends[i] == nil)
            continue;
        NSString *key = [sides[i] name];

        if (added) {
            NSSet *stored = [self stored: ends[i] key: key], *read = [self read: ends[i] key: key];

            // both changed the value only if it differs from what was read here too, not just at the other end
            if (!_objectWins && ![stored containsObject: partners[i]] && ![stored isEqual: read]
                    && ![idSet([[_context objectWithID: ends[i]] _primitiveIDsForKey: key]) isEqual: read])
                return NO;
            continue;
        }
        // a stored edge: this context may have moved the to-one end, or cleared it
        NSSet *own = [[_added objectForKey: ends[i]] objectForKey: key];

        if ([own count] > 0) {
            if ([self holds: ends[i] by: sides[i] to: [own anyObject]])
                return NO;
        } else if (_objectWins) {
            NSSet *read = [self read: ends[i] key: key];

            if ([read count] > 0 && [read isSubsetOfSet: [[_removed objectForKey: ends[i]] objectForKey: key] ?: [NSSet set]])
                return NO;
        }
    }
    return YES;
}

- (void) decide: (NSManagedObjectID *) from by: (NSRelationshipDescription *) relationship to: (NSManagedObjectID *) to {
    if (![self holds: from by: relationship to: to]) {
        addEdge(_off, from, relationship, to);
        return;
    }
    addEdge(_on, from, relationship, to);
    [self letGo: from by: relationship to: to];
}

// a to-one end lets go of what else it has, here or in the store
- (void) letGo: (NSManagedObjectID *) from by: (NSRelationshipDescription *) relationship to: (NSManagedObjectID *) to {
    NSRelationshipDescription *inverse = [relationship inverseRelationship];
    for (int i = 0; i < 2; i++) {
        NSRelationshipDescription *side = i == 0 ? relationship : inverse;
        NSManagedObjectID *end = i == 0 ? from : to, *partner = i == 0 ? to : from;

        if (side == nil || [side isToMany])
            continue;
        NSMutableSet *others = [NSMutableSet setWithSet: [self stored: end key: [side name]]];

        [others unionSet: idSet([[_context objectWithID: end] _primitiveIDsForKey: [side name]])];
        [others removeObject: partner];
        for (NSManagedObjectID *otherID in others)
            addEdge(_off, end, side, otherID);
    }
}

- (void) decide {
    for (NSManagedObject *object in _conflicting)
        for (NSRelationshipDescription *relationship in [[[object entity] relationshipsByName] allValues]) {
            NSString *key = [relationship name];
            NSMutableSet *others = [NSMutableSet setWithSet: [self read: [object objectID] key: key]];

            [others unionSet: idSet([object _primitiveIDsForKey: key])];
            [others unionSet: [self stored: [object objectID] key: key]];
            for (NSManagedObjectID *otherID in others) {
                NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

                [self decide: [object objectID] by: relationship to: otherID];
                [pool drain];
            }
        }
}

// The edges of the changes at an end this context would not write by itself: its outdated set shows no change.
- (void) followChanges {
    NSMapTable *changes[2] = {_added, _removed};

    for (int i = 0; i < 2; i++)
        for (NSManagedObjectID *from in changes[i]) {
            if ([from isTemporaryID] || [_context _isPendingObject: [_context objectRegisteredForID: from]]
                    || [self isDead: from])
                continue;
            NSDictionary *byKey = [changes[i] objectForKey: from];

            for (NSString *key in byKey) {
                NSRelationshipDescription *relationship = [[[from entity] relationshipsByName] objectForKey: key];

                for (NSManagedObjectID *to in [byKey objectForKey: key]) {
                    if (i == 1)
                        addEdge(_off, from, relationship, to);
                    else if (![self isDead: to]) {
                        addEdge(_on, from, relationship, to);
                        [self letGo: from by: relationship to: to];
                    }
                }
            }
        }
}

// An object this context has not changed may be behind the store. What a reload changes in its relationships is read
// again at the other end too, so that both ends have the same age.
- (void) catchUp: (NSManagedObject *) first {
    NSMutableArray *queue = [NSMutableArray arrayWithObject: first];

    while ([queue count] > 0) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        {
            NSManagedObject *object = [[[queue lastObject] retain] autorelease];

            [queue removeLastObject];
            if ([_caughtUp containsObject: [object objectID]] || [_context _isPendingObject: object]
                    || [_context _isLost: [object objectID]]) {
                [pool drain];
                continue;
            }
            [_caughtUp addObject: [object objectID]];
            NSDictionary *before = [[[object _committedValues] retain] autorelease];

            [object _mergeCommittedValues];
            for (NSString *key in [[object entity] relationshipsByName]) {
                NSSet *had = idSet([before objectForKey: key]);
                NSSet *has = idSet([[object _committedValues] objectForKey: key]);
                NSMutableSet *changed = [NSMutableSet setWithSet: had];
                NSMutableSet *came = [NSMutableSet setWithSet: has];

                [changed minusSet: has];
                [came minusSet: had];
                [changed unionSet: came];
                for (NSManagedObjectID *otherID in changed) {
                    NSManagedObject *other = [_context objectRegisteredForID: otherID];

                    if (other != nil)
                        [queue addObject: other];
                }
            }
        }
        [pool drain];
    }
}

static NSSet *merged(NSSet *ids, NSSet *on, NSSet *off, BOOL toMany) {
    if (!toMany && [on count] > 0)
        return on;
    NSMutableSet *result = [[ids mutableCopy] autorelease]; // an ordered relationship's keeps its order

    if (off != nil)
        [result minusSet: off];
    if (on != nil)
        [result unionSet: on];
    return result;
}

- (void) apply: (NSString *) key of: (NSManagedObject *) object {
    BOOL toMany = [[[[object entity] relationshipsByName] objectForKey: key] isToMany];
    NSSet *on = [[_on objectForKey: [object objectID]] objectForKey: key];
    NSSet *off = [[_off objectForKey: [object objectID]] objectForKey: key];
    NSSet *current = idSet([object _primitiveIDsForKey: key]);

    if ([merged(current, on, off, toMany) isEqual: current]) {
        // what is not written must already be so in the store
        NSSet *stored = [self stored: [object objectID] key: key];

        if ([_context _isPendingObject: object] || [merged(stored, on, off, toMany) isEqual: stored])
            return;
    }
    [self catchUp: object];
    current = idSet([object _primitiveIDsForKey: key]);
    NSSet *result = merged(current, on, off, toMany);

    if (![result isEqual: current])
        [_context _setMergedIDs: (toMany ? (id) [[result mutableCopy] autorelease] : [result anyObject])
                         forKey: key of: object];
}

- (void) apply {
    NSMutableSet *objectIDs = [NSMutableSet set];

    for (NSManagedObjectID *objectID in _on)
        [objectIDs addObject: objectID];
    for (NSManagedObjectID *objectID in _off)
        [objectIDs addObject: objectID];
    for (NSManagedObjectID *objectID in objectIDs) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        {
            // what is deleted keeps its values
            if ([self isDead: objectID]) {
                [pool drain];
                continue;
            }
            NSManagedObject *object = [_context objectWithID: objectID];
            NSMutableSet *keys = [NSMutableSet setWithArray: [[_on objectForKey: objectID] allKeys] ?: [NSArray array]];

            [keys addObjectsFromArray: [[_off objectForKey: objectID] allKeys] ?: [NSArray array]];
            for (NSString *key in keys)
                [self apply: key of: object];
        }
        [pool drain];
    }
}

@end

struct _NSManagedObjectContextState {
    NSUInteger internalReads; // fetches matching and sorting
    NSUInteger eventGeneration;        // counts -processPendingChanges
    NSUInteger reportedEvent;         // 1 + the event whose changes were reported last
    NSMutableSet *deletedByMerge;      // of deletedObjects (and earlier ones): the deletion came from a merge
    NSMutableArray *snapshotObjects;   // to be sent -awakeFromSnapshotEvents:
    NSMutableSet *preparedForDeletion; // during -deleteObject:
    BOOL bypassesSaveHooks, validatingSave; // a batch request's context; inside a save's validation
    NSMapTable *undoRecordedKeys;      // what of each object is recorded for undo already, by key
};

extern id objc_storeWeak(id *location, id value);
extern id objc_loadWeak(id *location);

// Processes a context's pending changes later, without keeping the context alive: on macOS one that nothing else holds
// is released with changes pending, or after a save that no run loop has turned after.
@interface _DarlingPendingChanges : NSObject {
    id _weakContext;
}
- (id) initWithContext: (NSManagedObjectContext *) context;
- (void) process;
@end

@implementation _DarlingPendingChanges
- (id) initWithContext: (NSManagedObjectContext *) context {
    self = [super init];
    if (self != nil)
        objc_storeWeak(&_weakContext, context);
    return self;
}

- (void) process {
    [objc_loadWeak(&_weakContext) _processPendingChangesForRequest];
}

- (void) dealloc {
    objc_storeWeak(&_weakContext, nil);
    [super dealloc];
}
@end

@implementation NSPersistentStoreRequest (DarlingExecution)
- (void) _wasUsedWithModel: (NSManagedObjectModel *) model {
}
@end

static NSError *batchInsertError(NSInteger code, NSDictionary *info) {
    return [NSError errorWithDomain: NSCocoaErrorDomain code: code userInfo: info];
}

// Adds values to a tree of dictionaries, a level for each; NO if they are in it already.
static BOOL batchInsertMark(NSMutableDictionary *tree, NSArray *values) {
    BOOL added = NO;

    for (id value in values) {
        NSMutableDictionary *next = [tree objectForKey: value];

        if (next == nil) {
            [tree setObject: (next = [NSMutableDictionary dictionary]) forKey: value];
            added = YES;
        }
        tree = next;
    }
    return added;
}

// The object's values for a constraint; nil if one is missing: as in SQL, no value is not equal to another one.
static NSArray *batchInsertValues(NSManagedObject *object, NSArray *constraint) {
    NSMutableArray *values = [NSMutableArray array];

    for (NSString *name in constraint) {
        id value = [object valueForKey: name];

        if (value == nil)
            return nil;
        [values addObject: value];
    }
    return values;
}

// Whether a unique value of the object is taken by a stored object or by an earlier one of the batch. trees holds what
// is taken for each constraint, read from the store once.
static BOOL batchInsertIsTaken(NSManagedObject *object, NSManagedObjectContext *context, NSMutableDictionary *trees) {
    NSMutableArray *own = [NSMutableArray array];

    for (NSEntityDescription *entity = [object entity]; entity != nil; entity = [entity superentity]) {
        for (NSArray *constraint in [entity uniquenessConstraints]) {
            NSArray *values = batchInsertValues(object, constraint);

            if (values == nil)
                continue;

            NSArray *key = [NSArray arrayWithObjects: [entity name], [constraint componentsJoinedByString: @","], nil];
            NSMutableDictionary *tree = [trees objectForKey: key];

            if (tree == nil) {
                NSFetchRequest *stored = [NSFetchRequest fetchRequestWithEntityName: [entity name]];
                [stored setIncludesPendingChanges: NO];
                [trees setObject: (tree = [NSMutableDictionary dictionary]) forKey: key];
                for (NSManagedObject *other in [context executeFetchRequest: stored error: NULL]) {
                    NSArray *taken = batchInsertValues(other, constraint);

                    if (taken != nil)
                        batchInsertMark(tree, taken);
                }
            }

            NSDictionary *level = tree;
            for (id value in values)
                level = [level objectForKey: value];
            if (level != nil)
                return YES;
            [own addObject: [NSArray arrayWithObjects: tree, values, nil]];
        }
    }
    for (NSArray *mark in own)
        batchInsertMark([mark objectAtIndex: 0], [mark objectAtIndex: 1]);
    return NO;
}

@implementation NSManagedObjectContext

+ (id) allocWithZone: (NSZone *) zone {
    NSManagedObjectContext *instance = [super allocWithZone: zone];
    if (instance != nil && (instance->_state = calloc(1, sizeof(*instance->_state))) == NULL) {
        [instance release];
        return nil;
    }
    return instance;
}

- init {
    return [self initWithConcurrencyType:NSConfinementConcurrencyType];
}

- (instancetype)initWithConcurrencyType:(NSManagedObjectContextConcurrencyType)type {
    self = [super init];
    if (!self)
        return nil;
    if (type > NSMainQueueConcurrencyType) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"Invalid context concurrency type"];
        return nil;
    }
    _concurrencyType = type;
#if __BLOCKS__
    if (type == NSPrivateQueueConcurrencyType) {
        _contextQueue = dispatch_queue_create("org.darling.CoreData.context", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(_contextQueue, &ContextQueueKey, self, NULL);
    } else if (type == NSMainQueueConcurrencyType) {
        _contextQueue = dispatch_get_main_queue();
        dispatch_retain(_contextQueue);
    }
#endif /* __BLOCKS__ */
    [NSMergePolicy class];
    _mergePolicy = [NSErrorMergePolicy retain];
    _pendingInserted = [NSMutableSet new];
    _pendingUpdated = [NSMutableSet new];
    _pendingDeleted = [NSMutableSet new];
    _pendingRefreshed = [NSMutableSet new];
    _lock = [[NSLock alloc] init];
    _storeCoordinator = nil;
    // QUIRK: a program linked against the macOS SDK 10.11 or older gets contexts with an undo manager, which groups by
    // event except in a private queue context; one linked against a later SDK gets none. Evidence: black-box observation
    // on macOS 10.14.4, 26.7.3 and 27.3 (tier 2) of programs linked against the SDKs 10.9, 10.11, 10.12 and current ones,
    // all systems alike. Test: tests/coredata-context-undo.m, "default undo manager".
    if (dyld_get_program_sdk_version() < DYLD_MACOSX_VERSION_10_12) {
        _undoManager = [[NSUndoManager alloc] init];
        [_undoManager setGroupsByEvent: type != NSPrivateQueueConcurrencyType];
    }
    _undoTarget = [[DarlingContextUndoTarget alloc] init];
    _registeredObjects = [[NSMutableSet alloc] init];
    _insertedObjects = [[NSMutableSet alloc] init];
    _updatedObjects = [[NSMutableSet alloc] init];
    _deletedObjects = [[NSMutableSet alloc] init];

    _objectIdToObject = NSCreateMapTable(NSObjectMapKeyCallBacks,
                                         NSObjectMapValueCallBacks, 0);
    _requestedProcessPendingChanges = NO;
    _shouldDeleteInaccessibleFaults = YES;
    [self _observeUndoGroups];
    return self;
}

- (NSManagedObjectContextConcurrencyType)concurrencyType {
    return _concurrencyType;
}

- (BOOL)_isOnContextQueue {
#if __BLOCKS__
    return (_concurrencyType == NSMainQueueConcurrencyType && [NSThread isMainThread]) ||
           dispatch_get_specific(&ContextQueueKey) == self;
#else
    return _concurrencyType == NSMainQueueConcurrencyType && [NSThread isMainThread];
#endif /* __BLOCKS__ */
}

#if __BLOCKS__
// Per thread: a block of a main queue context has no queue of its own to find the context by.
static NSString *const CurrentContextKey = @"DarlingCoreDataCurrentContext";

static void runBlockOfContext(NSManagedObjectContext *context, void (^block)(void)) {
    NSMutableDictionary *thread = [[NSThread currentThread] threadDictionary];
    id previous = [[[thread objectForKey: CurrentContextKey] retain] autorelease];

    [thread setObject: context forKey: CurrentContextKey];
    @try {
        block();
    } @finally {
        if (previous != nil)
            [thread setObject: previous forKey: CurrentContextKey];
        else
            [thread removeObjectForKey: CurrentContextKey];
    }
}

+ (NSManagedObjectContext *) _contextOfCurrentBlock {
    return [[[NSThread currentThread] threadDictionary] objectForKey: CurrentContextKey];
}

- (void)performBlock:(void (^)(void))block {
    if (!_contextQueue)
        [NSException raise:NSInvalidArgumentException format:@"A queue-based context is required"];
    dispatch_async(_contextQueue, ^{
        @autoreleasepool {
            runBlockOfContext(self, block);
            [self processPendingChanges];
        }
    });
}

- (void)performBlockAndWait:(void (^)(void))block {
    if (!_contextQueue)
        [NSException raise:NSInvalidArgumentException format:@"A queue-based context is required"];
    void (^work)(void) = ^{
        @autoreleasepool {
            runBlockOfContext(self, block);
            [self processPendingChanges];
        }
    };
    if ([self _isOnContextQueue])
        work();
    else
        dispatch_sync(_contextQueue, work);
}
#endif /* __BLOCKS__ */

// As on macOS 26.7.3 a context that has fetched or saved is still there after its last owner lets go, so that
// the objects of a temporary context can be read; macOS keeps it until the run loop turns, this until the pool drains.
- (void) _outliveCaller {
    [[self retain] autorelease];
}

// Objects may outlive the context. Their pointer to it is weak, so those it dropped earlier need nothing here; those it
// still holds lose their values.
- (void) _detachObjectsForDealloc {
    for (NSManagedObject *object in _registeredObjects) {
        [object _detachFromGoneContext: self];
    }
}

- (void) dealloc {
    // first: releasing anything below may release objects, whose -didTurnIntoFault can ask for the context
    [self _detachObjectsForDealloc];
#if __BLOCKS__
    if (_contextQueue)
        dispatch_release(_contextQueue);
#endif /* __BLOCKS__ */
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_name release];
    [_pendingRefreshed release];
    [_state->snapshotObjects release];
    [_state->deletedByMerge release];
    if (_state->undoRecordedKeys != nil)
        NSFreeMapTable(_state->undoRecordedKeys);
    [_undoManager removeAllActionsWithTarget: _undoTarget];
    [_undoManager release];
    [_undoTarget release];
    [_registeredObjects release];
    [_insertedObjects release];
    [_updatedObjects release];
    [_deletedObjects release];
    [_pendingInserted release];
    [_pendingUpdated release];
    [_pendingDeleted release];
    [_mergePolicy release];
    [_userInfo release];
    [_transactionAuthor release];
    [_queryGenerationToken release];
    [_lock release];
    NSFreeMapTable(_objectIdToObject);
    // last: an object released above may still ask its values of them
    [_storeCoordinator release];
    [_parentContext release];
    free(_state);
    [super dealloc];
}

- (NSPersistentStoreCoordinator *) persistentStoreCoordinator {
    return [self _coordinator];
}

- (NSUndoManager *) undoManager {
    return _undoManager;
}

- (BOOL) retainsRegisteredObjects {
    return _retainsRegisteredObjects;
}

- (BOOL) propagatesDeletesAtEndOfEvent {
    return _propagatesDeletesAtEndOfEvent;
}

- (NSTimeInterval) stalenessInterval {
    return _stalenessInterval;
}

- mergePolicy {
    return _mergePolicy;
}

- (BOOL)automaticallyMergesChangesFromParent { return _automaticallyMergesChangesFromParent; }
- (void)setAutomaticallyMergesChangesFromParent:(BOOL)value { _automaticallyMergesChangesFromParent = value; }

- (void)_siblingDidSave:(NSNotification *)notification {
    NSManagedObjectContext *source = [notification object];
    if (source == self || !_automaticallyMergesChangesFromParent) return;
    // A child context follows its parent's saves only; contexts with a coordinator follow the
    // saves of other contexts of that coordinator that reach the store (not those of child contexts).
    if (_parentContext != nil) {
        if (source != _parentContext) return;
    } else if ([source parentContext] != nil || [source persistentStoreCoordinator] != _storeCoordinator) return;
#if __BLOCKS__
    if (_contextQueue) {
        // The object IDs are read here, on the posting thread, as before; the queue gets IDs only.
        NSMutableDictionary *info = [NSMutableDictionary dictionary];

        for (NSString *key in [NSArray arrayWithObjects: NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey, nil]) {
            NSMutableSet *ids = [NSMutableSet set];

            for (NSManagedObject *object in [[notification userInfo] objectForKey: key])
                [ids addObject: [object objectID]];
            [info setObject: ids forKey: key];
        }

        NSNotification *snapshot = [NSNotification notificationWithName: [notification name] object: source userInfo: info];

        [self performBlock: ^{ [self mergeChangesFromContextDidSaveNotification: snapshot]; }];
        return;
    }
#endif /* __BLOCKS__ */
    [self mergeChangesFromContextDidSaveNotification: notification];
}

// Documented: objects updated in the other context are refreshed and newly inserted ones are
// faulted in; deleted ones are deleted. The header makes the caller responsible for the thread
// safety of the receiver, so this runs on the calling thread. The notification is posted before the
// call returns. The sets of the notification hold the managed objects of the saving context; this
// also takes their object IDs, as the automatic merge passes them on (macOS refuses them).
// Observed on macOS 10.14.4 and 26.7.3 (probe mrg1.m of batch11b): an object the saving context
// deleted becomes a pending delete of the receiver (in deletedObjects, still registered, removed
// by the next save) also when the receiver has changed it; an object the receiver deleted stays
// deleted and takes the values of an update; the receiver's own changes to an updated object stay
// on top of the refreshed values; a notification without user info changes nothing.
- (void) mergeChangesFromContextDidSaveNotification: (NSNotification *) notification {
    NSMutableDictionary *identifiers = [NSMutableDictionary dictionary];
    for (NSString *key in [NSArray arrayWithObjects: NSInsertedObjectsKey, NSUpdatedObjectsKey, NSDeletedObjectsKey, nil]) {
        NSMutableArray *ids = [NSMutableArray array];
        for (id object in [[notification userInfo] objectForKey:key]) [ids addObject:[object isKindOfClass:[NSManagedObjectID class]] ? object : [object objectID]];
        [identifiers setObject:ids forKey:key];
    }
    _mergingChanges = YES;
    @try {
        for (NSManagedObjectID *objectID in [identifiers objectForKey:NSUpdatedObjectsKey]) {
            NSManagedObject *object = [self objectRegisteredForID:objectID];
            if (object) {
                [object _mergeCommittedValues];
                [_pendingRefreshed addObject:object];
            }
        }
        // An object held here that another context inserted into the store again (an undone deletion) has a new row.
        NSManagedObjectContext *source = [notification object];
        BOOL stored = [source parentContext] == nil || source == _parentContext;
        for (NSManagedObjectID *objectID in [identifiers objectForKey:NSInsertedObjectsKey]) {
            NSManagedObject *held = [self objectRegisteredForID:objectID];
            NSManagedObject *object = held ?: [self objectWithID:objectID];
            if (held && stored && ![_insertedObjects containsObject:held]) {
                // Only a deletion a merge told of is taken back. One of this context's own stays, and is of the new row.
                if ([_deletedObjects containsObject:held] && [_state->deletedByMerge containsObject:held])
                    [self _takeBackDeletionOf:held];
                else
                    [held _mergeCommittedValues];
            }
            if (![_deletedObjects containsObject:object])
                [_pendingInserted addObject:object];
        }
    } @finally { _mergingChanges = NO; }
    NSMutableArray *deleted = [NSMutableArray array];
    for (NSManagedObjectID *objectID in [identifiers objectForKey:NSDeletedObjectsKey]) {
        NSManagedObject *object = [self objectRegisteredForID:objectID];
        if (object)
            [deleted addObject:object];
    }
    [self _prepareDeletionsFromElsewhere: deleted];
    _mergingChanges = YES;
    @try {
        for (NSManagedObjectID *objectID in [identifiers objectForKey:NSDeletedObjectsKey]) {
            NSManagedObject *object = [self objectRegisteredForID:objectID];
            if (object && ![_deletedObjects containsObject:object]) {
                [self _markDeleted:object];
                if (_state->deletedByMerge == nil)
                    _state->deletedByMerge = [[NSMutableSet alloc] init];
                [_state->deletedByMerge addObject:object];
            }
        }
    } @finally { _mergingChanges = NO; }
    [self processPendingChanges];
}

// The pending deletion goes. Runs while merging: none of this is a change of this context. What this context changed
// itself stays on top of the new row.
- (void) _takeBackDeletionOf: (NSManagedObject *) object {
    [_deletedObjects removeObject: object];
    [_pendingDeleted removeObject: object];
    [object _mergeCommittedValues];
    [object _setInserted: NO updated: [_updatedObjects containsObject: object] deleted: NO];
    [self _recomputeHasChanges];
}

// -prepareForDeletion for objects another context deleted, before any of them changes. It runs as an ordinary change,
// so that what it does to other objects is saved.
- (void) _prepareDeletionsFromElsewhere: (NSArray *) objects {
    BOOL outermost = _state->preparedForDeletion == nil;
    if (outermost)
        _state->preparedForDeletion = [[NSMutableSet alloc] init];
    @try {
        for (NSManagedObject *object in objects) {
            if (![_deletedObjects containsObject: object] && ![_state->preparedForDeletion containsObject: object]) {
                [_state->preparedForDeletion addObject: object];
                [object _setUnused: NO];
                [object prepareForDeletion];
            }
        }
    } @finally {
        if (outermost) {
            [_state->preparedForDeletion release];
            _state->preparedForDeletion = nil;
        }
    }
}

// The coordinator the context works on: its own, or the one of the root of its parent chain.
- (NSPersistentStoreCoordinator *) _coordinator {
    return _parentContext != nil ? [_parentContext _coordinator] : _storeCoordinator;
}

struct ContextCall {
    void (*function)(void *context);
    void *context;
};

#if __BLOCKS__
// A call on the context's queue, in an autorelease pool of its own.
static void callInPool(void *argument) {
    struct ContextCall *call = argument;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    call->function(call->context);
    [pool drain];
}
#endif /* __BLOCKS__ */

// Runs the function on the context's own queue and waits for it.
- (void) _performSync: (void (*)(void *context)) function context: (void *) context {
#if __BLOCKS__
    if (_contextQueue != NULL && ![self _isOnContextQueue]) {
        struct ContextCall call = { function, context };
        dispatch_sync_f(_contextQueue, &call, callInPool);
        return;
    }
#endif /* __BLOCKS__ */
    function(context);
}

- (NSManagedObjectContext *) parentContext {
    return _parentContext;
}

- (void) setParentContext: (NSManagedObjectContext *) parent {
    if (parent == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"Parent NSManagedObjectContext must not be nil."];
    if (_storeCoordinator != nil || _parentContext != nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Context already has a coordinator;  cannot replace."];
    _parentContext = [parent retain];
    [[NSNotificationCenter defaultCenter] addObserver: self
                                             selector: @selector(_siblingDidSave:)
                                                 name: NSManagedObjectContextDidSaveNotification
                                               object: nil];
}

- (NSString *) name {
    return _name;
}

- (NSMutableDictionary *) userInfo {
    if (_userInfo == nil)
        _userInfo = [[NSMutableDictionary alloc] init];
    return _userInfo;
}

- (NSString *) transactionAuthor {
    return _transactionAuthor;
}

- (void) setTransactionAuthor: (NSString *) value {
    value = [value copy];
    [_transactionAuthor release];
    _transactionAuthor = value;
}

- (BOOL) shouldDeleteInaccessibleFaults {
    return _shouldDeleteInaccessibleFaults;
}

- (void) setShouldDeleteInaccessibleFaults: (BOOL) value {
    _shouldDeleteInaccessibleFaults = value;
}

- (BOOL) shouldHandleInaccessibleFault: (NSManagedObject *) fault
                           forObjectID: (NSManagedObjectID *) objectID
                   triggeredByProperty: (NSPropertyDescription *) property {
    return _shouldDeleteInaccessibleFaults;
}

- (void) _deleteGoneObject: (NSManagedObject *) object {
    [self _markDeleted: object];
    [self _registerUndoWithSelector: @selector(undoDelete:) object: object];
}

- (BOOL) _isDeleting: (NSManagedObject *) object {
    return [_state->preparedForDeletion containsObject: object];
}

// As documented, what -awakeFromFetch writes is not tracked as a change.
- (void) _sendAwakeFromFetch: (NSManagedObject *) object {
    BOOL wasMerging = _mergingChanges;

    _mergingChanges = YES;
    @try {
        [object awakeFromFetch];
    } @finally {
        _mergingChanges = wasMerging;
    }
}

- (BOOL) _isReadingInternally {
    return _state->internalReads > 0;
}

- (NSQueryGenerationToken *) queryGenerationToken {
    return _queryGenerationToken;
}

// Pinning needs a store that keeps generations (SQLite in WAL mode); Darling's stores do not, so a context
// pinned to the current generation keeps reading the latest contents. nil unpins the context.
- (BOOL) setQueryGenerationFromToken: (NSQueryGenerationToken *) generation error: (NSError **) error {
    [generation retain];
    [_queryGenerationToken release];
    _queryGenerationToken = generation;
    return YES;
}

// As documented: every registered object is refreshed, keeping its unsaved changes.
- (void) refreshAllObjects {
    for (NSManagedObject *object in [[_registeredObjects copy] autorelease])
        [self refreshObject: object mergeChanges: YES];
}

// The object for the ID, never a fault, if this context has it or the store has its row; one deleted here and not yet
// saved too. An ID the store does not know fails with NSManagedObjectReferentialIntegrityError, as does a temporary ID
// of an object this context does not have.
- (id) existingObjectWithID: (NSManagedObjectID *) objectID error: (NSError **) error {
    NSManagedObject *object = [self objectRegisteredForID: objectID];
    if (object == nil && ![objectID isTemporaryID]) {
        id store = [[self _coordinator] _persistentStoreForObjectID: objectID];

        if ((_parentContext != nil && [_parentContext objectRegisteredForID: objectID] != nil)
                || ([store respondsToSelector: @selector(cacheNodeForObjectID:)]
                        && [store cacheNodeForObjectID: objectID] != nil))
            object = [self objectWithID: objectID];
    }
    if (object != nil && !([object _isUnused] && [object _isRowGone])) {
        [object willAccessValueForKey: nil];
        return object;
    }
    if (error != NULL)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSManagedObjectReferentialIntegrityError userInfo: nil];
    return nil;
}

// The changes are given as object IDs or their URI representations under the keys of a save notification; each
// context merges them as it would merge a save notification of another context.
+ (void) mergeChangesFromRemoteContextSave: (NSDictionary *) changeNotificationData
                              intoContexts: (NSArray *) contexts
{
    for (NSManagedObjectContext *context in contexts) {
        NSPersistentStoreCoordinator *coordinator = [context _coordinator];
        NSMutableDictionary *userInfo = [NSMutableDictionary dictionary];
        for (NSString *key in changeNotificationData) {
            NSMutableSet *ids = [NSMutableSet set];
            for (id item in [changeNotificationData objectForKey: key]) {
                NSManagedObjectID *objectID = item;
                if ([item isKindOfClass: [NSURL class]])
                    objectID = [coordinator managedObjectIDForURIRepresentation: item];
                if ([objectID isKindOfClass: [NSManagedObjectID class]])
                    [ids addObject: objectID];
            }
            [userInfo setObject: ids forKey: key];
        }
        NSNotification *note = [NSNotification notificationWithName: NSManagedObjectContextDidSaveNotification
                                                              object: nil
                                                            userInfo: userInfo];
#if __BLOCKS__
        if ([context concurrencyType] != NSConfinementConcurrencyType) {
            [context performBlockAndWait: ^{ [context mergeChangesFromContextDidSaveNotification: note]; }];
            continue;
        }
#endif
        [context mergeChangesFromContextDidSaveNotification: note];
    }
}

- (void) setName: (NSString *) value {
    value = [value copy];
    [_name release];
    _name = value;
}

// The values (committed ones with the pending changes laid over them) a child context starts
// from for an object of this context; nil if this context does not know the object.
struct SnapshotRequest {
    NSManagedObjectContext *context;
    NSManagedObjectID *objectID;
    NSDictionary *result; // retained
    NSSet *unread; // retained
};

static void takeSnapshot(void *argument) {
    struct SnapshotRequest *request = argument;
    NSManagedObjectContext *context = request->context;
    NSManagedObjectID *objectID = request->objectID;
    {
        NSManagedObject *object = [context objectRegisteredForID: objectID];

        if (object == nil && ![objectID isTemporaryID])
            object = [context objectWithID: objectID];
        if (object != nil) {
            NSMutableDictionary *values = [NSMutableDictionary dictionaryWithDictionary: [object _committedValues]];
            NSDictionary *changed = [object _changedIDs];
            NSSet *unread = [object _unreadRelationships];

            [values removeObjectsForKeys: [unread allObjects] ?: [NSArray array]];
            for (NSString *key in changed) {
                id value = [changed objectForKey: key];

                if (value == [NSNull null])
                    [values removeObjectForKey: key];
                else
                    [values setObject: value forKey: key];
            }
            request->result = [values retain];
            request->unread = [unread retain];
        }
    }
}

- (NSDictionary *) _snapshotForObjectID: (NSManagedObjectID *) objectID unread: (NSSet **) unread {
    struct SnapshotRequest request = { self, objectID, nil, nil };

    [self _performSync: takeSnapshot context: &request];
    *unread = [request.unread autorelease];
    return [request.result autorelease];
}

struct RelatedRequest {
    NSManagedObjectContext *context;
    NSManagedObjectID *objectID;
    NSString *key;
    id result; // retained
};

static void takeRelated(void *argument) {
    struct RelatedRequest *request = argument;
    id value = [[request->context objectWithID: request->objectID] _primitiveIDsForKey: request->key];

    request->result = [value copy];
}

// The relationship as this context has it, which from then on is in use here.
- (id) _relatedIDsForKey: (NSString *) key ofObjectID: (NSManagedObjectID *) objectID {
    struct RelatedRequest request = { self, objectID, key, nil };

    [self _performSync: takeRelated context: &request];
    return [request.result autorelease];
}

- (void) persistentStoresDidChange: (NSNotification *) note {
    NSArray *stores =
            [[note userInfo] objectForKey: NSRemovedPersistentStoresKey];

    for (NSPersistentStore *store in stores) {
        NSArray *allObjects = NSAllMapTableValues(_objectIdToObject);

        for (NSManagedObject *check in allObjects) {
            NSManagedObjectID *objectID = [check objectID];

            if ([objectID persistentStore] == store) {

                [check _detach];

                [_registeredObjects removeObject: check];
                [_insertedObjects removeObject: check];
                [_updatedObjects removeObject: check];
                [_deletedObjects removeObject: check];
                NSMapRemove(_objectIdToObject, objectID);
            }
        }
    }
}

- (void) setPersistentStoreCoordinator: (NSPersistentStoreCoordinator *) value {
    if (_parentContext != nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"Context already has a coordinator;  cannot replace."];
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait:^{ [self setPersistentStoreCoordinator:value]; }];
        return;
    }
#endif /* __BLOCKS__ */
    if (_storeCoordinator != nil) {
        [[NSNotificationCenter defaultCenter]
                removeObserver: self
                          name: NSPersistentStoreCoordinatorStoresDidChangeNotification
                        object: _storeCoordinator];
    }

    value = [value retain];
    [_storeCoordinator release];
    _storeCoordinator = value;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:NSManagedObjectContextDidSaveNotification object:nil];
    if (value) [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_siblingDidSave:) name:NSManagedObjectContextDidSaveNotification object:nil];

    if (_storeCoordinator != nil) {
        [[NSNotificationCenter defaultCenter]
                addObserver: self
                   selector: @selector(persistentStoresDidChange:)
                       name: NSPersistentStoreCoordinatorStoresDidChangeNotification
                     object: _storeCoordinator];
    }
}

- (void) setUndoManager: (NSUndoManager *) value {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait:^{ [self setUndoManager:value]; }];
        return;
    }
#endif /* __BLOCKS__ */
    if (value == _undoManager)
        return;
    value = [value retain];
    [_undoManager removeAllActionsWithTarget: _undoTarget];
    [self _forgetUndoRecords];
    if (_undoManager != nil)
        [[NSNotificationCenter defaultCenter] removeObserver: self name: NSUndoManagerCheckpointNotification
                                                      object: _undoManager];
    [_undoManager release];
    _undoManager = value;
    [self _observeUndoGroups];
}

// A record covers the changes of its value only inside one undo group.
- (void) _observeUndoGroups {
    if (_undoManager != nil)
        [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(_undoCheckpoint:)
                                                     name: NSUndoManagerCheckpointNotification object: _undoManager];
}

- (void) _undoCheckpoint: (NSNotification *) notification {
    [self _forgetUndoRecords];
}

- (void) _forgetUndoRecords {
    if (_state->undoRecordedKeys != nil)
        NSResetMapTable(_state->undoRecordedKeys);
}

// macOS records changes with the undo manager as it processes the pending changes, so a value that is changed many times
// before that takes one record. The records here are made at once: only the first change of a value is recorded until
// then, and the later ones are undone with it. The record of a relationship, what it gained and lost, takes them in.
// Tests: tests/coredata-change-memory.m, tests/coredata-undo-relationship-changes.m
- (id) _undoRecordFor: (NSString *) key of: (NSManagedObject *) object {
    if (_state->undoRecordedKeys == nil || [_undoManager isUndoing] || [_undoManager isRedoing])
        return nil;
    if (![_undoManager canUndo]) {
        // the actions were removed
        [self _forgetUndoRecords];
        return nil;
    }
    return [(NSMutableDictionary *) NSMapGet(_state->undoRecordedKeys, object) objectForKey: key];
}

- (void) _noteUndoRecord: (id) record for: (NSString *) key of: (NSManagedObject *) object {
    // a manager that groups nothing gets a step of its own for each change
    if (![_undoManager isUndoRegistrationEnabled] || [_undoManager isUndoing] || [_undoManager isRedoing]
            || ([_undoManager groupingLevel] == 0 && ![_undoManager groupsByEvent]))
        return;
    if (_state->undoRecordedKeys == nil)
        _state->undoRecordedKeys = NSCreateMapTable(NSObjectMapKeyCallBacks, NSObjectMapValueCallBacks, 0);
    NSMutableDictionary *keys = NSMapGet(_state->undoRecordedKeys, object);
    if (keys == nil) {
        keys = [NSMutableDictionary dictionary];
        NSMapInsert(_state->undoRecordedKeys, object, keys);
    }
    [keys setObject: record forKey: key];
}

- (void) setRetainsRegisteredObjects: (BOOL) value {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait:^{ [self setRetainsRegisteredObjects:value]; }];
        return;
    }
#endif /* __BLOCKS__ */
    _retainsRegisteredObjects = value;
    // FIXME: actually release/retain if needed
    NSUnimplementedMethod();
}

- (void) setPropagatesDeletesAtEndOfEvent: (BOOL) value {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait:^{ [self setPropagatesDeletesAtEndOfEvent:value]; }];
        return;
    }
#endif /* __BLOCKS__ */
    _propagatesDeletesAtEndOfEvent = value;
}

- (void) setStalenessInterval: (NSTimeInterval) value {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait:^{ [self setStalenessInterval:value]; }];
        return;
    }
#endif /* __BLOCKS__ */
    _stalenessInterval = value;
}

- (void) setMergePolicy: value {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait:^{ [self setMergePolicy:value]; }];
        return;
    }
#endif /* __BLOCKS__ */
    value = [value retain];
    [_mergePolicy release];
    _mergePolicy = value;
}

- (NSSet *) registeredObjects {
    return _registeredObjects;
}

- (NSSet *) insertedObjects {
    return _insertedObjects;
}

- (NSSet *) updatedObjects {
    return _updatedObjects;
}

- (NSSet *) deletedObjects {
    return _deletedObjects;
}

- (void) _setHasChanges: (BOOL) value {
    _hasChanges = value;
}

- (BOOL) hasChanges {
    return _hasChanges;
}

- (void) lock {
    [_lock lock];
}

- (void) unlock {
    [_lock unlock];
}

- (BOOL) tryLock {
    return [_lock tryLock];
}

// Documented: sends undo to the context's undo manager. The context records there the changes of
// attribute values (see -_object:didChangeProperty:from:), insertions and deletions
// of objects; an undo sets the previous value again, drops an insertion or restores a deleted
// object, and records the inverse, which redo applies. Observed on macOS 10.14.4 and 26.7.3 (probe
// und1.m of batch11b): a save does not end the history, a rollback does; undoing every change of
// an object leaves it not updated (and the context without changes); the history is the manager's
// to keep, so a manager shared with other targets keeps their actions.
- (void) undo {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait: ^{ [self undo]; }];
        return;
    }
#endif /* __BLOCKS__ */
    [_undoManager undo];
    [self _sendSnapshotEvents];
}

- (void) redo {
#if __BLOCKS__
    if (_contextQueue && ![self _isOnContextQueue]) {
        [self performBlockAndWait: ^{ [self redo]; }];
        return;
    }
#endif /* __BLOCKS__ */
    [_undoManager redo];
    [self _sendSnapshotEvents];
}

// The documentation says every managed object of the context is forgotten and the context
// returns to its base state. Observed on macOS 10.14.4 and 26.7.3 (black-box, tier 2): the pending
// changes and the undo stack are dropped, and reset posts one
// NSManagedObjectContextObjectsDidChangeNotification at once (also for a context with no objects)
// whose user info holds NSInvalidatedAllObjectsKey: an array of the object ids the context had
// registered. Not touched: the objects themselves, which the documentation tells the caller to
// discard. Test: coredata-context-reset.
- (void) reset {
    NSMutableArray *invalidated = [NSMutableArray array];
    for (NSManagedObject *object in [_registeredObjects allObjects]) {
        [invalidated addObject: [object objectID]];
        [object _forgetOpenPairs];
        [object _detach];
    }
    [_registeredObjects removeAllObjects];
    NSResetMapTable(_objectIdToObject);
    [_insertedObjects removeAllObjects];
    [_updatedObjects removeAllObjects];
    [_deletedObjects removeAllObjects];
    [_pendingInserted removeAllObjects];
    [_pendingUpdated removeAllObjects];
    [_pendingDeleted removeAllObjects];
    [_pendingRefreshed removeAllObjects];
    for (NSManagedObject *object in _state->snapshotObjects)
        [object _takeSnapshotEvents];
    [_state->snapshotObjects removeAllObjects];
    [_state->deletedByMerge removeAllObjects];
    _hasChanges = NO;
    [_undoManager removeAllActions];
    [self _forgetUndoRecords];

    [[NSNotificationCenter defaultCenter]
            postNotificationName: NSManagedObjectContextObjectsDidChangeNotification
                          object: self
                        userInfo: [NSDictionary dictionaryWithObject: invalidated
                                                              forKey: NSInvalidatedAllObjectsKey]];
}

- (void)rollback {
    NSMutableSet *changed = [NSMutableSet setWithSet: _updatedObjects];

    [changed unionSet: _insertedObjects];
    [changed unionSet: _deletedObjects];
    for (NSManagedObject *object in _registeredObjects) [object _discardPendingValues];
    for (NSManagedObject *object in _insertedObjects) {
        [_registeredObjects removeObject:object];
        NSMapRemove(_objectIdToObject, [object objectID]);
        [object _dropFetchedValues]; // they may hold the object itself
    }
    [_insertedObjects removeAllObjects]; [_updatedObjects removeAllObjects]; [_deletedObjects removeAllObjects];
    [_pendingInserted removeAllObjects]; [_pendingUpdated removeAllObjects]; [_pendingDeleted removeAllObjects];
    _hasChanges = NO;
    [_undoManager removeAllActionsWithTarget: _undoTarget];
    [self _forgetUndoRecords];
    for (NSManagedObject *object in changed) {
        [object awakeFromSnapshotEvents: NSSnapshotEventRollback];
        // no change notification is posted here, and macOS 26.7.3 sends objectWillChange
        if ([object respondsToSelector: @selector(_darlingSendObjectWillChange)])
            [object _darlingSendObjectWillChange];
    }
}

- (NSAtomicStoreCacheNode *) _cacheNodeForObjectID:
        (NSManagedObjectID *) objectID
{
    NSAtomicStore *store = (NSAtomicStore *) [[self _coordinator]
            _persistentStoreForObjectID: objectID];

    return [store cacheNodeForObjectID: objectID];
}

- (NSManagedObject *) objectRegisteredForID: (NSManagedObjectID *) objectID {
    return NSMapGet(_objectIdToObject, objectID);
}

- (void) _registerObject: (NSManagedObject *) object {
    [_registeredObjects addObject: object];
    NSMapInsert(_objectIdToObject, [object objectID], object);
}

- (NSManagedObject *) objectWithID: (NSManagedObjectID *) objectID {
    NSManagedObject *result = NSMapGet(_objectIdToObject, objectID);

    if (result == nil) {
        result = [[[NSManagedObject alloc] initWithObjectID: objectID
                                       managedObjectContext: self] autorelease];
        NSMapInsert(_objectIdToObject, objectID, result);
        [self _registerObject: result];
    }

    return result;
}

// Predicates may compare against object IDs (a relationship or SELF with an NSManagedObjectID, or
// a collection of them); evaluation works on objects, so those constants become the objects.
- (id) _valueByResolvingObjectIDs: (id) value {
    if ([value isKindOfClass: [NSManagedObjectID class]])
        return [self objectWithID: value];
    if ([value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]]) {
        NSMutableArray *resolved = [NSMutableArray array];
        BOOL changed = NO;

        for (id item in value) {
            id replacement = [self _valueByResolvingObjectIDs: item];
            changed = changed || replacement != item;
            [resolved addObject: replacement];
        }
        if (!changed)
            return value;
        return [value isKindOfClass: [NSSet class]] ? (id) [NSSet setWithArray: resolved] : (id) resolved;
    }
    return value;
}

- (NSPredicate *) _predicateByResolvingObjectIDs: (NSPredicate *) predicate {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        NSCompoundPredicate *compound = (NSCompoundPredicate *) predicate;
        NSMutableArray *subpredicates = [NSMutableArray array];

        for (NSPredicate *sub in [compound subpredicates])
            [subpredicates addObject: [self _predicateByResolvingObjectIDs: sub]];
        return [[[NSCompoundPredicate alloc] initWithType: [compound compoundPredicateType]
                                            subpredicates: subpredicates] autorelease];
    }
    if ([predicate isKindOfClass: [NSComparisonPredicate class]]) {
        NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;
        NSExpression *sides[2] = { [comparison leftExpression], [comparison rightExpression] };
        BOOL changed = NO;

        for (int i = 0; i < 2; i++) {
            // the key path objectID gives IDs, which stay IDs
            if (DarlingExpressionGivesObjectIDs(sides[1 - i]))
                continue;
            if ([sides[i] expressionType] == NSConstantValueExpressionType) {
                id value = [sides[i] constantValue];
                id resolved = [self _valueByResolvingObjectIDs: value];

                if (resolved != value) {
                    sides[i] = [NSExpression expressionForConstantValue: resolved];
                    changed = YES;
                }
            }
        }
        if (changed) {
            return [[[NSComparisonPredicate alloc]
                    initWithLeftExpression: sides[0]
                           rightExpression: sides[1]
                                  modifier: [comparison comparisonPredicateModifier]
                                      type: [comparison predicateOperatorType]
                                   options: [comparison options]] autorelease];
        }
    }
    return predicate;
}

static BOOL sortObjects(NSMutableArray *objects, NSArray *descriptors);
static void checkSQLSortDescriptors(NSArray *descriptors, NSEntityDescription *entity);

// QUIRK: a dictionary fetch from a SQLite store can sort by the name of a computed column that it fetches, like the count of
// a group. Not documented. An attribute of the same name goes first. nil if no descriptor names such a column, else the
// descriptors for the rows. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/coredata-sort-by-expression.m
static NSArray *rowSortDescriptors(NSFetchRequest *request, NSEntityDescription *entity, NSArray *stores) {
    NSMutableDictionary *computed = [NSMutableDictionary dictionary];
    NSMutableArray *stored = [NSMutableArray array], *result = [NSMutableArray array];

    for (NSPersistentStore *store in stores)
        if (![store isKindOfClass: [NSSQLitePersistentStore class]])
            return nil;
    for (id property in [request propertiesToFetch])
        if ([property isKindOfClass: [NSExpressionDescription class]] && [property name] != nil
                && [entity _propertyNamed: [property name]] == nil)
            [computed setObject: property forKey: [property name]];
    for (NSSortDescriptor *descriptor in [request sortDescriptors]) {
        NSExpressionDescription *column = [descriptor key] ? [computed objectForKey: [descriptor key]] : nil;

        if (column == nil) {
            [stored addObject: descriptor];
        } else if ([column expressionResultType] != NSStringAttributeType) {
            // SQL ignores a text collation for other values
            descriptor = [NSSortDescriptor sortDescriptorWithKey: [descriptor key] ascending: [descriptor ascending]];
        }
        [result addObject: descriptor];
    }
    if ([stored count] == [result count])
        return nil;
    checkSQLSortDescriptors(stored, entity);
    return result;
}

- (NSArray *) executeFetchRequest: (NSFetchRequest *) fetchRequest
                            error: (NSError **) error
{
    [self _outliveCaller];
    [fetchRequest _wasUsedWithModel: [[self _coordinator] managedObjectModel]];
    NSFetchRequestResultType resultType = [fetchRequest resultType];
    if ([[fetchRequest propertiesToGroupBy] count]
            && (resultType != NSDictionaryResultType || ![[fetchRequest propertiesToFetch] count]))
        [NSException raise: NSInvalidArgumentException
                    format: @"A grouped fetch takes dictionary results and the grouped or aggregated propertiesToFetch"];
    if (resultType == NSManagedObjectResultType) {
        NSArray *found = [self _executeObjectFetchRequest: fetchRequest error: error];

        if (![fetchRequest returnsObjectsAsFaults])
            for (NSManagedObject *object in found)
                [object willAccessValueForKey: nil];
        return found;
    }
    if (resultType != NSManagedObjectIDResultType && resultType != NSDictionaryResultType && resultType != NSCountResultType) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOperationError userInfo:nil];
        return nil;
    }
    // The other result types are made from the managed objects the request matches.
    NSFetchRequest *objectRequest = [[fetchRequest copy] autorelease];
    [objectRequest setResultType: NSManagedObjectResultType];
    NSManagedObjectContext *source = self;
    BOOL distinct = resultType == NSDictionaryResultType && [fetchRequest returnsDistinctResults];
    // Offset and limit count rows, and distinct, grouped and aggregate rows are not the objects.
    BOOL windowed = NO;
    NSArray *rowSort = nil;
    if (resultType == NSDictionaryResultType) {
        NSEntityDescription *entity = [fetchRequest _entityIfKnown] ?: [[[[self _coordinator] managedObjectModel] entitiesByName]
                objectForKey: [fetchRequest entityName]];
        NSArray *stores = [fetchRequest affectedStores] ?: [[self _coordinator] persistentStores];

        windowed = distinct || [[fetchRequest propertiesToGroupBy] count] > 0;
        for (id property in [fetchRequest propertiesToFetch])
            windowed = windowed || [property isKindOfClass: [NSExpressionDescription class]];
        // As documented, dictionary results show the persistent store as it is, without the context's pending
        // changes; and the offset and limit count distinct results.
        if ([self _coordinator] != nil) {
            source = [[[NSManagedObjectContext alloc] init] autorelease];
            [source setPersistentStoreCoordinator: [self _coordinator]];
            // that context has no pending changes to leave out
            [objectRequest setIncludesPendingChanges: YES];
        }
        rowSort = rowSortDescriptors(fetchRequest, entity, stores);
        if (rowSort != nil)
            [objectRequest setSortDescriptors: nil];
        if (windowed) {
            [objectRequest setFetchOffset: 0];
            [objectRequest setFetchLimit: 0];
        }
    }
    // a count does not depend on the order, and must not fail on it
    if (resultType == NSCountResultType)
        [objectRequest setSortDescriptors: nil];
    // counts and object IDs need no objects
    BOOL ids = resultType != NSDictionaryResultType;
    NSArray *objects = [source _matchesOfFetchRequest: objectRequest objectIDs: ids error: error];
    if (objects == nil)
        return nil;

    if (resultType == NSCountResultType)
        return [NSArray arrayWithObject: [NSNumber numberWithUnsignedInteger: [objects count]]];
    if (resultType == NSManagedObjectIDResultType)
        return objects;

    NSArray *rows = [fetchRequest _dictionaryRowsForObjects: objects];
    if (rows == nil) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOperationError userInfo:nil];
        return nil;
    }
    NSMutableArray *result = [NSMutableArray arrayWithArray: rows];
    if (distinct) {
        NSMutableSet *seen = [NSMutableSet set];
        [result removeAllObjects];
        for (NSDictionary *row in rows) {
            if ([seen containsObject: row])
                continue;
            [seen addObject: row];
            [result addObject: row];
        }
    }
    if (rowSort != nil && !sortObjects(result, rowSort)) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOperationError userInfo:nil];
        return nil;
    }
    if (windowed) {
        NSUInteger offset = [fetchRequest fetchOffset], limit = [fetchRequest fetchLimit];
        [result removeObjectsInRange: NSMakeRange(0, MIN(offset, [result count]))];
        if (limit > 0 && [result count] > limit)
            [result removeObjectsInRange: NSMakeRange(limit, [result count] - limit)];
    }
    return result;
}

static BOOL fetchCovers(NSFetchRequest *request, NSEntityDescription *requested, NSEntityDescription *entity) {
    return [request includesSubentities] ? [entity _isKindOfEntity: requested] : [[entity name] isEqual: [requested name]];
}

// NO for a value the descriptor cannot compare, though macOS may sort by it in SQL.
static BOOL canCompare(id object, NSSortDescriptor *descriptor) {
    SEL selector = [descriptor selector]; // NULL for a comparator block, which takes any value
    id value = object;

    if ([descriptor key] != nil) {
        @try {
            value = [object valueForKeyPath: [descriptor key]];
        } @catch (NSException *exception) {
            if (![[exception name] isEqualToString: NSUndefinedKeyException])
                @throw;
            return NO;
        }
    }
    return selector == NULL || value == nil || [value respondsToSelector: selector];
}

struct SortContext {
    NSArray *descriptors;
    BOOL sorted;
};

// A C function and not a Block: the ppc slice has none.
static NSInteger compareForSort(id first, id second, void *context) {
    struct SortContext *sort = context;

    for (NSSortDescriptor *descriptor in sort->descriptors) {
        if (!canCompare(first, descriptor) || !canCompare(second, descriptor)) {
            sort->sorted = NO;
            break;
        }
        NSComparisonResult result = [descriptor compareObject: first toObject: second];
        if (result != NSOrderedSame)
            return result;
    }
    return NSOrderedSame;
}

// A key is looked at only for objects that tie on the keys before it. NO if one then cannot be compared.
static BOOL sortObjects(NSMutableArray *objects, NSArray *descriptors) {
    struct SortContext sort = { descriptors, YES };

    [objects sortUsingFunction: compareForSort context: &sort];
    return sort.sorted;
}

// macOS sorts a SQLite fetch in SQL, and refuses what SQL cannot do even when nothing needs comparing.
static void checkSQLSortDescriptors(NSArray *descriptors, NSEntityDescription *entity) {
    for (NSSortDescriptor *descriptor in descriptors) {
        SEL selector = [descriptor selector];
        NSString *key = [descriptor key];

        if (selector == NULL)
            [NSException raise: NSInvalidArgumentException
                        format: @"a fetch from a SQLite store cannot sort with a comparator block"];
        if (selector != @selector(compare:) && selector != @selector(caseInsensitiveCompare:)
                && selector != @selector(localizedCompare:)
                && selector != @selector(localizedCaseInsensitiveCompare:)
                && selector != @selector(localizedStandardCompare:))
            [NSException raise: NSInvalidArgumentException
                        format: @"a fetch from a SQLite store cannot sort with the selector %@", NSStringFromSelector(selector)];
        if (key == nil || [key isEqualToString: @"self"] || [key isEqualToString: @"objectID"])
            continue;
        if ([key rangeOfString: @"@"].location != NSNotFound)
            [NSException raise: NSInvalidArgumentException
                        format: @"a fetch from a SQLite store cannot sort by the collection operator in %@", key];

        NSEntityDescription *step = entity;
        for (NSString *name in [key componentsSeparatedByString: @"."]) {
            id property = [step _propertyNamed: name];

            if (property == nil || [property isTransient])
                [NSException raise: NSInvalidArgumentException
                            format: @"cannot sort by %@: %@ has no such stored property", key, [entity name]];
            if (![property isKindOfClass: [NSRelationshipDescription class]])
                break;
            if ([property isToMany])
                [NSException raise: NSInvalidArgumentException format: @"a fetch from a SQLite store cannot sort through a to-many relationship"];
            step = [property destinationEntity];
        }
    }
}

// A fetch without pending changes: what the stores have decides which objects are found and in what order, also below a
// parent context with changes of its own. The objects are those of this context, with their changes, also deleted ones.
- (NSArray *) _objectsStoredForFetchRequest: (NSFetchRequest *) fetchRequest
                                     entity: (NSEntityDescription *) entity
                                  objectIDs: (BOOL) ids
                                      error: (NSError **) error
{
    NSManagedObjectContext *stored = [[[NSManagedObjectContext alloc] init] autorelease];
    [stored setPersistentStoreCoordinator: [self _coordinator]];

    NSFetchRequest *storedFetch = [[fetchRequest copy] autorelease];
    [storedFetch setEntity: entity];
    [storedFetch setIncludesPendingChanges: YES];
    [storedFetch setShouldRefreshRefetchedObjects: NO];
    [storedFetch setRelationshipKeyPathsForPrefetching: nil];

    NSArray *found = [stored _matchesOfFetchRequest: storedFetch
                                          objectIDs: ids && ![fetchRequest shouldRefreshRefetchedObjects] error: error];
    if (found == nil)
        return nil;
    if (ids && ![fetchRequest shouldRefreshRefetchedObjects])
        return found;

    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [found count]];
    for (NSManagedObject *object in found) {
        NSManagedObject *own = [self objectWithID: [object objectID]];

        if ([fetchRequest shouldRefreshRefetchedObjects] && ![_deletedObjects containsObject: own])
            [self _refreshRefetched: own];
        [result addObject: own];
    }
    if (ids)
        return [result valueForKey: @"objectID"];
    [self _prefetchFor: fetchRequest objects: result];
    return result;
}

- (void) _prefetchFor: (NSFetchRequest *) fetchRequest objects: (NSArray *) result {
    // the sets named here are no faults, as on macOS; later steps of a key path are left to their first use
    for (NSString *path in [fetchRequest relationshipKeyPathsForPrefetching])
        [result makeObjectsPerformSelector: @selector(_usedIDsForKey:)
                                withObject: [[path componentsSeparatedByString: @"."] objectAtIndex: 0]];
}

// Whether this context or one above it has unsaved changes of objects of these entities, or of ones above or below.
- (BOOL) _hasPendingChangesOfEntities: (NSSet *) entities {
    NSMutableSet *changed = [NSMutableSet setWithSet: _insertedObjects];

    [changed unionSet: _updatedObjects];
    [changed unionSet: _deletedObjects];
    for (NSManagedObject *object in _registeredObjects)
        if ([[object _changedIDs] count] != 0)
            [changed addObject: object];
    for (NSManagedObject *object in changed)
        for (NSEntityDescription *entity in entities)
            if ([[object entity] _isKindOfEntity: entity] || [entity _isKindOfEntity: [object entity]])
                return YES;
    if (_parentContext == nil)
        return NO;
    struct PendingChanges request = { _parentContext, entities, NO };

    [_parentContext _performSync: findPendingChanges context: &request];
    return request.found;
}

// The fetch over SQLite stores, on the values of their rows: managed objects are made for the
// results only, and for none when IDs are asked for. Objects with unsaved changes are matched as objects. *handled is
// NO when the request asks for something the rows do not tell.
- (NSArray *) _rowMatchesOfFetchRequest: (NSFetchRequest *) fetchRequest
                                 entity: (NSEntityDescription *) requestedEntity
                                 stores: (NSArray *) affectedStores
                              objectIDs: (BOOL) ids
                                handled: (BOOL *) handled
                                  error: (NSError **) error
{
    *handled = NO;
    if ([affectedStores count] == 0)
        return nil;
    for (NSPersistentStore *store in affectedStores)
        if (![store isKindOfClass: [NSSQLitePersistentStore class]])
            return nil;

    NSPredicate *predicate = [fetchRequest predicate];
    NSMutableSet *reached = [NSMutableSet set];

    if (predicate != nil && !DarlingRowsCanMatch(predicate, requestedEntity, reached))
        return nil;
    for (NSSortDescriptor *descriptor in [fetchRequest sortDescriptors])
        if (!DarlingRowsCanSort(descriptor, requestedEntity, reached))
            return nil;

    // A context with a parent sees the stores as they are only if no context above has changes of its own of what the
    // fetch looks at.
    if (_parentContext != nil) {
        NSMutableSet *looked = [NSMutableSet setWithSet: reached];
        struct PendingChanges request = { _parentContext, looked, NO };

        [looked addObject: requestedEntity];
        [_parentContext _performSync: findPendingChanges context: &request];
        if (request.found)
            return nil;
    }

    NSMutableSet *changed = [NSMutableSet setWithSet: _insertedObjects];
    NSMutableSet *unsaved = [NSMutableSet set]; // the IDs of those matched in memory

    [changed unionSet: _updatedObjects];
    for (NSManagedObject *object in changed)
        [unsaved addObject: [object objectID]];
    [changed unionSet: _deletedObjects];
    // setPrimitiveValue:forKey: alone changes an object without telling the context
    for (NSManagedObject *object in _registeredObjects)
        if ([[object _changedIDs] count] != 0)
            [changed addObject: object];

    NSMutableSet *changedIDs = [NSMutableSet set];

    for (NSManagedObject *object in changed) {
        // a row reached through a relationship is looked at as the store has it
        for (NSEntityDescription *entity in reached)
            if ([[object entity] _isKindOfEntity: entity] || [entity _isKindOfEntity: [object entity]])
                return nil;
        [changedIDs addObject: [object objectID]];
    }
    *handled = YES;

    BOOL distinctEntity = ![fetchRequest includesSubentities];
    NSMutableArray *result = [NSMutableArray array];
    // SQL answers what it can: the rows it names are looked at no further
    BOOL window = [changed count] == 0 && [affectedStores count] == 1;
    NSArray *found = [affectedStores count] != 1 ? nil
            : [[affectedStores objectAtIndex: 0] _objectIDsOfEntity: requestedEntity
                    subentities: [fetchRequest includesSubentities] predicate: predicate
                    sortDescriptors: window ? [fetchRequest sortDescriptors] : nil
                    offset: window ? [fetchRequest fetchOffset] : 0 limit: window ? [fetchRequest fetchLimit] : 0];

    if (found != nil && window) {
        NSMutableArray *matched = [NSMutableArray arrayWithArray: found];

        if (!ids) {
            for (NSUInteger i = 0; i < [matched count]; i++)
                [matched replaceObjectAtIndex: i withObject: [self objectWithID: [matched objectAtIndex: i]]];
            [self _prefetchFor: fetchRequest objects: matched];
        }
        return matched;
    }
    if (found != nil)
        for (NSManagedObjectID *objectID in found) {
            if ([changedIDs containsObject: objectID])
                continue;
            NSAtomicStoreCacheNode *node = [(NSAtomicStore *) [affectedStores objectAtIndex: 0]
                    cacheNodeForObjectID: objectID];
            DarlingRow *row = [[DarlingRow alloc] initWithNode: node objectID: objectID];

            [result addObject: row];
            [row release];
        }

    NSPredicate *rowPredicate = predicate != nil && found == nil ? DarlingRowPredicate(predicate) : nil;

    for (NSAtomicStore *store in found != nil ? [NSArray array] : affectedStores) {
        NSArray *nodes;

        // Saves of other contexts wait, so that the rows are read as the store is at one moment.
        @synchronized (store) {
        nodes = [[store cacheNodes] allObjects];

        NSUInteger count = [nodes count];

        for (NSUInteger start = 0; start < count; start += 1024) {
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

            [(NSSQLitePersistentStore *) store
                    _loadNodes: [nodes subarrayWithRange: NSMakeRange(start, MIN((NSUInteger) 1024, count - start))]];
            for (NSUInteger i = start; i < count && i < start + 1024; i++) {
                NSAtomicStoreCacheNode *node = [nodes objectAtIndex: i];
                NSManagedObjectID *objectID = [node objectID];
                NSEntityDescription *entity = [objectID entity];

                if (distinctEntity ? ![[entity name] isEqual: [requestedEntity name]]
                                   : ![entity _isKindOfEntity: requestedEntity])
                    continue;
                if ([changedIDs containsObject: objectID])
                    continue;
                DarlingRow *row = [[DarlingRow alloc] initWithNode: node objectID: objectID];

                if (rowPredicate == nil
                        || _DarlingPredicateMatches(rowPredicate, row, YES) == DarlingPredicateTrue)
                    [result addObject: row];
                [row release];
            }
            [pool drain];
        }
        }
    }

    BOOL sorted = YES;

    _state->internalReads++;
    @try {
        NSPredicate *objectPredicate = nil;

        for (NSManagedObject *object in changed) {
            NSPersistentStore *store = [[object objectID] persistentStore];

            if ([_deletedObjects containsObject: object]
                    || !fetchCovers(fetchRequest, requestedEntity, [object entity])
                    || (store != nil && ![affectedStores containsObject: store]))
                continue;
            if (predicate != nil && objectPredicate == nil)
                objectPredicate = [self _predicateByResolvingObjectIDs: predicate];
            if (predicate == nil || _DarlingPredicateMatches(objectPredicate, object,
                    ![unsaved containsObject: [object objectID]]) == DarlingPredicateTrue)
                [result addObject: object];
        }
        sorted = sortObjects(result, [fetchRequest sortDescriptors]);
    } @finally {
        _state->internalReads--;
    }
    if (!sorted) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOperationError userInfo:nil];
        return nil;
    }
    [self _applyWindowOf: fetchRequest to: result];

    NSUInteger count = [result count];

    for (NSUInteger i = 0; i < count; i++) {
        id match = [result objectAtIndex: i];

        if ([match isKindOfClass: [DarlingRow class]])
            [result replaceObjectAtIndex: i
                              withObject: ids ? (id) [match objectID] : (id) [self objectWithID: [match objectID]]];
        else if (ids)
            [result replaceObjectAtIndex: i withObject: [match objectID]];
    }
    if (!ids)
        [self _prefetchFor: fetchRequest objects: result];
    return result;
}

- (void) _applyWindowOf: (NSFetchRequest *) fetchRequest to: (NSMutableArray *) result {
    NSUInteger fetchOffset = [fetchRequest fetchOffset];
    if (fetchOffset > 0)
        [result removeObjectsInRange: NSMakeRange(0, MIN(fetchOffset, [result count]))];

    NSUInteger fetchLimit = [fetchRequest fetchLimit];
    if (fetchLimit > 0 && [result count] > fetchLimit) {
        [result removeObjectsInRange: NSMakeRange(fetchLimit, [result count] - fetchLimit)];
    }
}

- (NSArray *) _executeObjectFetchRequest: (NSFetchRequest *) fetchRequest
                                   error: (NSError **) error
{
    return [self _matchesOfFetchRequest: fetchRequest objectIDs: NO error: error];
}

// The managed objects the request matches, or their IDs.
- (NSArray *) _matchesOfFetchRequest: (NSFetchRequest *) fetchRequest
                           objectIDs: (BOOL) ids
                               error: (NSError **) error
{
    NSEntityDescription *requestedEntity = [fetchRequest _entityIfKnown];
    if (!requestedEntity) requestedEntity = [[[[self _coordinator] managedObjectModel] entitiesByName] objectForKey:[fetchRequest entityName]];
    // As documented, propertiesToFetch and returnsDistinctResults apply to dictionary results only, and prefetching
    // relationships only saves faulting later: for managed objects all three leave the objects as they are.
    BOOL supported = requestedEntity && [[[[self _coordinator] managedObjectModel] entities] containsObject:requestedEntity];
    if (!supported) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOperationError userInfo:nil];
        return nil;
    }
    NSArray *affectedStores = [fetchRequest affectedStores];

    if (affectedStores == nil)
        affectedStores = [[self _coordinator] persistentStores];

    for (NSPersistentStore *store in affectedStores) {
        if ([store isKindOfClass: [NSSQLitePersistentStore class]]) {
            checkSQLSortDescriptors([fetchRequest sortDescriptors], requestedEntity);
            break;
        }
    }

    if (![fetchRequest includesPendingChanges])
        return [self _objectsStoredForFetchRequest: fetchRequest entity: requestedEntity objectIDs: ids error: error];

    NSMutableSet *resultSet = [NSMutableSet set];

    // Before matching, so that the predicate sees what the store has now; pending changes stay.
    if ([fetchRequest shouldRefreshRefetchedObjects])
        for (NSManagedObject *object in [_registeredObjects allObjects])
            if (![[object objectID] isTemporaryID] && ![_deletedObjects containsObject: object]
                    && fetchCovers(fetchRequest, requestedEntity, [object entity]))
                [self _refreshRefetched: object];

    BOOL handled = NO;
    NSArray *matches = [self _rowMatchesOfFetchRequest: fetchRequest entity: requestedEntity stores: affectedStores
                                             objectIDs: ids handled: &handled error: error];

    if (handled)
        return matches;

    // Pending changes only: the store and the parent, asked below, have the rest.
    for (NSManagedObject *check in [_updatedObjects setByAddingObjectsFromSet: _insertedObjects]) {
        NSEntityDescription *entity = [check entity];

        if (fetchCovers(fetchRequest, requestedEntity, entity)) {
            if (![_deletedObjects containsObject: check]) {
                if ([affectedStores count] == 0 ||
                    [[check objectID] persistentStore] == nil ||
                    [affectedStores containsObject: [[check objectID]
                                                            persistentStore]]) {
                    [resultSet addObject: check];
                }
            }
        }
    }

    NSMutableSet *unsaved = [NSMutableSet set]; // matched in memory, also over SQLite

    for (NSSet *objects in [NSArray arrayWithObjects: _insertedObjects, _updatedObjects, nil])
        for (NSManagedObject *object in objects)
            [unsaved addObject: [object objectID]];

    if (_parentContext != nil) {
        // The parent's objects (with its unsaved changes) are what this context sees besides
        // its own changes.
        NSFetchRequest *parentFetch = [[[NSFetchRequest alloc] init] autorelease];
        struct ParentFetch fetch = { _parentContext, parentFetch, nil, nil, unsaved };

        [parentFetch setEntity: requestedEntity];
        [parentFetch setIncludesSubentities: [fetchRequest includesSubentities]];
        [parentFetch setAffectedStores: [fetchRequest affectedStores]];
        [_parentContext _performSync: fetchInParent context: &fetch];
        NSArray *parentIDs = [fetch.ids autorelease];
        NSError *parentError = [fetch.error autorelease];
        if (parentIDs == nil) {
            if (error) *error = parentError;
            return nil;
        }
        for (NSManagedObjectID *checkID in parentIDs) {
            NSManagedObject *check = [self objectWithID: checkID];

            if (![_deletedObjects containsObject: check])
                [resultSet addObject: check];
        }
    }

    for (NSAtomicStore *store in (_parentContext != nil ? [NSArray array] : affectedStores)) {
        NSArray *nodes;

        // a copy: a save of another queue changes the set
        @synchronized (store) {
            nodes = [[store cacheNodes] allObjects];
        }

        for (NSAtomicStoreCacheNode *node in nodes) {
            NSManagedObjectID *checkID = [node objectID];
            NSEntityDescription *entity = [checkID entity];

            if (fetchCovers(fetchRequest, requestedEntity, entity)) {
                NSManagedObject *check = [self objectWithID: checkID];

                if (![_deletedObjects containsObject: check]) {
                    [resultSet addObject: check];
                }
            }
        }
    }

    NSMutableArray *result =
            [NSMutableArray arrayWithArray: [resultSet allObjects]];

    _state->internalReads++;
    @try {
        NSPredicate *p = [fetchRequest predicate];

        if (p != nil) {
            BOOL sqlNulls = [affectedStores count] > 0;

            for (NSPersistentStore *store in affectedStores) {
                if (![store isKindOfClass: [NSSQLitePersistentStore class]])
                    sqlNulls = NO;
            }
            p = [self _predicateByResolvingObjectIDs: p];

            NSMutableArray *matching = [NSMutableArray array];

            for (NSManagedObject *object in result) {
                // macOS 26 evaluates what is unsaved in memory, also over SQLite
                if (_DarlingPredicateMatches(p, object, sqlNulls && ![unsaved containsObject: [object objectID]])
                        == DarlingPredicateTrue)
                    [matching addObject: object];
            }
            result = matching;
        }

        supported = sortObjects(result, [fetchRequest sortDescriptors]);
    } @finally {
        _state->internalReads--;
    }
    if (!supported) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOperationError userInfo:nil];
        return nil;
    }

    [self _applyWindowOf: fetchRequest to: result];
    if (ids)
        return [result valueForKey: @"objectID"];
    [self _prefetchFor: fetchRequest objects: result];
    return result;
}

- (NSUInteger) countForFetchRequest: (NSFetchRequest *) request
                              error: (NSError **) error
{
    if ([[request propertiesToGroupBy] count])
        [NSException raise: NSInvalidArgumentException format: @"A grouped fetch takes dictionary results, not a count"];
    [request _wasUsedWithModel: [[self _coordinator] managedObjectModel]];
    // dictionary results can be aggregated or distinct rows, which are not the objects
    NSFetchRequest *unsorted = [[request copy] autorelease];
    [unsorted setSortDescriptors: nil];
    NSArray *result = [unsorted resultType] == NSDictionaryResultType
            ? [self executeFetchRequest:unsorted error:error]
            : [self _matchesOfFetchRequest:unsorted objectIDs:YES error:error];
    return result ? [result count] : NSNotFound;
}

// Batch inserts run no validation methods and send the objects no messages, but the values have to fit the attributes.
// QUIRK: one value that doesn't fit refuses the whole batch, with the error codes below; without objects there is neither a
// result nor an error; an object whose unique value is taken is left out, whatever the merge policy, and isn't counted.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/coredata-execute-request.m
- (id) _executeBatchInsert: (NSBatchInsertRequest *) insert error: (NSError **) error {
    NSManagedObjectModel *model = [[self _coordinator] managedObjectModel];
    NSEntityDescription *entity = [[model entitiesByName] objectForKey: [insert entityName]];

    if (entity == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"a batch insert for an entity the model does not have: %@", [insert entityName]];

    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: [self _coordinator]];
    context->_state->bypassesSaveHooks = YES;

    Class objectClass = NSClassFromString([entity managedObjectClassName]) ?: [NSManagedObject class];
    NSDictionary *attributes = [entity attributesByName];
    NSMutableArray *inserted = [NSMutableArray array];
    NSMutableDictionary *taken = [NSMutableDictionary dictionary];
    NSArray *given = [insert objectsToInsert];
    NSUInteger handled = 0;

    for (;;) {
        NSManagedObject *object = [[[objectClass alloc] initWithEntity: entity insertIntoManagedObjectContext: nil] autorelease];
        NSDictionary *values = nil;

        if (given != nil) {
            if (handled == [given count])
                break;
            values = [given objectAtIndex: handled];
        }
#if __BLOCKS__
        else if ([insert dictionaryHandler] != nil) {
            NSMutableDictionary *filled = [NSMutableDictionary dictionary];

            if ([insert dictionaryHandler](filled))
                break;
            values = filled;
        } else if ([insert managedObjectHandler] != nil) {
            if ([insert managedObjectHandler](object))
                break;
        }
#endif /* __BLOCKS__ */
        else {
            break;
        }
        handled++;

        NSError *refusal = nil;
        for (NSString *key in values) {
            NSAttributeDescription *attribute = [attributes objectForKey: key];
            id value = [values objectForKey: key];

            if (attribute == nil) {
                refusal = batchInsertError(1605, [NSDictionary dictionaryWithObjectsAndKeys: key, NSValidationKeyErrorKey,
                        [entity name], NSValidationObjectErrorKey, nil]); // NSManagedObjectUnknownKeyError
                break;
            }
            if (value == [NSNull null])
                continue; // the default value stays
            Class valueClass = [attribute attributeValueClassName] ? NSClassFromString([attribute attributeValueClassName]) : Nil;
            if ([attribute attributeType] == NSDecimalAttributeType)
                valueClass = [NSNumber class]; // any number will do
            if (valueClass != Nil && [attribute attributeType] != NSTransformableAttributeType && ![value isKindOfClass: valueClass]) {
                NSString *reason = [NSString stringWithFormat: @"Unacceptable type of value for attribute: property = "
                        @"\"%@\"; desired type = %@; given type = %@; value = %@.", key, valueClass, [value class], value];
                refusal = batchInsertError(NSManagedObjectValidationError, [NSDictionary dictionaryWithObjectsAndKeys:
                        key, NSValidationKeyErrorKey, value, NSValidationValueErrorKey, entity, NSValidationObjectErrorKey,
                        key, @"key", value, @"value", reason, @"reason", nil]);
                break;
            }
            [object setValue: value forKey: key];
        }
        for (NSString *key in attributes)
            if (refusal == nil && ![[attributes objectForKey: key] isOptional] && [object valueForKey: key] == nil)
                refusal = batchInsertError(NSValidationMissingMandatoryPropertyError, [NSDictionary
                        dictionaryWithObjectsAndKeys: key, NSValidationKeyErrorKey, [NSNull null], NSValidationValueErrorKey,
                        entity, NSValidationObjectErrorKey, @"mandatory property not set", @"reason", nil]);
        if (refusal != nil) {
            if (error != NULL)
                *error = refusal;
            return nil;
        }
        if (!batchInsertIsTaken(object, context, taken)) {
            [context _insertObject: object];
            [inserted addObject: object];
        }
    }
    if (handled == 0)
        return nil;
    if ([inserted count] > 0 && ![context save: error])
        return nil;

    id value;
    switch ([insert resultType]) {
    case NSBatchInsertRequestResultTypeObjectIDs:
        value = [inserted valueForKey: @"objectID"];
        break;
    case NSBatchInsertRequestResultTypeCount:
        value = [NSNumber numberWithUnsignedInteger: [inserted count]];
        break;
    default:
        value = [NSNumber numberWithBool: YES];
        break;
    }
    return [[[NSBatchInsertResult alloc] _initWithResult: value type: [insert resultType]] autorelease];
}

// The documented contract: the changes of a batch request go to the stores directly, so the
// calling context's pending changes are neither saved nor affected. They run through a context
// of their own that is saved before the result is returned.
- (id) executeRequest: (NSPersistentStoreRequest *) request
                error: (NSError **) error
{
    [request _wasUsedWithModel: [[self _coordinator] managedObjectModel]];
    return [self _executeRequest: request error: error];
}

- (id) _executeRequest: (NSPersistentStoreRequest *) request error: (NSError **) error {
    NSBatchUpdateRequest *update = nil;
    NSBatchDeleteRequest *delete = nil;

#if __BLOCKS__ // the ppc slice has no save requests
    // QUIRK: a save request is refused with NSCoreDataError, whatever it holds. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2). Test: tests/coredata-execute-request.m
    if ([request isKindOfClass: [NSSaveChangesRequest class]]) {
        if (error != NULL)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain code: 134060 userInfo: nil];
        return nil;
    }
#endif
#if __BLOCKS__ // NSAsynchronousFetchRequest takes a block
    // QUIRK: a fetch gives an asynchronous fetch result too, already filled in. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2). Test: tests/coredata-execute-request.m
    if ([request isKindOfClass: [NSFetchRequest class]])
        return [NSAsynchronousFetchRequest _resultOfFetch: (NSFetchRequest *) request inContext: self error: error];
    if ([request isKindOfClass: [NSAsynchronousFetchRequest class]])
        return [(NSAsynchronousFetchRequest *) request _executeInContext: self error: error];
#endif /* __BLOCKS__ */
    if ([request isKindOfClass: [NSBatchInsertRequest class]] && [self _coordinator] != nil)
        return [self _executeBatchInsert: (NSBatchInsertRequest *) request error: error];
    if ([request isKindOfClass: [NSBatchUpdateRequest class]])
        update = (NSBatchUpdateRequest *) request;
    else if ([request isKindOfClass: [NSBatchDeleteRequest class]])
        delete = (NSBatchDeleteRequest *) request;

    if ([self _coordinator] == nil || (update == nil && delete == nil)) {
        if (error != NULL)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                         code: NSPersistentStoreOperationError
                                     userInfo: nil];
        return nil;
    }

    NSManagedObjectContext *context =
            [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: [self _coordinator]];
    context->_state->bypassesSaveHooks = YES; // documented: batch requests run no validation and send no willSave

    NSArray *objects;
    NSFetchRequest *fetch;

    if (update != nil) {
        fetch = [NSFetchRequest fetchRequestWithEntityName: [update entityName]];
        [fetch setEntity: [update _entityIfKnown]];
        [fetch setPredicate: [update predicate]];
        [fetch setIncludesSubentities: [update includesSubentities]];
    } else if ([delete _objectIDs] != nil) {
        NSMutableArray *found = [NSMutableArray array];

        for (NSManagedObjectID *objectID in [delete _objectIDs])
            [found addObject: [context objectWithID: objectID]];
        objects = found;
        fetch = nil;
    } else {
        // The fetch request only selects the rows: whatever it says about the result type, the
        // pending changes or batching does not change which objects are deleted.
        fetch = [delete fetchRequest];
        [fetch setResultType: NSManagedObjectResultType];
        [fetch setIncludesPendingChanges: YES];
        [fetch setFetchBatchSize: 0];
    }

    if (fetch != nil) {
        if ([request affectedStores] != nil)
            [fetch setAffectedStores: [request affectedStores]];
        objects = [context executeFetchRequest: fetch error: error];
        if (objects == nil)
            return nil;
    }

    if (delete != nil) {
        // macOS 26.7.3 refuses such a batch delete and deletes nothing
        NSDictionary *refusal = nil;

        if (fetch != nil)
            refusal = batchDeleteRefusal([fetch _entityIfKnown] ?: [[[[self _coordinator] managedObjectModel] entitiesByName]
                    objectForKey: [fetch entityName]], [fetch includesSubentities]);
        for (NSManagedObjectID *objectID in [delete _objectIDs])
            if (refusal == nil)
                refusal = batchDeleteRefusal([objectID entity], NO);
        if (refusal != nil) {
            if (error != NULL)
                *error = [NSError errorWithDomain: NSCocoaErrorDomain code: 134060 userInfo: refusal]; // NSCoreDataError
            return nil;
        }
    }

    NSMutableArray *objectIDs = [NSMutableArray array];

    if (update != nil) {
        NSDictionary *changes = [update propertiesToUpdate];

        for (NSManagedObject *object in objects) {
            // all values first: an expression may read an attribute that this update changes
            NSMutableDictionary *values = [[changes mutableCopy] autorelease];
            NSMutableArray *cleared = [NSMutableArray array];

            for (NSString *key in changes) {
                NSAttributeDescription *attribute = [[[object entity] attributesByName] objectForKey: key];

                if ([attribute attributeType] == NSUUIDAttributeType) {
                    id value = batchUUIDValue([changes objectForKey: key], attribute, object);

                    if (value != nil) {
                        [values setObject: value forKey: key];
                    } else {
                        [values removeObjectForKey: key];
                        [cleared addObject: key];
                    }
                }
            }
            for (NSString *key in cleared)
                [object setValue: nil forKey: key];
            for (NSString *key in values)
                [object setValue: [values objectForKey: key] forKey: key];
            [objectIDs addObject: [object objectID]];
        }
    } else {
        for (NSManagedObject *object in objects) {
            [objectIDs addObject: [object objectID]];
            [context deleteObject: object];
        }
    }

    if (![context save: error])
        return nil;

    if (update != nil) {
        id value;

        switch ([update resultType]) {
        case NSUpdatedObjectIDsResultType:
            value = objectIDs;
            break;
        case NSUpdatedObjectsCountResultType:
            value = [NSNumber numberWithUnsignedInteger: [objectIDs count]];
            break;
        default:
            value = [NSNumber numberWithBool: YES];
            break;
        }
        return [[[NSBatchUpdateResult alloc] _initWithResult: value
                                                        type: [update resultType]] autorelease];
    }

    id value;

    switch ([delete resultType]) {
    case NSBatchDeleteResultTypeObjectIDs:
        value = objectIDs;
        break;
    case NSBatchDeleteResultTypeCount:
        value = [NSNumber numberWithUnsignedInteger: [objectIDs count]];
        break;
    default:
        value = [NSNumber numberWithBool: YES];
        break;
    }
    return [[[NSBatchDeleteResult alloc] _initWithResult: value
                                                    type: [delete resultType]] autorelease];
}

- (void) insertObject: (NSManagedObject *) object {
    [self _insertObject: object];
    // only a direct insertion: undo and redo send no awakeFromInsert, which may make objects of its own
    [object _wasInsertedInto: self];
}

- (void) _insertObject: (NSManagedObject *) object {
    NSPersistentStore *store =
            [[self _coordinator] _persistentStoreForObject: object];

    [[object objectID] setStoreIdentifier: [store identifier]];
    [[object objectID] setPersistentStore: store];

    [_insertedObjects addObject: object];
    [object _setInserted:YES updated:NO deleted:NO];
    _hasChanges = YES;
    [_pendingInserted addObject:object];
    [self _registerObject:object];
    [self _registerUndoWithSelector: @selector(undoInsert:) object: object];
    [self _requestProcessPendingChanges];
}

- (void) deleteObject: (NSManagedObject *) object {
    if ([object managedObjectContext] != self)
        [NSException raise:NSInvalidArgumentException format:@"The object belongs to another context."];
    // An object the context no longer holds (its deletion was saved, or the context was reset) has nothing to delete
    // (macOS 26.7.3).
    if ([_deletedObjects containsObject:object] || NSMapGet(_objectIdToObject, [object objectID]) != object)
        return;
    // The delete rules, as documented: nullify clears the relationship (and so the inverse); cascade deletes the
    // destination objects too; deny and no action leave the relationship and its destination objects as they are
    // (a save refuses a denied deletion). One undo takes back all of it, also with a manager that has no open group.
    BOOL ownGroup = [_undoManager groupingLevel] == 0 && ![_undoManager groupsByEvent];
    if (ownGroup)
        [_undoManager beginUndoGrouping];
    BOOL outermost = _state->preparedForDeletion == nil;
    if (outermost)
        _state->preparedForDeletion = [[NSMutableSet alloc] init];
    @try {
        [self _prepareDeletionOf: object];
        // -prepareForDeletion may have deleted it
        if (![_deletedObjects containsObject: object])
            [self _deleteObject: object];
    } @finally {
        if (outermost) {
            [_state->preparedForDeletion release];
            _state->preparedForDeletion = nil;
        }
        if (ownGroup)
            [_undoManager endUndoGrouping];
    }
}

// -prepareForDeletion for the object and everything a cascade reaches from it, while the relationships are intact
- (void) _prepareDeletionOf: (NSManagedObject *) object {
    if ([_deletedObjects containsObject: object] || [_state->preparedForDeletion containsObject: object])
        return;
    [_state->preparedForDeletion addObject: object];
    [object _useForDeletion];
    if (!_state->bypassesSaveHooks)
        [object prepareForDeletion];
    for (NSRelationshipDescription *relationship in [[[object entity] relationshipsByName] allValues]) {
        if ([relationship deleteRule] != NSCascadeDeleteRule)
            continue;
        id value = [object valueForKey: [relationship name]];
        if ([relationship isToMany]) {
            for (NSManagedObject *destination in [value allObjects])
                [self _prepareDeletionOf: destination];
        } else if (value != nil)
            [self _prepareDeletionOf: value];
    }
}

- (void) _deleteObject: (NSManagedObject *) object {
    NSMutableArray *cascade = [NSMutableArray array];
    for (NSRelationshipDescription *relationship in [[[object entity] relationshipsByName] allValues]) {
        NSDeleteRule rule = [relationship deleteRule];
        if (rule == NSDenyDeleteRule || rule == NSNoActionDeleteRule)
            continue;
        id value = [object valueForKey:[relationship name]];
        if (rule == NSCascadeDeleteRule) {
            if ([relationship isToMany]) [cascade addObjectsFromArray:[value allObjects]];
            else if (value) [cascade addObject:value];
        }
        // an empty side is left alone: setting it would mark the object updated, also after an undo
        if ([relationship isToMany] ? [value count] > 0 : value != nil)
            [object setValue:([relationship isToMany] ? (id)[NSSet set] : nil) forKey:[relationship name]];
    }
    [self _markDeleted:object];
    for (NSManagedObject *destination in cascade)
        [self deleteObject:destination];
    [self _registerUndoWithSelector: @selector(undoDelete:) object: object];
}

// The undo and redo of insertions and deletions (see -undo). Undoing an insertion forgets the
// object as a rollback does for it (a saved insertion: deletes it), redoing it inserts the object again; undoing a
// deletion makes the object a registered object again (a saved deletion: inserts it again), redoing it deletes it.
// Each records the inverse with the undo manager, which files it as the redo or the undo according to the manager's
// state. An object that the context has meanwhile lost is left alone.
// Records an action with the undo manager. A manager that does not group by event and has no open group
// would raise: the context then records each action in a group of its own, as macOS does (observed on
// macOS 10.14.4 and 26.7.3, probe und2.m of batch11b: an undo step per change, no group left open).
- (void) _registerUndoWithSelector: (SEL) selector object: (id) object {
    // macOS also records a change made while registration was off if it is on again when the changes are processed.
    if (![_undoManager isUndoRegistrationEnabled])
        return;
    BOOL ownGroup = [_undoManager groupingLevel] == 0 && ![_undoManager groupsByEvent];

    if (ownGroup)
        [_undoManager beginUndoGrouping];
    [_undoManager registerUndoWithTarget: _undoTarget selector: selector object: object];
    if (ownGroup)
        [_undoManager endUndoGrouping];
}

- (void) _undoInsertOfObject: (NSManagedObject *) object {
    if (![_insertedObjects containsObject: object]) {
        if (NSMapGet(_objectIdToObject, [object objectID]) == object && ![_deletedObjects containsObject: object]
                && [object _wasSaved]) {
            [object prepareForDeletion];
            [self _deleteSavedInsertion: object];
        }
        return;
    }
    // one deleted without an undo step has been told already
    if (![_deletedObjects containsObject: object])
        [object prepareForDeletion];
    [_registeredObjects removeObject: object];
    NSMapRemove(_objectIdToObject, [object objectID]);
    [object _dropFetchedValues];
    [_insertedObjects removeObject: object];
    [_updatedObjects removeObject: object];
    // also a deletion that had no undo step: a save must not meet the object again
    [_deletedObjects removeObject: object];
    [_pendingInserted removeObject: object];
    [_pendingUpdated removeObject: object];
    [object _setInserted: NO updated: NO deleted: NO];
    [self _recomputeHasChanges];
    [self _registerUndoWithSelector: @selector(redoInsert:) object: object];
    [self _requestProcessPendingChanges];
}

// Undoing an insertion that was saved since, here or through a child: the object leaves its relationships and is
// deleted, without the delete rules (macOS 26.7.3). Redo takes the deletion back; an undo after that deletes it with
// -deleteObject:, and so with its delete rules.
- (void) _deleteSavedInsertion: (NSManagedObject *) object {
    for (NSRelationshipDescription *relationship in [[[object entity] relationshipsByName] allValues]) {
        id value = [object valueForKey: [relationship name]];

        if ([relationship isToMany] ? [value count] > 0 : value != nil)
            [object setValue: ([relationship isToMany] ? (id) [NSSet set] : nil) forKey: [relationship name]];
    }
    [_updatedObjects removeObject: object];
    [self _markDeleted: object];
    [self _registerUndoWithSelector: @selector(undoDelete:) object: object];
}

// referrer points to object again, unless it has got another one since; either way the save has to write it.
- (void) _giveBack: (NSManagedObject *) object to: (NSManagedObject *) referrer forKey: (NSString *) key {
    if ([self objectRegisteredForID: [referrer objectID]] != referrer)
        return;
    BOOL toMany = [[[[referrer entity] relationshipsByName] objectForKey: key] isToMany];
    id current = [referrer _primitiveIDsForKey: key];

    if (!toMany && current != nil && ![current isEqual: [object objectID]])
        return;
    [referrer _setUnused: NO];
    [referrer willChangeValueForKey: key];
    NSMutableSet *members = [[(current ?: [NSSet set]) mutableCopy] autorelease];
    if (toMany)
        [members addObject: [object objectID]];
    [referrer _setPrimitiveIDs: (toMany ? (id) members : (id) [object objectID]) forKey: key];
    [referrer didChangeValueForKey: key];
}

- (void) _redoInsertOfObject: (NSManagedObject *) object {
    if ([_registeredObjects containsObject: object])
        return;
    [self _insertObject: object];
}

- (void) _undoDeleteOfObject: (NSManagedObject *) object {
    if ([_deletedObjects containsObject: object]) {
        [_deletedObjects removeObject: object];
        // A deletion that was reported is taken back by reporting an insertion; one that was not reported yet is just
        // dropped.
        if ([_pendingDeleted containsObject: object])
            [_pendingDeleted removeObject: object];
        else {
            [_pendingInserted addObject: object];
            [_pendingUpdated removeObject: object];
        }
        [object _setInserted: [_insertedObjects containsObject: object]
                     updated: ![_insertedObjects containsObject: object] && [_updatedObjects containsObject: object]
                     deleted: NO];
        [self _recomputeHasChanges];
    } else {
        NSManagedObject *known = [self objectRegisteredForID: [object objectID]];

        // A read of a reference to the saved deletion registered a new object under its ID: that one gives way.
        if (known != nil && known != object && ![_insertedObjects containsObject: known]
                && ![_deletedObjects containsObject: known] && [[known _changedIDs] count] == 0) {
            [known _detach]; // before its owners release it
            [_registeredObjects removeObject: known];
            NSMapRemove(_objectIdToObject, [known objectID]);
            known = nil;
        }
        if (known == nil) {
            // The deletion was saved: the object is inserted again, with its values and, to keep what refers to it valid,
            // the ID it had (macOS 26.7.3 reports it as inserted).
            [object _becomeNewAgain];
            [_undoManager disableUndoRegistration];
            [self _insertObject: object];
            for (NSArray *reference in [object _droppedReferences])
                [self _giveBack: object to: [reference objectAtIndex: 0] forKey: [reference objectAtIndex: 1]];
            [object _setDroppedReferences: nil];
            [_undoManager enableUndoRegistration];
        } else if (known != object)
            return;
        // else: an earlier step took the deletion back, this one still has to be redone
    }
    [self _registerUndoWithSelector: @selector(redoDelete:) object: object];
    [self _requestProcessPendingChanges];
}

- (void) _redoDeleteOfObject: (NSManagedObject *) object {
    if ([_registeredObjects containsObject: object] && ![_deletedObjects containsObject: object])
        [self deleteObject: object];
}

// An object whose values were all set back to the committed ones by an undo is not updated any more.
- (void) _objectDidChangeThroughUndo: (NSManagedObject *) object {
    [object _dropChangedValuesEqualToCommitted];
    if ([_insertedObjects containsObject: object] || [_deletedObjects containsObject: object] || [[object _changedIDs] count] > 0)
        return;
    [_updatedObjects removeObject: object];
    [_pendingUpdated removeObject: object];
    [object _setInserted: NO updated: NO deleted: NO];
    [self _recomputeHasChanges];
}

// What the undo of a delete changed is reported as updated, also where it equals the saved state again, which takes
// it out of updatedObjects.
- (void) _reportUpdatedByUndo: (NSSet *) objects {
    for (NSManagedObject *object in objects)
        if (![_pendingInserted containsObject: object] && ![_deletedObjects containsObject: object])
            [_pendingUpdated addObject: object];
    [self _requestProcessPendingChanges];
}

- (void) _recomputeHasChanges {
    _hasChanges = [_insertedObjects count] > 0 || [_updatedObjects count] > 0 || [_deletedObjects count] > 0;
}

- (void) _markDeleted: (NSManagedObject *) object {
    [_deletedObjects addObject:object];
    [_state->deletedByMerge removeObject:object];
    [_pendingDeleted addObject:object];
    [_pendingUpdated removeObject:object];
    [object _setInserted:[_insertedObjects containsObject:object] updated:NO deleted:YES];
    _hasChanges = YES;
    [self _requestProcessPendingChanges];
}

- (void) assignObject: object toPersistentStore: (NSPersistentStore *) store {
    [object retain];

    NSMapRemove(_objectIdToObject, [object objectID]);

    [[object objectID] setStoreIdentifier: [store identifier]];

    [[object objectID] setPersistentStore: store];

    NSMapInsert(_objectIdToObject, [object objectID], object);
    [object release];
}

- (void) detectConflictsForObject: (NSManagedObject *) object {
    // NOT NEEDED
    NSUnimplementedMethod();
}

// Documented: the object's values are reloaded from the store (here the atomic store's cache, the
// only place such a store keeps its values, so the staleness interval has nothing to decide).
// With flag NO the object's own changes, including those to transient properties, are discarded;
// with YES they are kept on top of the reloaded values and transient properties are untouched.
// Observed on macOS 10.14.4 and 26.7.3 (probes ref1.m and ref2.m of batch11b): the object is
// reported as refreshed in the change notification in both cases; NO also drops a pending delete;
// an object that is inserted and not yet saved is left alone with YES and with NO loses its values
// and its insertion (it stays registered and is not stored by the next save); hasChanges is not
// recomputed by a refresh (it stays YES until a save or rollback); an object that is not
// registered with this context, or nil, is ignored (macOS 26.7.3 raises for another context's
// object, 10.14.4 does not: the widest behaviour is kept). Not done: the object does not become a
// fault again (the tree does not track that state reliably).
// A fetch that refreshes what it finds again leaves a loaded object loaded (black-box, macOS 26.7.3).
- (void) _refreshRefetched: (NSManagedObject *) object {
    BOOL loaded = ![object isFault];

    [self refreshObject: object mergeChanges: YES];
    if (loaded)
        [object _setUnused: NO];
}

- (void) refreshObject: (NSManagedObject *) object mergeChanges: (BOOL) flag {
    if (object == nil || [self objectRegisteredForID: [object objectID]] != object)
        return;

    BOOL inserted = [_insertedObjects containsObject: object];

    if (inserted && flag) {
        [object _dropFetchedValues]; // nothing to reload, but what was fetched is fetched again
        return;
    }

    BOOL wasMerging = _mergingChanges;

    _mergingChanges = YES;
    @try {
        if (inserted) {
            // QUIRK: refreshing an unsaved inserted object without merging discards its values and
            // its insertion. Evidence: macOS 10.14.4 and 26.7.3 (tier 2), probe ref2.m. Test:
            // tests/coredata-context-refresh-object.m, "inserted object (QUIRK)".
            [object _discardInsertedValues];
            [_insertedObjects removeObject: object];
            [_pendingInserted removeObject: object];
        } else {
            [object _reloadCommittedValuesDiscardingChanges: !flag];
            if ([[object _changedIDs] count] == 0 && ![[object objectID] isTemporaryID])
                [object _setUnused: YES];
        }
    } @finally {
        _mergingChanges = wasMerging;
    }
    if (!flag) {
        [_updatedObjects removeObject: object];
        [_deletedObjects removeObject: object];
        [_pendingUpdated removeObject: object];
        [_pendingDeleted removeObject: object];
    }
    [_pendingRefreshed addObject: object];
    [self _requestProcessPendingChanges];
    [object awakeFromSnapshotEvents: NSSnapshotEventRefresh];
}

- (void) _requestProcessPendingChanges {
    if (!_requestedProcessPendingChanges) {
        _DarlingPendingChanges *later = [[[_DarlingPendingChanges alloc] initWithContext: self] autorelease];

        _requestedProcessPendingChanges = YES;
        if (_contextQueue) {
#if __BLOCKS__
            dispatch_async(_contextQueue, ^{ [later process]; });
#endif /* __BLOCKS__ */
            return;
        }
        NSRunLoop *runLoop = [NSRunLoop mainRunLoop];
        [runLoop performSelector: @selector(process)
                          target: later
                        argument: nil
                           order: 0
                           modes: [NSArray arrayWithObject:
                                                   NSRunLoopCommonModes]];
    }
}

- (void) _processPendingChanges {
    _requestedProcessPendingChanges = NO;
    [self _forgetUndoRecords];
    [self _sendSnapshotEvents];
    BOOL pending = [_pendingInserted count] || [_pendingUpdated count] || [_pendingDeleted count] || [_pendingRefreshed count];
    // Called by an observer of the changes: with more to report the event it observes ends here, else it goes on.
    if ([self _isReportingChanges]) {
        if (!pending)
            return;
        _state->eventGeneration++;
    }
    if (!pending) {
        _state->eventGeneration++;
        return;
    }
    NSDictionary *changes = _DarlingChangeNotificationInfo(_pendingInserted, _pendingUpdated, _pendingDeleted, _pendingRefreshed);
    [_pendingInserted removeAllObjects]; [_pendingUpdated removeAllObjects]; [_pendingDeleted removeAllObjects]; [_pendingRefreshed removeAllObjects];
    NSUInteger reported = _state->eventGeneration + 1;

    _state->reportedEvent = reported;
    @try {
        [[NSNotificationCenter defaultCenter] postNotificationName:NSManagedObjectContextObjectsDidChangeNotification object:self userInfo:changes];
    } @finally {
        // After the notification, so that its observers still see what the event changed; unless one of them ended it.
        if (_state->eventGeneration + 1 == reported)
            _state->eventGeneration++;
    }
}

- (NSUInteger) _eventGeneration {
    return _state->eventGeneration;
}

- (BOOL) _isReportingChanges {
    return _state->reportedEvent == _state->eventGeneration + 1;
}

- (void) _noteUnmodeledChange: (NSManagedObject *) object {
    if (_mergingChanges || [self objectRegisteredForID: [object objectID]] != object
            || [_insertedObjects containsObject: object] || [_deletedObjects containsObject: object])
        return;
    [_updatedObjects addObject: object];
    [_pendingUpdated addObject: object];
    [object _setInserted: NO updated: YES deleted: NO];
    _hasChanges = YES;
    [self _requestProcessPendingChanges];
}

- (void) _noteSnapshotEvents: (NSSnapshotEventType) flags of: (NSManagedObject *) object {
    if (_state->snapshotObjects == nil)
        _state->snapshotObjects = [[NSMutableArray alloc] init];
    if ([object _addSnapshotEvents: flags])
        [_state->snapshotObjects addObject: object];
    [self _requestProcessPendingChanges];
}

- (void) _sendSnapshotEvents {
    NSArray *objects = [_state->snapshotObjects autorelease];

    _state->snapshotObjects = nil;
    for (NSManagedObject *object in objects)
        [object awakeFromSnapshotEvents: [object _takeSnapshotEvents]];
}

- (void) processPendingChanges {
    [self _processPendingChanges];
}

- (void) _processPendingChangesForRequest {
    if (_requestedProcessPendingChanges)
        [self _processPendingChanges];
}

- (BOOL) _wantsValuesBeforeChanges {
    return _undoManager != nil && !_mergingChanges;
}

// What NSManagedObject's -didChange... methods tell. old is the value before the change, NSNull for none, or nil if it
// was not asked for.
- (void) _object: (NSManagedObject *) object didChangeProperty: (NSPropertyDescription *) property from: (id) old
{
    NSString *keyPath = [property name];

    if (!_mergingChanges && NSMapGet(_objectIdToObject, [object objectID]) == object) {
        BOOL deleted = [_deletedObjects containsObject: object];
        BOOL relationship = [property isKindOfClass: [NSRelationshipDescription class]];

        // A pending deletion keeps its state; only its relationships are still recorded for undo.
        if (deleted && !relationship)
            return;
        if (!deleted && ![_insertedObjects containsObject:object]) {
            [_updatedObjects addObject:object];
            [object _setInserted:NO updated:YES deleted:NO];
        }
        if (!deleted && ![_pendingInserted containsObject:object])
            [_pendingUpdated addObject:object];
        if (_undoManager != nil && !relationship) {
            if (old != nil && [self _undoRecordFor: keyPath of: object] == nil) {
                [self _registerUndoWithSelector: @selector(undoChange:)
                                     object: [NSDictionary dictionaryWithObjectsAndKeys:
                                                                   object, @"object", keyPath, @"key",
                                                                   old, @"value", nil]];
                // after the registration, which may open a group
                [self _noteUndoRecord: [NSNull null] for: keyPath of: object];
            }
        } else if (_undoManager != nil && relationship
                && [(NSRelationshipDescription *) property isOrdered]) {
            NSSet *before = [object _takeOrderBefore: keyPath];

            if (before != nil)
                [self _registerUndoWithSelector: @selector(undoOrder:)
                                         object: [NSDictionary dictionaryWithObjectsAndKeys:
                                                                       object, @"object", keyPath, @"key",
                                                                       before, @"members", nil]];
            if (deleted && ![_undoManager isUndoing] && ![_undoManager isRedoing])
                [self _registerUndoWithSelector: @selector(undoDelete:) object: object];
        } else if (_undoManager != nil && relationship && old != nil) {
            // Copies: the old and new values may be live views. Both are empty when the same value was set again,
            // which is an undo step too (macOS 26.7.3).
            NSMutableSet *removed = relatedObjects(old);
            NSMutableSet *added = relatedObjects([object valueForKey: keyPath]);
            NSSet *before = [NSSet setWithSet: removed];

            [removed minusSet: added];
            [added minusSet: before];
            // the record of a deleted object's relationship stands before what takes the deletion back
            NSDictionary *record = deleted ? nil : [self _undoRecordFor: keyPath of: object];

            if (record != nil) {
                mergeRelationshipChange([record objectForKey: @"added"], [record objectForKey: @"removed"],
                                        added, removed);
            } else {
                record = [NSDictionary dictionaryWithObjectsAndKeys:
                                               object, @"object", keyPath, @"key",
                                               added, @"added", removed, @"removed", nil];
                [self _registerUndoWithSelector: @selector(undoRelationship:) object: record];
                if (!deleted)
                    [self _noteUndoRecord: record for: keyPath of: object];
            }
            // Undoing this change also takes the deletion back (macOS 26.7.3, deny and no action rules).
            if (deleted && ![_undoManager isUndoing] && ![_undoManager isRedoing])
                [self _registerUndoWithSelector: @selector(undoDelete:) object: object];
        }
        _hasChanges = YES;
        [self _requestProcessPendingChanges];
    }
}

- (BOOL) obtainPermanentIDsForObjects: (NSArray *) objects
                                error: (NSError **) error
{
    // a SQLite store takes its numbers out of the database, at once for all of one kind
    for (NSPersistentStore *store in [[self _coordinator] persistentStores])
        if ([store isKindOfClass: [NSSQLitePersistentStore class]])
            [(NSSQLitePersistentStore *) store _reserveReferenceObjectsForObjects: objects];

    for (NSManagedObject *check in objects) {
        NSManagedObjectID *checkID = [check objectID];

        if ([checkID isTemporaryID]) {
            NSAtomicStore *store = (NSAtomicStore *) [checkID persistentStore];

            NSMapRemove(_objectIdToObject, checkID);

            if (!store) {
                NSMapInsert(_objectIdToObject, checkID, check);
                if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreIncompleteSaveError userInfo:nil];
                return NO;
            }

            id referenceObject =
                    [store newReferenceObjectForManagedObject: check];

            [checkID setReferenceObject:referenceObject];
            [referenceObject release];

            [store _uniqueObjectID: checkID];

            NSMapInsert(_objectIdToObject, checkID, check);
        }
    }

    return YES;
}

// Takes over the changes of a child context that is saving: objects inserted there appear here
// as inserted (with the same temporary IDs), updated ones receive the changed values, deleted
// ones are deleted. Nothing reaches the stores until this context is saved. All of it is one undo step here, every
// relationship side included (macOS 26.7.3).
- (void) _adoptChangesInserted: (NSSet *) inserted updated: (NSSet *) updated deleted: (NSSet *) deleted {
    BOOL ownGroup = [_undoManager groupingLevel] == 0 && ![_undoManager groupsByEvent];
    if (ownGroup)
        [_undoManager beginUndoGrouping];
    NSMutableArray *leaving = [NSMutableArray array];
    for (NSManagedObject *child in deleted)
        [leaving addObject: [self objectWithID: [child objectID]]];
    [self _prepareDeletionsFromElsewhere: leaving];
    for (NSManagedObject *child in inserted) {
        NSManagedObject *object = [self objectRegisteredForID: [child objectID]];

        if (object == nil)
            object = [[[NSManagedObject alloc] initWithObjectID: [child objectID]
                                           managedObjectContext: self] autorelease];

        NSDictionary *values = [[child managedObjectContext] _storableChangesOf: child];

        // The child took back a deletion it had saved here: that takes the deletion back and inserts nothing, and the
        // context still has changes (macOS 26.7.3).
        if ([_deletedObjects containsObject: object]) {
            [self _undoDeleteOfObject: object];
            for (NSString *key in values) {
                id value = [values objectForKey: key], current = [object _primitiveIDsForKey: key];

                if (![(value == [NSNull null] ? nil : value) isEqual: current] && (current != nil || value != [NSNull null])) {
                    [object willChangeValueForKey: key];
                    [object _setPrimitiveIDs: value forKey: key];
                    [object didChangeValueForKey: key];
                }
            }
            [self _objectDidChangeThroughUndo: object];
            _hasChanges = YES;
            continue;
        }
        // first: an inserted object's values are not asked of this context's parent
        [object _setInserted: YES updated: NO deleted: NO];
        for (NSString *key in values)
            [object _setPrimitiveIDs: [values objectForKey: key] forKey: key];
        [_insertedObjects addObject: object];
        _hasChanges = YES;
        [_pendingInserted addObject: object];
        if (NSMapGet(_objectIdToObject, [object objectID]) != object)
            [self _registerObject: object];
        [self _registerUndoWithSelector: @selector(undoInsert:) object: object];
        [self _requestProcessPendingChanges];
    }
    for (NSManagedObject *child in updated) {
        // the inverse of a reference to an undone insertion changes it too: it has nothing to go into
        if ([[child managedObjectContext] _storableIDs: [child objectID]] == nil)
            continue;
        NSManagedObject *object = [self objectWithID: [child objectID]];
        NSDictionary *values = [[child managedObjectContext] _storableChangesOf: child];

        [object _setUnused: NO];
        for (NSString *key in values) {
            [object willChangeValueForKey: key];
            [object _setPrimitiveIDs: [values objectForKey: key] forKey: key];
            [object didChangeValueForKey: key];
        }
    }
    for (NSManagedObject *child in deleted) {
        NSManagedObject *object = [self objectWithID: [child objectID]];

        // The child's delete rules cleared relationships of the object; validation here has to see that.
        NSDictionary *values = [[child managedObjectContext] _storableChangesOf: child];

        [object _setUnused: NO];
        for (NSString *key in values) {
            [object willChangeValueForKey: key];
            [object _setPrimitiveIDs: [values objectForKey: key] forKey: key];
            [object didChangeValueForKey: key];
        }
        if (![_deletedObjects containsObject: object]) {
            [self _markDeleted: object];
            [self _registerUndoWithSelector: @selector(undoDelete:) object: object];
        }
    }
    [self processPendingChanges];
    if (ownGroup)
        [_undoManager endUndoGrouping];
}

// Once the save is complete and the coordinator unlocked: an app may change objects or save again in -didSave.
- (void) _sendDidSave: (NSDictionary *) changes {
    if (_state->bypassesSaveHooks)
        return;
    NSSet *inserted = [changes objectForKey: NSInsertedObjectsKey], *deleted = [changes objectForKey: NSDeletedObjectsKey];
    NSMutableSet *saved = [NSMutableSet setWithSet: [changes objectForKey: NSUpdatedObjectsKey] ?: [NSSet set]];

    [saved unionSet: inserted ?: [NSSet set]];
    [saved unionSet: deleted ?: [NSSet set]];
    for (NSManagedObject *object in saved)
        [object _sendDidSaveInserted: [inserted containsObject: object]];
}

// The save of a child context: the changes move into the parent context.
- (BOOL) _saveToParent: (NSError **) error {
    [[NSNotificationCenter defaultCenter] postNotificationName:NSManagedObjectContextWillSaveNotification object:self];
    [self processPendingChanges];
    if (![self _prepareSave: error])
        return NO;

    NSMutableSet *inserted = [NSMutableSet setWithSet: _insertedObjects];
    NSMutableSet *updated = [NSMutableSet setWithSet: _updatedObjects];
    NSMutableSet *deleted = [NSMutableSet setWithSet: _deletedObjects];

    [inserted minusSet: _deletedObjects];
    [updated minusSet: _deletedObjects];
    [updated minusSet: _insertedObjects];

    // Objects that were inserted and deleted again never existed for the parent.
    NSMutableSet *pushedDeletes = [NSMutableSet setWithSet: deleted];

    [pushedDeletes minusSet: _insertedObjects];
    if ([inserted count] || [updated count] || [pushedDeletes count]) {
        struct ChildSave save = { _parentContext, inserted, updated, pushedDeletes };
        [_parentContext _performSync: adoptChildSave context: &save];
    }

    for (NSManagedObject *object in _registeredObjects) {
        if ([_deletedObjects containsObject: object])
            continue;
        if ([inserted containsObject: object] || [updated containsObject: object])
            [object _didCommit];
    }
    for (NSManagedObject *object in _deletedObjects) {
        NSMapRemove(_objectIdToObject, [object objectID]);
        [_registeredObjects removeObject: object];
        [object _dropFetchedValues];
        if ([object _isRowFoundGone]) [object _detach];
    }
    [_insertedObjects removeAllObjects];
    [_updatedObjects removeAllObjects];
    [_state->deletedByMerge minusSet:_deletedObjects];
    [_deletedObjects removeAllObjects];
    _hasChanges = NO;
    NSDictionary *changes = _DarlingChangeNotificationInfo(inserted, updated, pushedDeletes, nil);

    [self _sendDidSave: changes];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSManagedObjectContextDidSaveNotification
                                                        object: self
                                                      userInfo: changes];
    return YES;
}

- (BOOL) _isValidatingSave {
    return _state->validatingSave;
}

// Every pending object with what a save would write of it.
- (NSMapTable *) _pendingState {
    NSMapTable *state = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality
                                              valueOptions: NSPointerFunctionsStrongMemory];
    NSMutableSet *pending = [NSMutableSet setWithSet: _insertedObjects];

    [pending unionSet: _updatedObjects];
    [pending unionSet: _deletedObjects];
    for (NSManagedObject *object in pending)
        [state setObject: [NSArray arrayWithObjects: [NSNumber numberWithBool: [object isDeleted]],
                                                     [NSDictionary dictionaryWithDictionary: [object _changedIDs]], nil]
                  forKey: object];
    return state;
}

// willSave goes to every pending object, again as long as it changes something. macOS 26.7.3 fails a save that is
// still dirty after 1000 rounds; here the rounds end silently after 100.
- (void) _sendWillSave {
    NSMapTable *state = [self _pendingState];

    for (int round = 0; round < 100; round++) {
        NSMutableArray *objects = [NSMutableArray array];
        for (id object in state)
            [objects addObject: object];
        [objects makeObjectsPerformSelector: @selector(willSave)];
        [self processPendingChanges];

        NSMapTable *after = [self _pendingState];
        if (sameChanges(state, after))
            break;
        state = after;
    }
}

// validateForInsert:, validateForUpdate: and validateForDelete: of what is inserted, updated and deleted. One failure
// is the error, several are an NSValidationMultipleErrorsError that lists them under NSDetailedErrorsKey. A NO without
// an error fails too and reports none (macOS 26.7.3).
- (BOOL) _validateForSave: (NSError **) error {
    NSMutableSet *inserted = [NSMutableSet setWithSet: _insertedObjects];
    NSMutableSet *updated = [NSMutableSet setWithSet: _updatedObjects];
    NSMutableSet *deleted = [NSMutableSet setWithSet: _deletedObjects];
    NSMutableArray *errors = [NSMutableArray array];
    BOOL valid = YES;

    // Copies: a validator may change other objects.
    [inserted minusSet: _deletedObjects];
    [updated minusSet: _insertedObjects];
    [updated minusSet: _deletedObjects];
    [deleted minusSet: _insertedObjects];
    _state->validatingSave = YES;
    @try {
        for (NSManagedObject *object in inserted) {
            NSError *failure = nil;
            if (![object validateForInsert: &failure]) {
                valid = NO;
                if (failure != nil)
                    [errors addObject: failure];
            }
        }
        for (NSManagedObject *object in updated) {
            NSError *failure = nil;
            if (![object validateForUpdate: &failure]) {
                valid = NO;
                if (failure != nil)
                    [errors addObject: failure];
            }
        }
        for (NSManagedObject *object in deleted) {
            NSError *failure = nil;
            if (![object validateForDelete: &failure]) {
                valid = NO;
                if (failure != nil)
                    [errors addObject: failure];
            }
        }
    } @finally {
        _state->validatingSave = NO;
    }
    if (valid)
        return YES;
    if (error != NULL && [errors count] > 0) {
        if ([errors count] == 1)
            *error = [errors objectAtIndex: 0];
        else
            *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSValidationMultipleErrorsError
                                     userInfo: [NSDictionary dictionaryWithObjectsAndKeys: errors, NSDetailedErrorsKey,
                                                @"There is more than one problem with the values.", NSLocalizedDescriptionKey, nil]];
    }
    return NO;
}

// What a save may write of value, an ID or a set of them: not of an object the save deletes, and a temporary ID only
// of an inserted object (an undone insertion has no row). Memory keeps what it has.
- (id) _storableIDs: (id) value {
    if ([value isKindOfClass: [NSSet class]]) {
        NSMutableSet *kept = [[value mutableCopy] autorelease]; // in its order, where it has one

        for (NSManagedObjectID *objectID in [value allObjects])
            if ([self _storableIDs: objectID] == nil)
                [kept removeObject: objectID];
        return kept;
    }
    if (![value isKindOfClass: [NSManagedObjectID class]])
        return value;
    NSManagedObject *object = [self objectRegisteredForID: value];

    if (object != nil && [_deletedObjects containsObject: object])
        return nil;
    if (![value isTemporaryID])
        return value;
    // a read may have registered an object under the ID, which is not an inserted one
    for (NSManagedObjectContext *context = self; context != nil; context = context->_parentContext)
        if ([[context objectRegisteredForID: value] isInserted])
            return value;
    return nil;
}

// The changes of object as they go into the parent context.
- (NSDictionary *) _storableChangesOf: (NSManagedObject *) object {
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithDictionary: [object _changedIDs]];

    for (NSString *key in [[[object entity] relationshipsByName] allKeys]) {
        id value = [values objectForKey: key];

        if (value != nil)
            [values setObject: [self _storableIDs: value] ?: [NSNull null] forKey: key];
    }
    return values;
}

// The objects whose relationships point to an object this save deletes. The deleted objects keep what one-way
// relationships lose by it, for an undo of the deletion to give back (macOS 26.7.3).
- (NSSet *) _referrersOfDeletedObjects {
    NSMutableSet *referrers = [NSMutableSet set];

    if ([_deletedObjects count] == 0)
        return referrers;
    for (NSManagedObject *object in _deletedObjects)
        [object _setDroppedReferences: [NSMutableArray array]];
    for (NSManagedObject *object in [_registeredObjects allObjects]) {
        if ([_deletedObjects containsObject: object])
            continue;
        for (NSRelationshipDescription *relationship in [[[object entity] relationshipsByName] allValues]) {
            id value = [object _primitiveIDsForKey: [relationship name]];

            for (NSManagedObjectID *objectID in [value isKindOfClass: [NSSet class]] ? value
                    : (value != nil ? [NSSet setWithObject: value] : nil)) {
                NSManagedObject *target = [self objectRegisteredForID: objectID];

                if (target == nil || ![_deletedObjects containsObject: target])
                    continue;
                [referrers addObject: object];
                if ([relationship inverseRelationship] == nil)
                    [[target _droppedReferences] addObject: [NSArray arrayWithObjects: object, [relationship name], nil]];
            }
        }
    }
    return referrers;
}

- (BOOL) _prepareSave: (NSError **) error {
    if (_state->bypassesSaveHooks)
        return YES;
    // Validation comes first, then willSave (macOS 26.7.3).
    NSMapTable *validated = [self _pendingState];
    if (![self _validateForSave: error])
        return NO;
    [self _sendWillSave];
    // What validators and willSave changed, inserted or deleted is validated before it is written (macOS 26.7.3).
    return sameChanges(validated, [self _pendingState]) || [self _validateForSave: error];
}

// The changes and deletions whose stored object is no longer the one they were made from. The caller holds the
// coordinator's lock. Nil, with the error, when a store cannot be read.
- (NSArray *) _saveConflicts: (NSError **) error {
    NSMutableArray *conflicts = [NSMutableArray array];
    NSMutableSet *changed = [NSMutableSet setWithSet: _updatedObjects];

    [changed unionSet: _deletedObjects];
    [changed minusSet: _insertedObjects];
    for (NSManagedObject *object in changed) {
        NSAtomicStore *store = (NSAtomicStore *) [[object objectID] persistentStore];

        if (![store isKindOfClass: [NSAtomicStore class]])
            continue;
        long long version = [store _versionForObjectID: [object objectID]];
        long long known = [object _storeVersion];

        // taken for a deleted row, a failed read would have a policy drop the changes
        if (version == DarlingVersionUnread || known == DarlingVersionUnread) {
            if (error != NULL)
                *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSPersistentStoreSaveError userInfo: nil];
            return nil;
        }
        // a row that is gone already is what a deletion asks for
        if (version == known || (version == 0 && [_deletedObjects containsObject: object])
                || (version != 0 && ![store isKindOfClass: [NSSQLitePersistentStore class]]))
            continue;
        NSDictionary *row = version == 0 ? [NSDictionary dictionary]
                : [object _snapshotOfValues: [object _valuesInStore]];
        NSMergeConflict *conflict = [[NSMergeConflict alloc] initWithSource: object newVersion: (NSUInteger) version
                oldVersion: (NSUInteger) MAX(known, 0) cachedSnapshot: row persistedSnapshot: nil];

        [conflicts addObject: conflict];
        [conflict release];
    }
    return conflicts;
}

// Neither in its store nor about to be written to it.
- (BOOL) _isLost: (NSManagedObjectID *) objectID {
    NSAtomicStore *store = (NSAtomicStore *) [objectID persistentStore];

    if ([objectID isTemporaryID] || ![store isKindOfClass: [NSAtomicStore class]] || [store _versionForObjectID: objectID] != 0)
        return NO;
    NSManagedObject *object = [self objectRegisteredForID: objectID];

    return ![_insertedObjects containsObject: object]
            && !([_updatedObjects containsObject: object] && [object _storeVersion] == 0);
}

- (BOOL) _isPendingObject: (NSManagedObject *) object {
    return [_updatedObjects containsObject: object] || [_insertedObjects containsObject: object]
            || [_deletedObjects containsObject: object];
}

// The IDs of what this context and its parents have inserted or changed and no store has. To be sent on this
// context's queue.
- (void) _addUnsavedIDsTo: (NSMutableSet *) ids {
    for (NSSet *objects in [NSArray arrayWithObjects: _insertedObjects, _updatedObjects, nil])
        for (NSManagedObject *object in objects)
            [ids addObject: [object objectID]];
    struct UnsavedIDs parent = { _parentContext, ids };

    [_parentContext _performSync: addUnsavedIDs context: &parent];
}

- (void) _setMergedIDs: (id) value forKey: (NSString *) key of: (NSManagedObject *) object {
    [object _setUnused: NO];
    [object willChangeValueForKey: key];
    [object _setPrimitiveIDs: value forKey: key];
    [object didChangeValueForKey: key];
    if (![_insertedObjects containsObject: object]) {
        [_updatedObjects addObject: object];
        [_pendingUpdated addObject: object];
        [object _setInserted: NO updated: YES deleted: NO];
        _hasChanges = YES;
        [self _requestProcessPendingChanges];
    }
}

// Settles the conflicts of this context's objects as the merge type says. Merging: none of it is a change of this
// context or a step to undo.
- (void) _settleConflicts: (NSArray *) conflicts mergeType: (NSMergePolicyType) type {
    BOOL wasMerging = _mergingChanges;
    DarlingRelationshipMerge *merge = [[DarlingRelationshipMerge alloc]
            initWithContext: self type: type];

    _mergingChanges = YES;
    @try {
        NSMutableArray *ours = [NSMutableArray array];

        for (NSMergeConflict *conflict in conflicts) {
            NSManagedObject *object = [conflict sourceObject];

            if ([object managedObjectContext] != self)
                continue;
            NSUInteger version = [conflict newVersionNumber];
            // only the overwrite policy writes a deleted row again
            BOOL discarded = version == 0 && type != NSOverwriteMergePolicyType;
            BOOL restored = type == NSRollbackMergePolicyType && !discarded && [_deletedObjects containsObject: object];
            // a row that is written again has what was read
            NSDictionary *stored = version == 0 ? [object _committedValues]
                    : [conflict persistedSnapshot] ?: [conflict cachedSnapshot];

            [merge addConflicting: object stored: stored gone: discarded restored: restored];
            [ours addObject: conflict];
        }
        NSMutableSet *pending = [NSMutableSet setWithSet: _updatedObjects];

        [pending unionSet: _insertedObjects];
        [pending unionSet: _deletedObjects];
        // everything is decided before the first value changes
        [merge collectChangesOf: pending];
        [merge decide];

        for (NSMergeConflict *conflict in ours) {
            NSManagedObject *object = [conflict sourceObject];
            NSUInteger version = [conflict newVersionNumber];

            if (type == NSRollbackMergePolicyType || (version == 0 && type != NSOverwriteMergePolicyType))
                [self refreshObject: object mergeChanges: NO];
            else
                // a deletion has no values to merge: it goes ahead against the version found
                [object _resolveWithMergeType: ([_deletedObjects containsObject: object]
                                                        ? NSMergeByPropertyObjectTrumpMergePolicyType : type)
                                 storedValues: [conflict persistedSnapshot] ?: [conflict cachedSnapshot]
                                      version: (long long) version];
        }
        [merge apply];
    } @finally {
        _mergingChanges = wasMerging;
        [merge release];
    }
}

// Writes every edge the save changes at both of its ends.
- (void) _followChanges {
    BOOL wasMerging = _mergingChanges;
    DarlingRelationshipMerge *merge = [[DarlingRelationshipMerge alloc]
            initWithContext: self type: NSErrorMergePolicyType]; // the type decides nothing here
    NSMutableSet *pending = [NSMutableSet setWithSet: _updatedObjects];

    [pending unionSet: _insertedObjects];
    [pending unionSet: _deletedObjects];
    _mergingChanges = YES;
    @try {
        [merge collectChangesOf: pending];
        [merge followChanges];
        [merge apply];
    } @finally {
        _mergingChanges = wasMerging;
        [merge release];
    }
    if ([_pendingUpdated count] > 0)
        [self processPendingChanges];
}

// Hands the conflicts to the merge policy, which may be a subclass of the app's, before anything is written.
- (BOOL) _resolveSaveConflicts: (NSError **) error handed: (NSMutableDictionary *) handed {
    [_storeCoordinator lock];
    NSArray *conflicts = [self _saveConflicts: error];
    [_storeCoordinator unlock];

    if (conflicts == nil)
        return NO;
    for (NSMergeConflict *conflict in conflicts)
        [handed setObject: [NSNumber numberWithUnsignedInteger: [conflict newVersionNumber]]
                   forKey: [[conflict sourceObject] objectID]];
    if ([conflicts count] == 0 || ![_mergePolicy respondsToSelector: @selector(resolveConflicts:error:)])
        return YES;
    if (![_mergePolicy resolveConflicts: conflicts error: error])
        return NO;
    [self processPendingChanges];
    return YES;
}

- (BOOL)save:(NSError **)error {
    [self _outliveCaller];
    if (_parentContext != nil)
        return [self _saveToParent: error];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSManagedObjectContextWillSaveNotification object:self];
    [self processPendingChanges];
    if (![self _prepareSave: error]) return NO;
    NSMutableDictionary *handed = [NSMutableDictionary dictionary];
    NSArray *conflicts = nil;
    // A row written between the resolution and the check under the lock is resolved again, three times at most.
    for (int attempt = 1; ; attempt++) {
        if (![self _resolveSaveConflicts: error handed: handed]) return NO;
        [self _followChanges];
        [_storeCoordinator lock];
        // Looked for before any store is written: what the policy left unsettled fails the save.
        conflicts = [self _saveConflicts: error];
        if (attempt == 3 || !writtenSince(conflicts, handed))
            break;
        [_storeCoordinator unlock];
    }
    NSDictionary *changes = nil;
    BOOL success = YES;
    @try {
        NSMutableSet *inserted = [NSMutableSet setWithSet:_insertedObjects];
        [inserted minusSet:_deletedObjects];
        if (![self obtainPermanentIDsForObjects:[inserted allObjects] error:error]) return NO;
        NSSet *referrers = [self _referrersOfDeletedObjects];
        // as on macOS 26.7.3, nobody hears of an object that was inserted and deleted again
        NSMutableSet *deleted = [NSMutableSet setWithSet:_deletedObjects];
        [deleted minusSet:_insertedObjects];
        changes = _DarlingChangeNotificationInfo(inserted, _updatedObjects, deleted, nil);
        if (conflicts == nil)
            success = NO;
        else if ([conflicts count] > 0) {
            if (error != NULL)
                *error = _DarlingMergeError(NSManagedObjectMergeError, conflicts);
            success = NO;
        }
        // settled conflicts with a lost object leave it to be written again
        NSMutableSet *rewritten = [NSMutableSet set];
        for (NSManagedObject *object in _updatedObjects) {
            NSAtomicStore *store = (NSAtomicStore *) [[object objectID] persistentStore];

            if ([store isKindOfClass:[NSAtomicStore class]] && ![inserted containsObject:object]
                    && ![_deletedObjects containsObject:object] && [store _versionForObjectID:[object objectID]] == 0)
                [rewritten addObject:object];
        }
        // what the atomic stores had of the objects written, to put back if the save fails, and the stores that wrote
        NSMutableArray *journal = [NSMutableArray array], *written = [NSMutableArray array];
        // SQLite stores last: each is all or nothing by itself, and an atomic store can be put back. Of two SQLite
        // stores the first stays written when the second refuses.
        NSMutableArray *stores = [NSMutableArray array];
        NSUInteger atomicStores = 0;
        for (NSPersistentStore *store in [_storeCoordinator persistentStores])
            if ([store isKindOfClass:[NSSQLitePersistentStore class]]) [stores addObject:store];
            else [stores insertObject:store atIndex:atomicStores++];
        if (success) for (NSAtomicStore *store in stores) {
            NSMutableSet *storeInserted = [NSMutableSet set], *storeUpdated = [NSMutableSet set], *storeDeleted = [NSMutableSet set];
            for (NSManagedObject *object in inserted) if ([[object objectID] persistentStore] == store) [storeInserted addObject:object];
            for (NSManagedObject *object in _updatedObjects) if ([[object objectID] persistentStore] == store) [storeUpdated addObject:object];
            for (NSManagedObject *object in _deletedObjects)
                if ([[object objectID] persistentStore] == store && ![_insertedObjects containsObject:object])
                    [storeDeleted addObject:object];
            // an atomic store keeps what it has of an object until that is written again
            if (![store isKindOfClass:[NSSQLitePersistentStore class]])
                for (NSManagedObject *object in referrers)
                    if ([[object objectID] persistentStore] == store && ![inserted containsObject:object]) {
                        [object _setUnused: NO]; // it is written: no fault any more
                        [storeUpdated addObject:object];
                    }
            for (NSManagedObject *object in rewritten)
                if ([[object objectID] persistentStore] == store) {
                    [storeUpdated removeObject:object];
                    [storeInserted addObject:object];
                }
            if (![storeInserted count] && ![storeUpdated count] && ![storeDeleted count] &&
                    !([store isKindOfClass:[NSSQLitePersistentStore class]] && [(NSSQLitePersistentStore *)store _hasUnsavedMetadata])) continue;
            if ([store isKindOfClass:[NSSQLitePersistentStore class]]) {
                success = [(NSSQLitePersistentStore *)store _commitInserted:storeInserted updated:storeUpdated deleted:storeDeleted error:error];
            } else @synchronized(store) {
                // readers on other queues wait while the nodes change
                NSMutableSet *touched = [NSMutableSet setWithSet:storeInserted];
                [touched unionSet:storeUpdated];
                [touched unionSet:storeDeleted];
                for (NSManagedObject *object in touched) {
                    NSManagedObjectID *objectID = [object objectID];
                    [journal addObject:[NSArray arrayWithObjects:store, objectID, [store _stateOfObjectID:objectID], nil]];
                }
                for (NSManagedObject *object in storeDeleted) {
                    NSAtomicStoreCacheNode *node = [store cacheNodeForObjectID:[object objectID]];
                    // one that another context removed is deleted already
                    if (node && [[store cacheNodes] containsObject:node]) [store willRemoveCacheNodes:[NSSet setWithObject:node]];
                }
                for (NSManagedObject *object in storeInserted) {
                    NSAtomicStoreCacheNode *node = [store newCacheNodeForManagedObject:object];
                    [store addCacheNodes:[NSSet setWithObject:node]];
                    [node release];
                }
                // Objects saved together may refer to each other, so the properties are set once
                // all their nodes exist.
                for (NSManagedObject *object in storeInserted)
                    [store updateCacheNode:[store cacheNodeForObjectID:[object objectID]] fromManagedObject:object];
                for (NSManagedObject *object in storeUpdated) if (![storeDeleted containsObject:object]) [store updateCacheNode:[store cacheNodeForObjectID:[object objectID]] fromManagedObject:object];
                success = [store save:error];
                if (success) [written addObject:store];
            }
            if (!success) break;
        }
        if (!success) {
            for (NSArray *entry in [journal reverseObjectEnumerator])
                @synchronized([entry objectAtIndex:0]) {
                    [[entry objectAtIndex:0] _restoreState:[entry objectAtIndex:2] ofObjectID:[entry objectAtIndex:1]];
                }
            // a store that wrote before another one refused writes what it had again
            for (NSAtomicStore *store in written)
                [store save:NULL];
        }
        if (success) {
            for (NSManagedObject *object in _registeredObjects) {
                if ([_deletedObjects containsObject:object]) continue;
                if ([inserted containsObject:object] || [_updatedObjects containsObject:object]) [object _didCommit];
                // the store no longer has what it pointed to: read again, or a later save would write it
                else if ([referrers containsObject:object]) [object _dropCommittedValues];
            }
            for (NSManagedObject *object in _deletedObjects) {
                // undoing the deletion registers the object again
                NSMapRemove(_objectIdToObject, [object objectID]);
                [_registeredObjects removeObject:object];
                [object _dropFetchedValues];
                if ([object _isRowFoundGone]) [object _detach];
            }
            [_state->deletedByMerge minusSet:_deletedObjects];
            [_insertedObjects removeAllObjects]; [_updatedObjects removeAllObjects]; [_deletedObjects removeAllObjects];
            _hasChanges = NO;
        }
    } @finally { [_storeCoordinator unlock]; }
    if (!success) return NO;
    [self _sendDidSave:changes];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSManagedObjectContextDidSaveNotification object:self userInfo:changes];
    return YES;
}

- (BOOL) commitEditing {
    NSUnimplementedMethod();
    return NO;
}

- (void) commitEditingWithDelegate: (id) delegate
                 didCommitSelector: (SEL) didCommitSelector
                       contextInfo: (void *) contextInfo
{
    NSUnimplementedMethod();
}

- (void) discardEditing {
    NSUnimplementedMethod();
}

- (void) objectDidBeginEditing: (id) editor {
    NSUnimplementedMethod();
}

- (void) objectDidEndEditing: (id) editor {
    NSUnimplementedMethod();
}

@end

@implementation NSQueryGenerationToken

+ (NSQueryGenerationToken *) currentQueryGenerationToken {
    static NSQueryGenerationToken *current;
    @synchronized (self) {
        if (current == nil)
            current = [[NSQueryGenerationToken alloc] init];
    }
    return current;
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (void) encodeWithCoder: (NSCoder *) coder {
}

- (id) initWithCoder: (NSCoder *) coder {
    [self release];
    return [[NSQueryGenerationToken currentQueryGenerationToken] retain];
}

@end
