/* Copyright (c) 2008 Dan Knapp

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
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
#import <Foundation/NSObject.h>
#import <CoreData/NSFetchRequest.h>

@class NSManagedObjectID, NSEntityDescription, NSManagedObjectContext,
        NSPropertyDescription, NSMutableDictionary, NSDictionary, NSError,
        NSArray, NSMutableSet, NSFetchRequest;

COREDATA_EXPORT NSString *const NSValidationKeyErrorKey;
COREDATA_EXPORT NSString *const NSValidationObjectErrorKey;
COREDATA_EXPORT NSString *const NSValidationPredicateErrorKey;
COREDATA_EXPORT NSString *const NSValidationValueErrorKey;

typedef NS_OPTIONS(NSUInteger, NSSnapshotEventType) {
    NSSnapshotEventUndoInsertion = 1 << 1,
    NSSnapshotEventUndoDeletion = 1 << 2,
    NSSnapshotEventUndoUpdate = 1 << 3,
    NSSnapshotEventRollback = 1 << 4,
    NSSnapshotEventRefresh = 1 << 5,
    NSSnapshotEventMergePolicy = 1 << 6,
};

@interface NSManagedObject : NSObject <NSFetchRequestResult> {
    NSManagedObjectID *_objectID;
    long long _storeVersion;
    NSManagedObjectContext *_context;
    BOOL _isInserted, _isUpdated, _isDeleted, _isFault;
    NSMutableArray *_droppedReferences;
    NSMutableDictionary *_eventValues; // what the persistent properties changed in this event held before
    NSUInteger _eventGeneration;       // the event _eventValues belongs to
    NSMutableDictionary *_nextEventValues; // changes made while that event is being reported
    NSSnapshotEventType _snapshotEvents; // to be told by -awakeFromSnapshotEvents:
    BOOL _wasSaved;
    BOOL _awaitsInsert; // made without a context: each insertObject: sends awakeFromInsert (macOS 26.7.3)
    NSDictionary *_committedValues;
    BOOL _asCreated;                    // those are still the ones read when the object was made
    NSMutableSet *_accessedRelationships; // and these have been read again since
    NSMutableDictionary *_changedValues;
    NSCountedSet *_openPairs; // relationships between willChange and didChange, once per open pair
    NSMutableDictionary *_primitiveBefore; // what one of them held before its first primitive set
    void *_observationInfo;
}

+ (NSEntityDescription *)entity;
+ (NSFetchRequest *)fetchRequest;
- (instancetype)initWithContext:(NSManagedObjectContext *)context;

- initWithEntity: (NSEntityDescription *) entity
        insertIntoManagedObjectContext: (NSManagedObjectContext *) context;

- (NSEntityDescription *) entity;
- (NSManagedObjectID *) objectID;
- self;

- (NSManagedObjectContext *) managedObjectContext;
- (BOOL) isInserted;
- (BOOL) isUpdated;
- (BOOL) isDeleted;
- (BOOL) isFault;
- (BOOL) hasFaultForRelationshipNamed: (NSString *) key;

- (void) awakeFromFetch;
- (void) awakeFromInsert;
- (void) awakeFromSnapshotEvents: (NSSnapshotEventType) flags;
- (void) prepareForDeletion;
+ (BOOL) contextShouldIgnoreUnmodeledPropertyChanges;
- (BOOL) hasChanges;
- (BOOL) hasPersistentChangedValues;
- (NSUInteger) faultingState;
- (NSDictionary *) changedValuesForCurrentEvent;
- (NSArray *) objectIDsForRelationshipNamed: (NSString *) key;
- (NSDictionary *) changedValues;
- (NSDictionary *) committedValuesForKeys: (NSArray *) keys;
- (void) dealloc;
- (void) didSave;
- (void) willTurnIntoFault;
- (void) didTurnIntoFault;
- (void) willSave;

- valueForKey: (NSString *) key;
- (void) setValue: value forKey: (NSString *) key;
- (NSMutableSet *) mutableSetValueForKey: (NSString *) key;
- primitiveValueForKey: (NSString *) key;
- (void) setPrimitiveValue: (id) value forKey: (NSString *) key;

- (BOOL) validateValue: (id *) value
                forKey: (NSString *) key
                 error: (NSError **) error;
- (BOOL) validateForDelete: (NSError **) error;
- (BOOL) validateForInsert: (NSError **) error;
- (BOOL) validateForUpdate: (NSError **) error;

+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key;
- (void) didAccessValueForKey: (NSString *) key;
- (void) willAccessValueForKey: (NSString *) key;

@end
