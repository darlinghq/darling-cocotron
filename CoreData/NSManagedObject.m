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
#import "NSEntityDescription-Private.h"
#import "NSManagedObject-Private.h"
#import "NSManagedObjectContext-Private.h"
#import "NSManagedObjectID-Private.h"
#import "NSManagedObjectMutableSet.h"
#import "NSManagedObjectSet.h"
#import "NSManagedObjectSetEnumerator.h"
#import "NSOrderedRelationship.h"
#import <CoreData/NSAtomicStoreCacheNode.h>
#import <CoreData/CoreDataErrors.h>
#import <Foundation/NSException.h>
#import <Foundation/NSPredicate.h>
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSFetchedPropertyDescription.h>
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import <CoreData/NSFetchRequest.h>
#import "NSManagedObjectModel-Private.h"
#import "NSSQLitePersistentStore.h"
#import <CoreData/NSRelationshipDescription.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSUndoManager.h>

// The pointer of an object to its context is weak: it may outlive the context, held by the context or not.
extern id objc_storeWeak(id *location, id value);
extern id objc_loadWeak(id *location);
extern id objc_loadWeakRetained(id *location);

NSString *const NSValidationKeyErrorKey = @"NSValidationErrorKey";
NSString *const NSValidationObjectErrorKey = @"NSValidationErrorObject";
NSString *const NSValidationPredicateErrorKey = @"NSValidationErrorPredicate";
NSString *const NSValidationValueErrorKey = @"NSValidationErrorValue";

// The text of the validation errors, in our own words like those of Foundation's NSCocoaErrorDescriptions.m. The property
// placeholder is left in the text, as macOS does.
static NSString *DarlingValidationDescription(NSInteger code) {
    switch (code) {
    case NSValidationMissingMandatoryPropertyError:
        return @"Nothing is entered for %{PROPERTY}@.";
    case NSValidationRelationshipLacksMinimumCountError:
        return @"%{PROPERTY}@ has fewer items than it needs.";
    case NSValidationRelationshipExceedsMaximumCountError:
        return @"%{PROPERTY}@ has more items than it may have.";
    case NSValidationRelationshipDeniedDeleteError:
        return @"This cannot be deleted while %{PROPERTY}@ still has items.";
    case NSValidationMultipleErrorsError:
        return @"There is more than one problem with the values.";
    default:
        return nil;
    }
}

// An error of a validation failure of one property: the key, the object and, when there is one, the
// offending value, as macOS puts them in the user info.
static NSError *DarlingValidationError(NSInteger code, NSManagedObject *object, NSString *key, id value) {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    NSString *description = DarlingValidationDescription(code);

    if (description != nil)
        [info setObject: description forKey: NSLocalizedDescriptionKey];
    [info setObject: object forKey: NSValidationObjectErrorKey];
    if (key != nil)
        [info setObject: key forKey: NSValidationKeyErrorKey];
    if (value != nil && value != [NSNull null])
        [info setObject: value forKey: NSValidationValueErrorKey];
    return [NSError errorWithDomain: NSCocoaErrorDomain code: code userInfo: info];
}

// One failure is returned as it is; several are collected under NSDetailedErrorsKey in an error of
// the "multiple errors" code (observed on both Macs, also for a validate<Key>:error: failure that
// comes together with a failed model check). A NULL error output asks the callers' loops to stop
// at the first failure, which they do themselves.
static BOOL DarlingReportErrors(NSArray *errors, NSError **error) {
    if ([errors count] == 0)
        return YES;
    if (error != NULL) {
        if ([errors count] == 1)
            *error = [errors objectAtIndex: 0];
        else
            *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                         code: NSValidationMultipleErrorsError
                                     userInfo: [NSDictionary dictionaryWithObjectsAndKeys:
                                                                     errors, NSDetailedErrorsKey,
                                                                     DarlingValidationDescription(NSValidationMultipleErrorsError),
                                                                     NSLocalizedDescriptionKey, nil]];
    }
    return NO;
}

// The checks the property description itself settles: a missing value for a non-optional property
// (attribute, to-one or to-many relationship) and the count limits of a to-many relationship.
// Returns nil when the value is acceptable. macOS does not check the class of an attribute value
// here: a string for a number attribute passes and stays a string (observed on both Macs).
static NSError *DarlingModelConstraintFailure(NSManagedObject *object, NSPropertyDescription *property, id value) {
    NSString *key = [property name];

    if ([property isKindOfClass: [NSAttributeDescription class]]) {
        if ((value == nil || value == [NSNull null]) && ![property isOptional])
            return DarlingValidationError(NSValidationMissingMandatoryPropertyError, object, key, nil);
        return nil;
    }

    if ([property isKindOfClass: [NSRelationshipDescription class]]) {
        NSRelationshipDescription *relationship = (NSRelationshipDescription *) property;

        if (![relationship isToMany])
            return (value == nil && ![relationship isOptional])
                    ? DarlingValidationError(NSValidationMissingMandatoryPropertyError, object, key, nil)
                    : nil;

        NSUInteger count = [value respondsToSelector: @selector(count)] ? [value count] : 0;

        // An optional relationship that is empty skips the limits; a non-optional one is checked,
        // and a missing set counts as empty (macOS gives the same results for min and max counts).
        if (count == 0 && [relationship isOptional])
            return nil;
        if (count < [relationship minCount])
            return DarlingValidationError(NSValidationRelationshipLacksMinimumCountError, object, key, value);
        if ([relationship maxCount] > 0 && count > [relationship maxCount])
            return DarlingValidationError(NSValidationRelationshipExceedsMaximumCountError, object, key, value);
    }
    return nil;
}

// The checks of the property description for a value: the model constraints (a missing mandatory value,
// the count limits), and otherwise the validation predicates of an attribute or relationship, each with the
// warning at the same index as its message. The predicates are evaluated with the value being validated as
// their subject (SELF; the related object of a to-one relationship, the set of a to-many one), which is how
// a predicate such as "length > 2" or "SELF MATCHES ..." reads; a nil value skips them. Every failing
// predicate is an error with the code NSManagedObjectValidationError, the warning as its text and the
// predicate under NSValidationPredicateErrorKey; several failures of one value are collected by the caller
// under the "multiple errors" code. The public headers and the documentation word the predicates as
// evaluated against the managed objects; this is what the Macs do. Evidence: black-box observation on macOS
// 26.7.3 and 10.14.4 (tier 2, x86_64 and i386, mac-probes p797): "SELF.length > 2" and
// "SELF MATCHES ..." on a string attribute, "SELF > 5" on a number, "SELF.@count >= 2" on a to-many
// relationship and a FALSEPREDICATE on a to-one relationship are applied to the value, a key-path predicate
// "k.length > 2" raises for an undefined key, a value failing two predicates gives a multiple-errors error
// (code 1560) with both, and nil passes. Test: coredata-validation-predicates.
static NSArray *DarlingBasicValidationFailures(NSManagedObject *object, NSPropertyDescription *property, id value) {
    NSError *failure = DarlingModelConstraintFailure(object, property, value);

    if (failure != nil)
        return [NSArray arrayWithObject: failure];
    if (value == nil)
        return [NSArray array];

    NSArray *predicates = [property validationPredicates];
    NSArray *warnings = [property validationWarnings];
    NSMutableArray *failures = [NSMutableArray array];

    for (NSUInteger index = 0; index < [predicates count]; index++) {
        NSPredicate *predicate = [predicates objectAtIndex: index];

        if (![predicate evaluateWithObject: value]) {
            NSError *base = DarlingValidationError(NSManagedObjectValidationError, object, [property name], value);
            NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary: [base userInfo]];

            [info setObject: predicate forKey: NSValidationPredicateErrorKey];
            [info setObject: [warnings objectAtIndex: index] forKey: NSLocalizedDescriptionKey];
            [failures addObject: [NSError errorWithDomain: NSCocoaErrorDomain code: NSManagedObjectValidationError userInfo: info]];
        }
    }
    return failures;
}

// validateForInsert: and validateForUpdate: validate every property through the object's own
// validateValue:forKey:error:, so overrides take part (macOS gives the same results for both).
static BOOL DarlingValidateAllProperties(NSManagedObject *object, NSError **error) {
    NSMutableArray *errors = [NSMutableArray array];
    NSDictionary *properties = [[object entity] propertiesByName];

    for (NSString *key in [[properties allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        // what a fetched property finds is not a value of the object
        if ([[properties objectForKey: key] isKindOfClass: [NSFetchedPropertyDescription class]])
            continue;
        id value = [object valueForKey: key];
        NSError *failure = nil;

        if (![object validateValue: &value forKey: key error: &failure]) {
            [errors addObject: failure != nil ? failure
                                              : DarlingValidationError(NSManagedObjectValidationError, object, key, value)];
            if (error == NULL)
                break;
        }
    }
    return DarlingReportErrors(errors, error);
}

@interface NSManagedObjectContext (DarlingSave)
- (BOOL) _isValidatingSave;
@end

struct _NSManagedObjectState {
    NSMutableArray *droppedReferences;
    NSMutableDictionary *eventValues; // what the persistent properties changed in this event held before
    NSUInteger eventGeneration;       // the event eventValues belongs to
    NSMutableDictionary *nextEventValues; // changes made while that event is being reported
    NSSnapshotEventType snapshotEvents; // to be told by -awakeFromSnapshotEvents:
    BOOL wasSaved;
    BOOL awaitsInsert; // made without a context: each insertObject: sends awakeFromInsert (macOS 26.7.3)
    NSCountedSet *openPairs; // relationships between willChange and didChange, once per open pair
    NSMutableDictionary *primitiveBefore; // what one of them held before its first primitive set
    BOOL asCreated;                        // the committed values are still the ones read when the object was made
    NSMutableSet *accessedRelationships;   // and these have been read again since
    BOOL asking;                           // the context is being asked about the missing row
    BOOL rowFoundGone;                     // emptied: no fetch lists it unless its store does
    BOOL hadContext;                       // it has one, or had one that was deallocated; NO after a reset
    BOOL everHadContext;                   // also after that
    NSMutableSet *unfiredSets;             // to-many keys whose set was given out but not used
    NSUInteger takingOldValue;             // key-value observing asks what an ordered relationship holds before a change
    NSMutableDictionary *openChanges;      // of modeled properties: key to a stack, see -_willChangeModeledKey:
    NSMutableDictionary *orderBefore;      // ordered relationships before their last change, for undo
    NSMutableDictionary *fetched;          // what the fetched properties found, until the object turns into a fault
};

@implementation NSManagedObject

+ (id) allocWithZone: (NSZone *) zone {
    NSManagedObject *instance = [super allocWithZone: zone];
    if (instance != nil && (instance->_state = calloc(1, sizeof(*instance->_state))) == NULL) {
        [instance release];
        return nil;
    }
    return instance;
}

+ (NSEntityDescription *)entity {
    return [NSManagedObjectModel _entityForManagedClass:self entityName:NULL];
}

+ (NSFetchRequest *)fetchRequest {
    NSString *name = nil;
    NSEntityDescription *entity = [NSManagedObjectModel _entityForManagedClass:self entityName:&name];
    // a name shared by several models is looked up in the model of the context that runs the request
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:name];
    if (entity)
        [request setEntity:entity];
    return request;
}

- (instancetype)initWithContext:(NSManagedObjectContext *)context {
    NSEntityDescription *match = nil;
    for (NSEntityDescription *entity in [[[context persistentStoreCoordinator] managedObjectModel] entities]) {
        if (NSClassFromString([entity managedObjectClassName]) == [self class]) {
            if (match) [NSException raise:NSInvalidArgumentException format:@"Multiple entities represent this managed class."];
            match = entity;
        }
    }
    if (!match) [NSException raise:NSInvalidArgumentException format:@"No entity represents this managed class in the context."];
    return [self initWithEntity:match insertIntoManagedObjectContext:context];
}

- init {
    NSLog(@"Error - can't initialize an NSManagedObject with -init");
    return nil;
}

- initWithObjectID: (NSManagedObjectID *) objectID
        managedObjectContext: (NSManagedObjectContext *) context
{
    NSEntityDescription *entity = [objectID entity];
    [entity _prepareAccessors];
    NSString *className = [entity managedObjectClassName];
    Class class = NSClassFromString(className);

    if (class == Nil) {
        NSLog(@"Unable to find class %@ specified by entity %@ in the runtime, "
              @"using NSManagedObject,objectID=%@",
              className, [entity name], objectID);

        class = [NSManagedObject class];
    }

    free(_state);
    [super dealloc];
    self = [class allocWithZone: NULL];

    _objectID = [objectID copy];
    [self _setContext: context];
    _committedValues = nil;
    _changedValues = [[NSMutableDictionary alloc] init];
    _isFault = ![objectID isTemporaryID]; // until the first use
    if (![objectID isTemporaryID]) {
        [self _readValuesAndVersion];
        // in a child context the values say themselves what of them is still to be read
        if ([context parentContext] == nil)
            _state->asCreated = YES;
    }
    return self;
}

- initWithEntity: (NSEntityDescription *) entity
        insertIntoManagedObjectContext: (NSManagedObjectContext *) context
{
    if (entity == nil)
        [NSException raise: NSInvalidArgumentException
                    format: @"No entity was given to initialize an object of class '%@'.", [self class]];

    NSManagedObjectID *objectID =
            [[[NSManagedObjectID alloc] initWithEntity: entity] autorelease];

    if ((self = [self initWithObjectID: objectID
                  managedObjectContext: context]) == nil)
        return nil;

    // before the defaults: an inserted object has no committed values to ask a parent context for
    _isInserted = context != nil;

    NSDictionary *attributes = [entity attributesByName];
    NSEnumerator *state = [attributes keyEnumerator];
    NSString *key;

    while ((key = [state nextObject]) != nil) {
        id object = [attributes objectForKey: key];
        id value = [object defaultValue];

        if (value != nil)
            [self setPrimitiveValue: value forKey: key];
    }

    [context insertObject: self];
    if (context != nil)
        [self awakeFromInsert];
    else
        _state->awaitsInsert = YES;

    return self;
}

- (void) _dropFetchedValues {
    NSMutableDictionary *fetched = _state->fetched;

    _state->fetched = nil; // first: what is released may lead back here
    [fetched release];
}

- (void) dealloc {
    _state->asCreated = NO; // the context may be gone
    _isFault = NO;
    [self didTurnIntoFault];
    objc_storeWeak((id *) &_context, nil);

    [_objectID release];
    [_changedValues release];
    [_state->openPairs release];
    [_state->primitiveBefore release];
    [_state->openChanges release];
    [_state->droppedReferences release];
    [_state->accessedRelationships release];
    [_state->unfiredSets release];
    [_state->orderBefore release];
    [self _dropEventValues];
    [self _dropFetchedValues];
    [_committedValues release];
    free(_state);
    [super dealloc];
}

- (NSUInteger) hash {
    return [_objectID hash];
}

- (BOOL) isEqual: otherX {
    if (![otherX isKindOfClass: [NSManagedObject class]])
        return NO;

    NSManagedObject *other = otherX;

    return [_objectID isEqual: other->_objectID];
}

- (NSEntityDescription *) entity {
    return [_objectID entity];
}

- (NSManagedObjectID *) objectID {
    return _objectID;
}

- self {
    return self;
}

- (NSManagedObjectContext *) managedObjectContext {
    return objc_loadWeak((id *) &_context); // nil once the context is deallocating
}

- (BOOL) isInserted {
    return _isInserted && ![self _isContextGone];
}

- (BOOL) isUpdated {
    return _isUpdated && ![self _isContextGone];
}

- (BOOL) isDeleted {
    return _isDeleted && ![self _isContextGone];
}

- (BOOL) isFault {
    return _isFault || (![_objectID isTemporaryID] && [self _isContextGone]);
}

// As on macOS 26.7.3: a fault answers YES for any key but a prefetched to-many, and a to-one stays a fault until its
// destination is used.
- (BOOL) hasFaultForRelationshipNamed: (NSString *) key {
    if (key != nil && _isFault
            && !([[self _relationshipNamed: key] isToMany] && [_state->accessedRelationships containsObject: key]
                 && ![_state->unfiredSets containsObject: key]))
        return YES;
    NSPropertyDescription *property = key != nil ? [[self entity] _propertyNamed: key] : nil;

    if (property == nil) {
        [self valueForUndefinedKey: key];
        return NO;
    }
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    if (relationship == nil)
        return NO;
    if ([[self _unreadRelationships] containsObject: key])
        return YES;
    if ([relationship isToMany])
        return [_state->unfiredSets containsObject: key];

    NSManagedObjectID *objectID = [self _primitiveIDsForKey: key];

    if (objectID == nil)
        return NO;
    NSManagedObject *destination = [_context objectRegisteredForID: objectID];

    return _context != nil && (destination == nil || [destination isFault]);
}

- (id) _usedIDsForKey: (NSString *) key {
    id ids = [self _primitiveIDsForKey: key];

    [_state->unfiredSets removeObject: key];
    return ids;
}

// For subclasses; sent when a fault has been filled from its store.
- (void) awakeFromFetch {
}

- (void) prepareForDeletion {
}

- (void) awakeFromSnapshotEvents: (NSSnapshotEventType) flags {
}

- (BOOL) _addSnapshotEvents: (NSSnapshotEventType) flags {
    BOOL first = _state->snapshotEvents == 0;

    _state->snapshotEvents |= flags;
    return first;
}

- (NSSnapshotEventType) _takeSnapshotEvents {
    NSSnapshotEventType flags = _state->snapshotEvents;

    _state->snapshotEvents = 0;
    // the steps on the relationships of an object that comes or goes are no update of their own
    if (flags & (NSSnapshotEventUndoInsertion | NSSnapshotEventUndoDeletion))
        flags &= ~(NSSnapshotEventType) NSSnapshotEventUndoUpdate;
    return flags;
}

+ (BOOL) contextShouldIgnoreUnmodeledPropertyChanges {
    return YES;
}

- (BOOL) hasChanges {
    return (_isInserted || _isUpdated || _isDeleted) && ![self _isContextGone];
}

// there is no transition between being a fault and not to report
- (NSUInteger) faultingState {
    return 0;
}

// Whether a changed value is what is stored: nil is NSNull, or an empty set for a to-many relationship.
static BOOL sameAsStored(id changed, id stored) {
    if (changed == stored || (stored != nil && [changed isEqual: stored]))
        return YES;
    return stored == nil && (changed == [NSNull null] || ([changed isKindOfClass: [NSSet class]] && [changed count] == 0));
}

- (BOOL) hasPersistentChangedValues {
    for (NSString *key in _changedValues) {
        NSPropertyDescription *property = [[self entity] _propertyNamed: key];

        if (property != nil && ![property isTransient]
                && !sameAsStored([_changedValues objectForKey: key], [[self _committedValues] objectForKey: key]))
            return YES;
    }
    return NO;
}

// Drops the values of past events. What was changed while an event was reported is the next one's.
- (void) _rollEventValues {
    NSUInteger generation = [_context _eventGeneration];

    if (_state->eventValues == nil || _state->eventGeneration == generation)
        return;
    [_state->eventValues release];
    _state->eventValues = nil;
    if (_state->eventGeneration + 1 == generation) {
        _state->eventValues = _state->nextEventValues;
        _state->eventGeneration = generation;
    } else
        [_state->nextEventValues release];
    _state->nextEventValues = nil;
}

- (void) _dropEventValues {
    [_state->eventValues release];
    [_state->nextEventValues release];
    _state->eventValues = _state->nextEventValues = nil;
}

- (NSDictionary *) changedValuesForCurrentEvent {
    NSMutableDictionary *changed = [NSMutableDictionary dictionary];

    [self _rollEventValues];
    for (NSString *key in _state->eventValues) {
        id old = [_state->eventValues objectForKey: key];
        id now = [self _primitiveIDsForKey: key];

        if (now == nil)
            now = [old isKindOfClass: [NSSet class]] ? (id) [NSSet set] : (id) [NSNull null];
        if (!sameAsStored(now, old == [NSNull null] ? nil : old))
            [changed setObject: old forKey: key];
    }
    return [self _objectValues: changed];
}

- (NSArray *) objectIDsForRelationshipNamed: (NSString *) key {
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    if (relationship == nil)
        [NSException raise: NSUndefinedKeyException
                    format: @"%@ has no relationship named %@.", [[self entity] name], key];
    id value = [self _primitiveIDsForKey: key];

    if ([relationship isToMany])
        return value != nil ? [value allObjects] : [NSArray array];
    return value != nil ? [NSArray arrayWithObject: value] : [NSArray array];
}

- (void) _wasInsertedInto: (NSManagedObjectContext *) context {
    if (!_state->awaitsInsert)
        return;
    [self _setContext: context];
    [self awakeFromInsert];
}

- (void) awakeFromInsert {
}

- (NSDictionary *) _changedIDs {
    return _changedValues;
}

// values with the managed objects in place of the IDs of relationships
- (NSDictionary *) _objectValues: (NSDictionary *) values {
    NSMutableDictionary *result = [NSMutableDictionary dictionaryWithDictionary: values];

    for (NSString *key in values) {
        id value = [values objectForKey: key];

        if (value == [NSNull null] || [self _relationshipNamed: key] == nil)
            continue;
        // without a context there are no objects to give for the IDs
        if ([self managedObjectContext] == nil)
            [result removeObjectForKey: key];
        else if ([value isKindOfClass: [DarlingOrderedMembers class]]) {
            NSMutableOrderedSet *objects = [NSMutableOrderedSet orderedSet];

            for (NSManagedObjectID *objectID in value)
                [objects addObject: [_context objectWithID: objectID]];
            [result setObject: objects forKey: key];
        } else if ([value isKindOfClass: [NSSet class]]) {
            NSMutableSet *objects = [NSMutableSet set];

            for (NSManagedObjectID *objectID in value)
                [objects addObject: [_context objectWithID: objectID]];
            [result setObject: objects forKey: key];
        } else
            [result setObject: [_context objectWithID: value] forKey: key];
    }
    return result;
}

- (NSRelationshipDescription *) _relationshipNamed: (NSString *) key {
    NSPropertyDescription *property = [[self entity] _propertyNamed: key];

    return [property isKindOfClass: [NSRelationshipDescription class]] ? (id) property : nil;
}

- (NSDictionary *) changedValues {
    return [self _objectValues: _changedValues];
}

- (NSDictionary *) _committedValues {
    NSManagedObjectContext *parent = [_context parentContext];

    if (parent != nil) {
        // A child context starts from the values its parent has for the object (including the
        // parent's unsaved changes); an object inserted in the child itself has none.
        if (_committedValues == nil && !_isInserted) {
            NSSet *unread = nil;
            NSDictionary *snapshot = [parent _snapshotForObjectID: [self objectID] unread: &unread];

            if (snapshot != nil) {
                NSMutableDictionary *values = [[NSMutableDictionary alloc] init];

                for (NSString *key in snapshot) {
                    id value = [snapshot objectForKey: key];

                    [values setObject: ([value isKindOfClass: [NSSet class]] ? [[value copy] autorelease] : value)
                               forKey: key];
                }
                _committedValues = values;
                // what the parent has not read is not taken from it before it is used here
                [_state->accessedRelationships release];
                _state->accessedRelationships = [[NSMutableSet alloc] initWithArray: [[[self entity] relationshipsByName] allKeys]];
                [_state->accessedRelationships minusSet: unread ?: [NSSet set]];
                _state->asCreated = [unread count] > 0;
                // a change held here needs the value it was made against
                for (NSString *key in unread)
                    if ([_changedValues objectForKey: key] != nil)
                        [self _readRelationship: key];
            }
        }
        return _committedValues;
    }
    if ([[self objectID] isTemporaryID])
        return nil;

    if (_committedValues == nil) {
        _committedValues = [[self _valuesInStore] retain];
    }
    return _committedValues;
}

// Read under the lock the store's saves write under: one on another queue rebuilds or changes the nodes meanwhile.
- (NSDictionary *) _valuesInStore {
    NSPersistentStore *store = [self _liveStore];

    if (store == nil)
        return [NSDictionary dictionary];
    @synchronized (store) {
        return [self _valuesOfCacheNode: [_context _cacheNodeForObjectID: _objectID]];
    }
}

// As one: a save in between would leave old values with the new version, and what it changed would be lost.
- (void) _readValuesAndVersion {
    // a child context asks its parent's queue for the values, which must not happen under the lock
    @synchronized ([_context parentContext] == nil ? [self _liveStore] : nil) {
        [self _committedValues];
        [self _readStoreVersion];
    }
}

// What a cache node holds of one property, in the form of the committed values; nil for nothing.
static id valueInCacheNode(NSAtomicStoreCacheNode *node, NSPropertyDescription *property) {
    id value = [[node propertyCache] objectForKey: [property name]];

    if ([property isKindOfClass: [NSAttributeDescription class]] || value == nil)
        return value;
    if (![property isKindOfClass: [NSRelationshipDescription class]])
        return nil;
    if (![(NSRelationshipDescription *) property isToMany])
        return [value objectID];
    NSMutableSet *ids = DarlingMembers([(NSRelationshipDescription *) property isOrdered]);

    for (NSAtomicStoreCacheNode *related in value)
        [ids addObject: [related objectID]];
    return ids;
}

- (NSDictionary *) _valuesOfCacheNode: (NSAtomicStoreCacheNode *) node {
    NSMutableDictionary *storedValues = [NSMutableDictionary dictionary];

    for (NSPropertyDescription *property in [[self entity] properties]) {
        id value = valueInCacheNode(node, property);

        if (value != nil)
            [storedValues setObject: value forKey: [property name]];
    }
    return storedValues;
}

// Every stored property, nil as NSNull: the form of the snapshots of a merge conflict.
- (NSDictionary *) _snapshotOfValues: (NSDictionary *) values {
    NSMutableDictionary *snapshot = [NSMutableDictionary dictionary];

    for (NSPropertyDescription *property in [[self entity] properties]) {
        if ([property isTransient] || !([property isKindOfClass: [NSAttributeDescription class]]
                                        || [property isKindOfClass: [NSRelationshipDescription class]]))
            continue;
        id value = [values objectForKey: [property name]];

        [snapshot setObject: (value ?: [NSNull null]) forKey: [property name]];
    }
    return snapshot;
}

// As on macOS, the values before this context's changes.
- (NSDictionary *) _objectSnapshot {
    return [self _snapshotOfValues: [self _committedValues]];
}

// Settles a conflict with the stored version: which of the values here stay pending changes against it.
- (void) _resolveWithMergeType: (NSMergePolicyType) type storedValues: (NSDictionary *) stored version: (long long) version {
    NSDictionary *committed = [self _committedValues];

    for (NSString *key in [self _snapshotOfValues: nil]) {
        id changed = [_changedValues objectForKey: key];
        id original = [committed objectForKey: key];
        BOOL relationship = [self _relationshipNamed: key] != nil;

        // relationships nothing here changed stay the store's, unless the row is to be written anew
        if (type == NSOverwriteMergePolicyType && changed == nil && (version == 0 || !relationship))
            [_changedValues setObject: (original ?: [NSNull null]) forKey: key];
        else if (type == NSMergeByPropertyStoreTrumpMergePolicyType && changed != nil) {
            id theirs = [stored objectForKey: key];

            if (theirs == [NSNull null])
                theirs = nil;
            if (!sameAsStored(theirs ?: (id) [NSNull null], original) && !sameAsStored(original ?: (id) [NSNull null], theirs))
                [_changedValues removeObjectForKey: key];
        }
    }
    if (version == 0) {
        // the row is gone: what was overwritten above is all there is to write
        [self _dropCommittedValues];
        _storeVersion = 0;
    } else {
        [self _reloadCommittedValuesDiscardingChanges: NO];
        _storeVersion = version;
    }
}

// 0, what a store answers for an object it lost, is kept for an object that is to be written again.
- (void) _readStoreVersion {
    NSPersistentStore *store = [self _liveStore];

    if ([store isKindOfClass: [NSAtomicStore class]])
        _storeVersion = [(NSAtomicStore *) store _versionForObjectID: _objectID] ?: -1;
}

- (BOOL) _isUnused {
    return _isFault;
}

- (void) _setUnused: (BOOL) unused {
    _isFault = unused;
    if (unused) { // its relationships are faults again
        [_state->accessedRelationships removeAllObjects];
        _state->asCreated = YES;
        [self _dropFetchedValues];
    }
}

// The store of the ID while the coordinator has it. A removed store may still be alive, so it is looked up.
- (NSPersistentStore *) _liveStore {
    NSArray *stores = [[_context _coordinator] persistentStores];
    NSPersistentStore *store = [_objectID persistentStore];

    if (stores == nil || [stores indexOfObjectIdenticalTo: store] == NSNotFound)
        return nil;
    return [[store identifier] isEqual: [_objectID storeIdentifier]] ? store : nil;
}

// DarlingVersionUnread also for an ID no live store numbers.
- (long long) _rowVersion {
    NSPersistentStore *store = [self _liveStore];

    return [store isKindOfClass: [NSAtomicStore class]] ? [(NSAtomicStore *) store _versionForObjectID: _objectID]
            : DarlingVersionUnread;
}

// Held here unsaved, or by a parent: one that has used or changed the object has it.
- (BOOL) _isHeldWithoutRow {
    if ([_context _isPendingObject: self])
        return YES;
    for (NSManagedObjectContext *parent = [_context parentContext]; parent != nil; parent = [parent parentContext]) {
        NSManagedObject *held = [parent objectRegisteredForID: _objectID];

        if (held != nil && !held->_isFault && !held->_isDeleted && !held->_state->rowFoundGone)
            return YES;
    }
    return NO;
}

- (BOOL) _isRowGone {
    return [self _rowVersion] == 0 && ![self _isHeldWithoutRow];
}

// NO when the row is gone. As on macOS a fault is otherwise read at its first use: what a refresh read may be
// behind the store by then.
- (BOOL) _readCurrentRow {
    long long version = [self _rowVersion];

    if (version == 0)
        return [self _isHeldWithoutRow];
    if (version != DarlingVersionUnread && version != _storeVersion && _committedValues != nil
            && [_context parentContext] == nil) {
        [_committedValues release];
        _committedValues = nil;
        _state->asCreated = NO;
        [self _readValuesAndVersion];
    }
    return YES;
}

- (void) _emptyAsGone {
    [_committedValues release];
    _committedValues = [[NSDictionary alloc] init]; // a removed cache node may still hold values
    _state->asCreated = NO;
    _state->rowFoundGone = YES;
    _isFault = NO;
}

// The first use of a fault: only now is its row looked for. NO when it is gone and the context refuses to delete the
// object; it then stays unused and the next use asks again.
- (BOOL) _tryUse: (NSPropertyDescription *) property {
    // what the app's method reads does not ask again, and a pending change is read without the row
    if (_context == nil || _state->asking || [_context _isReadingInternally]
            || (property != nil && [_changedValues objectForKey: [property name]] != nil))
        return YES;
    if ([self _readCurrentRow]) {
        if (_isFault) {
            _isFault = NO;
            if (!_isInserted)
                [_context _sendAwakeFromFetch: self];
        }
        return YES;
    }
    return [self _handleGone: property];
}

// The context is asked about a fault whose row is gone.
- (BOOL) _handleGone: (NSPropertyDescription *) property {
    BOOL handle = NO;

    if (_state->asking)
        return YES;
    _state->asking = YES;
    @try {
        handle = [_context shouldHandleInaccessibleFault: self forObjectID: _objectID triggeredByProperty: property];
    } @finally {
        _state->asking = NO;
    }
    if (!handle)
        return NO;
    [self _emptyAsGone];
    [_context _deleteGoneObject: self];
    return YES;
}

- (void) _raiseInaccessible {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject: [NSArray arrayWithObject: self]
                                                                  forKey: NSAffectedObjectsErrorKey];

    // macOS 26.7.3 adds it for an SQLite store, and not in a child context
    if ([_context parentContext] == nil && [[self _liveStore] isKindOfClass: [NSSQLitePersistentStore class]])
        [info setObject: [NSError errorWithDomain: NSCocoaErrorDomain code: NSManagedObjectReferentialIntegrityError
                                         userInfo: nil]
                 forKey: NSUnderlyingErrorKey];
    [[NSException exceptionWithName: @"NSObjectInaccessibleException"
                             reason: [NSString stringWithFormat: @"No stored data is left to load the object '%@' from", _objectID]
                           userInfo: info] raise];
}

- (void) _use: (NSString *) key {
    if (![self _tryUse: key != nil ? [[self entity] _propertyNamed: key] : nil])
        [self _raiseInaccessible];
}

// A deletion never asks about the object itself: one that is gone is emptied and deleted.
- (void) _useForDeletion {
    if (_isFault && ![self _readCurrentRow])
        [self _emptyAsGone];
    _isFault = NO;
}

- (BOOL) _isRowFoundGone {
    return _state->rowFoundGone;
}

// What an object the context no longer holds is left with (macOS 26.7.3): a fault without context or values.
- (void) _detach {
    [self _discardPendingValues];
    [_committedValues release];
    _committedValues = [[NSDictionary alloc] init];
    _state->asCreated = NO;
    [_state->accessedRelationships removeAllObjects];
    [self _setContext: nil];
    _isInserted = _isUpdated = _isDeleted = NO;
    _isFault = YES;
    [self _dropFetchedValues];
}

- (void) _setContext: (NSManagedObjectContext *) context {
    objc_storeWeak((id *) &_context, context);
    _state->hadContext = context != nil;
    _state->everHadContext |= context != nil;
}

// Not for an object that has since been inserted into another context.
- (void) _detachFromGoneContext: (NSManagedObjectContext *) context {
    if (_context != context)
        return;
    [self _detach];
    _state->hadContext = YES;
}

// Also while the context deallocates, when the pointer is still set but no new weak reference may be made to it.
- (BOOL) _isContextGone {
    if (!_state->hadContext)
        return NO;
    id context = objc_loadWeakRetained((id *) &_context);

    [context release];
    return context == nil;
}

// What an object without its context still has: the attributes stored in it since, and no relationships, not even an
// empty to-many (macOS 26).
- (id) _valueWithoutContextForKey: (NSString *) key {
    if ([self _relationshipNamed: key] != nil)
        return nil;
    id value = [_changedValues objectForKey: key];

    return value == [NSNull null] ? nil : value;
}

// As on macOS 26.7.3, what had a row cannot be written or faulted in once its context is gone; an unsaved
// object can.
- (void) _requireContext {
    if ([self _isContextGone] && ![_objectID isTemporaryID])
        [self _raiseInaccessible];
}

- (NSDictionary *) committedValuesForKeys: (NSArray *) keys {
    [self _requireContext];
    if ([_context parentContext] != nil)
        for (NSString *key in keys ?: [[[self entity] relationshipsByName] allKeys])
            [self _readRelationshipOnFirstUse: key];
    if (keys == nil)
        return [self _objectValues: [self _committedValues]];
    else {
        NSMutableDictionary *result = [NSMutableDictionary dictionary];

        for (NSString *key in keys) {
            id object = [[self _committedValues] objectForKey: key];

            if (object != nil) {
                [result setObject: object forKey: key];
            }
        }

        return [self _objectValues: result];
    }
}

- (void)_setInserted:(BOOL)inserted updated:(BOOL)updated deleted:(BOOL)deleted {
    _isInserted = inserted; _isUpdated = updated; _isDeleted = deleted;
    if (inserted || updated)
        _isFault = NO; // what the context changes is no fault
}

- (long long)_storeVersion { return _storeVersion; }

// An unsaved inserted object that is refreshed without merging: its values and its insertion go.
- (void)_discardInsertedValues {
    NSArray *keys = [[[self entity] propertiesByName] allKeys];
    for (NSString *key in keys) [self willChangeValueForKey:key];
    [self _dropEventValues];
    [_changedValues removeAllObjects];
    [self _forgetOpenPairs];
    _isInserted = _isUpdated = _isDeleted = NO;
    [self _dropFetchedValues];
    for (NSString *key in keys) [self didChangeValueForKey:key];
}

- (void)_mergeCommittedValues {
    [self _reloadCommittedValuesDiscardingChanges:NO];
}

// Reloads the committed values from the store's cache, optionally dropping the object's own
// changes (and its updated and deleted state) in the same observed step.
- (void)_reloadCommittedValuesDiscardingChanges:(BOOL)discard {
    if (discard)
        [self _dropEventValues];
    NSArray *keys = [[[self entity] propertiesByName] allKeys];
    BOOL unused = _isFault;

    _isFault = NO; // the notifications of a reload are no use of the object
    _state->rowFoundGone = NO;
    for (NSString *key in keys) [self willChangeValueForKey:key];
    if (discard) {
        [_changedValues removeAllObjects];
        _isUpdated = _isDeleted = NO;
    }
    [_committedValues release]; _committedValues = nil;
    _state->asCreated = NO;
    [self _forgetOpenPairs];
    [self _readValuesAndVersion];
    [self _dropFetchedValues];
    for (NSString *key in keys) [self didChangeValueForKey:key];
    _isFault = unused;
}

// A value that an undo set back to the committed one is no change any more.
- (void)_dropChangedValuesEqualToCommitted {
    NSDictionary *committed = [self _committedValues];

    for (NSString *key in [_changedValues allKeys]) {
        id changed = [_changedValues objectForKey:key];
        id stored = [committed objectForKey:key];

        if (sameAsStored(changed, stored))
            [_changedValues removeObjectForKey:key];
    }
}

// A saved deletion that is undone: the row is gone, so every value is to be written again.
- (void)_becomeNewAgain {
    _isFault = NO;
    for (NSString *key in [[self entity] relationshipsByName])
        [self _readRelationshipOnFirstUse: key];
    NSDictionary *committed = [self _committedValues];

    for (NSString *key in committed)
        if ([_changedValues objectForKey:key] == nil)
            [_changedValues setObject:[committed objectForKey:key] forKey:key];
    [_committedValues release];
    _committedValues = nil;
    _state->asCreated = NO;
}

- (void)_discardPendingValues {
    [self _dropEventValues];
    [_changedValues removeAllObjects];
    [self _forgetOpenPairs];
    _isInserted = _isUpdated = _isDeleted = NO;
}

- (NSMutableArray *) _droppedReferences {
    return _state->droppedReferences;
}

- (void) _setDroppedReferences: (NSMutableArray *) references {
    [references retain];
    [_state->droppedReferences release];
    _state->droppedReferences = references;
}

- (void) _dropCommittedValues {
    [_committedValues release];
    _committedValues = nil;
    _state->asCreated = NO;
}

- (BOOL) _wasSaved {
    return _state->wasSaved;
}

- (void)_didCommit {
    [self _dropEventValues];
    _state->wasSaved = YES;
    // A store may keep less of a decimal than the object holds (the SQLite one keeps what a double does); the saved
    // object keeps its digits until it is read again, as on macOS.
    NSMutableDictionary *decimals = [NSMutableDictionary dictionary];
    for (NSString *key in _changedValues) {
        id value = [_changedValues objectForKey:key];
        if ([value isKindOfClass:[NSDecimalNumber class]])
            [decimals setObject:value forKey:key];
    }
    [_changedValues removeAllObjects];
    [self _forgetOpenPairs];
    [_committedValues release];
    _committedValues = nil;
    _state->asCreated = NO;
    _isInserted = _isUpdated = NO; // first: an inserted object is not looked up
    _state->rowFoundGone = NO;
    [self _readValuesAndVersion];
    if ([decimals count] && _committedValues != nil) {
        NSMutableDictionary *values = [_committedValues mutableCopy];
        [values addEntriesFromDictionary:decimals];
        [_committedValues release];
        _committedValues = values;
    }
    _isFault = NO;
}

// An inserted object still says so in its -didSave, as on macOS 26.7.3.
- (void) _sendDidSaveInserted: (BOOL) inserted {
    if (inserted)
        _isInserted = YES;
    @try {
        [self didSave];
    } @finally {
        if (inserted)
            _isInserted = NO;
    }
}

- (void) didSave {
}

- (void) willTurnIntoFault {
    // do nothing per doc.s
}

- (void) didTurnIntoFault {
    // do nothing also?
}

- (void) willSave {
}

// The objects a fetched property's request finds, fetched at the first use and kept, or what was set in their place.
// QUIRK: an object that never had a context has an empty array, and a fetch that fails raises. Not documented.
// Evidence: black-box observation on macOS 26.7.3 and 27.3 (tier 2), where the array itself fetches, when it is first
// used. Test: tests/coredata-fetched-property.m
- (id) _fetchedValueForProperty: (NSFetchedPropertyDescription *) property {
    NSArray *result = [_state->fetched objectForKey: [property name]];

    if (result != nil)
        return (id) result == [NSNull null] ? nil : [[result retain] autorelease];
    if (_context == nil)
        return _state->everHadContext ? nil : [NSArray array];
    // the copy takes the variables and the entity of this context; the model's request stays as it is
    NSFetchRequest *request = [[[property fetchRequest] copy] autorelease];

    if (request == nil)
        return nil;
    if ([request predicate] != nil) {
        NSDictionary *variables = [NSDictionary dictionaryWithObjectsAndKeys:
                self, @"FETCH_SOURCE", property, @"FETCHED_PROPERTY", nil];

        [request setPredicate: [[request predicate] predicateWithSubstitutionVariables: variables]];
    }
    NSError *error = nil;
    NSArray *found = [_context executeFetchRequest: request error: &error];

    if (found == nil)
        [NSException raise: NSObjectInaccessibleException
                    format: @"The fetched property %@.%@ could not be fetched: %@", [[self entity] name], [property name],
                            [error localizedDescription]];
    result = [NSArray arrayWithArray: found];
    [self _setFetchedValue: result forKey: [property name]];
    return result;
}

// Kept as what was fetched is: nothing of it is saved, and a refresh drops it.
- (void) _setFetchedValue: (id) value forKey: (NSString *) key {
    if (_state->fetched == nil)
        _state->fetched = [[NSMutableDictionary alloc] init];
    [_state->fetched setObject: value ?: [NSNull null] forKey: key];
}

// The stored value of a modeled property, as key-value coding and the generated accessors reach it.
- (id) _valueForProperty: (NSPropertyDescription *) property {
    NSString *propertyName = [property name];

    if ([self _isContextGone]) // willAccess would raise
        return [self _valueWithoutContextForKey: propertyName];

    if ([property isKindOfClass: [NSAttributeDescription class]]) {
        [self willAccessValueForKey: propertyName];

        id result = [self primitiveValueForKey: propertyName];

        [self didAccessValueForKey: propertyName];

        return result;
    } else if ([property isKindOfClass: [NSRelationshipDescription class]]) {
        NSRelationshipDescription *relationship =
                (NSRelationshipDescription *) property;

        [self willAccessValueForKey: propertyName];

        id result = [self _primitiveIDsForKey: propertyName];

        if ([relationship isToMany] && [relationship isOrdered]) {
            NSManagedObjectOrderedSet *view = [[[NSManagedObjectOrderedSet alloc] initWithObject: self
                                                        key: propertyName primitive: NO] autorelease];
            // what observers keep as the old value must not follow the change
            result = _state->takingOldValue ? (id) [NSOrderedSet orderedSetWithArray: [view array]] : (id) view;
            [self didAccessValueForKey: propertyName];
            return result;
        }
        if ([relationship isToMany] && !result)
            result = [NSSet set];
        if (result != nil) {
            if ([relationship isToMany])
                result = [[[NSManagedObjectSet alloc]
                        initWithManagedObjectContext: _context
                                                 set: result
                                             unfired: _state->unfiredSets
                                                 key: propertyName] autorelease];
            else
                result = [_context objectWithID: result];
        }

        [self didAccessValueForKey: propertyName];

        return result;
    } else if ([property isKindOfClass: [NSFetchedPropertyDescription class]]) {
        [self willAccessValueForKey: propertyName];

        id result = [self _fetchedValueForProperty: (NSFetchedPropertyDescription *) property];

        [self didAccessValueForKey: propertyName];

        return result;
    }

    return [super valueForKey: propertyName];
}

// All sides of a relationship change are one undo step, also with a manager that has no open group. Returns the manager
// whose group the caller ends, or nil.
static NSUndoManager *openOwnUndoGroup(NSManagedObjectContext *context) {
    NSUndoManager *manager = [context undoManager];

    if ([manager groupingLevel] != 0 || [manager groupsByEvent] || ![manager isUndoRegistrationEnabled])
        return nil;
    [manager beginUndoGrouping];
    return manager;
}

// Makes the other side of relationship follow a change of this object's IDs.
// Returns an object of the other side that is gone and whose context refused it, for the caller to raise once the
// rest of the change is made.
- (NSManagedObject *) _changeInverseOf: (NSRelationshipDescription *) relationship from: (NSSet *) oldIDs
                                    to: (NSSet *) newIDs {
    NSRelationshipDescription *inverse = [relationship inverseRelationship];
    NSString *propertyName = [relationship name];

    NSManagedObject *refused = nil;

    if (inverse == nil || _context == nil) // without a context there is no other side
        return nil;
    NSString *inverseName = [inverse name];
    // only the members that came or went: the others stay as they are and hear nothing
    NSMutableSet *changedIDs = [NSMutableSet setWithSet:oldIDs], *addedIDs = [NSMutableSet setWithSet:newIDs];
    [changedIDs minusSet:newIDs];
    [addedIDs minusSet:oldIDs];
    [changedIDs unionSet:addedIDs];
    for (NSManagedObjectID *targetID in changedIDs) {
        BOOL added = [newIDs containsObject:targetID];
        NSManagedObject *target = [_context objectWithID:targetID];
        // a fault's side is compared as the store has it now, which is not yet a use of it
        BOOL gone = target->_isFault && ![target _readCurrentRow];
        // a deletion never asks about the other side: what is gone there stays as it is
        if (gone && [_context _isDeleting: self])
            continue;
        id oldInverse = [target _primitiveIDsForKey:inverseName];
        // An object whose side stays as it is is not touched: setting the same value changes this one only.
        if ([inverse isToMany] ? [oldInverse containsObject:[self objectID]] == added
                               : (oldInverse == [self objectID]) == added)
            continue;
        if (gone) {
            if (![target _handleGone: inverse]) {
                refused = target;
                continue;
            }
            oldInverse = [target _primitiveIDsForKey:inverseName];
        }
        target->_isFault = NO;
        if (added && ![inverse isToMany] && oldInverse && oldInverse != [self objectID]) {
            NSManagedObject *oldOwner = [_context objectWithID:oldInverse];
            if (oldOwner->_isFault && ![oldOwner _tryUse: relationship])
                refused = oldOwner;
            else {
                id oldOwnerValue = [oldOwner _primitiveIDsForKey:propertyName];
                if ([relationship isToMany]) {
                    NSMutableSet *remaining = [[oldOwnerValue ?: DarlingMembers([relationship isOrdered]) mutableCopy] autorelease];
                    [remaining removeObject:targetID];
                    [oldOwner _changeRelationship:relationship from:oldOwnerValue to:remaining];
                } else {
                    [oldOwner willChangeValueForKey:propertyName];
                    [oldOwner _setPrimitiveIDs:nil forKey:propertyName];
                    [oldOwner didChangeValueForKey:propertyName];
                }
            }
        }
        if ([inverse isToMany]) {
            NSMutableSet *set = [[oldInverse ?: DarlingMembers([inverse isOrdered]) mutableCopy] autorelease];
            if (added) [set addObject:[self objectID]]; else [set removeObject:[self objectID]];
            [target _changeRelationship:inverse from:oldInverse to:set];
        } else {
            [target willChangeValueForKey:inverseName];
            if (added || oldInverse == [self objectID])
                [target _setPrimitiveIDs:(added ? [self objectID] : nil) forKey:inverseName];
            [target didChangeValueForKey:inverseName];
        }
    }
    return refused;
}

// Gives a to-many relationship new members; an ordered one tells observers where its one member came or went.
- (void) _changeRelationship: (NSRelationshipDescription *) relationship from: (NSSet *) old to: (NSSet *) new {
    NSString *key = [relationship name];
    NSIndexSet *indexes = nil;
    NSKeyValueChange kind = NSKeyValueChangeInsertion;

    if ([relationship isOrdered] && [new count] == [old count] + 1)
        indexes = [NSIndexSet indexSetWithIndex: [old count]];
    else if ([relationship isOrdered] && [new count] + 1 == [old count]) {
        NSUInteger index = 0;

        for (id member in old) {
            if (![new containsObject: member])
                break;
            index++;
        }
        kind = NSKeyValueChangeRemoval;
        indexes = [NSIndexSet indexSetWithIndex: index];
    }
    if (indexes != nil)
        [self willChange: kind valuesAtIndexes: indexes forKey: key];
    else
        [self willChangeValueForKey: key];
    [self _setPrimitiveIDs: new forKey: key];
    if (indexes != nil)
        [self didChange: kind valuesAtIndexes: indexes forKey: key];
    else
        [self didChangeValueForKey: key];
}

// A change made through the value or a generated accessor of an ordered relationship.
- (void) _setOrderedObjects: (NSArray *) objects forKey: (NSString *) key kind: (NSKeyValueChange) kind
                    indexes: (NSIndexSet *) indexes {
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    [self _requireContext];
    if (_isFault)
        [self _use: key];
    NSMutableSet *newIDs = DarlingMembers(YES);
    for (NSManagedObject *target in objects)
        [newIDs addObject: [self _IDOfRelated: target by: relationship]];
    NSSet *oldIDs = [[[self _primitiveIDsForKey: key] ?: newIDs copy] autorelease];
    if ([self _primitiveIDsForKey: key] == nil)
        oldIDs = DarlingMembers(YES);
    NSUndoManager *ownGroup = openOwnUndoGroup(_context);
    if (kind != 0)
        [self willChange: kind valuesAtIndexes: indexes forKey: key];
    else
        [self willChangeValueForKey: key];
    [self _setPrimitiveIDs: newIDs forKey: key];
    if (kind != 0)
        [self didChange: kind valuesAtIndexes: indexes forKey: key];
    else
        [self didChangeValueForKey: key];
    NSManagedObject *refused = [self _changeInverseOf: relationship from: oldIDs to: newIDs];
    [ownGroup endUndoGrouping];
    [refused _raiseInaccessible];
}

- (NSSet *) _takeOrderBefore: (NSString *) key {
    NSSet *before = [[[_state->orderBefore objectForKey: key] retain] autorelease];

    [_state->orderBefore removeObjectForKey: key];
    return before;
}

static NSSet *relatedIDs(id value) {
    if (value == nil)
        return [NSSet set];
    return [value isKindOfClass: [NSSet class]] ? [[value copy] autorelease] : [NSSet setWithObject: value];
}

// A custom accessor sets the primitive value between willChange and didChange: the inverse follows at didChange
// (macOS 26.7.3), from what the relationship held before the first such set.
- (void) _relationshipWillChange: (NSString *) key {
    if ([[self _relationshipNamed: key] inverseRelationship] == nil)
        return;
    if (_state->openPairs == nil) {
        _state->openPairs = [[NSCountedSet alloc] init];
        _state->primitiveBefore = [[NSMutableDictionary alloc] init];
    }
    [_state->openPairs addObject: key];
}

// Taken out before observers hear of the change, as they may change the relationship again.
- (id) _takePrimitiveCapture: (NSString *) key {
    id before = [[[_state->primitiveBefore objectForKey: key] retain] autorelease];

    [_state->primitiveBefore removeObjectForKey: key];
    [_state->openPairs removeObject: key]; // nothing to remove after a did without a will
    return before;
}

// for when the values the open pairs are about go away
- (void) _forgetOpenPairs {
    [_state->openPairs removeAllObjects];
    [_state->primitiveBefore removeAllObjects];
    [_state->openChanges removeAllObjects];
}

// The context learns of the changes of the modeled properties from the -willChange... and -didChange... methods: there
// is no observer of each object. As with key-value observing a change counts when its -willChange... was sent: the
// stack of a key holds one entry for each that is open, the value from before it when the context's undo will record it
// (an ordered relationship keeps that itself).
static NSString *const DarlingValueNotRead = @"DarlingValueNotRead";

- (void) _willChangeModeledKey: (NSString *) key {
    NSPropertyDescription *property = [[self entity] _propertyNamed: key];

    // no value of a fetched property is saved or undone, and reading it would fetch
    if (property == nil || _context == nil || [property isKindOfClass: [NSFetchedPropertyDescription class]])
        return;
    id value = DarlingValueNotRead;
    BOOL toMany = [property isKindOfClass: [NSRelationshipDescription class]]
            && [(NSRelationshipDescription *) property isToMany];

    if ([_context _wantsValuesBeforeChanges] && !(toMany && [(NSRelationshipDescription *) property isOrdered])) {
        value = [self valueForKey: key];
        if (toMany) // the set the value gives follows the change
            value = value != nil ? [NSSet setWithSet: value] : [NSSet set];
    }
    if (_state->openChanges == nil)
        _state->openChanges = [[NSMutableDictionary alloc] init];
    NSMutableArray *values = [_state->openChanges objectForKey: key];

    if (values == nil) {
        values = [NSMutableArray array];
        [_state->openChanges setObject: values forKey: key];
    }
    [values addObject: value ?: [NSNull null]];
}

- (void) _didChangeModeledKey: (NSString *) key {
    NSMutableArray *values = [_state->openChanges objectForKey: key];

    if ([values count] == 0)
        return;
    id old = [[[values lastObject] retain] autorelease];

    [values removeLastObject];
    [_context _object: self didChangeProperty: [[self entity] _propertyNamed: key]
                 from: old != DarlingValueNotRead ? old : nil];
}

- (NSManagedObject *) _applyPrimitiveCapture: (id) before forKey: (NSString *) key {
    if (before == nil)
        return nil;
    return [self _changeInverseOf: [self _relationshipNamed: key]
                             from: before
                               to: relatedIDs([self _primitiveIDsForKey: key])];
}

- (void) willChangeValueForKey: (NSString *) key {
    if (_isFault)
        [self _use: key];
    [self _relationshipWillChange: key];
    _state->takingOldValue++;
    [self _willChangeModeledKey: key];
    [super willChangeValueForKey: key];
    _state->takingOldValue--;
}

- (void) willChange: (NSKeyValueChange) kind valuesAtIndexes: (NSIndexSet *) indexes forKey: (NSString *) key {
    if (_isFault)
        [self _use: key];
    [self _relationshipWillChange: key];
    _state->takingOldValue++;
    [self _willChangeModeledKey: key];
    [super willChange: kind valuesAtIndexes: indexes forKey: key];
    _state->takingOldValue--;
}

- (void) didChange: (NSKeyValueChange) kind valuesAtIndexes: (NSIndexSet *) indexes forKey: (NSString *) key {
    NSUndoManager *ownGroup = [self _undoGroupForPrimitiveChange: key];
    id before = [self _takePrimitiveCapture: key];

    [self _didChangeModeledKey: key];
    [super didChange: kind valuesAtIndexes: indexes forKey: key];
    NSManagedObject *refused = [self _applyPrimitiveCapture: before forKey: key];
    [ownGroup endUndoGrouping];
    [refused _raiseInaccessible];
}

- (NSUndoManager *) _undoGroupForPrimitiveChange: (NSString *) key {
    return [_state->primitiveBefore objectForKey: key] != nil ? openOwnUndoGroup(_context) : nil;
}

- (void) didChangeValueForKey: (NSString *) key {
    NSUndoManager *ownGroup = [self _undoGroupForPrimitiveChange: key];
    id before = [self _takePrimitiveCapture: key];

    if (![[self class] contextShouldIgnoreUnmodeledPropertyChanges] && [[self entity] _propertyNamed: key] == nil)
        [_context _noteUnmodeledChange: self];
    [self _didChangeModeledKey: key];
    [super didChangeValueForKey: key];
    NSManagedObject *refused = [self _applyPrimitiveCapture: before forKey: key];
    [ownGroup endUndoGrouping];
    [refused _raiseInaccessible];
}

- (void) willChangeValueForKey: (NSString *) key
               withSetMutation: (NSKeyValueSetMutationKind) kind
                  usingObjects: (NSSet *) objects {
    if (_isFault)
        [self _use: key];
    [self _relationshipWillChange: key];
    [self _willChangeModeledKey: key];
    [super willChangeValueForKey: key withSetMutation: kind usingObjects: objects];
}

- (void) didChangeValueForKey: (NSString *) key
              withSetMutation: (NSKeyValueSetMutationKind) kind
                 usingObjects: (NSSet *) objects {
    NSUndoManager *ownGroup = [self _undoGroupForPrimitiveChange: key];
    id before = [self _takePrimitiveCapture: key];

    if (![[self class] contextShouldIgnoreUnmodeledPropertyChanges] && [[self entity] _propertyNamed: key] == nil)
        [_context _noteUnmodeledChange: self];
    [self _didChangeModeledKey: key];
    [super didChangeValueForKey: key withSetMutation: kind usingObjects: objects];
    NSManagedObject *refused = [self _applyPrimitiveCapture: before forKey: key];
    [ownGroup endUndoGrouping];
    [refused _raiseInaccessible];
}

- valueForKey: (NSString *) key {
    if (!key)
        return [self valueForUndefinedKey: nil];

    NSPropertyDescription *property = [[self entity] _propertyForKey: key];

    if (![property isKindOfClass: [NSAttributeDescription class]] &&
        ![property isKindOfClass: [NSRelationshipDescription class]] &&
        ![property isKindOfClass: [NSFetchedPropertyDescription class]])
        return [super valueForKey: key];
    NSString *classKey = [[self entity] _classGetterKeyForProperty: property ofClass: [self class]];
    return classKey != nil ? [super valueForKey: classKey] : [self _valueForProperty: property];
}

- (void) _setValue: value forProperty: (NSPropertyDescription *) property {
    NSString *propertyName = [property name];

    [self _requireContext];
    if ([self _isContextGone])
        _isFault = NO;

    if (_isFault)
        [self _use: propertyName];

    if ([property isKindOfClass: [NSAttributeDescription class]]) {
        // macOS refuses another class here for every attribute type; only UUID is checked so far
        if ([(NSAttributeDescription *) property attributeType] == NSUUIDAttributeType) {
            if (value == [NSNull null])
                value = nil;
            if (value != nil && ![value isKindOfClass: [NSUUID class]])
                [NSException raise: NSInvalidArgumentException
                            format: @"the attribute %@ takes an NSUUID, not the %@ %@",
                                    propertyName, [value class], value];
        }
        [self willChangeValueForKey: propertyName];
        [self setPrimitiveValue: value forKey: propertyName];
        [self didChangeValueForKey: propertyName];
        return;
    } else if ([property isKindOfClass: [NSRelationshipDescription class]]) {
        NSRelationshipDescription *relationship = (NSRelationshipDescription *)property;
        BOOL ordered = [relationship isToMany] && [relationship isOrdered];
        NSMutableSet *newIDs = DarlingMembers(ordered);
        NSSet *newObjects = [relationship isToMany] ? value : (value ? [NSSet setWithObject:value] : [NSSet set]);
        for (NSManagedObject *target in newObjects)
            [newIDs addObject:[self _IDOfRelated:target by:relationship]];
        id previous = [self _primitiveIDsForKey:propertyName];
        NSSet *oldIDs = [relationship isToMany] ? (previous ?: [NSSet set]) : (previous ? [NSSet setWithObject:previous] : [NSSet set]);
        oldIDs = [[oldIDs copy] autorelease];
        NSUndoManager *ownGroup = openOwnUndoGroup(_context);
        [self willChangeValueForKey:propertyName];
        [self _setPrimitiveIDs:([relationship isToMany] ? (id)newIDs : [newIDs anyObject]) forKey:propertyName];
        [self didChangeValueForKey:propertyName];
        NSManagedObject *refused = [self _changeInverseOf: relationship from: oldIDs to: newIDs];
        [ownGroup endUndoGrouping];
        [refused _raiseInaccessible];
        return;
    } else if ([property isKindOfClass: [NSFetchedPropertyDescription class]]) {
        // QUIRK: taken and kept until the object is refreshed; the object counts as updated, without a changed value.
        // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
        // Test: tests/coredata-fetched-property.m
        [self willChangeValueForKey: propertyName];
        [self _setFetchedValue: value forKey: propertyName];
        [_context _noteUnmodeledChange: self];
        [self didChangeValueForKey: propertyName];
        return;
    }

    [super setValue: value forKey: propertyName];
}

- (void) setValue: value forKey: (NSString *) key {
    NSPropertyDescription *property = [[self entity] _propertyForKey: key];

    if (![property isKindOfClass: [NSAttributeDescription class]] &&
        ![property isKindOfClass: [NSRelationshipDescription class]] &&
        ![property isKindOfClass: [NSFetchedPropertyDescription class]]) {
        [super setValue: value forKey: key];
        return;
    }
    [self _requireContext];
    if ([property isKindOfClass: [NSRelationshipDescription class]])
        [self _requireOrderedSet: value for: (NSRelationshipDescription *) property];
    NSString *classKey = [[self entity] _classSetterKeyForProperty: property ofClass: [self class]];
    if (classKey != nil)
        [super setValue: value forKey: classKey];
    else
        [self _setValue: value forProperty: property];
}

// As on macOS an ordered relationship takes an ordered set; anything empty will do too.
- (void) _requireOrderedSet: (id) value for: (NSRelationshipDescription *) relationship {
    if ([relationship isToMany] && [relationship isOrdered] && value != nil && ![value isKindOfClass: [NSOrderedSet class]]
            && !([value isKindOfClass: [NSSet class]] && [value count] == 0))
        [NSException raise: NSInvalidArgumentException
                    format: @"Unacceptable type of value for ordered to-many relationship %@: an NSOrderedSet, not %@",
                            [relationship name], [value class]];
}

- (NSMutableOrderedSet *) mutableOrderedSetValueForKey: (NSString *) key {
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    if (relationship == nil)
        return [super mutableOrderedSetValueForKey: key];
    if (![relationship isToMany] || ![relationship isOrdered])
        [NSException raise: NSInvalidArgumentException
                    format: @"NSManagedObjects of entity '%@' do not support -mutableOrderedSetValueForKey: for '%@'",
                            [[self entity] name], key];
    return [[[NSManagedObjectOrderedSet alloc] initWithObject: self key: key primitive: NO] autorelease];
}

- (NSMutableArray *) mutableArrayValueForKey: (NSString *) key {
    if ([[self _relationshipNamed: key] isToMany])
        [NSException raise: NSInvalidArgumentException
                    format: @"NSManagedObjects of entity '%@' do not support -mutableArrayValueForKey: for '%@'",
                            [[self entity] name], key];
    return [super mutableArrayValueForKey: key];
}

- (NSMutableSet *) mutableSetValueForKey: (NSString *) key {
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    if ([relationship isToMany] && [relationship isOrdered])
        [NSException raise: NSInvalidArgumentException
                    format: @"NSManagedObjects of entity '%@' do not support -mutableSetValueForKey: for '%@'",
                            [[self entity] name], key];
    return [[[NSManagedObjectMutableSet alloc] initWithManagedObject: self
                                                                 key: key]
            autorelease];
}

- primitiveValueForKey: (NSString *) key {
    if ([self _isContextGone])
        return [self _valueWithoutContextForKey: key];
    if (_isFault)
        [self _use: key];
    NSPropertyDescription *property = [[self entity] _propertyNamed: key];

    if ([property isKindOfClass: [NSFetchedPropertyDescription class]])
        return [self _fetchedValueForProperty: (NSFetchedPropertyDescription *) property];
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    if ([relationship isToMany] && [relationship isOrdered])
        return [[[NSManagedObjectOrderedSet alloc] initWithObject: self key: key primitive: YES] autorelease];
    if ([relationship isToMany])
        return [[[NSManagedObjectPrimitiveSet alloc] initWithManagedObject: self key: key] autorelease];

    id result = [self _primitiveIDsForKey: key];

    return relationship != nil && result != nil ? [_context objectWithID: result] : result;
}

// A relationship is a fault until first used, as on macOS: what another context saved between the making of the object
// and that use is seen. The row version stays the older one, so a save still finds the conflict.
- (void) _readRelationshipOnFirstUse: (NSString *) key {
    if ([_changedValues objectForKey: key] != nil || [self _relationshipNamed: key] == nil)
        return;
    [self _committedValues]; // in a child context this is what tells the unread relationships
    if (_state->asCreated && ![_state->accessedRelationships containsObject: key])
        [self _readRelationship: key];
}

// Takes the relationship from where the values of the object come from, the store or the parent context.
- (void) _readRelationship: (NSString *) key {
    if (_state->accessedRelationships == nil)
        _state->accessedRelationships = [[NSMutableSet alloc] init];
    [_state->accessedRelationships addObject: key];
    if ([[self _relationshipNamed: key] isToMany]) {
        if (_state->unfiredSets == nil)
            _state->unfiredSets = [[NSMutableSet alloc] init];
        [_state->unfiredSets addObject: key]; // reading the IDs is no use of the set
    }
    NSManagedObjectContext *parent = [_context parentContext];
    id value = nil;

    if (parent != nil)
        value = [parent _relatedIDsForKey: key ofObjectID: _objectID];
    else
        @synchronized ([self _liveStore]) {
            NSAtomicStoreCacheNode *node = [self _liveStore] != nil ? [_context _cacheNodeForObjectID: _objectID] : nil;

            // a deleted row leaves what was read
            if (node == nil)
                return;
            value = valueInCacheNode(node, [self _relationshipNamed: key]);
        }
    NSMutableDictionary *values = [_committedValues mutableCopy];

    [values setValue: value forKey: key];
    [_committedValues autorelease];
    _committedValues = values;
}

- (NSSet *) _unreadRelationships {
    if (!_state->asCreated)
        return nil;
    NSMutableSet *unread = [NSMutableSet setWithArray: [[[self entity] relationshipsByName] allKeys]];

    [unread minusSet: _state->accessedRelationships ?: [NSSet set]];
    [unread minusSet: [NSSet setWithArray: [_changedValues allKeys]]];
    return unread;
}

- (id) _primitiveIDsForKey: (NSString *) key {
    [self _readRelationshipOnFirstUse: key];
    id result = [_changedValues objectForKey: key];

    if (result == nil)
        result = [[self _committedValues] objectForKey: key];

    return result == [NSNull null] ? nil : result;
}

// Stores what stands for value: no inverse is kept and no observer told, as documented.
- (void) setPrimitiveValue: value forKey: (NSString *) key {
    NSRelationshipDescription *relationship = [self _relationshipNamed: key];

    if ([[[self entity] _propertyNamed: key] isKindOfClass: [NSFetchedPropertyDescription class]]) {
        if (_isFault)
            [self _use: key];
        [self _setFetchedValue: value forKey: key];
        return;
    }
    // also for nil: the pair around it takes the object out of the inverse
    if ([_state->openPairs countForObject: key] > 0 && [_state->primitiveBefore objectForKey: key] == nil)
        [_state->primitiveBefore setObject: relatedIDs([self _primitiveIDsForKey: key]) forKey: key];
    if (relationship != nil && value != nil) {
        if ([relationship isToMany]) {
            [self _requireOrderedSet: value for: relationship];
            NSMutableSet *ids = DarlingMembers([relationship isOrdered]);

            for (id object in value)
                [ids addObject: [self _IDOfRelated: object by: relationship]];
            value = ids;
        } else
            value = [self _IDOfRelated: value by: relationship];
    }
    [self _setPrimitiveIDs: value forKey: key];
}

// An object of another context, or of none, would leave an ID this context cannot resolve.
- (NSManagedObjectID *) _IDOfRelated: (id) object by: (NSRelationshipDescription *) relationship {
    if (![object isKindOfClass: [NSManagedObject class]] || [object managedObjectContext] != _context)
        [NSException raise: NSInvalidArgumentException
                    format: @"Relationship '%@' only takes managed objects of its owner's context",
                            [relationship name]];
    if (![[object entity] _isKindOfEntity: [relationship destinationEntity]])
        [NSException raise: NSInvalidArgumentException
                    format: @"A relationship requires objects in this context with the declared entity."];
    return [object objectID];
}

- (void) _setPrimitiveIDs: value forKey: (NSString *) key {
    NSPropertyDescription *property = [[self entity] _propertyNamed: key];

    [self _rollEventValues];
    if (_state->eventValues == nil) {
        _state->eventValues = [[NSMutableDictionary alloc] init];
        _state->eventGeneration = [_context _eventGeneration];
    }
    NSMutableDictionary *values = _state->eventValues;

    if ([_context _isReportingChanges]) {
        if (_state->nextEventValues == nil)
            _state->nextEventValues = [[NSMutableDictionary alloc] init];
        values = _state->nextEventValues;
    }
    BOOL ordered = [property isKindOfClass: [NSRelationshipDescription class]]
            && [(NSRelationshipDescription *) property isToMany] && [(NSRelationshipDescription *) property isOrdered];
    if (ordered) {
        // whatever collection it came from, what is kept has an order
        if ([value isKindOfClass: [NSSet class]] && ![value isKindOfClass: [DarlingOrderedMembers class]]) {
            NSMutableSet *members = DarlingMembers(YES);

            for (id member in value)
                [members addObject: member];
            value = members;
        }
        if ([_context undoManager] != nil) {
            if (_state->orderBefore == nil)
                _state->orderBefore = [[NSMutableDictionary alloc] init];
            [_state->orderBefore setObject: ([[[self _primitiveIDsForKey: key] copy] autorelease] ?: DarlingMembers(YES))
                                    forKey: key];
        }
    }
    if (property != nil && [values objectForKey: key] == nil) {
        id old = [[[self _primitiveIDsForKey: key] copy] autorelease];

        if (old == nil && [property isKindOfClass: [NSRelationshipDescription class]]
                && [(NSRelationshipDescription *) property isToMany])
            old = [NSSet set];
        [values setObject: old ?: [NSNull null] forKey: key];
    }
    [_state->unfiredSets removeObject: key];
    [_changedValues setObject:(value ?: [NSNull null]) forKey:key];
}

- (BOOL) validateValue: (id *) value
                forKey: (NSString *) key
                 error: (NSError **) error
{
    NSMutableArray *errors = [NSMutableArray array];

    // The documented hook: a method validate<Key>:error: of the object is invoked when there is one.
    // It is invoked first and always, whatever the model says (also for nil), and may replace the
    // value; the model checks then see that value, and a failure of both is reported as several
    // errors (observed on macOS 10.14.4 and 26.7.3).
    if ([key length] > 0) {
        SEL hook = NSSelectorFromString([NSString stringWithFormat: @"validate%@%@:error:",
                                                  [[key substringToIndex: 1] uppercaseString],
                                                  [key substringFromIndex: 1]]);

        if ([self respondsToSelector: hook]) {
            BOOL (*validator)(id, SEL, id *, NSError **) = (BOOL (*)(id, SEL, id *, NSError **)) [self methodForSelector: hook];
            NSError *hookError = nil;

            if (!validator(self, hook, value, &hookError))
                [errors addObject: hookError != nil ? hookError
                                                    : DarlingValidationError(NSManagedObjectValidationError, self, key, *value)];
        }
    }

    NSPropertyDescription *property = [[[self entity] propertiesByName] objectForKey: key];

    if (property != nil) {
        [errors addObjectsFromArray: DarlingBasicValidationFailures(self, property, *value)];
    }
    return DarlingReportErrors(errors, error);
}

- (BOOL) validateForInsert: (NSError **) error {
    return DarlingValidateAllProperties(self, error);
}

- (BOOL) validateForUpdate: (NSError **) error {
    return DarlingValidateAllProperties(self, error);
}

// QUIRK: every relationship whose delete rule is not "no action" and that has a destination object
// fails the check, with NSValidationRelationshipDeniedDeleteError, not just deny rules: on macOS a
// direct call of validateForDelete: on an object with a nullify, cascade or deny relationship that
// is not empty fails alike, with a to-one or to-many relationship, with or without an inverse; only
// the no-action rule passes. The documentation speaks of the deny rule only. Evidence: black-box
// observation on macOS 10.14.4 and 26.7.3 (tier 2), probes val2.m and val3.m of batch11b. Test:
// tests/coredata-managed-object-validation.m, "delete rules (QUIRK)".
- (BOOL) validateForDelete: (NSError **) error {
    NSMutableArray *errors = [NSMutableArray array];

    NSDictionary *relationships = [[self entity] relationshipsByName];
    // A save has applied nullify and cascade already, so there only deny is left to check, and a destination that is
    // being deleted as well does not count.
    BOOL saving = [_context _isValidatingSave];

    for (NSString *name in [[relationships allKeys] sortedArrayUsingSelector: @selector(compare:)]) {
        NSRelationshipDescription *relationship = [relationships objectForKey: name];

        if ([relationship deleteRule] == NSNoActionDeleteRule || (saving && [relationship deleteRule] != NSDenyDeleteRule))
            continue;

        id value = [self _primitiveIDsForKey: [relationship name]];
        BOOL hasDestination = [relationship isToMany] ? [value count] > 0 : value != nil;

        if (hasDestination && saving) {
            id objects = [self valueForKey: name];
            hasDestination = NO;
            for (NSManagedObject *destination in [relationship isToMany] ? [objects allObjects] : [NSArray arrayWithObject: objects])
                if (![destination isDeleted])
                    hasDestination = YES;
        }
        if (hasDestination) {
            [errors addObject: DarlingValidationError(NSValidationRelationshipDeniedDeleteError, self,
                                                      [relationship name], [self valueForKey: name])];
            if (error == NULL)
                break;
        }
    }
    return DarlingReportErrors(errors, error);
}

+ (BOOL) automaticallyNotifiesObserversForKey: (NSString *) key {
    // FIXME: Doc.s for NSManagedObject state this returns YES for unmodeled
    // properties.

    return NO;
}

- (void) didAccessValueForKey: (NSString *) key {
}

- (void *) observationInfo {
    return _observationInfo;
}

- (void) setObservationInfo: (void *) value {
    _observationInfo = value;
}

- (void) willAccessValueForKey: (NSString *) key {
    if (key == nil) // asks for the whole object
        [self _requireContext];
    if (_isFault)
        [self _use: key];
}

- (NSString *) description {
    NSMutableDictionary *values = [NSMutableDictionary
            dictionaryWithDictionary: [self _committedValues]];

    [values addEntriesFromDictionary: _changedValues];

    return [NSString
            stringWithFormat: @"<%@ %p:objectID=%@ entity name=%@, values=%@>",
                              [self class], self, _objectID, [self entity],
                              values];
}

@end
