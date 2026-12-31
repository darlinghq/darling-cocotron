/*
 * Copyright (C) 2026 Lubos Dolezel
 */

// The rows of the SQLite store. The tables are described in NSSQLiteSchema.m; the values, as macOS stores them
// (QUIRK, same evidence): integers and booleans as integers, dates as seconds since 2001, floating point and decimal
// numbers as reals, strings and URLs as text, UUIDs as their 16 bytes. Binary data of an attribute that allows external
// storage starts with 1 and the data, or is 2, the name of a file in .<store>_SUPPORT/_EXTERNAL_DATA and a zero.
// Test: coredata-sqlite-schema.

#import "NSSQLitePersistentStore-Private.h"
#import "NSOrderedRelationship.h"
#import "NSManagedObjectID-Private.h"
#import "NSEntityDescription-Private.h"
#import <CoreData/NSAtomicStoreCacheNode.h>
#include <limits.h>
#include <math.h>
#include <stdint.h>

// QUIRK: data of an attribute that allows external storage stays in its column up to 131073 bytes and goes to a
// file of its own from 131074 bytes; macOS 26.7.3 does so from 131073 bytes, and each reads the other's rows. Not
// documented. Evidence: black-box observation of the store on macOS 10.14.4 and 26.7.3 (bisected); the older
// behaviour is followed. Test: coredata-store-files.m.
#define EXTERNAL_DATA_SIZE 131074

// QUIRK: the transformer of an attribute turns values into data, except NSSecureUnarchiveFromDataTransformer, its
// subclasses and the other transformers that unarchive from data: they turn data into values, so they run in reverse to
// make the data. The subclasses are documented as the way to allow other classes, the direction is not. A name without a
// transformer works like no name, and a value or data that the transformer refuses with an exception is an error of the
// save or no value. Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/coredata-value-transformers.m
id DarlingTransform(NSAttributeDescription *attribute, id value, BOOL toData) {
    NSString *name = [attribute valueTransformerName];
    NSValueTransformer *transformer = name ? [NSValueTransformer valueTransformerForName:name] : nil;

    if (transformer == nil) {
        name = NSKeyedUnarchiveFromDataTransformerName;
        transformer = [NSValueTransformer valueTransformerForName:name];
    }
    BOOL reversed = [transformer isKindOfClass:[NSSecureUnarchiveFromDataTransformer class]]
        || [name isEqual:NSKeyedUnarchiveFromDataTransformerName] || [name isEqual:NSUnarchiveFromDataTransformerName]
        || [name isEqual:NSSecureUnarchiveFromDataTransformerName];
    @try {
        return reversed == toData ? [transformer reverseTransformedValue:value] : [transformer transformedValue:value];
    } @catch (NSException *refusal) {
        return nil;
    }
}

// "OR REPLACE " and "OR IGNORE " are what a merge policy can ask of a row with the unique values of another.
static const char *conflictClauseOf(NSManagedObject *object) {
    id policy = [[object managedObjectContext] mergePolicy];
    if (![policy isKindOfClass:[NSMergePolicy class]]) return "";
    NSMergePolicyType type = [policy mergeType];
    return type == NSMergeByPropertyObjectTrumpMergePolicyType || type == NSOverwriteMergePolicyType ? "OR REPLACE " : "";
}

@implementation DarlingSQLNode

- initWithObjectID:(NSManagedObjectID *)objectID store:(NSSQLitePersistentStore *)store {
    self = [super initWithObjectID:objectID];
    _store = store;
    return self;
}

// The values may be dropped by another thread at any time: the caller gets them retained.
- (NSMutableDictionary *)propertyCache {
    @synchronized(_store) {
        if (!_loaded)
            [_store _loadNode:self];
        return [[[super propertyCache] retain] autorelease];
    }
}

- valueForKey:(NSString *)key {
    return [[self propertyCache] objectForKey:key];
}

- (void)setValue:value forKey:(NSString *)key {
    [self propertyCache];
    [super setValue:value forKey:key];
}

- (void)setPropertyCache:(NSMutableDictionary *)values {
    _loaded = YES;
    [super setPropertyCache:values];
}

- (void)_unload {
    _loaded = NO;
    [super setPropertyCache:nil];
}

- (void)_leaveStore {
    _store = nil;
}

@end

@implementation NSSQLitePersistentStore (DarlingRows)

- (NSString *)_externalDataDirectory {
    NSString *path = [[self URL] path];
    NSString *support = [NSString stringWithFormat:@".%@_SUPPORT", [[path lastPathComponent] stringByDeletingPathExtension]];
    return [[[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:support]
        stringByAppendingPathComponent:@"_EXTERNAL_DATA"];
}

// The name of the file a stored value refers to, or nil.
static NSString *externalName(const unsigned char *bytes, int length) {
    if (length < 3 || bytes[0] != 2 || bytes[length - 1] != 0 || memchr(bytes + 1, '/', length - 2) || bytes[1] == '.')
        return nil;
    return [NSString stringWithUTF8String:(const char *)bytes + 1];
}

// The data of a value of an attribute that allows external storage, as the column has it: with a byte before it, or
// the name of the file holding it, or bare.
- (NSData *)_dataOfExternalColumn:(const unsigned char *)bytes length:(int)length {
    if (length > 0 && bytes[0] == 1)
        return [NSData dataWithBytes:bytes + 1 length:length - 1];
    NSString *name = externalName(bytes, length);
    if (name != nil)
        return [NSData dataWithContentsOfFile:[[self _externalDataDirectory] stringByAppendingPathComponent:name]];
    return [NSData dataWithBytes:bytes length:length];
}

// Binds what the column has for a value that is not nil; NO for a value the attribute cannot take.
- (BOOL)_bind:(id)value attribute:(NSAttributeDescription *)attribute statement:(sqlite3_stmt *)statement at:(int)index
     newFiles:(NSMutableArray *)newFiles
{
    NSAttributeType type = [attribute attributeType];
    long long integer;
    double real;
    NSData *bytes = nil;
    switch (type) {
        case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType: case NSBooleanAttributeType:
            if (![value isKindOfClass:[NSNumber class]]) return NO;
            integer = [value longLongValue];
            if ((type == NSInteger16AttributeType && (integer < INT16_MIN || integer > INT16_MAX)) ||
                (type == NSInteger32AttributeType && (integer < INT32_MIN || integer > INT32_MAX)) ||
                (type == NSBooleanAttributeType && integer != 0 && integer != 1)) return NO;
            return sqlite3_bind_int64(statement, index, integer) == SQLITE_OK;
        case NSFloatAttributeType: case NSDoubleAttributeType:
            if (![value isKindOfClass:[NSNumber class]]) return NO;
            real = type == NSFloatAttributeType ? [value floatValue] : [value doubleValue];
            if (!isfinite(real)) return NO;
            return sqlite3_bind_double(statement, index, real) == SQLITE_OK;
        case NSDateAttributeType:
            if (![value isKindOfClass:[NSDate class]] || !isfinite(real = [value timeIntervalSinceReferenceDate])) return NO;
            return sqlite3_bind_double(statement, index, real) == SQLITE_OK;
        case NSDecimalAttributeType: {
            if (![value isKindOfClass:[NSNumber class]]) return NO;
            NSDecimal decimal = [value decimalValue];
            // QUIRK: a number that is no decimal (NaN, or beyond a decimal's range) is saved, as the text NaN. Observed
            // on stores of macOS 10.14.4 and 26.7.3. Test: coredata-sqlite-decimal.
            if (NSDecimalIsNotANumber(&decimal) || (![value isKindOfClass:[NSDecimalNumber class]] &&
                    !(fabs([value doubleValue]) <= [[NSDecimalNumber maximumDecimalNumber] doubleValue])))
                return DarlingBindString(statement, index, @"NaN") == SQLITE_OK;
            // QUIRK: the column keeps what a double or a 64-bit integer holds, so most other decimals are read back with
            // 15 digits. Same evidence and test.
            return DarlingBindString(statement, index, NSDecimalString(&decimal, nil)) == SQLITE_OK;
        }
        case NSStringAttributeType:
            return [value isKindOfClass:[NSString class]] && DarlingBindString(statement, index, value) == SQLITE_OK;
        case NSURIAttributeType:
            return [value isKindOfClass:[NSURL class]] && [[value scheme] length]
                && DarlingBindString(statement, index, [value absoluteString]) == SQLITE_OK;
        case NSUUIDAttributeType: {
            if (![value isKindOfClass:[NSUUID class]]) return NO;
            uuid_t uuid;
            [value getUUIDBytes:uuid];
            bytes = [NSData dataWithBytes:uuid length:sizeof(uuid)]; break;
        }
        case NSBinaryDataAttributeType:
            if (![value isKindOfClass:[NSData class]]) return NO;
            bytes = value;
            if ([attribute allowsExternalBinaryDataStorage]) {
                NSMutableData *stored = [NSMutableData data];
                if ([bytes length] < EXTERNAL_DATA_SIZE) {
                    [stored appendBytes:"\1" length:1];
                    [stored appendData:bytes];
                } else {
                    NSString *name = [[NSUUID UUID] UUIDString], *directory = [self _externalDataDirectory];
                    NSString *file = [directory stringByAppendingPathComponent:name];
                    if (![[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES
                                                                    attributes:nil error:NULL]
                        || ![bytes writeToFile:file atomically:YES])
                        return NO;
                    [newFiles addObject:file];
                    [stored appendBytes:"\2" length:1];
                    [stored appendBytes:[name UTF8String] length:strlen([name UTF8String]) + 1];
                }
                bytes = stored;
            }
            break;
        case NSTransformableAttributeType:
            bytes = DarlingTransform(attribute, value, YES);
            if (![bytes isKindOfClass:[NSData class]]) {
                _transformerRefused = YES;
                return NO;
            }
            break;
        default: return NO;
    }
    return bytes && [bytes length] <= INT_MAX
        && sqlite3_bind_blob(statement, index, [bytes length] ? [bytes bytes] : "", (int)[bytes length], SQLITE_TRANSIENT) == SQLITE_OK;
}

// The value of a column that is not NULL, or nil.
- (id)_value:(sqlite3_stmt *)statement at:(int)index attribute:(NSAttributeDescription *)attribute {
    switch ([attribute attributeType]) {
        case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
            return [NSNumber numberWithLongLong:sqlite3_column_int64(statement, index)];
        case NSBooleanAttributeType: return [NSNumber numberWithBool:sqlite3_column_int64(statement, index) != 0];
        case NSFloatAttributeType: return [NSNumber numberWithFloat:sqlite3_column_double(statement, index)];
        case NSDoubleAttributeType: return [NSNumber numberWithDouble:sqlite3_column_double(statement, index)];
        case NSDateAttributeType:
            return [NSDate dateWithTimeIntervalSinceReferenceDate:sqlite3_column_double(statement, index)];
        case NSDecimalAttributeType:
            if (sqlite3_column_type(statement, index) != SQLITE_FLOAT)
                {
                NSString *string = DarlingColumnString(statement, index);
                return [string isEqual:@"NaN"] ? [NSDecimalNumber notANumber] : [NSDecimalNumber decimalNumberWithString:string];
            }
            // 15 digits, as many as a double keeps
            return [NSDecimalNumber decimalNumberWithString:
                [NSString stringWithFormat:@"%.15g", sqlite3_column_double(statement, index)]];
        case NSStringAttributeType: return DarlingColumnString(statement, index);
        case NSURIAttributeType: {
            NSString *string = DarlingColumnString(statement, index);
            return string ? [NSURL URLWithString:string] : nil;
        }
        case NSUUIDAttributeType:
            if (sqlite3_column_bytes(statement, index) != sizeof(uuid_t)) return nil;
            return [[[NSUUID alloc] initWithUUIDBytes:sqlite3_column_blob(statement, index)] autorelease];
        default: break;
    }
    const unsigned char *bytes = sqlite3_column_blob(statement, index);
    int length = sqlite3_column_bytes(statement, index);
    if ([attribute attributeType] != NSTransformableAttributeType && [attribute allowsExternalBinaryDataStorage])
        return [self _dataOfExternalColumn:bytes length:length];
    NSData *data = [NSData dataWithBytes:bytes length:length];
    if ([attribute attributeType] == NSTransformableAttributeType)
        return DarlingTransform(attribute, data, NO);
    return data;
}

static NSDictionary *columnsByName(sqlite3_stmt *statement) {
    NSMutableDictionary *columns = [NSMutableDictionary dictionary];
    for (int i = 0; i < sqlite3_column_count(statement); i++)
        [columns setObject:[NSNumber numberWithInt:i] forKey:[[NSString stringWithUTF8String:sqlite3_column_name(statement, i)] uppercaseString]];
    return columns;
}

static int columnIndex(NSDictionary *columns, NSString *name) {
    NSNumber *index = [columns objectForKey:[name uppercaseString]];
    return index ? [index intValue] : -1;
}

// The node of the row with the given primary key, when it is an object of the entity.
static NSAtomicStoreCacheNode *nodeOf(NSDictionary *tables, DarlingSQLEntity *entity, long long number) {
    NSAtomicStoreCacheNode *node = [[tables objectForKey:entity->table] objectForKey:[NSNumber numberWithLongLong:number]];
    return node && [[[node objectID] entity] _isKindOfEntity:entity->entity] ? node : nil;
}

// The attributes of an entity and where the statement has their columns: found once, not for each row.
static NSArray *layoutOf(DarlingSQLEntity *entity, NSDictionary *columns) {
    NSMutableArray *layout = [NSMutableArray array];
    for (NSString *name in entity->attributes) {
        DarlingSQLColumn *column = [entity->attributes objectForKey:name];
        int index = columnIndex(columns, column->name);
        if (index >= 0)
            [layout addObject:[NSArray arrayWithObjects:name, [NSNumber numberWithInt:index], column->attribute, nil]];
    }
    return layout;
}

static void addTarget(NSMutableDictionary *cache, NSString *name, NSAtomicStoreCacheNode *target, BOOL ordered) {
    NSMutableSet *set = [cache objectForKey:name];
    if (set == nil) {
        set = DarlingMembers(ordered);
        [cache setObject:set forKey:name];
    }
    [set addObject:target];
}

// The node the store has of a row of the entity's table, or nil.
- (NSAtomicStoreCacheNode *)_cachedNodeInTable:(NSString *)table number:(NSNumber *)number {
    for (DarlingSQLEntity *entity in [_schema entities]) {
        if (!entity->selected || ![entity->table isEqual:table])
            continue;
        NSManagedObjectID *objectID = [[_objectIDTable objectForKey:[entity->entity name]] objectForKey:number];
        NSAtomicStoreCacheNode *node = objectID ? [_objectIDToCacheNode objectForKey:objectID] : nil;
        if (node != nil)
            return node;
    }
    return nil;
}

// New nodes with the values of the rows whose numbers wanted has by table, as nodes by object ID. A row points to rows
// that were not read by the nodes the store already has.
- (NSDictionary *)_readNodesOfRows:(NSDictionary *)wanted error:(NSError **)error {
    NSMutableDictionary *tables = [NSMutableDictionary dictionary]; // table -> number -> node
    NSMutableDictionary *nodes = [NSMutableDictionary dictionary], *caches = [NSMutableDictionary dictionary];
    NSMutableArray *references = [NSMutableArray array]; // relation, owner's table, owner's number, target's number
    NSArray *relations = [_schema relations];
    BOOL failed = NO;
    BOOL transaction = sqlite3_get_autocommit(_database) && [self _execute:"BEGIN"];

    for (DarlingSQLEntity *root in [_schema roots]) {
        NSMutableDictionary *rows = [NSMutableDictionary dictionary];
        [tables setObject:rows forKey:root->table];
        NSSet *only = [wanted objectForKey:root->table];
        if ([only count] == 0)
            continue;
        NSString *where = [NSString stringWithFormat:@" WHERE Z_PK IN (%@)", [[only allObjects] componentsJoinedByString:@","]];
        sqlite3_stmt *statement = [self _prepare:[[NSString stringWithFormat:@"SELECT * FROM %@%@",
            DarlingSQLQuote(root->table), where] UTF8String]];
        if (!statement) { failed = YES; break; }
        NSDictionary *columns = columnsByName(statement);
        int key = columnIndex(columns, @"Z_PK"), type = columnIndex(columns, @"Z_ENT"), status;
        NSMutableDictionary *layouts = [NSMutableDictionary dictionary]; // entity name -> [name, index, attribute]...
        int indexes[[relations count] + 1]; // where the statement has the column of each relation
        for (NSUInteger i = 0; i < [relations count]; i++) {
            NSString *column = ((DarlingSQLRelation *)[relations objectAtIndex:i])->column;
            indexes[i] = column ? columnIndex(columns, column) : -1;
        }
        while (key >= 0 && type >= 0 && (status = sqlite3_step(statement)) == SQLITE_ROW) {
            NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
            DarlingSQLEntity *entity = [_schema entityNumbered:sqlite3_column_int(statement, type)];
            if (entity == nil || !entity->selected || entity->root != root) {
                [pool drain];
                continue;
            }
            long long number = sqlite3_column_int64(statement, key);
            NSNumber *reference = [NSNumber numberWithLongLong:number];
            NSManagedObjectID *objectID = [self objectIDForEntity:entity->entity referenceObject:reference];
            NSAtomicStoreCacheNode *node = [[[NSAtomicStoreCacheNode alloc] initWithObjectID:objectID] autorelease];
            NSMutableDictionary *cache = [NSMutableDictionary dictionary];
            [rows setObject:node forKey:reference];
            [nodes setObject:node forKey:objectID];
            [caches setObject:cache forKey:objectID];
            NSArray *layout = [layouts objectForKey:[entity->entity name]];
            if (layout == nil) {
                layout = layoutOf(entity, columns);
                [layouts setObject:layout forKey:[entity->entity name]];
            }
            for (NSArray *item in layout) {
                int index = [[item objectAtIndex:1] intValue];
                if (sqlite3_column_type(statement, index) == SQLITE_NULL)
                    continue;
                // nil for data that cannot be read any more, or a class a transformer does not allow
                id value = [self _value:statement at:index attribute:[item objectAtIndex:2]];
                if (value != nil)
                    [cache setObject:value forKey:[item objectAtIndex:0]];
            }
            NSUInteger relationNumber = 0;
            for (NSUInteger next = 0; next < [relations count]; next++) {
                DarlingSQLRelation *relation = [relations objectAtIndex:next];
                relationNumber = next;
                // to-many relationships are read by their keys below
                if (relation->kind != DarlingSQLToOne || ![relation->table isEqual:root->table])
                    continue;
                int index = indexes[relationNumber];
                if (index < 0 || sqlite3_column_type(statement, index) == SQLITE_NULL)
                    continue;
                NSNumber *other = [NSNumber numberWithLongLong:sqlite3_column_int64(statement, index)];
                if ([entity->entity _isKindOfEntity:relation->source->entity])
                    [references addObject:[NSArray arrayWithObjects:relation, reference, other, nil]];
            }
            [pool drain];
        }
        if (key < 0 || type < 0 || status != SQLITE_DONE)
            failed = YES;
        sqlite3_finalize(statement);
        if (failed) break;
    }
    for (DarlingSQLRelation *relation in relations) {
        BOOL join = relation->kind == DarlingSQLJoin;
        if (failed || !join && relation->kind != DarlingSQLForeign)
            continue;
        NSSet *owners = [wanted objectForKey:relation->source->table];
        if ([owners count] == 0)
            continue;
        NSString *ownerColumn = join ? relation->ownerColumn : relation->column;
        NSString *targetColumn = join ? relation->targetColumn : @"Z_PK";
        // equal or missing keys, which another writer may leave, go by the object's number
        NSString *order = relation->orderColumn ? [NSString stringWithFormat:@" ORDER BY %@,%@",
            DarlingSQLQuote(relation->orderColumn), DarlingSQLQuote(targetColumn)] : @"";
        NSString *which = [NSString stringWithFormat:@"IN (%@)", [[owners allObjects] componentsJoinedByString:@","]];
        sqlite3_stmt *statement = [self _prepare:[[NSString stringWithFormat:@"SELECT %@,%@ FROM %@ WHERE %@ %@%@",
            DarlingSQLQuote(ownerColumn), DarlingSQLQuote(targetColumn), DarlingSQLQuote(relation->table),
            DarlingSQLQuote(ownerColumn), which, order] UTF8String]];
        if (!statement) { failed = YES; break; }
        int status;
        while ((status = sqlite3_step(statement)) == SQLITE_ROW)
            [references addObject:[NSArray arrayWithObjects:relation,
                [NSNumber numberWithLongLong:sqlite3_column_int64(statement, 0)],
                [NSNumber numberWithLongLong:sqlite3_column_int64(statement, 1)], nil]];
        failed = status != SQLITE_DONE;
        sqlite3_finalize(statement);
    }
    if (transaction)
        [self _execute:"COMMIT"];
    if (failed) {
        DarlingStoreError(error, NSPersistentStoreOpenError);
        return nil;
    }
    // a key without a row, as other writers may leave, is no relationship
    for (NSArray *reference in references) {
        DarlingSQLRelation *relation = [reference objectAtIndex:0];
        long long owner = [[reference objectAtIndex:1] longLongValue], target = [[reference objectAtIndex:2] longLongValue];
        NSAtomicStoreCacheNode *from = nodeOf(tables, relation->source, owner), *to = nodeOf(tables, relation->destination, target);
        if (from != nil && to == nil) {
            NSNumber *number = [NSNumber numberWithLongLong:target];
            if (![[wanted objectForKey:relation->destination->table] containsObject:number]) {
                to = [self _cachedNodeInTable:relation->destination->table number:number];
                if (to != nil && ![[[to objectID] entity] _isKindOfEntity:relation->destination->entity])
                    to = nil;
            }
        }
        if (from == nil || to == nil)
            continue;
        NSMutableDictionary *cache = [caches objectForKey:[from objectID]];
        NSString *name = [relation->relationship name];
        if ([relation->relationship isToMany])
            addTarget(cache, name, to, [relation->relationship isOrdered]);
        else
            [cache setObject:to forKey:name];
    }
    for (NSManagedObjectID *objectID in nodes)
        [[nodes objectForKey:objectID] setPropertyCache:[caches objectForKey:objectID]];
    return nodes;
}

// Adds the rows a node's relationships lead to.
- (void)_addRowsRelatedTo:(NSAtomicStoreCacheNode *)node to:(NSMutableDictionary *)rows {
    for (id value in [[node propertyCache] allValues]) {
        if ([value isKindOfClass:[NSAtomicStoreCacheNode class]])
            [self _addRow:[value objectID] to:rows];
        else if ([value isKindOfClass:[NSSet class]])
            for (NSAtomicStoreCacheNode *member in value)
                [self _addRow:[member objectID] to:rows];
    }
}

- (void)_addRow:(NSManagedObjectID *)objectID to:(NSMutableDictionary *)rows {
    NSString *table = [_schema entityNamed:[[objectID entity] name]]->table;
    NSMutableSet *numbers = [rows objectForKey:table];
    if (numbers == nil) {
        numbers = [NSMutableSet set];
        [rows setObject:numbers forKey:table];
    }
    [numbers addObject:[NSNumber numberWithLongLong:[[objectID referenceObject] longLongValue]]];
}

- (NSAtomicStoreCacheNode *)_cachedNodeOfID:(NSManagedObjectID *)objectID {
    return [_objectIDToCacheNode objectForKey:objectID];
}

// The rows whose nodes a save of the object changes, noted before it writes: its own, those it is related to, and
// those it is to be related to with what they are related to now.
- (void)_addRowsChangedBy:(NSManagedObject *)object values:(NSDictionary *)values to:(NSMutableDictionary *)rows {
    NSManagedObjectID *objectID = [object objectID];
    [self _addRow:objectID to:rows];
    [self _addRowsRelatedTo:[self _cachedNodeOfID:objectID] to:rows];
    for (id value in [values allValues]) {
        NSArray *targets = [value isKindOfClass:[NSManagedObjectID class]] ? [NSArray arrayWithObject:value]
            : [value isKindOfClass:[NSSet class]] ? [value allObjects] : nil;
        for (id target in targets) {
            if (![target isKindOfClass:[NSManagedObjectID class]])
                break;
            NSString *table = [_schema entityNamed:[[target entity] name]]->table;
            if ([[rows objectForKey:table] containsObject:[NSNumber numberWithLongLong:[[target referenceObject] longLongValue]]])
                continue;
            [self _addRow:target to:rows];
            [self _addRowsRelatedTo:[self _cachedNodeOfID:target] to:rows];
        }
    }
}

// Whether a save of these objects can change rows they do not lead to: through a relationship without an inverse, or
// by replacing a row with the same unique values.
- (BOOL)_savingMayChangeAnyRow:(NSArray *)objects {
    for (NSManagedObject *object in objects) {
        NSEntityDescription *entity = [object entity];
        if (*conflictClauseOf(object) != 0)
            for (NSEntityDescription *each = entity; each != nil; each = [each superentity])
                if ([[each uniquenessConstraints] count] != 0)
                    return YES;
        for (DarlingSQLRelation *relation in [_schema relations])
            if ([relation->relationship inverseRelationship] == nil
                    && ([entity _isKindOfEntity:relation->source->entity] || [entity _isKindOfEntity:relation->destination->entity]))
                return YES;
    }
    return NO;
}

// The nodes of the rows forget their values, deleted objects' go, and inserted ones get theirs.
- (void)_updateNodesOfRows:(NSDictionary *)rows inserted:(NSSet *)inserted deleted:(NSSet *)deleted {
    for (NSString *table in rows)
        for (NSNumber *number in [rows objectForKey:table])
            [self _unloadNode:[self _cachedNodeInTable:table number:number]];
    for (NSManagedObject *object in deleted) {
        NSAtomicStoreCacheNode *node = [self _cachedNodeOfID:[object objectID]];
        if (node != nil) {
            [_cacheNodes removeObject:node];
            [_objectIDToCacheNode removeObjectForKey:[object objectID]];
        }
    }
    NSMutableSet *nodes = [NSMutableSet set];
    for (NSManagedObject *object in inserted)
        if (![deleted containsObject:object] && [self _cachedNodeOfID:[object objectID]] == nil)
            [nodes addObject:[[[DarlingSQLNode alloc] initWithObjectID:[object objectID] store:self] autorelease]];
    [self addCacheNodes:nodes];
}

// A node without values for every row, keeping those the store has.
- (NSDictionary *)_readNodes:(NSError **)error {
    NSMutableDictionary *nodes = [NSMutableDictionary dictionary];
    for (DarlingSQLEntity *root in [_schema roots]) {
        sqlite3_stmt *statement = [self _prepare:[[NSString stringWithFormat:@"SELECT Z_PK, Z_ENT FROM %@",
            DarlingSQLQuote(root->table)] UTF8String]];
        int status = SQLITE_ERROR;
        while (statement && (status = sqlite3_step(statement)) == SQLITE_ROW) {
            DarlingSQLEntity *entity = [_schema entityNumbered:sqlite3_column_int(statement, 1)];
            if (entity == nil || !entity->selected || entity->root != root)
                continue;
            NSManagedObjectID *objectID = [self objectIDForEntity:entity->entity
                                                  referenceObject:[NSNumber numberWithLongLong:sqlite3_column_int64(statement, 0)]];
            NSAtomicStoreCacheNode *node = [self _cachedNodeOfID:objectID];
            if (node == nil)
                node = [[[DarlingSQLNode alloc] initWithObjectID:objectID store:self] autorelease];
            [nodes setObject:node forKey:objectID];
        }
        sqlite3_finalize(statement);
        if (status != SQLITE_DONE) {
            DarlingStoreError(error, NSPersistentStoreOpenError);
            return nil;
        }
    }
    return nodes;
}

- (void)_unloadNode:(NSAtomicStoreCacheNode *)node {
    if ([node isKindOfClass:[DarlingSQLNode class]])
        [(DarlingSQLNode *)node _unload];
}

- (void)_unloadAll {
    for (DarlingSQLNode *node in _loadedNodes)
        [node _unload];
    [_loadedNodes removeAllObjects];
}

// Reads the values of those of the nodes that have none. Of the rows read, the store keeps a number; the ones read
// longest ago forget their values again, so that memory does not grow with the database.
- (void)_loadNodes:(NSArray *)nodes {
    @synchronized(self) {
        NSMutableDictionary *wanted = [NSMutableDictionary dictionary];
        NSMutableArray *empty = [NSMutableArray array];
        for (DarlingSQLNode *node in nodes)
            if ([node isKindOfClass:[DarlingSQLNode class]] && !node->_loaded) {
                [empty addObject:node];
                [self _addRow:[node objectID] to:wanted];
            }
        if ([empty count] == 0 || _database == NULL)
            return;
        NSDictionary *read = [self _readNodesOfRows:wanted error:NULL];
        if (read == nil)
            return;
        for (DarlingSQLNode *node in empty) {
            NSAtomicStoreCacheNode *fresh = [read objectForKey:[node objectID]];
            NSMutableDictionary *values = [NSMutableDictionary dictionary];
            NSDictionary *cache = [fresh propertyCache];
            // related rows are the store's nodes, not those just read with them
            for (NSString *name in cache) {
                id value = [cache objectForKey:name];
                if ([value isKindOfClass:[NSAtomicStoreCacheNode class]])
                    value = [self _cachedNodeOfID:[value objectID]];
                else if ([value isKindOfClass:[NSSet class]] && [[value anyObject] isKindOfClass:[NSAtomicStoreCacheNode class]]) {
                    NSMutableSet *members = DarlingMembers([value isKindOfClass:[DarlingOrderedMembers class]]);
                    for (NSAtomicStoreCacheNode *member in value) {
                        NSAtomicStoreCacheNode *known = [self _cachedNodeOfID:[member objectID]];
                        if (known != nil)
                            [members addObject:known];
                    }
                    value = members;
                }
                if (value != nil)
                    [values setObject:value forKey:name];
            }
            [node setPropertyCache:values];
            [_loadedNodes addObject:node];
        }
        // the nodes just read refer to each other
        for (NSAtomicStoreCacheNode *fresh in [read allValues])
            [fresh setPropertyCache:nil];
        while ([_loadedNodes count] > DarlingLoadedRows) {
            [(DarlingSQLNode *)[_loadedNodes objectAtIndex:0] _unload];
            [_loadedNodes removeObjectAtIndex:0];
        }
    }
}

// Reads a node asked for, with the ones of the rows that follow it, which are likely to be asked for next.
- (void)_loadNode:(DarlingSQLNode *)node {
    @synchronized(self) {
        NSString *table = [_schema entityNamed:[[[node objectID] entity] name]]->table;
        long long number = [[[node objectID] referenceObject] longLongValue];
        NSMutableArray *nodes = [NSMutableArray arrayWithObject:node];
        for (long long next = number + 1; next < number + DarlingReadAhead; next++) {
            NSAtomicStoreCacheNode *following = [self _cachedNodeInTable:table number:[NSNumber numberWithLongLong:next]];
            if (following != nil)
                [nodes addObject:following];
        }
        [self _loadNodes:nodes];
    }
}

- (BOOL)_createTables {
    for (NSString *statement in [_schema creationStatements])
        if (![self _run:statement])
            return NO;
    if (![self _execute:"CREATE TABLE Z_PRIMARYKEY (Z_ENT INTEGER PRIMARY KEY, Z_NAME VARCHAR, Z_SUPER INTEGER, Z_MAX INTEGER);"
                        "CREATE TABLE Z_METADATA (Z_VERSION INTEGER PRIMARY KEY, Z_UUID VARCHAR(255), Z_PLIST BLOB);"
                        "CREATE TABLE Z_MODELCACHE (Z_CONTENT BLOB)"])
        return NO;
    for (DarlingSQLEntity *entity in [_schema entities]) {
        sqlite3_stmt *statement = [self _prepare:"INSERT INTO Z_PRIMARYKEY VALUES(?,?,?,0)"];
        BOOL success = statement && sqlite3_bind_int(statement, 1, entity->number) == SQLITE_OK
            && DarlingBindString(statement, 2, [entity->entity name]) == SQLITE_OK
            && sqlite3_bind_int(statement, 3, entity->superNumber) == SQLITE_OK && sqlite3_step(statement) == SQLITE_DONE;
        sqlite3_finalize(statement);
        if (!success)
            return NO;
    }
    return YES;
}

// The files the external storage columns of a row refer to.
- (void)_addFilesOf:(DarlingSQLEntity *)entity number:(long long)number keys:(NSArray *)keys to:(NSMutableArray *)files {
    for (NSString *name in keys) {
        DarlingSQLColumn *column = [entity->attributes objectForKey:name];
        if (column == nil || ![column->attribute allowsExternalBinaryDataStorage])
            continue;
        sqlite3_stmt *statement = [self _prepare:[[NSString stringWithFormat:@"SELECT %@ FROM %@ WHERE Z_PK=%lld",
            DarlingSQLQuote(column->name), DarlingSQLQuote(entity->table), number] UTF8String]];
        if (statement && sqlite3_step(statement) == SQLITE_ROW) {
            NSString *file = externalName(sqlite3_column_blob(statement, 0), sqlite3_column_bytes(statement, 0));
            if (file != nil)
                [files addObject:[[self _externalDataDirectory] stringByAppendingPathComponent:file]];
        }
        sqlite3_finalize(statement);
    }
}

// The column of the ordering keys that an ordered inverse keeps beside a to-one relationship's column.
- (NSString *)_orderColumnBeside:(DarlingSQLRelation *)toOne {
    for (DarlingSQLRelation *relation in [_schema relations])
        if (relation->kind == DarlingSQLForeign && relation->orderColumn != nil && [relation->table isEqual:toOne->table]
            && [relation->column isEqual:toOne->column])
            return relation->orderColumn;
    return nil;
}

- (BOOL)_writeRow:(DarlingSQLEntity *)entity number:(long long)number version:(long long)version
           values:(NSDictionary *)values keys:(NSArray *)keys inserted:(BOOL)inserted
         newFiles:(NSMutableArray *)newFiles oldFiles:(NSMutableArray *)oldFiles conflicts:(const char *)conflicts
{
    NSMutableArray *columns = [NSMutableArray array], *bound = [NSMutableArray array];
    NSMutableString *cleared = [NSMutableString string];
    for (NSString *name in keys) {
        DarlingSQLColumn *column = [entity->attributes objectForKey:name];
        DarlingSQLRelation *relation = [entity->relations objectForKey:name];
        if (column != nil) {
            id value = [values objectForKey:name];
            if (value == nil && ![column->attribute isOptional]) return NO;
            [columns addObject:column->name];
            [bound addObject:value ? [NSArray arrayWithObjects:value, column->attribute, nil] : [NSArray array]];
        } else if (relation != nil && relation->kind == DarlingSQLToOne) {
            NSManagedObjectID *target = [values objectForKey:name];
            DarlingSQLEntity *destination = nil;
            if (target != nil) {
                destination = [_schema entityNamed:[[target entity] name]];
                if ([target isTemporaryID] || [target persistentStore] != self || destination == nil
                    || ![[target entity] _isKindOfEntity:[relation->relationship destinationEntity]])
                    return NO;
            }
            // a row that leaves one owner of an ordered relationship has no place with the next yet
            NSString *order = inserted ? nil : [self _orderColumnBeside:relation];
            if (order != nil)
                [cleared appendFormat:@",%@=CASE WHEN %@ IS %@ THEN %@ ELSE NULL END", DarlingSQLQuote(order),
                    DarlingSQLQuote(relation->column), target ? [[target referenceObject] description] : @"NULL",
                    DarlingSQLQuote(order)];
            [columns addObject:relation->column];
            [bound addObject:target ? [NSArray arrayWithObject:[target referenceObject]] : [NSArray array]];
            if (relation->entityColumn != nil) {
                [columns addObject:relation->entityColumn];
                [bound addObject:target ? [NSArray arrayWithObject:[NSNumber numberWithInt:destination->number]] : [NSArray array]];
            }
        }
    }
    NSMutableString *sql = [NSMutableString string];
    if (inserted) {
        [sql appendFormat:@"INSERT %sINTO %@ (Z_PK,Z_ENT,Z_OPT", conflicts, DarlingSQLQuote(entity->table)];
        for (NSString *column in columns)
            [sql appendFormat:@",%@", DarlingSQLQuote(column)];
        [sql appendFormat:@") VALUES(%lld,%d,%lld", number, entity->number, version];
        for (unsigned i = 0; i < [columns count]; i++)
            [sql appendString:@",?"];
        [sql appendString:@")"];
    } else {
        [self _addFilesOf:entity number:number keys:keys to:oldFiles];
        [sql appendFormat:@"UPDATE %s%@ SET Z_OPT=%lld", conflicts, DarlingSQLQuote(entity->table), version + 1];
        for (NSString *column in columns)
            [sql appendFormat:@",%@=?", DarlingSQLQuote(column)];
        [sql appendString:cleared];
        // The context has settled conflicts before; this catches a row written since.
        [sql appendFormat:@" WHERE Z_PK=%lld AND Z_ENT=%d AND ifnull(Z_OPT,1)=%lld", number, entity->number, version];
    }
    sqlite3_stmt *statement = [self _prepare:[sql UTF8String]];
    BOOL success = statement != NULL;
    int index = 1;
    for (NSArray *item in bound) {
        if (!success) break;
        if ([item count] == 2)
            success = [self _bind:[item objectAtIndex:0] attribute:[item objectAtIndex:1] statement:statement at:index
                         newFiles:newFiles];
        else if ([item count] == 1)
            success = sqlite3_bind_int64(statement, index, [[item objectAtIndex:0] longLongValue]) == SQLITE_OK;
        index++;
    }
    // a row left out for another of the same unique values is what "OR IGNORE " asks for
    success = success && sqlite3_step(statement) == SQLITE_DONE && (sqlite3_changes(_database) == 1 || strstr(conflicts, "IGNORE"));
    sqlite3_finalize(statement);
    return success;
}

// Ordering keys for members whose keys are now those given, 0 for none: as many of them as are in order stay, so that
// a move writes few rows, and the others go between them, as macOS does it: 1024 apart at either end, halfway between
// two, the first of a new list at 2048. Without room every key is given anew.
static void orderKeys(long long *keys, NSUInteger count) {
    // length[i] is that of the longest increasing run of keys that starts at i; head[n] the highest key starting one of n
    NSUInteger *length = calloc(count, sizeof(*length)), longest = 0;
    long long *head = calloc(count + 1, sizeof(*head));
    char *stays = calloc(count, 1);

    for (NSUInteger i = count; i-- > 0; ) {
        if (keys[i] <= 0)
            continue;
        NSUInteger low = 0, high = longest;
        while (low < high) {
            NSUInteger middle = (low + high) / 2;
            if (head[middle + 1] > keys[i]) low = middle + 1; else high = middle;
        }
        length[i] = low + 1;
        if (low + 1 > longest) { longest = low + 1; head[longest] = keys[i]; }
        else if (keys[i] > head[low + 1]) head[low + 1] = keys[i];
    }
    // of the longest runs the one of the earliest members stays
    long long last = 0;
    NSUInteger needed = longest;
    for (NSUInteger i = 0; i < count && needed > 0; i++)
        if (length[i] >= needed && keys[i] > last) {
            stays[i] = 1;
            last = keys[i];
            needed--;
        }
    BOOL anew = longest == 0;
    for (NSUInteger start = 0; !anew && start < count; ) {
        if (stays[start]) { start++; continue; }
        NSUInteger end = start;
        while (end < count && !stays[end]) end++;
        long long run = end - start, low = start > 0 ? keys[start - 1] : 0, high = end < count ? keys[end] : 0;
        long long step = 1024, first;
        if (end == count)
            first = low + 1024;
        else if (start == 0 && high > 1024 * run)
            first = high - 1024 * run;
        else {
            step = (high - low) / (run + 1);
            first = low + step;
        }
        if (step < 1)
            anew = YES;
        else
            for (NSUInteger i = start; i < end; i++)
                keys[i] = first + step * (long long)(i - start);
        start = end;
    }
    if (anew)
        for (NSUInteger i = 0; i < count; i++)
            keys[i] = 2048 + 1024 * (long long)i;
    free(length); free(head); free(stays);
}

static NSString *numberList(NSSet *targets) {
    NSMutableArray *numbers = [NSMutableArray array];
    for (NSManagedObjectID *target in targets)
        [numbers addObject:[[target referenceObject] description]];
    return [numbers componentsJoinedByString:@","];
}

// Writes the ordering keys of an ordered relationship's rows: those of owner, found by the number of their target.
- (BOOL)_writeOrderOf:(NSArray *)targets in:(DarlingSQLRelation *)relation owner:(long long)number {
    NSUInteger count = [targets count];
    if (count == 0)
        return YES;
    // a relationship held by the objects' own rows, or by a join table
    BOOL join = relation->kind == DarlingSQLJoin;
    NSString *table = DarlingSQLQuote(relation->table), *order = DarlingSQLQuote(relation->orderColumn),
             *owner = DarlingSQLQuote(join ? relation->ownerColumn : relation->column),
             *column = DarlingSQLQuote(join ? relation->targetColumn : @"Z_PK");
    sqlite3_stmt *statement = [self _prepare:[[NSString stringWithFormat:@"SELECT %@,%@ FROM %@ WHERE %@=%lld",
        column, order, table, owner, number] UTF8String]];
    if (!statement)
        return NO;
    NSMutableDictionary *written = [NSMutableDictionary dictionary];
    int status;
    while ((status = sqlite3_step(statement)) == SQLITE_ROW)
        [written setObject:[NSNumber numberWithLongLong:sqlite3_column_int64(statement, 1)]
                    forKey:[NSNumber numberWithLongLong:sqlite3_column_int64(statement, 0)]];
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE)
        return NO;
    long long *keys = calloc(count, sizeof(*keys));
    for (NSUInteger i = 0; i < count; i++)
        keys[i] = [[written objectForKey:[NSNumber numberWithLongLong:
                       [[[targets objectAtIndex:i] referenceObject] longLongValue]]] longLongValue];
    orderKeys(keys, count);
    BOOL success = YES;
    for (NSUInteger i = 0; success && i < count; i++) {
        long long other = [[[targets objectAtIndex:i] referenceObject] longLongValue];
        NSNumber *was = [written objectForKey:[NSNumber numberWithLongLong:other]];
        if (was == nil || [was longLongValue] != keys[i])
            success = [self _run:[NSString stringWithFormat:@"UPDATE %@ SET %@=%lld WHERE %@=%lld AND %@=%lld", table,
                order, keys[i], owner, number, column, other]];
    }
    free(keys);
    return success;
}

- (BOOL)_writeRelations:(DarlingSQLEntity *)entity number:(long long)number values:(NSDictionary *)values keys:(NSArray *)keys {
    for (NSString *name in keys) {
        DarlingSQLRelation *relation = [entity->relations objectForKey:name];
        if (relation == nil || relation->kind == DarlingSQLToOne || !relation->destination->selected)
            continue;
        NSSet *targets = [values objectForKey:name];
        for (NSManagedObjectID *target in targets)
            if ([target isTemporaryID] || [target persistentStore] != self
                || ![[target entity] _isKindOfEntity:[relation->relationship destinationEntity]]) return NO;
        NSString *table = DarlingSQLQuote(relation->table);
        NSString *order = relation->orderColumn ? DarlingSQLQuote(relation->orderColumn) : nil;
        if (relation->kind == DarlingSQLForeign) {
            NSString *column = DarlingSQLQuote(relation->column);
            if (![self _run:[NSString stringWithFormat:@"UPDATE %@ SET %@=NULL%@ WHERE %@=%lld AND Z_PK NOT IN (%@)", table,
                    column, order ? [NSString stringWithFormat:@",%@=NULL", order] : @"", column, number, numberList(targets)]])
                return NO;
            for (NSManagedObjectID *target in targets) {
                long long other = [[target referenceObject] longLongValue];
                if (![self _run:[NSString stringWithFormat:@"UPDATE %@ SET %@=%lld%@ WHERE Z_PK=%lld AND %@ IS NOT %lld", table,
                        column, number, order ? [NSString stringWithFormat:@",%@=NULL", order] : @"", other, column, number]])
                    return NO;
            }
            if (order && ![self _writeOrderOf:[targets allObjects] in:relation owner:number])
                return NO;
        } else {
            NSString *owner = DarlingSQLQuote(relation->ownerColumn), *column = DarlingSQLQuote(relation->targetColumn);
            if (![self _run:[NSString stringWithFormat:@"DELETE FROM %@ WHERE %@=%lld AND %@ NOT IN (%@)", table, owner, number,
                    column, numberList(targets)]])
                return NO;
            for (NSManagedObjectID *target in targets) {
                long long other = [[target referenceObject] longLongValue];
                if (![self _run:[NSString stringWithFormat:@"INSERT OR IGNORE INTO %@ (%@,%@) VALUES(%lld,%lld)", table, owner,
                        column, number, other]])
                    return NO;
            }
            if (order && ![self _writeOrderOf:[targets allObjects] in:relation owner:number])
                return NO;
        }
    }
    return YES;
}

- (BOOL)_deleteRow:(DarlingSQLEntity *)entity number:(long long)number version:(long long)version
          oldFiles:(NSMutableArray *)oldFiles
{
    [self _addFilesOf:entity number:number keys:[entity->attributes allKeys] to:oldFiles];
    NSString *table = DarlingSQLQuote(entity->table);
    if (![self _run:[NSString stringWithFormat:@"DELETE FROM %@ WHERE Z_PK=%lld AND Z_ENT=%d AND ifnull(Z_OPT,1)=%lld", table,
            number, entity->number, version]])
        return NO;
    // A row that is gone already is what was asked for; one with another version is a conflict.
    if (sqlite3_changes(_database) != 1)
        return [self _integer:[NSString stringWithFormat:@"SELECT count(*) FROM %@ WHERE Z_PK=%lld AND Z_ENT=%d", table, number,
                                        entity->number] otherwise:1] == 0;
    for (NSString *name in entity->relations) {
        DarlingSQLRelation *relation = [entity->relations objectForKey:name];
        if (!relation->destination->selected || relation->kind == DarlingSQLToOne)
            continue;
        BOOL success;
        if (relation->kind == DarlingSQLJoin)
            success = [self _run:[NSString stringWithFormat:@"DELETE FROM %@ WHERE %@=%lld", DarlingSQLQuote(relation->table),
                                           DarlingSQLQuote(relation->ownerColumn), number]];
        else
            success = [self _run:[NSString stringWithFormat:@"UPDATE %@ SET %@=NULL%@ WHERE %@=%lld",
                DarlingSQLQuote(relation->table), DarlingSQLQuote(relation->column),
                relation->orderColumn ? [NSString stringWithFormat:@",%@=NULL", DarlingSQLQuote(relation->orderColumn)] : @"",
                DarlingSQLQuote(relation->column), number]];
        if (!success)
            return NO;
    }
    return YES;
}

// Takes primary keys out of Z_PRIMARYKEY, as every writer of the database does; returns the first, or 0.
- (long long)_reserve:(long long)count numbersOf:(DarlingSQLEntity *)root {
    BOOL transaction = sqlite3_get_autocommit(_database);
    if (transaction && ![self _execute:"BEGIN IMMEDIATE"])
        return 0;
    long long last = [self _integer:[NSString stringWithFormat:@"SELECT ifnull(Z_MAX,0) FROM Z_PRIMARYKEY WHERE Z_ENT=%d",
                                             root->number] otherwise:-1];
    BOOL success = last >= 0 && [self _run:[NSString stringWithFormat:@"UPDATE Z_PRIMARYKEY SET Z_MAX=%lld WHERE Z_ENT=%d",
                                                     last + count, root->number]];
    if (transaction && (!success || ![self _execute:"COMMIT"])) {
        [self _execute:"ROLLBACK"];
        return 0;
    }
    return success ? last + 1 : 0;
}

@end
