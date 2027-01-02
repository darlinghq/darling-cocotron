/* Copyright (C) 2026 Lubos Dolezel

This file is part of Darling.

Darling is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

Darling is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import "NSFetchRows.h"
#import "NSSQLitePersistentStore.h"

#import "NSEntityDescription-Private.h"
#import <CoreData/NSAtomicStoreCacheNode.h>
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSManagedObject.h>
#import <CoreData/NSManagedObjectID.h>
#import <CoreData/NSRelationshipDescription.h>

@interface NSSQLitePersistentStore (DarlingCurrentNodes)
- (NSAtomicStoreCacheNode *) _currentNodeForObjectID: (NSManagedObjectID *) objectID;
@end

@implementation DarlingRow

- (instancetype) initWithNode: (NSAtomicStoreCacheNode *) node objectID: (NSManagedObjectID *) objectID {
    if ((self = [super init]) != nil) {
        _node = [node retain];
        _objectID = [objectID retain];
    }
    return self;
}

- (void) dealloc {
    [_node release];
    [_objectID release];
    [super dealloc];
}

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSManagedObjectID *) objectID {
    return _objectID;
}

- (NSUInteger) hash {
    return [_objectID hash];
}

- (BOOL) isEqual: (id) other {
    return other == self || ([other isKindOfClass: [DarlingRow class]] && [_objectID isEqual: [other objectID]]);
}

// The row a relationship leads to, as the store has it: the node at the other end may be one a save has replaced.
static DarlingRow *rowOfNode(NSAtomicStoreCacheNode *node) {
    NSManagedObjectID *objectID = [node objectID];
    NSAtomicStoreCacheNode *current = [(NSSQLitePersistentStore *) [objectID persistentStore] _currentNodeForObjectID: objectID];

    return [[[DarlingRow alloc] initWithNode: current ?: node objectID: objectID] autorelease];
}

- (id) valueForKey: (NSString *) key {
    NSPropertyDescription *property = [[_objectID entity] _propertyNamed: key];

    if (property == nil) {
        if ([key isEqualToString: @"self"])
            return self;
        if ([key isEqualToString: @"objectID"])
            return _objectID;
        return [self valueForUndefinedKey: key];
    }
    id value = [[_node propertyCache] objectForKey: key];

    if (value == [NSNull null])
        value = nil;
    if (![property isKindOfClass: [NSRelationshipDescription class]])
        return value;
    NSRelationshipDescription *relationship = (NSRelationshipDescription *) property;

    if (![relationship isToMany])
        return value != nil ? rowOfNode(value) : nil;
    id members = [relationship isOrdered] ? (id) [NSMutableOrderedSet orderedSet] : (id) [NSMutableSet set];

    for (NSAtomicStoreCacheNode *member in value)
        [members addObject: rowOfNode(member)];
    return members;
}

@end

// A key path from an entity. YES if stored properties answer all of it; *rows is then the entity of the rows it ends
// in, or nil when it ends in a value.
static BOOL followPath(NSString *path, NSEntityDescription *entity, NSMutableSet *reached, NSEntityDescription **rows) {
    NSArray *names = [path componentsSeparatedByString: @"."];
    NSUInteger count = [names count];
    BOOL toMany = NO;

    *rows = nil;
    for (NSUInteger i = 0; i < count; i++) {
        NSString *name = [names objectAtIndex: i];

        if ([name isEqualToString: @"self"])
            continue;
        if ([name isEqualToString: @"objectID"])
            return i + 1 == count;
        if ([name hasPrefix: @"@"]) {
            if (!toMany)
                return NO;
            if ([name isEqualToString: @"@count"])
                return i + 1 == count;
            continue;
        }
        NSPropertyDescription *property = [entity _propertyNamed: name];

        if (property == nil || [property isTransient])
            return NO;
        // what follows an attribute is asked of its value
        if ([property isKindOfClass: [NSAttributeDescription class]])
            return YES;
        if (![property isKindOfClass: [NSRelationshipDescription class]])
            return NO;
        entity = [(NSRelationshipDescription *) property destinationEntity];
        toMany = toMany || [(NSRelationshipDescription *) property isToMany];
        if (i + 1 < count && ![[names objectAtIndex: i + 1] isEqualToString: @"@count"])
            [reached addObject: entity];
    }
    *rows = entity;
    return YES;
}

static BOOL holdsObjects(id value) {
    if ([value isKindOfClass: [NSManagedObject class]] || [value isKindOfClass: [NSManagedObjectID class]])
        return YES;
    if ([value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]]
            || [value isKindOfClass: [NSOrderedSet class]])
        for (id item in value)
            if (holdsObjects(item))
                return YES;
    return NO;
}

struct RowAnalysis {
    NSEntityDescription *entity;
    NSMutableSet *reached;
    NSMutableDictionary *variables;
    NSUInteger subqueries;
};

static BOOL predicateCanMatch(NSPredicate *predicate, struct RowAnalysis *analysis);

// *rows: the entity of the rows the expression gives, nil when it gives values. An argument is what a function is
// handed, which takes values only.
static BOOL expressionCanMatch(NSExpression *expression, struct RowAnalysis *analysis, BOOL argument,
                               NSEntityDescription **rows) {
    NSExpressionType type = [expression expressionType];

    *rows = nil;
    if (type == NSConstantValueExpressionType)
        // constants inside a function or a subquery are not replaced by rows
        return !(argument || analysis->subqueries > 0) || !holdsObjects([expression constantValue]);
    if (type == NSEvaluatedObjectExpressionType) {
        *rows = analysis->entity;
        return !argument;
    }
    if (type == NSVariableExpressionType) {
        *rows = [analysis->variables objectForKey: [expression variable]];
        return *rows != nil && !argument;
    }
    if (type == NSKeyPathExpressionType) {
        if (!followPath([expression keyPath], analysis->entity, analysis->reached, rows))
            return NO;
        return !argument || *rows == nil;
    }
    if (type == NSAggregateExpressionType) {
        for (NSExpression *element in [expression collection]) {
            NSEntityDescription *elementRows = nil;

            if (!expressionCanMatch(element, analysis, argument, &elementRows))
                return NO;
        }
        return YES;
    }
    if (type == NSSubqueryExpressionType) {
        NSEntityDescription *members = nil;

        if (!expressionCanMatch([expression collection], analysis, NO, &members) || members == nil)
            return NO;
        NSString *variable = [expression variable];
        id outer = [[[analysis->variables objectForKey: variable] retain] autorelease];

        [analysis->variables setObject: members forKey: variable];
        [analysis->reached addObject: members];
        analysis->subqueries++;
        BOOL can = predicateCanMatch([expression predicate], analysis);
        analysis->subqueries--;
        if (outer != nil)
            [analysis->variables setObject: outer forKey: variable];
        else
            [analysis->variables removeObjectForKey: variable];
        *rows = members;
        return can && !argument;
    }
    if (type != NSFunctionExpressionType)
        return NO;

    NSExpression *operand = [expression operand];
    NSArray *arguments = [expression arguments];
    NSString *function = [expression function];

    // a key path of a variable or of another expression
    if (([function isEqualToString: @"valueForKey:"] || [function isEqualToString: @"valueForKeyPath:"])
            && [arguments count] == 1 && [[arguments objectAtIndex: 0] respondsToSelector: @selector(keyPath)]) {
        NSEntityDescription *base = nil;

        // a key path of a substituted object, such as $FETCH_SOURCE.name, is the same value for every row
        if ([operand expressionType] == NSConstantValueExpressionType)
            return !holdsObjects([expression expressionValueWithObject: nil context: nil]);

        if (!expressionCanMatch(operand, analysis, NO, &base) || base == nil)
            return NO;
        [analysis->reached addObject: base];
        if (!followPath([[arguments objectAtIndex: 0] keyPath], base, analysis->reached, rows))
            return NO;
        return !argument || *rows == nil;
    }
    // the built-in functions, which work on the values of their arguments
    if ([operand expressionType] != NSConstantValueExpressionType
            || [operand constantValue] != (id) NSClassFromString(@"_NSPredicateUtilities"))
        return NO;
    for (NSExpression *each in arguments) {
        NSEntityDescription *argumentRows = nil;

        // count: asks only how many rows there are
        if (!expressionCanMatch(each, analysis, ![function isEqualToString: @"count:"], &argumentRows))
            return NO;
    }
    return YES;
}

static BOOL predicateCanMatch(NSPredicate *predicate, struct RowAnalysis *analysis) {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        for (NSPredicate *sub in [(NSCompoundPredicate *) predicate subpredicates])
            if (!predicateCanMatch(sub, analysis))
                return NO;
        return YES;
    }
    if ([predicate isKindOfClass: [NSComparisonPredicate class]]) {
        NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;
        NSEntityDescription *rows = nil;

        return [comparison predicateOperatorType] != NSCustomSelectorPredicateOperatorType
                && expressionCanMatch([comparison leftExpression], analysis, NO, &rows)
                && expressionCanMatch([comparison rightExpression], analysis, NO, &rows);
    }
    return [predicate isEqual: [NSPredicate predicateWithValue: YES]]
            || [predicate isEqual: [NSPredicate predicateWithValue: NO]];
}

BOOL DarlingRowsCanMatch(NSPredicate *predicate, NSEntityDescription *entity, NSMutableSet *reached) {
    struct RowAnalysis analysis = { entity, reached, [NSMutableDictionary dictionary], 0 };

    return predicateCanMatch(predicate, &analysis);
}

BOOL DarlingRowsCanSort(NSSortDescriptor *descriptor, NSEntityDescription *entity, NSMutableSet *reached) {
    NSString *key = [descriptor key];
    NSEntityDescription *rows = nil;

    if (key == nil || [key rangeOfString: @"@"].location != NSNotFound || [key hasSuffix: @"objectID"])
        return NO;
    return followPath(key, entity, reached, &rows) && rows == nil;
}

BOOL DarlingExpressionGivesObjectIDs(NSExpression *expression) {
    if ([expression expressionType] != NSKeyPathExpressionType)
        return NO;
    return [[[[expression keyPath] componentsSeparatedByString: @"."] lastObject] isEqualToString: @"objectID"];
}

static id rowValue(id value, BOOL ids) {
    if ([value isKindOfClass: [NSManagedObject class]])
        value = [(NSManagedObject *) value objectID];
    if ([value isKindOfClass: [NSManagedObjectID class]])
        return ids ? value : (id) [[[DarlingRow alloc] initWithNode: nil objectID: value] autorelease];
    if (([value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]]
            || [value isKindOfClass: [NSOrderedSet class]]) && holdsObjects(value)) {
        NSMutableArray *members = [NSMutableArray array];

        for (id item in value)
            [members addObject: rowValue(item, ids)];
        return [value isKindOfClass: [NSArray class]] ? (id) members : (id) [NSSet setWithArray: members];
    }
    return value;
}

static NSExpression *rowExpression(NSExpression *expression, BOOL ids) {
    if ([expression expressionType] == NSConstantValueExpressionType) {
        id value = [expression constantValue];
        id replacement = rowValue(value, ids);

        return replacement != value ? [NSExpression expressionForConstantValue: replacement] : expression;
    }
    if ([expression expressionType] == NSAggregateExpressionType) {
        NSMutableArray *elements = [NSMutableArray array];
        BOOL changed = NO;

        for (NSExpression *element in [expression collection]) {
            NSExpression *replacement = rowExpression(element, ids);

            changed = changed || replacement != element;
            [elements addObject: replacement];
        }
        return changed ? [NSExpression expressionForAggregate: elements] : expression;
    }
    return expression;
}

NSPredicate *DarlingRowPredicate(NSPredicate *predicate) {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        NSCompoundPredicate *compound = (NSCompoundPredicate *) predicate;
        NSMutableArray *subpredicates = [NSMutableArray array];

        for (NSPredicate *sub in [compound subpredicates])
            [subpredicates addObject: DarlingRowPredicate(sub)];
        return [[[NSCompoundPredicate alloc] initWithType: [compound compoundPredicateType]
                                            subpredicates: subpredicates] autorelease];
    }
    if ([predicate isKindOfClass: [NSComparisonPredicate class]]) {
        NSComparisonPredicate *comparison = (NSComparisonPredicate *) predicate;
        NSExpression *left = [comparison leftExpression], *right = [comparison rightExpression];
        NSExpression *newLeft = rowExpression(left, DarlingExpressionGivesObjectIDs(right));
        NSExpression *newRight = rowExpression(right, DarlingExpressionGivesObjectIDs(left));

        if (newLeft != left || newRight != right)
            return [[[NSComparisonPredicate alloc] initWithLeftExpression: newLeft
                                                          rightExpression: newRight
                                                                 modifier: [comparison comparisonPredicateModifier]
                                                                     type: [comparison predicateOperatorType]
                                                                  options: [comparison options]] autorelease];
    }
    return predicate;
}
