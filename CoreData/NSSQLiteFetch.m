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

// Fetches as SQL, for what SQL answers exactly as matching the rows would: comparisons of attributes of the entity with
// constants, IN, BETWEEN, nil, the integer operators, to-one relationships compared with objects, and sorting by
// attributes. Everything else is left to the caller. SQL's unknown for NULL is what matching the rows of a SQLite store
// does too (see _DarlingPredicateMatches).

#import "NSSQLiteFetch.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import "NSSQLitePersistentStore-Private.h"
#import "NSEntityDescription-Private.h"
#import "NSManagedObjectID-Private.h"
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSRelationshipDescription.h>

// The orders of the sort selectors, as collations: each compares the strings with its own selector.
static const char *const collationSelectors[] = {
    "compare:", "caseInsensitiveCompare:", "localizedCompare:", "localizedCaseInsensitiveCompare:",
    "localizedStandardCompare:"
};
static const char *const collationNames[] = {
    "DARLING_COMPARE", "DARLING_CASELESS", "DARLING_LOCALIZED", "DARLING_LOCALIZED_CASELESS", "DARLING_STANDARD"
};
enum { collations = 5 };

static int collate(void *selectorName, int firstLength, const void *first, int secondLength, const void *second) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *a = [[[NSString alloc] initWithBytes: first length: firstLength encoding: NSUTF8StringEncoding] autorelease];
    NSString *b = [[[NSString alloc] initWithBytes: second length: secondLength encoding: NSUTF8StringEncoding] autorelease];
    SEL selector = sel_registerName(selectorName);
    int result = (int) ((NSComparisonResult (*)(id, SEL, id)) objc_msgSend)(a, selector, b);

    [pool drain];
    return result;
}

struct Translation {
    DarlingSQLEntity *entity;
    NSPersistentStore *store;
    NSMutableArray *values; // bound to the ?s, in order
};

static BOOL isInteger(NSAttributeType type) {
    return type == NSInteger16AttributeType || type == NSInteger32AttributeType || type == NSInteger64AttributeType
            || type == NSBooleanAttributeType;
}

// The attribute a key path names, with its column; nil for anything else.
static DarlingSQLColumn *columnOf(NSExpression *expression, struct Translation *translation) {
    if ([expression expressionType] != NSKeyPathExpressionType)
        return nil;
    return [translation->entity->attributes objectForKey: [expression keyPath]];
}

// Whether the value compares with a column of the type as SQL compares what is stored.
static BOOL fits(id value, NSAttributeType type) {
    switch (type) {
    case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
    case NSBooleanAttributeType: case NSFloatAttributeType: case NSDoubleAttributeType:
        return [value isKindOfClass: [NSNumber class]] && ![value isKindOfClass: [NSDecimalNumber class]];
    case NSDateAttributeType:
        return [value isKindOfClass: [NSDate class]];
    case NSStringAttributeType:
        return [value isKindOfClass: [NSString class]];
    default:
        return NO;
    }
}

static BOOL constantOf(NSExpression *expression, id *value) {
    if ([expression expressionType] != NSConstantValueExpressionType)
        return NO;
    *value = [expression constantValue];
    if (*value == [NSNull null])
        *value = nil;
    return YES;
}

// SQL for an expression with an integer value made of integer columns and constants, or nil.
static NSString *integerSQL(NSExpression *expression, struct Translation *translation) {
    DarlingSQLColumn *column = columnOf(expression, translation);
    id value = nil;

    if (column != nil)
        return isInteger([column->attribute attributeType]) ? DarlingSQLQuote(column->name) : nil;
    if (constantOf(expression, &value)) {
        if (![value isKindOfClass: [NSNumber class]] || [value isKindOfClass: [NSDecimalNumber class]]
                || strchr("fd", [value objCType][0]) != NULL)
            return nil;
        [translation->values addObject: value];
        return @"?";
    }
    if ([expression expressionType] != NSFunctionExpressionType
            || [[expression operand] expressionType] != NSConstantValueExpressionType
            || [[expression operand] constantValue] != (id) NSClassFromString(@"_NSPredicateUtilities")
            || [[expression arguments] count] != 2)
        return nil;
    NSString *function = [expression function];
    NSString *operatorName = [function isEqualToString: @"bitwiseAnd:with:"] ? @"&"
            : [function isEqualToString: @"bitwiseOr:with:"] ? @"|"
            : [function isEqualToString: @"add:to:"] ? @"+"
            : [function isEqualToString: @"from:subtract:"] ? @"-" : nil;

    if (operatorName == nil)
        return nil;
    NSString *first = integerSQL([[expression arguments] objectAtIndex: 0], translation);
    NSString *second = first != nil ? integerSQL([[expression arguments] objectAtIndex: 1], translation) : nil;

    return second != nil ? [NSString stringWithFormat: @"(%@ %@ %@)", first, operatorName, second] : nil;
}

// The primary key of an object or ID of this store, of the entity or one below it.
static NSNumber *keyOf(id value, NSEntityDescription *entity, NSPersistentStore *store) {
    if ([value isKindOfClass: [NSManagedObject class]])
        value = [(NSManagedObject *) value objectID];
    if (![value isKindOfClass: [NSManagedObjectID class]] || [value isTemporaryID] || [value persistentStore] != store
            || ![[value entity] _isKindOfEntity: entity])
        return nil;
    return [NSNumber numberWithLongLong: [[value referenceObject] longLongValue]];
}

static NSString *comparisonSQL(NSComparisonPredicate *comparison, struct Translation *translation) {
    static NSString *const operators[] = { @"<", @"<=", @">", @">=", @"=", @"<>" };
    NSPredicateOperatorType type = [comparison predicateOperatorType];
    NSExpression *left = [comparison leftExpression], *right = [comparison rightExpression];

    if ([comparison comparisonPredicateModifier] != NSDirectPredicateModifier || [comparison options] != 0)
        return nil;
    // constant first: the other way round
    if ([left expressionType] == NSConstantValueExpressionType && type <= NSNotEqualToPredicateOperatorType) {
        NSExpression *swapped = left;
        NSPredicateOperatorType mirrored[] = { NSGreaterThanPredicateOperatorType, NSGreaterThanOrEqualToPredicateOperatorType,
                NSLessThanPredicateOperatorType, NSLessThanOrEqualToPredicateOperatorType,
                NSEqualToPredicateOperatorType, NSNotEqualToPredicateOperatorType };

        left = right;
        right = swapped;
        type = mirrored[type];
    }

    DarlingSQLColumn *column = columnOf(left, translation);
    DarlingSQLRelation *relation = column == nil && [left expressionType] == NSKeyPathExpressionType
            ? [translation->entity->relations objectForKey: [left keyPath]] : nil;
    NSString *subject = nil;
    id value = nil;

    if (relation != nil) {
        if (relation->kind != DarlingSQLToOne || relation->orderColumn != nil || !constantOf(right, &value)
                || (type != NSEqualToPredicateOperatorType && type != NSNotEqualToPredicateOperatorType))
            return nil;
        subject = DarlingSQLQuote(relation->column);
        if (value != nil) {
            value = keyOf(value, [relation->relationship destinationEntity], translation->store);
            if (value == nil)
                return nil;
        }
    } else if (column != nil) {
        subject = DarlingSQLQuote(column->name);
    }

    NSAttributeType attributeType = column != nil ? [column->attribute attributeType] : NSInteger64AttributeType;

    if (type <= NSNotEqualToPredicateOperatorType) {
        if (subject == nil) {
            subject = integerSQL(left, translation);
            if (subject == nil || !constantOf(right, &value) || !fits(value, NSInteger64AttributeType))
                return nil;
        } else if (relation == nil) {
            if (!constantOf(right, &value) || (value != nil && !fits(value, attributeType)))
                return nil;
        }
        if (value == nil) {
            if (column == nil && relation == nil)
                return nil;
            if (type == NSEqualToPredicateOperatorType)
                return [NSString stringWithFormat: @"%@ IS NULL", subject];
            if (type == NSNotEqualToPredicateOperatorType)
                return [NSString stringWithFormat: @"%@ IS NOT NULL", subject];
            return nil;
        }
        [translation->values addObject: value];
        BOOL ordered = attributeType == NSStringAttributeType && type < NSEqualToPredicateOperatorType;

        return [NSString stringWithFormat: @"%@ %@ ?%@", subject, operators[type],
                         ordered ? @" COLLATE DARLING_COMPARE" : @""];
    }

    if (column == nil || (type != NSInPredicateOperatorType && type != NSBetweenPredicateOperatorType))
        return nil;
    NSMutableArray *members = [NSMutableArray array];

    if ([right expressionType] == NSAggregateExpressionType) {
        for (NSExpression *element in [right collection]) {
            if (!constantOf(element, &value) || value == nil)
                return nil;
            [members addObject: value];
        }
    } else if (constantOf(right, &value) && ([value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]])) {
        for (id member in value)
            [members addObject: member];
    } else
        return nil;
    for (id member in members)
        if (!fits(member, attributeType))
            return nil;

    if (type == NSBetweenPredicateOperatorType) {
        if ([members count] != 2 || attributeType == NSStringAttributeType)
            return nil;
        [translation->values addObjectsFromArray: members];
        return [NSString stringWithFormat: @"(%@ >= ? AND %@ <= ?)", subject, subject];
    }
    // SQL says false, not unknown, for NULL IN nothing; and limits the number of ?s
    if ([members count] == 0 || [members count] > 500)
        return nil;
    NSMutableArray *marks = [NSMutableArray array];

    for (id member in members) {
        [translation->values addObject: member];
        [marks addObject: @"?"];
    }
    return [NSString stringWithFormat: @"%@ IN (%@)", subject, [marks componentsJoinedByString: @","]];
}

static NSString *predicateSQL(NSPredicate *predicate, struct Translation *translation) {
    if ([predicate isKindOfClass: [NSCompoundPredicate class]]) {
        NSCompoundPredicateType type = [(NSCompoundPredicate *) predicate compoundPredicateType];
        NSMutableArray *terms = [NSMutableArray array];

        for (NSPredicate *sub in [(NSCompoundPredicate *) predicate subpredicates]) {
            NSString *term = predicateSQL(sub, translation);

            if (term == nil)
                return nil;
            [terms addObject: [NSString stringWithFormat: @"(%@)", term]];
        }
        if (type == NSNotPredicateType)
            return [terms count] == 1 ? [@"NOT " stringByAppendingString: [terms objectAtIndex: 0]] : nil;
        if ([terms count] == 0)
            return type == NSAndPredicateType ? @"1" : @"0";
        return [terms componentsJoinedByString: type == NSAndPredicateType ? @" AND " : @" OR "];
    }
    if ([predicate isKindOfClass: [NSComparisonPredicate class]])
        return comparisonSQL((NSComparisonPredicate *) predicate, translation);
    if ([predicate isEqual: [NSPredicate predicateWithValue: YES]])
        return @"1";
    if ([predicate isEqual: [NSPredicate predicateWithValue: NO]])
        return @"0";
    return nil;
}

@implementation NSSQLitePersistentStore (DarlingFetch)

- (void) _prepareForFetches {
    _takesSQLFetches = YES;
    for (int i = 0; i < collations; i++)
        sqlite3_create_collation(_database, collationNames[i], SQLITE_UTF8, (void *) collationSelectors[i], collate);
    // a store made before its model named an index gets it now
    if (!_isReadOnly)
        for (NSString *statement in [_schema indexStatements])
            if ([statement hasPrefix: @"CREATE INDEX "])
                [self _run: [@"CREATE INDEX IF NOT EXISTS " stringByAppendingString: [statement substringFromIndex: 13]]];
}

- (NSArray *) _objectIDsOfEntity: (NSEntityDescription *) requested
                      subentities: (BOOL) subentities
                        predicate: (NSPredicate *) predicate
                  sortDescriptors: (NSArray *) descriptors
                           offset: (NSUInteger) offset
                            limit: (NSUInteger) limit
{
    @synchronized (self) {
        DarlingSQLEntity *entity = [_schema entityNamed: [requested name]];

        if (!_takesSQLFetches || _database == NULL || entity == nil || entity->entity != requested)
            return nil;
        struct Translation translation = { entity, self, [NSMutableArray array] };
        NSMutableArray *numbers = [NSMutableArray array], *order = [NSMutableArray array];

        for (DarlingSQLEntity *each in [_schema entities])
            if (each->selected && (each->entity == requested || (subentities && [each->entity _isKindOfEntity: requested])))
                [numbers addObject: [NSNumber numberWithInt: each->number]];
        if ([numbers count] == 0)
            return nil;
        NSString *condition = predicate != nil ? predicateSQL(predicate, &translation) : @"1";

        if (condition == nil)
            return nil;
        for (NSSortDescriptor *descriptor in descriptors) {
            DarlingSQLColumn *column = [entity->attributes objectForKey: [descriptor key]];
            NSString *collation = @"";

            if (column == nil || !(isInteger([column->attribute attributeType])
                    || [column->attribute attributeType] == NSFloatAttributeType
                    || [column->attribute attributeType] == NSDoubleAttributeType
                    || [column->attribute attributeType] == NSDateAttributeType
                    || [column->attribute attributeType] == NSStringAttributeType))
                return nil;
            if ([column->attribute attributeType] == NSStringAttributeType) {
                int i = 0;

                while (i < collations && ![NSStringFromSelector([descriptor selector])
                        isEqualToString: [NSString stringWithUTF8String: collationSelectors[i]]])
                    i++;
                if (i == collations)
                    return nil;
                collation = [NSString stringWithFormat: @" COLLATE %s", collationNames[i]];
            } else if ([descriptor selector] != @selector(compare:))
                return nil; // the string orders are refused for other values
            [order addObject: [NSString stringWithFormat: @"%@%@ %@", DarlingSQLQuote(column->name), collation,
                                        [descriptor ascending] ? @"ASC" : @"DESC"]];
        }

        // + keeps the index of the entity numbers from being chosen over one that narrows the rows
        NSMutableString *sql = [NSMutableString stringWithFormat: @"SELECT Z_PK, Z_ENT FROM %@ WHERE +Z_ENT IN (%@) AND (%@)",
                                                DarlingSQLQuote(entity->table), [numbers componentsJoinedByString: @","], condition];

        if ([order count])
            [sql appendFormat: @" ORDER BY %@", [order componentsJoinedByString: @","]];
        if (offset > 0 || limit > 0)
            [sql appendFormat: @" LIMIT %lld OFFSET %lld", limit > 0 ? (long long) limit : -1LL, (long long) offset];

        sqlite3_stmt *statement = [self _prepare: [sql UTF8String]];

        if (statement == NULL)
            return nil;
        int index = 1;

        for (id value in translation.values) {
            if ([value isKindOfClass: [NSString class]])
                DarlingBindString(statement, index++, value);
            else if ([value isKindOfClass: [NSDate class]])
                sqlite3_bind_double(statement, index++, [value timeIntervalSinceReferenceDate]);
            else if (strchr("fd", [value objCType][0]) != NULL)
                sqlite3_bind_double(statement, index++, [value doubleValue]);
            else
                sqlite3_bind_int64(statement, index++, [value longLongValue]);
        }
        NSMutableArray *result = [NSMutableArray array];
        int status;

        while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
            DarlingSQLEntity *each = [_schema entityNumbered: sqlite3_column_int(statement, 1)];

            [result addObject: [self objectIDForEntity: each->entity
                                       referenceObject: [NSNumber numberWithLongLong: sqlite3_column_int64(statement, 0)]]];
        }
        sqlite3_finalize(statement);
        return status == SQLITE_DONE ? result : nil;
    }
}

@end
