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
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectContext.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSString.h>
#import <Foundation/NSLegacyIvarAccess.h>

/* Keyed flags observed in macOS 26.7.3 archives of ordinary fetch requests. */
enum {
    FetchRequestDistinctResults = 1 << 0,
    FetchRequestIncludesSubentities = 1 << 1,
    FetchRequestIncludesPropertyValues = 1 << 2,
    FetchRequestReturnsFaults = 1 << 3,
    FetchRequestIncludesPendingChanges = 1 << 4,
};

@implementation NSFetchRequest

- init {
    _includesPendingChanges = YES;
    _includesPropertyValues = YES;
    _includesSubentities = YES;
    _returnsObjectsAsFaults = YES;
    _entity = nil;
    _predicate = nil;
    _sortDescriptors = nil;
    _affectedStores = nil;
    _fetchLimit = 0;
    return self;
}

+ (instancetype)fetchRequestWithEntityName:(NSString *)name {
    return [[[self alloc] initWithEntityName:name] autorelease];
}

- (instancetype)initWithEntityName:(NSString *)name {
    if ((self = [self init])) _entityName = [name copy];
    return self;
}

- (NSString *)entityName { return _entity ? [_entity name] : _entityName; }

- initWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException format: @"%@ requires keyed coding", [self class]];

    self = [self init];
    if (!self)
        return nil;

    id entity = [coder decodeObjectForKey: @"NSEntity"];
    if ([entity isKindOfClass: [NSString class]])
        _entityName = [entity copy];
    else
        _entity = [entity retain];

    _predicate = [[coder decodeObjectForKey: @"NSPredicate"] retain];
    _sortDescriptors = [[coder decodeObjectForKey: @"NSSortDescriptors"] copy];
    NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch = [[coder decodeObjectForKey: @"NSValuesToFetch"] copy];
    NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching =
            [[coder decodeObjectForKey: @"NSRelationshipKeyPathsForPrefetching"] copy];

    _fetchLimit = [coder decodeIntegerForKey: @"NSFetchLimit"];
    _fetchBatchSize = [coder decodeIntegerForKey: @"NSBatchSize"];
    _fetchOffset = [coder decodeIntegerForKey: @"NSFetchOffset"];
    _resultType = [coder decodeIntegerForKey: @"NSResultType"];

    if ([coder decodeBoolForKey: @"NSHasFetchRequestFlags"]) {
        int flags = [coder decodeIntForKey: @"NSFetchRequestFlags"];
        _returnsDistinctResults = (flags & FetchRequestDistinctResults) != 0;
        _includesSubentities = (flags & FetchRequestIncludesSubentities) != 0;
        _includesPropertyValues = (flags & FetchRequestIncludesPropertyValues) != 0;
        _returnsObjectsAsFaults = (flags & FetchRequestReturnsFaults) != 0;
        _includesPendingChanges = (flags & FetchRequestIncludesPendingChanges) != 0;
    }

    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        [NSException raise: NSInvalidArgumentException format: @"%@ requires keyed coding", [self class]];

    [coder encodeObject: (_entity ? (id) _entity : _entityName) forKey: @"NSEntity"];
    [coder encodeObject: _predicate forKey: @"NSPredicate"];
    [coder encodeObject: _sortDescriptors forKey: @"NSSortDescriptors"];
    [coder encodeObject: NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch forKey: @"NSValuesToFetch"];
    [coder encodeObject: NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching forKey: @"NSRelationshipKeyPathsForPrefetching"];

    [coder encodeInteger: _fetchLimit forKey: @"NSFetchLimit"];
    [coder encodeInteger: _fetchBatchSize forKey: @"NSBatchSize"];
    [coder encodeInteger: _fetchOffset forKey: @"NSFetchOffset"];
    [coder encodeInteger: _resultType forKey: @"NSResultType"];

    int flags = (_returnsDistinctResults ? FetchRequestDistinctResults : 0) |
            (_includesSubentities ? FetchRequestIncludesSubentities : 0) |
            (_includesPropertyValues ? FetchRequestIncludesPropertyValues : 0) |
            (_returnsObjectsAsFaults ? FetchRequestReturnsFaults : 0) |
            (_includesPendingChanges ? FetchRequestIncludesPendingChanges : 0);
    [coder encodeBool: YES forKey: @"NSHasFetchRequestFlags"];
    [coder encodeInt: flags forKey: @"NSFetchRequestFlags"];
}

- copyWithZone: (NSZone *) zone {
    NSFetchRequest *result = NSCopyObject(self, 0, zone);
    NS_EXTRA_COPY(NSFetchRequest, result, self);

    result->_entityName = [_entityName copy];
    result->_entity = [_entity retain];
    result->_predicate = [_predicate copy];
    result->_sortDescriptors = [_sortDescriptors copy];
    result->_affectedStores = [_affectedStores copy];
    NS_EXTRA(NSFetchRequest, result)->_propertiesToFetch = [NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch copy];
    NS_EXTRA(NSFetchRequest, result)->_relationshipKeyPathsForPrefetching =
            [NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching copy];

    return result;
}

- (void) dealloc {
    [_entityName release];
    [_entity release];
    [_predicate release];
    [_sortDescriptors release];
    [NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch release];
    [NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching release];
    NS_EXTRA_FREE(NSFetchRequest, self);
    [super dealloc];
}

- (NSPersistentStoreRequestType) requestType {
    return NSFetchRequestType;
}

- (NSFetchRequestResultType) resultType {
    return _resultType;
}

// QUIRK: -entity on a request created from an entity name raises NSObjectInaccessibleException
// until the request is used by a context. Not documented. Evidence: black-box observation on
// macOS 26.7.3 (tier 2).
// Test: tests/coredata-batch-requests.m (fetchRaised check)
- (NSEntityDescription *) entity {
    if (_entity == nil && _entityName != nil)
        [NSException raise: @"NSObjectInaccessibleException"
                    format: @"This fetch request was created with a string name (%@) and cannot "
                             "respond to -entity until used by an NSManagedObjectContext",
                            _entityName];
    return _entity;
}

- (NSEntityDescription *) _entityIfKnown {
    return _entity;
}

- (NSPredicate *) predicate {
    return _predicate;
}

- (NSArray *) sortDescriptors {
    return _sortDescriptors;
}

- (NSUInteger) fetchLimit {
    return _fetchLimit;
}

- (NSUInteger) fetchBatchSize {
    return _fetchBatchSize;
}

- (NSUInteger) fetchOffset {
    return _fetchOffset;
}

- (BOOL) includesPendingChanges {
    return _includesPendingChanges;
}

- (BOOL) includesPropertyValues {
    return _includesPropertyValues;
}

- (BOOL) includesSubentities {
    return _includesSubentities;
}

- (BOOL) returnsDistinctResults {
    return _returnsDistinctResults;
}

- (BOOL) returnsObjectsAsFaults {
    return _returnsObjectsAsFaults;
}

- (NSArray *) propertiesToFetch {
    return NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch;
}

- (NSArray *) relationshipKeyPathsForPrefetching {
    return NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching;
}

- (void) setResultType: (NSFetchRequestResultType) type {
    _resultType = type;
}

- (void) setEntity: (NSEntityDescription *) value {
    value = [value retain];
    [_entity release];
    _entity = value;
}

- (void) setPredicate: (NSPredicate *) value {
    value = [value retain];
    [_predicate release];
    _predicate = value;
}

- (void) setSortDescriptors: (NSArray *) value {
    value = [value copy];
    [_sortDescriptors release];
    _sortDescriptors = value;
}

- (void) setFetchLimit: (NSUInteger) value {
    _fetchLimit = value;
}

- (void) setFetchBatchSize: (NSUInteger) value {
    _fetchBatchSize = value;
}

- (void) setFetchOffset: (NSUInteger) value {
    _fetchOffset = value;
}

- (void) setIncludesPendingChanges: (BOOL) value {
    _includesPendingChanges = value;
}

- (void) setIncludesPropertyValues: (BOOL) value {
    _includesPropertyValues = value;
}

- (void) setIncludesSubentities: (BOOL) value {
    _includesSubentities = value;
}

- (void) setReturnsDistinctResults: (BOOL) value {
    _returnsDistinctResults = value;
}

- (void) setReturnsObjectsAsFaults: (BOOL) value {
    _returnsObjectsAsFaults = value;
}

- (void) setPropertiesToFetch: (NSArray *) value {
    value = [value copy];
    [NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch release];
    NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch = value;
}

- (void) setRelationshipKeyPathsForPrefetching: (NSArray *) value {
    value = [value copy];
    [NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching release];
    NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching = value;
}

- (NSUInteger) _countInContext: (NSManagedObjectContext *) _context {
    return [_context countForFetchRequest:self error:NULL];
}

@end
