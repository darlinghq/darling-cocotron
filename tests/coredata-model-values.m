// CFLAGS: -framework Foundation -framework CoreData
// Values of a model that an app sets and reads back: kept by copies, sub-entities, merged and archived models, and
// which of them the version hash depends on. Public API only; "OPEN" lines are what the documentation leaves open.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName: name];
    [a setAttributeType: type];
    return a;
}

// an entity with a sub-entity; its attributes and to-many relationship with every value of the properties set or not
static NSManagedObjectModel *makeModel(BOOL set) {
    NSEntityDescription *book = [[[NSEntityDescription alloc] init] autorelease];
    [book setName: @"Book"];
    NSEntityDescription *novel = [[[NSEntityDescription alloc] init] autorelease];
    [novel setName: @"Novel"];
    NSAttributeDescription *title = attribute(@"title", NSStringAttributeType),
        *cover = attribute(@"cover", NSBinaryDataAttributeType);
    NSRelationshipDescription *related = [[[NSRelationshipDescription alloc] init] autorelease],
        *back = [[[NSRelationshipDescription alloc] init] autorelease];
    [related setName: @"related"];
    [back setName: @"back"];
    for (NSRelationshipDescription *r in @[related, back]) {
        [r setDestinationEntity: book];
        [r setOptional: YES];
    }
    [related setInverseRelationship: back];
    [back setInverseRelationship: related];
    if (set) {
        [title setRenamingIdentifier: @"name"];
        [title setIndexed: YES];
        [title setIndexedBySpotlight: YES];
        [title setStoredInExternalRecord: YES];
        [title setPreservesValueInHistoryOnDeletion: YES];
        [title setAllowsCloudEncryption: YES];
        [cover setAllowsExternalBinaryDataStorage: YES];
        [related setOrdered: YES];
    }
    [book setProperties: @[title, cover, related, back]];
    [book setSubentities: @[novel]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[book, novel]];
    return model;
}

// every value set by makeModel(YES), on the entity and on the copy the sub-entity holds
static void checkProperties(NSManagedObjectModel *model, const char *what) {
    int before = failures;
    for (NSString *name in @[@"Book", @"Novel"]) {
        NSEntityDescription *entity = [[model entitiesByName] objectForKey: name];
        NSAttributeDescription *title = [[entity attributesByName] objectForKey: @"title"];
        NSAttributeDescription *cover = [[entity attributesByName] objectForKey: @"cover"];
        NSRelationshipDescription *related = [[entity relationshipsByName] objectForKey: @"related"];
        CHECK([[title renamingIdentifier] isEqual: @"name"]);
        CHECK([title isIndexed] && [title isIndexedBySpotlight] && [title isStoredInExternalRecord]);
        CHECK([title preservesValueInHistoryOnDeletion] && [title allowsCloudEncryption]);
        CHECK([cover allowsExternalBinaryDataStorage] && ![title allowsExternalBinaryDataStorage]);
        CHECK([related isOrdered]);
    }
    if (failures != before)
        printf("(in the %s model)\n", what);
}

static NSData *hashOf(NSManagedObjectModel *model) {
    return [[[[model entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"title"].versionHash;
}

int main(void) {
    @autoreleasepool {
        NSManagedObjectModel *plain = makeModel(NO);
        NSEntityDescription *book = [[plain entitiesByName] objectForKey: @"Book"];
        NSAttributeDescription *title = [[book attributesByName] objectForKey: @"title"];
        CHECK(![title isIndexed] && ![title isIndexedBySpotlight] && ![title isStoredInExternalRecord]);
        CHECK(![title allowsCloudEncryption] && ![title preservesValueInHistoryOnDeletion]);
        CHECK(![title allowsExternalBinaryDataStorage]);
        CHECK(![[[book relationshipsByName] objectForKey: @"related"] isOrdered]);
        CHECK([title versionHashModifier] == nil);
        printf("OPEN renamingIdentifier when none was set: %s\n", [[[title renamingIdentifier] description] UTF8String]);

        NSManagedObjectModel *model = makeModel(YES);
        checkProperties(model, "built");
        checkProperties([NSManagedObjectModel modelByMergingModels: @[model]], "merged");
        NSManagedObjectModel *decoded = [NSKeyedUnarchiver unarchiveObjectWithData:
            [NSKeyedArchiver archivedDataWithRootObject: model]];
        checkProperties(decoded, "archived");
        NSEntityDescription *copy = [[[[model entitiesByName] objectForKey: @"Book"] copy] autorelease];
        CHECK([[[[copy attributesByName] objectForKey: @"title"] renamingIdentifier] isEqual: @"name"]);

        // the version hash: the renaming identifier does not count, the modifier does
        NSManagedObjectModel *renamed = makeModel(NO), *modified = makeModel(NO);
        NSAttributeDescription *other = [[[[renamed entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"title"];
        [other setRenamingIdentifier: @"name"];
        CHECK([hashOf(renamed) isEqual: hashOf(plain)]);
        other = [[[[modified entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"title"];
        [other setVersionHashModifier: @"2"];
        CHECK([[other versionHashModifier] isEqual: @"2"]);
        CHECK(![hashOf(modified) isEqual: hashOf(plain)]);
        printf("OPEN version hash with the other values set equals the plain one: title %d, cover %d, related %d\n",
               [hashOf(model) isEqual: hashOf(plain)],
               [[[[[model entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"cover"].versionHash
                   isEqual: [[book attributesByName] objectForKey: @"cover"].versionHash],
               [[[[[model entitiesByName] objectForKey: @"Book"] relationshipsByName] objectForKey: @"related"].versionHash
                   isEqual: [[book relationshipsByName] objectForKey: @"related"].versionHash]);
    }
    printf(failures == 0 ? "PASS\n" : "FAIL\n");
    return failures != 0;
}
