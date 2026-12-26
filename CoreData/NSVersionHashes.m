/*
 * Copyright (C) 2026 Lubos Dolezel
 */
#import <CoreData/NSEntityDescription.h>
#import <CoreData/NSPropertyDescription.h>
#import <CoreData/NSAttributeDescription.h>
#import <CoreData/NSRelationshipDescription.h>
#import <CoreData/NSManagedObjectModel.h>
#import <CoreData/NSPersistentStoreCoordinator.h>
#import "NSEntityDescription-Private.h"
#include <CommonCrypto/CommonDigest.h>

// Version hashes identify the parts of a model that decide whether a store fits it. As documented they cover the
// names, the kinds and types of properties, optionality and transience, entity inheritance and the version hash
// modifiers, and leave out class names, default values, user info and validation. Apple's exact algorithm is not
// documented, so the hashes are Darling's own: a SHA-256 digest of a canonical description. They agree between
// Darling's models and stores, not with stores written by macOS.

static NSData *digest(id propertyList) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList: propertyList
                                                              format: NSPropertyListBinaryFormat_v1_0
                                                             options: 0
                                                               error: NULL];
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256([data bytes], (CC_LONG) [data length], bytes);
    return [NSData dataWithBytes: bytes length: sizeof(bytes)];
}

@implementation NSPropertyDescription (DarlingVersionHash)

- (NSData *) versionHash {
    NSMutableArray *parts = [NSMutableArray arrayWithObjects: [self name] ?: @"",
        [NSNumber numberWithBool: [self isOptional]], [NSNumber numberWithBool: [self isTransient]], nil];
    if ([self isKindOfClass: [NSAttributeDescription class]]) {
        [parts addObject: @"attribute"];
        [parts addObject: [NSNumber numberWithUnsignedInteger: [(NSAttributeDescription *) self attributeType]]];
    } else if ([self isKindOfClass: [NSRelationshipDescription class]]) {
        NSRelationshipDescription *relationship = (NSRelationshipDescription *) self;
        [parts addObject: @"relationship"];
        [parts addObject: [[relationship destinationEntity] name] ?: @""];
        [parts addObject: [NSNumber numberWithBool: [relationship isToMany]]];
    } else {
        [parts addObject: NSStringFromClass([self class])];
    }
    // the settings macOS 26.7.3 counts, each only when set, so that other hashes stay what they were
    if ([self isKindOfClass: [NSAttributeDescription class]]) {
        if ([(NSAttributeDescription *) self allowsExternalBinaryDataStorage])
            [parts addObject: @"externalStorage"];
        if ([(NSAttributeDescription *) self preservesValueInHistoryOnDeletion])
            [parts addObject: @"preservesValue"];
    } else if ([self isKindOfClass: [NSRelationshipDescription class]] && [(NSRelationshipDescription *) self isOrdered]) {
        [parts addObject: @"ordered"];
    }
    // only when there is one, so that the hashes of stores written before stay what they were
    if ([self versionHashModifier] != nil)
        [parts addObject: [self versionHashModifier]];
    return digest(parts);
}

@end

@implementation NSEntityDescription (DarlingVersionHash)

- (NSString *) versionHashModifier {
    return _versionHashModifier;
}

- (void) setVersionHashModifier: (NSString *) modifier {
    modifier = [modifier copy];
    [_versionHashModifier release];
    _versionHashModifier = modifier;
}

- (NSData *) versionHash {
    NSMutableArray *properties = [NSMutableArray array];
    // Inherited properties are the superentity's to hash: stores written before there were copies still fit.
    NSDictionary *byName = [self _ownPropertiesByName];
    for (NSString *name in [[byName allKeys] sortedArrayUsingSelector: @selector(compare:)])
        [properties addObject: [[byName objectForKey: name] versionHash]];
    NSMutableArray *parts = [NSMutableArray arrayWithObjects: [self name] ?: @"", [NSNumber numberWithBool: [self isAbstract]],
        [[self superentity] name] ?: @"", properties, _versionHashModifier ?: @"", nil];
    // only when there are some, as above
    if ([[self uniquenessConstraints] count] > 0)
        [parts addObject: [self uniquenessConstraints]];
    return digest(parts);
}

@end

@implementation NSManagedObjectModel (DarlingVersionHash)

- (NSDictionary *) entityVersionHashesByName {
    NSMutableDictionary *hashes = [NSMutableDictionary dictionary];
    for (NSEntityDescription *entity in [self entities])
        [hashes setObject: [entity versionHash] forKey: [entity name]];
    return hashes;
}

// As documented: the store fits the configuration (nil for all entities) when the store metadata has the same
// version hash for every entity of the configuration. Metadata without version hashes fits no model.
- (BOOL) isConfiguration: (NSString *) configuration compatibleWithStoreMetadata: (NSDictionary *) metadata {
    NSDictionary *storeHashes = [metadata objectForKey: NSStoreModelVersionHashesKey];
    if (![storeHashes isKindOfClass: [NSDictionary class]])
        return NO;
    NSArray *entities = configuration ? [self entitiesForConfiguration: configuration] : [self entities];
    for (NSEntityDescription *entity in entities) {
        if (![[storeHashes objectForKey: [entity name]] isEqual: [entity versionHash]])
            return NO;
    }
    return YES;
}

@end
