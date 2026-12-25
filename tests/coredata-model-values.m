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
    if (set) {
        [book setRenamingIdentifier: @"Volume"];
        [book setUniquenessConstraints: @[@[@"title"]]];
        [book setCompoundIndexes: @[@[@"title", @"cover"]]];
    }
    [book setSubentities: @[novel]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[book, novel]];
    if (set) {
        [model setVersionIdentifiers: [NSSet setWithObject: @"v1"]];
        NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
        [request setEntity: book];
        [model setFetchRequestTemplate: request forName: @"all"];
    }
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
    NSEntityDescription *book = [[model entitiesByName] objectForKey: @"Book"];
    CHECK([[book renamingIdentifier] isEqual: @"Volume"]);
    CHECK([[book uniquenessConstraints] count] == 1 && [[book compoundIndexes] count] == 1);
    CHECK([[[[book uniquenessConstraints] firstObject] description] rangeOfString: @"title"].location != NSNotFound);
    CHECK([[model versionIdentifiers] isEqual: [NSSet setWithObject: @"v1"]]);
    CHECK([[[model fetchRequestTemplatesByName] allKeys] isEqual: @[@"all"]]);
    if (failures != before)
        printf("(in the %s model)\n", what);
}

static NSData *hashOf(NSManagedObjectModel *model) {
    return [[[[[model entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"title"] versionHash];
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
        CHECK([[book uniquenessConstraints] count] == 0 && [[book compoundIndexes] count] == 0);
        CHECK([[plain versionIdentifiers] count] == 0 && [[plain fetchRequestTemplatesByName] count] == 0);
        printf("OPEN entity renamingIdentifier when none was set: %s\n", [[[book renamingIdentifier] description] UTF8String]);
        printf("OPEN renamingIdentifier when none was set: %s\n", [[[title renamingIdentifier] description] UTF8String]);

        NSManagedObjectModel *model = makeModel(YES);
        checkProperties(model, "built");
        checkProperties([NSManagedObjectModel modelByMergingModels: @[model]], "merged");
        NSManagedObjectModel *decoded = [NSKeyedUnarchiver unarchiveObjectWithData:
            [NSKeyedArchiver archivedDataWithRootObject: model]];
        checkProperties(decoded, "archived");
        printf("OPEN uniqueness constraints as decoded: %s\n", [[[[[decoded entitiesByName] objectForKey: @"Book"]
            uniquenessConstraints] description] UTF8String]);
        NSEntityDescription *copy = [[[[model entitiesByName] objectForKey: @"Book"] copy] autorelease];
        CHECK([[copy renamingIdentifier] isEqual: @"Volume"]);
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
        printf("OPEN entity hash with renaming, constraints and the other values set equals the plain one: %d\n",
               [[[[model entitiesByName] objectForKey: @"Book"] versionHash] isEqual: [book versionHash]]);
        printf("OPEN version hash with the other values set equals the plain one: title %d, cover %d, related %d\n",
               [hashOf(model) isEqual: hashOf(plain)],
               [[[[[[model entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"cover"] versionHash]
                   isEqual: [[[book attributesByName] objectForKey: @"cover"] versionHash]],
               [[[[[[model entitiesByName] objectForKey: @"Book"] relationshipsByName] objectForKey: @"related"] versionHash]
                   isEqual: [[[book relationshipsByName] objectForKey: @"related"] versionHash]]);
    }
    printf(failures == 0 ? "PASS\n" : "FAIL\n");
    return failures != 0;
}
