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
#import "NSManagedObjectContext-Private.h"
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSExpressionDescription.h>
#import <CoreData/CoreDataErrors.h>
#import <CoreData/NSFetchRequest.h>
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectContext.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSComparisonPredicate.h>
#import <Foundation/NSCompoundPredicate.h>
#import <Foundation/NSDecimalNumber.h>
#import <Foundation/NSExpression.h>
#import <Foundation/NSDictionary.h>
#import <string.h>
#import <Foundation/NSRaise.h>
#import <Foundation/NSString.h>
#import <Foundation/NSLegacyIvarAccess.h>
#import "NSBatchRequests-Private.h"
#import <CoreData/NSManagedObjectModel.h>

/* Keyed flags observed in macOS 26.7.3 archives of ordinary fetch requests. */
enum {
    FetchRequestDistinctResults = 1 << 0,
    FetchRequestIncludesSubentities = 1 << 1,
    FetchRequestIncludesPropertyValues = 1 << 2,
    FetchRequestReturnsFaults = 1 << 3,
    FetchRequestIncludesPendingChanges = 1 << 4,
};

// The value of one entry of propertiesToFetch for a dictionary result: an attribute's value, or the object ID of a
// to-one relationship's destination.
static id objectIDForObject(id value) {
    return [value isKindOfClass: [NSManagedObject class]] ? [(NSManagedObject *) value objectID] : value;
}

static BOOL isAggregate(NSExpression *expression) {
    return [expression expressionType] == NSFunctionExpressionType
            && [[NSArray arrayWithObjects: @"sum:", @"count:", @"min:", @"max:", @"average:", nil]
                       containsObject: [expression function]]
            && [[expression arguments] count] == 1;
}

// As in SQL, missing values are left out, and only the count of none of them is a value.
static id aggregateValue(NSExpression *expression, NSArray *objects) {
    NSString *function = [expression function];
    NSExpression *argument = [[expression arguments] objectAtIndex: 0];
    NSMutableArray *values = [NSMutableArray array];
    BOOL decimals = NO, integers = YES;

    for (NSManagedObject *object in objects) {
        id value = [argument expressionValueWithObject: object context: nil];

        if (value == nil || value == [NSNull null])
            continue;
        [values addObject: objectIDForObject(value)];
        if ([value isKindOfClass: [NSDecimalNumber class]])
            decimals = YES;
        if ([value isKindOfClass: [NSNumber class]] && strchr("fd", *[value objCType]) != NULL)
            integers = NO;
    }
    if ([function isEqual: @"count:"])
        return [NSNumber numberWithUnsignedInteger: [values count]];
    if ([values count] == 0)
        return nil;
    if ([function isEqual: @"min:"] || [function isEqual: @"max:"]) {
        NSComparisonResult wanted = [function isEqual: @"min:"] ? NSOrderedAscending : NSOrderedDescending;
        id result = [values objectAtIndex: 0];

        for (id value in values)
            if ([value compare: result] == wanted)
                result = value;
        return result;
    }
    BOOL average = [function isEqual: @"average:"];

    if (decimals) {
        NSDecimalNumber *sum = [NSDecimalNumber zero];

        for (NSNumber *value in values)
            sum = [sum decimalNumberByAdding: [NSDecimalNumber decimalNumberWithDecimal: [value decimalValue]]];
        return average ? [sum decimalNumberByDividingBy: (NSDecimalNumber *) [NSDecimalNumber numberWithUnsignedInteger: [values count]]] : sum;
    }
    long long whole = 0;
    double real = 0;

    for (NSNumber *value in values) {
        whole += [value longLongValue];
        real += [value doubleValue];
    }
    if (average)
        return [NSNumber numberWithDouble: real / [values count]];
    return integers ? [NSNumber numberWithLongLong: whole] : [NSNumber numberWithDouble: real];
}

static id valueOfProperty(id property, NSArray *objects);
static NSString *nameOfProperty(id property);

// The expression with each aggregate replaced by its value over the objects of a group, and, when there are columns,
// each variable by the value of the selected or grouped property it names.
static NSExpression *resolveAggregates(NSExpression *expression, NSArray *objects, NSArray *columns) {
    if (columns != nil && [expression expressionType] == NSVariableExpressionType) {
        for (id column in columns)
            if ([nameOfProperty(column) isEqual: [expression variable]])
                return [NSExpression expressionForConstantValue: valueOfProperty(column, objects)];
        [NSException raise: NSInvalidArgumentException format: @"Unknown variable %@", [expression variable]];
    }
    if (isAggregate(expression))
        return [NSExpression expressionForConstantValue: aggregateValue(expression, objects)];
    if ([expression expressionType] != NSFunctionExpressionType)
        return expression;
    NSMutableArray *arguments = [NSMutableArray array];
    BOOL changed = NO;

    for (NSExpression *argument in [expression arguments]) {
        NSExpression *resolved = resolveAggregates(argument, objects, columns);

        changed = changed || resolved != argument;
        [arguments addObject: resolved];
    }
    return changed ? [NSExpression expressionForFunction: [expression function] arguments: arguments] : expression;
}

static NSPredicate *resolveAggregatesOfPredicate(NSPredicate *predicate, NSArray *objects, NSArray *columns) {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        NSMutableArray *parts = [NSMutableArray array];

        for (NSPredicate *part in [(NSCompoundPredicate *) predicate subpredicates])
            [parts addObject: resolveAggregatesOfPredicate(part, objects, columns)];
        return [[[NSCompoundPredicate alloc] initWithType: [(NSCompoundPredicate *) predicate compoundPredicateType]
                                            subpredicates: parts] autorelease];
    }
    if (![predicate isKindOfClass: [NSComparisonPredicate class]])
        return predicate;
    NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;

    return [[[NSComparisonPredicate alloc]
            initWithLeftExpression: resolveAggregates([comparison leftExpression], objects, columns)
                   rightExpression: resolveAggregates([comparison rightExpression], objects, columns)
                          modifier: [comparison comparisonPredicateModifier]
                              type: [comparison predicateOperatorType]
                           options: [comparison options]] autorelease];
}

// A computed number as the type its expression description asks for.
static id valueOfType(id value, NSAttributeType type) {
    if (![value isKindOfClass: [NSNumber class]])
        return value;
    switch (type) {
    case NSInteger16AttributeType:
    case NSInteger32AttributeType:
    case NSInteger64AttributeType:
        return [NSNumber numberWithLongLong: [value longLongValue]];
    case NSBooleanAttributeType:
        return [NSNumber numberWithBool: [value boolValue]];
    case NSFloatAttributeType:
        return [NSNumber numberWithFloat: [value floatValue]];
    case NSDoubleAttributeType:
        return [NSNumber numberWithDouble: [value doubleValue]];
    case NSDecimalAttributeType:
        return [NSDecimalNumber decimalNumberWithDecimal: [value decimalValue]];
    default:
        return value;
    }
}

// The value of a selected or grouped property for a group, or for one object as a group of its own.
static id valueOfProperty(id property, NSArray *objects) {
    NSManagedObject *first = [objects count] ? [objects objectAtIndex: 0] : nil;

    if ([property isKindOfClass: [NSExpressionDescription class]])
        return valueOfType(objectIDForObject([resolveAggregates([property expression], objects, nil)
                expressionValueWithObject: first context: nil]), [property expressionResultType]);
    NSString *keyPath = [property isKindOfClass: [NSString class]] ? property : [(NSPropertyDescription *) property name];

    return objectIDForObject([first valueForKeyPath: keyPath]);
}

static NSString *nameOfProperty(id property) {
    return [property isKindOfClass: [NSString class]] ? property : [(NSPropertyDescription *) property name];
}

@implementation NSFetchRequest

// The rows of a dictionary result for the matching objects, nil when propertiesToFetch names something else.
- (NSArray *) _dictionaryRowsForObjects: (NSArray *) objects {
    NSArray *properties = NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch;
    NSArray *grouping = [NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy count] ? NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy : nil;

    if (properties == nil)
        // Without propertiesToFetch every attribute is fetched, or what the rows are grouped by.
        properties = grouping ?: ([objects count] ? [[[[objects objectAtIndex: 0] entity] attributesByName] allKeys] : [NSArray array]);
    BOOL aggregated = NO;
    NSMutableArray *grouped = [NSMutableArray array];

    for (id property in grouping)
        [grouped addObject: nameOfProperty(property)];
    for (id property in properties) {
        if (![property isKindOfClass: [NSPropertyDescription class]] && ![property isKindOfClass: [NSString class]])
            return nil;
        BOOL aggregate = [property isKindOfClass: [NSExpressionDescription class]]
                && resolveAggregates([property expression], [NSArray array], nil) != [property expression];

        aggregated = aggregated || aggregate;
        if (grouping != nil && !aggregate && ![grouped containsObject: nameOfProperty(property)])
            [NSException raise: NSInvalidArgumentException
                        format: @"%@ is neither grouped by nor an aggregate", nameOfProperty(property)];
    }

    NSMutableArray *groups = [NSMutableArray array];

    if (grouping != nil) {
        NSMutableDictionary *byKey = [NSMutableDictionary dictionary];

        for (NSManagedObject *object in objects) {
            NSMutableArray *key = [NSMutableArray array];

            for (id property in grouping)
                [key addObject: valueOfProperty(property, [NSArray arrayWithObject: object]) ?: [NSNull null]];
            NSMutableArray *group = [byKey objectForKey: key];

            if (group == nil) {
                group = [NSMutableArray array];
                [byKey setObject: group forKey: key];
                [groups addObject: group];
            }
            [group addObject: object];
        }
    } else if (aggregated)
        [groups addObject: objects];
    else
        for (NSManagedObject *object in objects)
            [groups addObject: [NSArray arrayWithObject: object]];

    NSMutableArray *rows = [NSMutableArray arrayWithCapacity: [groups count]];
    NSArray *columns = grouping != nil ? [properties arrayByAddingObjectsFromArray: grouping] : nil;

    for (NSArray *group in groups) {
        if (grouping != nil && NS_EXTRA(NSFetchRequest, self)->_havingPredicate != nil
                && ![resolveAggregatesOfPredicate(NS_EXTRA(NSFetchRequest, self)->_havingPredicate, group, columns) evaluateWithObject: [group objectAtIndex: 0]])
            continue;
        NSMutableDictionary *row = [NSMutableDictionary dictionaryWithCapacity: [properties count]];

        for (id property in properties) {
            id value = valueOfProperty(property, group);

            // A nil value leaves its key out.
            if (value != nil && value != [NSNull null])
                [row setObject: value forKey: nameOfProperty(property)];
        }
        [rows addObject: row];
    }
    return rows;
}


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
    // the keys macOS archives these under are not documented
    NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy = [[coder decodeObjectForKey: @"DarlingPropertiesToGroupBy"] copy];
    NS_EXTRA(NSFetchRequest, self)->_havingPredicate = [[coder decodeObjectForKey: @"DarlingHavingPredicate"] retain];
    NS_EXTRA(NSFetchRequest, self)->_shouldRefreshRefetchedObjects = [coder decodeBoolForKey: @"DarlingShouldRefreshRefetchedObjects"];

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

    [coder encodeObject: (_entityName ? (id) _entityName : _entity) forKey: @"NSEntity"];
    [coder encodeObject: _predicate forKey: @"NSPredicate"];
    [coder encodeObject: _sortDescriptors forKey: @"NSSortDescriptors"];
    [coder encodeObject: NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch forKey: @"NSValuesToFetch"];
    [coder encodeObject: NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching forKey: @"NSRelationshipKeyPathsForPrefetching"];

    [coder encodeInteger: _fetchLimit forKey: @"NSFetchLimit"];
    [coder encodeInteger: _fetchBatchSize forKey: @"NSBatchSize"];
    [coder encodeInteger: _fetchOffset forKey: @"NSFetchOffset"];
    [coder encodeInteger: _resultType forKey: @"NSResultType"];
    [coder encodeObject: NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy forKey: @"DarlingPropertiesToGroupBy"];
    [coder encodeObject: NS_EXTRA(NSFetchRequest, self)->_havingPredicate forKey: @"DarlingHavingPredicate"];
    [coder encodeBool: NS_EXTRA(NSFetchRequest, self)->_shouldRefreshRefetchedObjects forKey: @"DarlingShouldRefreshRefetchedObjects"];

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
    NS_EXTRA(NSFetchRequest, result)->_propertiesToGroupBy = [NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy copy];
    NS_EXTRA(NSFetchRequest, result)->_havingPredicate = [NS_EXTRA(NSFetchRequest, self)->_havingPredicate copy];

    return result;
}

- (void) dealloc {
    [_entityName release];
    [_entity release];
    [_predicate release];
    [_sortDescriptors release];
    [NS_EXTRA(NSFetchRequest, self)->_propertiesToFetch release];
    [NS_EXTRA(NSFetchRequest, self)->_relationshipKeyPathsForPrefetching release];
    [NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy release];
    [NS_EXTRA(NSFetchRequest, self)->_havingPredicate release];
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
// Test: tests/coredata-batch-requests.m (fetchRaised check), tests/coredata-request-entity-after-use.m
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

// A request keeps its name, so another context with another model finds its own entity.
- (void) _wasUsedWithModel: (NSManagedObjectModel *) model {
    if (_entityName == nil)
        return;
    NSEntityDescription *entity = [[model entitiesByName] objectForKey: _entityName];
    if (entity != nil && entity != _entity) {
        [_entity release];
        _entity = [entity retain];
    }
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
    if (value != nil) {
        [_entityName release];
        _entityName = nil;
    }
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

- (NSArray *) propertiesToGroupBy {
    return NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy;
}

- (void) setPropertiesToGroupBy: (NSArray *) value {
    value = [value copy];
    [NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy release];
    NS_EXTRA(NSFetchRequest, self)->_propertiesToGroupBy = value;
}

- (NSPredicate *) havingPredicate {
    return NS_EXTRA(NSFetchRequest, self)->_havingPredicate;
}

- (void) setHavingPredicate: (NSPredicate *) value {
    value = [value retain];
    [NS_EXTRA(NSFetchRequest, self)->_havingPredicate release];
    NS_EXTRA(NSFetchRequest, self)->_havingPredicate = value;
}

- (BOOL) shouldRefreshRefetchedObjects {
    return NS_EXTRA(NSFetchRequest, self)->_shouldRefreshRefetchedObjects;
}

- (void) setShouldRefreshRefetchedObjects: (BOOL) value {
    NS_EXTRA(NSFetchRequest, self)->_shouldRefreshRefetchedObjects = value;
}

- (NSArray *) execute: (NSError **) error {
    NSManagedObjectContext *context = [NSManagedObjectContext _contextOfCurrentBlock];

    // QUIRK: no exception outside a block, unlike most misuse (macOS 26.7.3).
    if (context == nil) {
        if (error != NULL)
            *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSCoreDataError userInfo: nil];
        return nil;
    }
    return [context executeFetchRequest: self error: error];
}

- (NSUInteger) _countInContext: (NSManagedObjectContext *) _context {
    return [_context countForFetchRequest:self error:NULL];
}

@end
