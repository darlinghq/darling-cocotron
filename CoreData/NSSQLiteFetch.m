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

// Fetches as SQL, for what SQL answers exactly as matching the rows would: comparisons of attributes, of the entity or
// reached through to-one relationships, with constants, IN, BETWEEN, nil, the integer and string operators, the rows
// themselves and to-one relationships compared with objects, and sorting by attributes. Everything else is left to the caller. SQL's unknown for NULL is what matching the rows of a SQLite store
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

// DARLING_DATA(value) is the data of a column of an attribute that allows external storage.
static void externalData(sqlite3_context *context, int count, sqlite3_value **arguments) {
    if (sqlite3_value_type(arguments[0]) == SQLITE_NULL) {
        sqlite3_result_null(context);
        return;
    }
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSData *data = [(NSSQLitePersistentStore *) sqlite3_user_data(context)
            _dataOfExternalColumn: sqlite3_value_blob(arguments[0]) length: sqlite3_value_bytes(arguments[0])];

    if (data == nil)
        sqlite3_result_null(context);
    else
        sqlite3_result_blob(context, [data length] ? [data bytes] : "", (int) [data length], SQLITE_TRANSIENT);
    [pool drain];
}

// DARLING_TEST(value, n) is what the n-th string predicate of the fetch says of the value.
static void testString(sqlite3_context *context, int count, sqlite3_value **arguments) {
    NSArray *tests = *(NSArray **) sqlite3_user_data(context);
    NSComparisonPredicate *test = [tests objectAtIndex: sqlite3_value_int(arguments[1])];

    // a missing value is unknown to == and != and simply does not match a string operator
    if (sqlite3_value_type(arguments[0]) == SQLITE_NULL) {
        if ([test predicateOperatorType] <= NSNotEqualToPredicateOperatorType)
            sqlite3_result_null(context);
        else
            sqlite3_result_int(context, 0);
        return;
    }
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *string = [[[NSString alloc] initWithBytes: sqlite3_value_text(arguments[0])
            length: sqlite3_value_bytes(arguments[0]) encoding: NSUTF8StringEncoding] autorelease];

    sqlite3_result_int(context, [test evaluateWithObject: string]);
    [pool drain];
}

struct Translation {
    DarlingSQLSchema *schema;
    DarlingSQLEntity *entity;
    NSPersistentStore *store;
    NSMutableArray *values; // bound to the ?s, in order
    NSMutableArray *tests; // the predicates of DARLING_TEST
    int joins;
};

static BOOL isInteger(NSAttributeType type) {
    return type == NSInteger16AttributeType || type == NSInteger32AttributeType || type == NSInteger64AttributeType
            || type == NSBooleanAttributeType;
}

// What a key path names: an attribute or a to-one relationship of the entity, or of one that to-one relationships lead
// to. The SQL of a column reached through them is a subquery, NULL where one of them leads nowhere.
struct Path {
    DarlingSQLColumn *column;
    DarlingSQLRelation *relation;
    NSString *sql;
};

static struct Path pathOf(NSString *keyPath, struct Translation *translation) {
    struct Path path = { nil, nil, nil };
    NSArray *keys = [keyPath componentsSeparatedByString: @"."];
    DarlingSQLEntity *entity = translation->entity;
    NSString *row = nil; // the SQL of the primary key of the row the path has got to

    for (NSUInteger i = 0; i < [keys count]; i++) {
        NSString *key = [keys objectAtIndex: i];
        DarlingSQLColumn *column = [entity->attributes objectForKey: key];
        DarlingSQLRelation *relation = column == nil ? [entity->relations objectForKey: key] : nil;

        if (column == nil && (relation == nil || relation->kind != DarlingSQLToOne || relation->orderColumn != nil
                || !relation->destination->selected))
            break;
        NSString *name = DarlingSQLQuote(column != nil ? column->name : relation->column);
        NSString *sql;

        if (row == nil)
            sql = [@"t0." stringByAppendingString: name];
        else {
            int join = ++translation->joins;

            sql = [NSString stringWithFormat: @"(SELECT j%d.%@ FROM %@ AS j%d WHERE j%d.Z_PK = %@)", join, name,
                            DarlingSQLQuote(entity->table), join, join, row];
        }
        if (i == [keys count] - 1) {
            path.column = column;
            path.relation = relation;
            path.sql = sql;
        } else if (column != nil)
            break;
        else {
            row = sql;
            entity = relation->destination;
        }
    }
    return path;
}

static struct Path pathOfExpression(NSExpression *expression, struct Translation *translation) {
    struct Path none = { nil, nil, nil };

    return [expression expressionType] == NSKeyPathExpressionType ? pathOf([expression keyPath], translation) : none;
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
    case NSBinaryDataAttributeType:
        return [value isKindOfClass: [NSData class]];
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
    struct Path path = pathOfExpression(expression, translation);
    id value = nil;

    if (path.column != nil)
        return isInteger([path.column->attribute attributeType]) ? path.sql : nil;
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

static BOOL isCollection(id value) {
    return [value isKindOfClass: [NSArray class]] || [value isKindOfClass: [NSSet class]]
            || [value isKindOfClass: [NSOrderedSet class]];
}

// The constant members of the right side of IN and BETWEEN, NSNull for nil; nil when they are not constants.
static NSArray *membersOf(NSExpression *expression) {
    NSMutableArray *members = [NSMutableArray array];
    id value = nil;

    if ([expression expressionType] == NSAggregateExpressionType) {
        for (NSExpression *element in [expression collection]) {
            if (!constantOf(element, &value))
                return nil;
            [members addObject: value ?: [NSNull null]];
        }
    } else if (constantOf(expression, &value) && isCollection(value)) {
        for (id member in value)
            [members addObject: member];
    } else
        return nil;
    return members;
}

// SELF, or the key path for it or for the object ID.
static BOOL isRow(NSExpression *expression) {
    if ([expression expressionType] == NSEvaluatedObjectExpressionType)
        return YES;
    if ([expression expressionType] != NSKeyPathExpressionType)
        return NO;
    NSString *path = [expression keyPath];

    return [path isEqualToString: @"self"] || [path isEqualToString: @"objectID"];
}

typedef enum {
    KeyFound,
    KeyOfNoRow, // the object is no row the store could give
    KeyUnknown
} Key;

// The primary key of an object or ID among the rows of the entity and those below it. A temporary ID, or one of another
// store, is equal to nothing. relation: what is compared is a relationship, not the row; an ID of an unrelated entity is
// then left to the caller.
static Key keyOf(id value, NSEntityDescription *entity, NSPersistentStore *store, BOOL relation, long long *key) {
    if ([value isKindOfClass: [NSManagedObject class]])
        value = [(NSManagedObject *) value objectID];
    if (![value isKindOfClass: [NSManagedObjectID class]])
        return KeyUnknown;
    if ([value isTemporaryID] || [value persistentStore] != store)
        return KeyOfNoRow;
    if (![[value entity] _isKindOfEntity: entity])
        return relation ? KeyUnknown : KeyOfNoRow;
    *key = [[value referenceObject] longLongValue];
    return KeyFound;
}

// The row (SELF) or a to-one relationship compared with objects and IDs: ==, != and IN.
static NSString *objectSQL(NSString *subject, NSEntityDescription *entity, BOOL relation, NSPredicateOperatorType type,
                           NSExpression *right, struct Translation *translation) {
    NSArray *members = nil;
    id value = nil;
    long long key = 0;

    if (type == NSEqualToPredicateOperatorType || type == NSNotEqualToPredicateOperatorType) {
        BOOL equal = type == NSEqualToPredicateOperatorType;

        if (!constantOf(right, &value))
            return nil;
        if (value == nil) // a row is never nil
            return relation ? [NSString stringWithFormat: equal ? @"%@ IS NULL" : @"%@ IS NOT NULL", subject]
                          : (equal ? @"0" : @"1");
        Key found = keyOf(value, entity, translation->store, relation, &key);

        if (found == KeyUnknown)
            return nil;
        if (found == KeyOfNoRow)
            return equal ? @"0" : @"1";
        return [NSString stringWithFormat: equal ? @"%@ = %lld" : @"%@ <> %lld", subject, key];
    }
    if (type != NSInPredicateOperatorType || (members = membersOf(right)) == nil)
        return nil;
    // the keys are written into the statement, which limits the number of ?s but not of these
    NSMutableString *keys = [NSMutableString string];

    for (id member in members) {
        NSString *separator = [keys length] ? @"," : @"";

        if (member == [NSNull null])
            [keys appendFormat: @"%@NULL", separator];
        else {
            Key found = keyOf(member, entity, translation->store, relation, &key);

            if (found == KeyUnknown)
                return nil;
            if (found == KeyFound)
                [keys appendFormat: @"%@%lld", separator, key];
        }
    }
    return [keys length] ? [NSString stringWithFormat: @"%@ IN (%@)", subject, keys] : @"0";
}

static NSString *comparisonSQL(NSComparisonPredicate *comparison, struct Translation *translation) {
    static NSString *const operators[] = { @"<", @"<=", @">", @">=", @"=", @"<>" };
    NSPredicateOperatorType type = [comparison predicateOperatorType];
    NSExpression *left = [comparison leftExpression], *right = [comparison rightExpression];

    if ([comparison comparisonPredicateModifier] != NSDirectPredicateModifier)
        return nil;
    // nothing is in an empty collection, whatever is asked
    if (type == NSInPredicateOperatorType
            && ([left expressionType] == NSKeyPathExpressionType || [left expressionType] == NSEvaluatedObjectExpressionType)) {
        NSArray *members = membersOf(right);

        if (members != nil && [members count] == 0)
            return @"0";
    }
    // the string operators, and equality that ignores case or diacritics: asked of each value
    if (type == NSBeginsWithPredicateOperatorType || type == NSEndsWithPredicateOperatorType
            || type == NSContainsPredicateOperatorType || type == NSLikePredicateOperatorType
            || ([comparison options] != 0 && type >= NSEqualToPredicateOperatorType && type <= NSNotEqualToPredicateOperatorType)) {
        struct Path path = pathOfExpression(left, translation);
        id string = nil;

        if (path.column == nil || [path.column->attribute attributeType] != NSStringAttributeType
                || !constantOf(right, &string) || ![string isKindOfClass: [NSString class]])
            return nil;
        [translation->values addObject: [NSNumber numberWithUnsignedInteger: [translation->tests count]]];
        [translation->tests addObject: [NSComparisonPredicate
                predicateWithLeftExpression: [NSExpression expressionForEvaluatedObject]
                            rightExpression: right modifier: NSDirectPredicateModifier type: type
                                    options: [comparison options]]];
        return [NSString stringWithFormat: @"DARLING_TEST(%@, ?)", path.sql];
    }
    if ([comparison options] != 0)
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

    if (isRow(left))
        return objectSQL(@"t0.Z_PK", translation->entity->entity, NO, type, right, translation);

    struct Path path = pathOfExpression(left, translation);
    DarlingSQLColumn *column = path.column;
    DarlingSQLRelation *relation = path.relation;
    NSString *subject = path.sql;
    id value = nil;

    if (relation != nil)
        return objectSQL(subject, [relation->relationship destinationEntity], YES, type, right, translation);

    NSAttributeType attributeType = column != nil ? [column->attribute attributeType] : NSInteger64AttributeType;

    // the data of a column that may name a file is read before it is compared
    if (attributeType == NSBinaryDataAttributeType && [column->attribute allowsExternalBinaryDataStorage])
        subject = [NSString stringWithFormat: @"DARLING_DATA(%@)", subject];

    if (type <= NSNotEqualToPredicateOperatorType) {
        if (subject == nil) {
            subject = integerSQL(left, translation);
            if (subject == nil || !constantOf(right, &value) || !fits(value, NSInteger64AttributeType))
                return nil;
        } else if (!constantOf(right, &value) || (value != nil && !fits(value, attributeType)))
            return nil;
        if (value == nil) {
            if (column == nil)
                return nil;
            // nil decides these: only a missing value is <= nil or >= nil, and nothing is < or > it
            if (type == NSEqualToPredicateOperatorType || type == NSLessThanOrEqualToPredicateOperatorType
                    || type == NSGreaterThanOrEqualToPredicateOperatorType)
                return [NSString stringWithFormat: @"%@ IS NULL", subject];
            if (type == NSNotEqualToPredicateOperatorType)
                return [NSString stringWithFormat: @"%@ IS NOT NULL", subject];
            return @"0";
        }
        if (attributeType == NSBinaryDataAttributeType && type < NSEqualToPredicateOperatorType)
            return nil;
        [translation->values addObject: value];
        BOOL ordered = attributeType == NSStringAttributeType && type < NSEqualToPredicateOperatorType;

        return [NSString stringWithFormat: @"%@ %@ ?%@", subject, operators[type],
                         ordered ? @" COLLATE DARLING_COMPARE" : @""];
    }

    if (column == nil || (type != NSInPredicateOperatorType && type != NSBetweenPredicateOperatorType))
        return nil;
    NSArray *members = membersOf(right);

    if (members == nil)
        return nil;
    if (type == NSBetweenPredicateOperatorType) {
        if ([members count] != 2 || attributeType == NSStringAttributeType || attributeType == NSBinaryDataAttributeType
                || !fits([members objectAtIndex: 0], attributeType) || !fits([members objectAtIndex: 1], attributeType))
            return nil;
        [translation->values addObjectsFromArray: members];
        return [NSString stringWithFormat: @"(%@ >= ? AND %@ <= ?)", subject, subject];
    }
    // SQLite limits the number of ?s
    if ([members count] > 500)
        return nil;
    NSMutableArray *marks = [NSMutableArray array];

    for (id member in members) {
        if (member == [NSNull null])
            [marks addObject: @"NULL"];
        else if (fits(member, attributeType)) {
            [translation->values addObject: member];
            [marks addObject: @"?"];
        } else
            return nil;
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
    sqlite3_create_function(_database, "DARLING_DATA", 1, SQLITE_UTF8, self, externalData, NULL, NULL);
    sqlite3_create_function(_database, "DARLING_TEST", 2, SQLITE_UTF8, &_fetchTests, testString, NULL, NULL);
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
        struct Translation translation = { _schema, entity, self, [NSMutableArray array], [NSMutableArray array], 0 };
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
            struct Path path = pathOf([descriptor key], &translation);
            DarlingSQLColumn *column = path.column;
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
            [order addObject: [NSString stringWithFormat: @"%@%@ %@", path.sql, collation,
                                        [descriptor ascending] ? @"ASC" : @"DESC"]];
        }

        // + keeps the index of the entity numbers from being chosen over one that narrows the rows
        NSMutableString *sql = [NSMutableString stringWithFormat: @"SELECT Z_PK, Z_ENT FROM %@ AS t0 WHERE +Z_ENT IN (%@) AND (%@)",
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
            else if ([value isKindOfClass: [NSData class]])
                sqlite3_bind_blob(statement, index++, [value length] ? [value bytes] : "", (int) [value length],
                        SQLITE_TRANSIENT);
            else if ([value isKindOfClass: [NSDate class]])
                sqlite3_bind_double(statement, index++, [value timeIntervalSinceReferenceDate]);
            else if (strchr("fd", [value objCType][0]) != NULL)
                sqlite3_bind_double(statement, index++, [value doubleValue]);
            else
                sqlite3_bind_int64(statement, index++, [value longLongValue]);
        }
        NSMutableArray *result = [NSMutableArray array];
        int status;

        _fetchTests = translation.tests;

        while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
            DarlingSQLEntity *each = [_schema entityNumbered: sqlite3_column_int(statement, 1)];

            [result addObject: [self objectIDForEntity: each->entity
                                       referenceObject: [NSNumber numberWithLongLong: sqlite3_column_int64(statement, 0)]]];
        }
        sqlite3_finalize(statement);
        _fetchTests = nil;
        return status == SQLITE_DONE ? result : nil;
    }
}

@end
