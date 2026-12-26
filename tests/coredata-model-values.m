// CFLAGS: -framework Foundation -framework CoreData
// Values of a model that an app sets and reads back: kept by copies, sub-entities, merged and archived models, and
// which of them the version hash depends on. Public API only; "OPEN" lines are what the documentation leaves open.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// On macOS, indexed set before the entity has the property, and compound indexes, turn into fetch indexes and do not
// read back.
static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
}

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
        printf("%s %s title: indexed %d, indexedBySpotlight %d, storedInExternalRecord %d\n", what, [name UTF8String],
               [title isIndexed], [title isIndexedBySpotlight], [title isStoredInExternalRecord]);
        if (onDarling())
            CHECK([title isIndexed]);
        CHECK([title isIndexedBySpotlight]);
        CHECK([title isStoredInExternalRecord]);
        CHECK([title preservesValueInHistoryOnDeletion] && [title allowsCloudEncryption]);
        CHECK([cover allowsExternalBinaryDataStorage] && ![title allowsExternalBinaryDataStorage]);
        CHECK([related isOrdered]);
    }
    NSEntityDescription *book = [[model entitiesByName] objectForKey: @"Book"];
    CHECK([[book renamingIdentifier] isEqual: @"Volume"]);
    printf("%s uniquenessConstraints %lu: %s\n", what, (unsigned long) [[book uniquenessConstraints] count],
           [[[book uniquenessConstraints] description] UTF8String]);
    printf("%s compoundIndexes %lu: %s\n", what, (unsigned long) [[book compoundIndexes] count],
           [[[book compoundIndexes] description] UTF8String]);
    CHECK([[book uniquenessConstraints] count] == 1);
    if (onDarling())
        CHECK([[book compoundIndexes] count] == 1);
    CHECK([[book uniquenessConstraints] isEqual: @[@[@"title"]]]);
    for (id property in [[book compoundIndexes] firstObject])
        CHECK([property isKindOfClass: [NSPropertyDescription class]]);
    CHECK([[model versionIdentifiers] isEqual: [NSSet setWithObject: @"v1"]]);
    CHECK([[[model fetchRequestTemplatesByName] allKeys] isEqual: @[@"all"]]);
    if (failures != before)
        printf("(in the %s model)\n", what);
}

static NSData *hashOf(NSManagedObjectModel *model) {
    return [[[[[model entitiesByName] objectForKey: @"Book"] attributesByName] objectForKey: @"title"] versionHash];
}

// the archive of a model as a property list, to look at the keys its objects have
static NSMutableDictionary *plistOf(NSManagedObjectModel *model) {
    return [NSPropertyListSerialization propertyListWithData: [NSKeyedArchiver archivedDataWithRootObject: model]
        options: NSPropertyListMutableContainers format: NULL error: NULL];
}

static NSArray *objectsWithKey(NSDictionary *plist, NSString *key) {
    NSMutableArray *found = [NSMutableArray array];
    for (id object in [plist objectForKey: @"$objects"])
        if ([object isKindOfClass: [NSDictionary class]] && [object objectForKey: key] != nil)
            [found addObject: object];
    return found;
}

static void checkArchiveKeys(void) {
    for (NSString *key in @[@"NSIsOrdered", @"NSIndexedBySpotlight", @"NSIsStoredInTruth", @"NSAllowsCloudEncryption",
                            @"NSIsIndexed", @"NSUniqueTuples"]) {
        BOOL set = [objectsWithKey(plistOf(makeModel(YES)), key) count] > 0;
        BOOL plain = [objectsWithKey(plistOf(makeModel(NO)), key) count] > 0;
        printf("OPEN archive key %s: set %d, unset %d\n", [key UTF8String], set, plain);
        if (onDarling() || ![key isEqual: @"NSIsIndexed"])
            CHECK(set && !plain);
    }
}

// each setting alone: whether it changes the version hash of its property and of the entity
static void printHashChanges(void) {
    for (NSString *setting in @[@"indexed", @"indexedBySpotlight", @"storedInExternalRecord",
            @"allowsExternalBinaryDataStorage", @"allowsCloudEncryption", @"preservesValueInHistoryOnDeletion", @"ordered",
            @"renamingIdentifier", @"uniquenessConstraints", @"compoundIndexes"]) {
        NSManagedObjectModel *model = makeModel(NO);
        NSEntityDescription *book = [[model entitiesByName] objectForKey: @"Book"],
            *plain = [[makeModel(NO) entitiesByName] objectForKey: @"Book"];
        NSString *name = [setting isEqual: @"allowsExternalBinaryDataStorage"] ? @"cover"
            : [setting isEqual: @"ordered"] ? @"related" : @"title";
        id property = [[book propertiesByName] objectForKey: name];
        if ([setting isEqual: @"uniquenessConstraints"])
            [book setUniquenessConstraints: @[@[@"title"]]];
        else if ([setting isEqual: @"compoundIndexes"])
            [book setCompoundIndexes: @[@[@"title", @"cover"]]];
        else if ([setting isEqual: @"renamingIdentifier"])
            [property setRenamingIdentifier: @"name"];
        else
            [property setValue: @YES forKey: setting];
        printf("OPEN version hash changed by %s: property %d, entity %d\n", [setting UTF8String],
               ![[property versionHash] isEqual: [[[plain propertiesByName] objectForKey: name] versionHash]],
               ![[book versionHash] isEqual: [plain versionHash]]);
        BOOL counted = [@[@"allowsExternalBinaryDataStorage", @"preservesValueInHistoryOnDeletion", @"ordered"]
            containsObject: setting];
        CHECK([[property versionHash] isEqual: [[[plain propertiesByName] objectForKey: name] versionHash]] == !counted);
        CHECK([[book versionHash] isEqual: [plain versionHash]] == !(counted || [setting isEqual: @"uniquenessConstraints"]));
    }
}

// without a renaming identifier of its own, it is the name, also in an archive and after a rename
static void checkRenaming(void) {
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject: makeModel(NO)];
    for (NSManagedObjectModel *model in @[makeModel(NO), [NSKeyedUnarchiver unarchiveObjectWithData: archive]]) {
        NSEntityDescription *book = [[model entitiesByName] objectForKey: @"Book"];
        NSAttributeDescription *title = [[book attributesByName] objectForKey: @"title"];
        CHECK([[book renamingIdentifier] isEqual: @"Book"]);
        CHECK([[title renamingIdentifier] isEqual: @"title"]);
        [title setName: @"heading"];
        CHECK([[title renamingIdentifier] isEqual: @"heading"]);
    }
    CHECK([objectsWithKey(plistOf(makeModel(NO)), @"NSRenamingIdentifier") count] > 0);
}

// a store made before these settings counted in the hashes, which the plain model stands for, still opens with them
static void openWithNewHashes(NSString *type) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-model-values-%d-%@", getpid(), type]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    for (int set = 0; set < 2; set++) {
        NSManagedObjectModel *model = makeModel(NO);
        NSEntityDescription *book = [[model entitiesByName] objectForKey: @"Book"];
        if (set) {
            [[[book attributesByName] objectForKey: @"cover"] setAllowsExternalBinaryDataStorage: YES];
            [[[book attributesByName] objectForKey: @"title"] setPreservesValueInHistoryOnDeletion: YES];
            [[[book relationshipsByName] objectForKey: @"related"] setOrdered: YES];
        }
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;
        NSPersistentStore *store = [coordinator addPersistentStoreWithType: type configuration: nil URL: url options: nil error: &error];
        CHECK(store != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
        [context setPersistentStoreCoordinator: coordinator];
        if (set) {
            CHECK([[context executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Book"] error: NULL] count] == 1);
            printf("OPEN %s store made without the settings, compatible with the model that has them: %d\n", [type UTF8String],
                   [model isConfiguration: nil compatibleWithStoreMetadata: [coordinator metadataForPersistentStore: store]]);
        } else {
            [NSEntityDescription insertNewObjectForEntityForName: @"Book" inManagedObjectContext: context];
            CHECK([context save: NULL]);
        }
    }
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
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
        CHECK([[book renamingIdentifier] isEqual: @"Book"]);
        CHECK([[title renamingIdentifier] isEqual: @"title"]);
        checkRenaming();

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

        checkArchiveKeys();
        printHashChanges();
        // macOS refuses such a store: its hashes always counted them
        if (onDarling()) {
            openWithNewHashes(NSSQLiteStoreType);
            openWithNewHashes(NSXMLStoreType);
        }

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
