/*
 * Copyright (C) 2026 Lubos Dolezel
 */

// Reading the layout Darling's SQLite store had before it took macOS's: one table of objects and one of values.

#import "NSSQLitePersistentStore-Private.h"
#import "NSOrderedRelationship.h"
#import "NSManagedObjectID-Private.h"
#import "NSEntityDescription-Private.h"
#include <limits.h>
#include <sys/stat.h>

#define STORED_DECIMAL_SIZE (4 + 2 * NSDecimalMaxSize)

static NSDecimalNumber *decimalFromBytes(const unsigned char *bytes, int length) {
    if (length != STORED_DECIMAL_SIZE || bytes[1] > NSDecimalMaxSize) return nil;
    NSDecimal decimal = {0};
    decimal._exponent = (signed char) bytes[0];
    decimal._length = bytes[1];
    decimal._isNegative = bytes[2] != 0;
    decimal._isCompact = bytes[3] != 0;
    for (unsigned i = 0; i < decimal._length; i++) decimal._mantissa[i] = bytes[4 + 2 * i] << 8 | bytes[5 + 2 * i];
    return [NSDecimalNumber decimalNumberWithDecimal:decimal];
}

static id transformedFromData(NSAttributeDescription *attribute, NSData *data) {
    NSString *name = [attribute valueTransformerName];
    NSValueTransformer *transformer = [NSValueTransformer valueTransformerForName:name ? name : NSKeyedUnarchiveFromDataTransformerName];
    BOOL reversed = name == nil || [name isEqual:NSKeyedUnarchiveFromDataTransformerName] ||
        [name isEqual:NSSecureUnarchiveFromDataTransformerName] || [name isEqual:NSUnarchiveFromDataTransformerName];
    return reversed ? [transformer transformedValue:data] : [transformer reverseTransformedValue:data];
}

// The number part of a row identifier of the given entity, or nil if it is not of that form.
static NSNumber *numberFromRowKey(NSString *key, NSString *entityName) {
    NSString *prefix = [entityName stringByAppendingString:@"/"];
    if (![key hasPrefix:prefix] || [key length] == [prefix length] || [key length] - [prefix length] > 18) return nil;
    long long value = 0;
    for (NSUInteger index = [prefix length]; index < [key length]; index++) {
        unichar c = [key characterAtIndex:index];
        if (c < '0' || c > '9') return nil;
        value = value * 10 + (c - '0');
    }
    return value > 0 ? [NSNumber numberWithLongLong:value] : nil;
}

static NSInteger compareReferences(id a, id b, void *context) {
    return [[[a objectID] referenceObject] compare:[[b objectID] referenceObject]];
}

@implementation NSSQLitePersistentStore (DarlingLegacy)

- (BOOL)_describeModel:(NSError **)error {
    NSManagedObjectModel *model = [[self persistentStoreCoordinator] managedObjectModel];
    NSArray *entities = [model entitiesForConfiguration:[self configurationName]];
    if (!entities || ![entities count]) return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
    _selectedEntities = [entities copy];
    NSMutableArray *description = [NSMutableArray array], *oldDescription = [NSMutableArray array];
    NSArray *names = [[[NSDictionary dictionaryWithObjects:entities forKeys:[entities valueForKey:@"name"]] allKeys] sortedArrayUsingSelector:@selector(compare:)];
    struct stat metadata;
    BOOL existing = [[self URL] isFileURL] && stat([[[self URL] path] fileSystemRepresentation], &metadata) == 0;
    for (NSString *name in names) {
        NSEntityDescription *entity = [[model entitiesByName] objectForKey:name];
        NSMutableArray *properties = [NSMutableArray array], *oldProperties = [NSMutableArray array];
        // Inherited properties are described with their own entity only, so a store written before sub-entities had
        // copies of them still opens. A new store also checks them, as the configuration may lack the parent. An
        // existing one is not refused for them: saving an object fails if it sets what the store cannot hold.
        NSDictionary *own = [entity _ownPropertiesByName];
        NSDictionary *checked = existing ? own : [entity propertiesByName];
        for (NSString *key in [[checked allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            NSPropertyDescription *property = [checked objectForKey:key];
            NSMutableArray *item = [NSMutableArray arrayWithObjects:key, [NSNumber numberWithBool:[property isOptional]], [NSNumber numberWithBool:[property isTransient]], nil];
            if ([property isKindOfClass:[NSAttributeDescription class]]) {
                NSAttributeType type = [(NSAttributeDescription *)property attributeType];
                switch (type) {
                    case NSStringAttributeType: case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
                    case NSBooleanAttributeType: case NSFloatAttributeType: case NSDoubleAttributeType: case NSDateAttributeType:
                    case NSBinaryDataAttributeType: case NSURIAttributeType: case NSTransformableAttributeType: case NSDecimalAttributeType:
                    case NSUUIDAttributeType: break;
                    default: return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
                }
                [item addObject:@"attribute"];
                [item addObject:[NSNumber numberWithUnsignedInteger:type]];
                id defaultValue = [(NSAttributeDescription *)property defaultValue];
                if ([defaultValue isKindOfClass:[NSURL class]]) defaultValue = [defaultValue absoluteString];
                if ([defaultValue isKindOfClass:[NSUUID class]]) defaultValue = [defaultValue UUIDString];
                // A property list would hold a decimal as a double.
                if (type == NSDecimalAttributeType && defaultValue) {
                    NSDecimal decimal = [defaultValue decimalValue];
                    defaultValue = NSDecimalString(&decimal, nil);
                }
                // The default of a transformable attribute need not be a property list: its transformer stands for it.
                if (type == NSTransformableAttributeType) defaultValue = [(NSAttributeDescription *)property valueTransformerName];
                [item addObject:defaultValue ?: [NSArray array]];
            } else if ([property isKindOfClass:[NSRelationshipDescription class]]) {
                NSRelationshipDescription *relationship = (NSRelationshipDescription *)property;
                NSRelationshipDescription *inverse = [relationship inverseRelationship];
                // Each object keeps the edges of its own side, so relationships without an inverse and many-to-many
                // ones are stored alike. Optionality, counts and delete rules are the context's to enforce.
                if ([property isTransient] || ![entities containsObject:[relationship destinationEntity]])
                    return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
                [item addObjectsFromArray:[NSArray arrayWithObjects: @"relationship", [[relationship destinationEntity] name], [inverse name] ?: @"", [NSNumber numberWithUnsignedInteger:[relationship maxCount]], nil]];
            } else return DarlingStoreError(error, NSPersistentStoreIncompatibleSchemaError);
            if (![own objectForKey:key]) continue;
            [properties addObject:item];
            if ([property isKindOfClass:[NSRelationshipDescription class]] && ![property _optionalWasSet]) {
                NSMutableArray *oldItem = [NSMutableArray arrayWithArray:item];
                [oldItem replaceObjectAtIndex:1 withObject:[NSNumber numberWithBool:NO]];
                [oldProperties addObject:oldItem];
            } else
                [oldProperties addObject:item];
        }
        [description addObject:[NSArray arrayWithObjects: name, [entity managedObjectClassName], properties, nil]];
        [oldDescription addObject:[NSArray arrayWithObjects: name, [entity managedObjectClassName], oldProperties, nil]];
    }
    _modelDescription = [[NSPropertyListSerialization dataWithPropertyList:description format:NSPropertyListBinaryFormat_v1_0 options:0 error:error] retain];
    _oldModelDescription = [[NSPropertyListSerialization dataWithPropertyList:oldDescription format:NSPropertyListBinaryFormat_v1_0 options:0 error:error] retain];
    return _modelDescription != nil && _oldModelDescription != nil;
}

- (NSDictionary *)_readLegacyNodes:(NSError **)error {
    NSMutableDictionary *nodes = [NSMutableDictionary dictionary];
    NSMutableDictionary *caches = [NSMutableDictionary dictionary];
    NSManagedObjectModel *model = [[self persistentStoreCoordinator] managedObjectModel];
    sqlite3_stmt *statement = [self _prepare:"SELECT identifier,entity FROM darling_objects"];
    if (!statement) { DarlingStoreError(error, NSPersistentStoreOpenError); return nil; }
    int status;
    while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
        NSString *reference = DarlingColumnString(statement, 0);
        NSEntityDescription *entity = [[model entitiesByName] objectForKey:DarlingColumnString(statement, 1)];
        NSNumber *number = [_selectedEntities containsObject:entity] ? numberFromRowKey(reference, [entity name]) : nil;
        if (!number) { status = SQLITE_CORRUPT; break; }
        NSManagedObjectID *objectID = [self objectIDForEntity:entity referenceObject:number];
        NSAtomicStoreCacheNode *node = [[[NSAtomicStoreCacheNode alloc] initWithObjectID:objectID] autorelease];
        [nodes setObject:node forKey:reference];
        [caches setObject:[NSMutableDictionary dictionary] forKey:reference];
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) { DarlingStoreError(error, NSPersistentStoreOpenError); return nil; }
    statement = [self _prepare:"SELECT object,key,kind,integer_value,real_value,bytes_value FROM darling_values"];
    if (!statement) { DarlingStoreError(error, NSPersistentStoreOpenError); return nil; }
    while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
        NSString *reference = DarlingColumnString(statement, 0), *key = DarlingColumnString(statement, 1);
        NSAtomicStoreCacheNode *node = [nodes objectForKey:reference];
        NSAttributeDescription *attribute = [[[[node objectID] entity] attributesByName] objectForKey:key];
        NSAttributeType type = sqlite3_column_int(statement, 2);
        id value = nil;
        if (!attribute || [attribute attributeType] != type || [attribute isTransient]) { status = SQLITE_CORRUPT; break; }
        switch (type) {
            case NSInteger16AttributeType: case NSInteger32AttributeType: case NSInteger64AttributeType:
                value = [NSNumber numberWithLongLong:sqlite3_column_int64(statement, 3)]; break;
            case NSBooleanAttributeType: value = [NSNumber numberWithBool:sqlite3_column_int64(statement, 3) != 0]; break;
            case NSFloatAttributeType: value = [NSNumber numberWithFloat:sqlite3_column_double(statement, 4)]; break;
            case NSDoubleAttributeType: value = [NSNumber numberWithDouble:sqlite3_column_double(statement, 4)]; break;
            case NSDateAttributeType: value = [NSDate dateWithTimeIntervalSinceReferenceDate:sqlite3_column_double(statement, 4)]; break;
            case NSBinaryDataAttributeType: value = [NSData dataWithBytes:sqlite3_column_blob(statement, 5) length:sqlite3_column_bytes(statement, 5)]; break;
            case NSStringAttributeType: value = DarlingColumnString(statement, 5); break;
            case NSDecimalAttributeType:
                value = decimalFromBytes(sqlite3_column_blob(statement, 5), sqlite3_column_bytes(statement, 5));
                break;
            case NSURIAttributeType: value = [NSURL URLWithString:DarlingColumnString(statement, 5)]; break;
            case NSUUIDAttributeType: {
                const unsigned char *uuid = sqlite3_column_blob(statement, 5);
                if (sqlite3_column_bytes(statement, 5) == sizeof(uuid_t))
                    value = [[[NSUUID alloc] initWithUUIDBytes:uuid] autorelease];
                break;
            }
            case NSTransformableAttributeType:
                value = transformedFromData(attribute, [NSData dataWithBytes:sqlite3_column_blob(statement, 5) length:sqlite3_column_bytes(statement, 5)]);
                break;
            default: break;
        }
        // A transformer may refuse data it can't turn into a value (a class that isn't allowed): the value is nil then.
        if (!value && type == NSTransformableAttributeType) continue;
        if (!value) { status = SQLITE_CORRUPT; break; }
        [[caches objectForKey:reference] setObject:value forKey:key];
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) { DarlingStoreError(error, NSPersistentStoreOpenError); return nil; }
    statement = [self _prepare:"SELECT source,key,target FROM darling_edges"];
    if (!statement) { DarlingStoreError(error, NSPersistentStoreOpenError); return nil; }
    while ((status = sqlite3_step(statement)) == SQLITE_ROW) {
        NSString *source = DarlingColumnString(statement, 0), *key = DarlingColumnString(statement, 1);
        NSAtomicStoreCacheNode *node = [nodes objectForKey:source], *target = [nodes objectForKey:DarlingColumnString(statement, 2)];
        NSRelationshipDescription *relationship = [[[[node objectID] entity] relationshipsByName] objectForKey:key];
        if (!node || !target || !relationship || ![[[target objectID] entity] _isKindOfEntity:[relationship destinationEntity]]) { status = SQLITE_CORRUPT; break; }
        NSMutableDictionary *cache = [caches objectForKey:source];
        if ([relationship isToMany]) {
            NSMutableSet *set = [cache objectForKey:key];
            if (!set) { set = DarlingMembers([relationship isOrdered]); [cache setObject:set forKey:key]; }
            [set addObject:target];
        } else {
            if ([cache objectForKey:key]) { status = SQLITE_CORRUPT; break; }
            [cache setObject:target forKey:key];
        }
    }
    sqlite3_finalize(statement);
    if (status != SQLITE_DONE) { DarlingStoreError(error, NSPersistentStoreOpenError); return nil; }
    // the earlier layout kept no order: an ordered relationship gets its objects by their numbers, the oldest first
    for (NSString *reference in caches)
        for (id value in [[caches objectForKey:reference] allValues])
            if ([value isKindOfClass:[DarlingOrderedMembers class]])
            {
                NSMutableOrderedSet *members = [value orderedMembers];
                NSArray *sorted = [[members array] sortedArrayUsingFunction:compareReferences context:NULL];

                [members removeAllObjects];
                [members addObjectsFromArray:sorted];
            }
    for (NSString *reference in nodes) [[nodes objectForKey:reference] setPropertyCache:[caches objectForKey:reference]];
    return nodes;
}

@end
