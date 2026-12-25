// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// The classes CoreData gained for the clients of macOS CoreData (public API, from its documentation): the state each holds,
// the requests' types, the defaults of the migration policy, and the honest failures of what Darling has no service
// for (a store migration, CloudKit, an incremental store without a subclass). Prints PASS when everything holds; the
// exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <dlfcn.h>

extern NSString *const _NSManagedObjectContextObjectsDidChangePrivateNotification;
extern NSString *const NSXPCStoreType; // exported, but in no public macOS header
static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// Prints the file the CoreData image was loaded from, to tell which build ran.
static void printCoreDataImage(void) {
    Dl_info info;
    void *symbol = (void *) &NSStoreTypeKey;
    void *method = (void *) class_getMethodImplementation(NSClassFromString(@"NSManagedObjectModel"), @selector(entities));
    printf("CoreData image: %s (symbol %p, method %p)\n",
           dladdr(symbol, &info) && info.dli_fname ? info.dli_fname :
           (dladdr(method, &info) && info.dli_fname ? info.dli_fname : "unknown"), symbol, method);
}

int main(void) {
    printCoreDataImage();
    @autoreleasepool {
        NSSaveChangesRequest *save = [[[NSSaveChangesRequest alloc] initWithInsertedObjects: [NSSet setWithObject: @"i"]
                updatedObjects: nil deletedObjects: nil lockedObjects: nil] autorelease];
        CHECK([save requestType] == NSSaveRequestType && [[save insertedObjects] count] == 1);

        NSFetchRequest *fetch = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        NSAsynchronousFetchRequest *async = [[[NSAsynchronousFetchRequest alloc] initWithFetchRequest: fetch
                completionBlock: ^(NSAsynchronousFetchResult *result) {}] autorelease];
        CHECK([async fetchRequest] == fetch && [async completionBlock] != nil);

        NSManagedObjectModelReference *ref = [[[NSManagedObjectModelReference alloc] initWithModel: [[[NSManagedObjectModel alloc] init] autorelease]
                versionChecksum: @"sum"] autorelease];
        // the two models differ, or macOS 26.7.3 finds duplicate version checksums
        NSEntityDescription *added = [[[NSEntityDescription alloc] init] autorelease];
        [added setName: @"Added"];
        NSManagedObjectModel *nextModel = [[[NSManagedObjectModel alloc] init] autorelease];
        [nextModel setEntities: @[added]];
        NSManagedObjectModelReference *next = [[[NSManagedObjectModelReference alloc] initWithModel: nextModel
                versionChecksum: @"next"] autorelease];
        NSCustomMigrationStage *custom = [[[NSCustomMigrationStage alloc] initWithCurrentModelReference: ref nextModelReference: next] autorelease];
        CHECK([custom currentModel] == ref && [custom nextModel] == next);
        NSLightweightMigrationStage *light = [[[NSLightweightMigrationStage alloc] initWithVersionChecksums: @[@"a", @"b"]] autorelease];
        [light setLabel: @"stage"];
        CHECK([[light versionChecksums] count] == 2 && [[light label] isEqualToString: @"stage"]);
        // one manager per stage: macOS 26.7.3 finds duplicate version checksums in the two together
        for (id stage in @[light, custom]) {
            NSStagedMigrationManager *staged = [[[NSStagedMigrationManager alloc] initWithMigrationStages: @[stage]] autorelease];
            CHECK([[staged stages] count] == 1);
        }

        NSEntityMigrationPolicy *policy = [[[NSEntityMigrationPolicy alloc] init] autorelease];
        NSError *error = nil;
        CHECK([policy beginEntityMapping: nil manager: nil error: &error] && [policy endEntityMapping: nil manager: nil error: &error]);

        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        NSEntityDescription *thing = [[[NSEntityDescription alloc] init] autorelease];
        [thing setName: @"Thing"];
        [model setEntities: @[thing]];
        NSMigrationManager *manager = [[[NSMigrationManager alloc] initWithSourceModel: model destinationModel: model] autorelease];
        CHECK([manager sourceModel] == model && [manager usesStoreSpecificMigrationManager]);
        error = nil;
        CHECK(![manager migrateStoreFromURL: [NSURL fileURLWithPath: @"/nonexistent"] type: NSSQLiteStoreType options: nil
                withMappingModel: nil toDestinationURL: [NSURL fileURLWithPath: @"/nonexistent2"] destinationType: NSSQLiteStoreType
                destinationOptions: nil error: &error] && error != nil);

        NSIncrementalStoreNode *node = [[[NSIncrementalStoreNode alloc] initWithObjectID: nil withValues: @{@"name": @"x"} version: 1] autorelease];
        NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
        [name setName: @"name"];
        CHECK([[node valueForPropertyDescription: name] isEqual: @"x"] && [node version] == 1);
        [node updateWithValues: @{@"name": @"y"} version: 2];
        CHECK([[node valueForPropertyDescription: name] isEqual: @"y"] && [node version] == 2);

        NSConstraintConflict *conflict = [[[NSConstraintConflict alloc] initWithConstraint: @[@"name"] databaseObject: nil
                databaseSnapshot: nil conflictingObjects: @[] conflictingSnapshots: @[]] autorelease];
        CHECK([[conflict constraint] count] == 1 && [[conflict constraintValues] count] == 0);

        NSPersistentCloudKitContainer *cloud = [NSPersistentCloudKitContainer persistentContainerWithName: @"c" managedObjectModel: model];
        CHECK(cloud != nil);
        error = nil;
        CHECK(![cloud initializeCloudKitSchemaWithOptions: 0 error: &error] && error != nil);

        CHECK([NSPersistentHistoryChangeRequest fetchHistoryAfterDate: [NSDate date]] != nil);
        CHECK(NSCoreDataVersionNumber > 0);

        // values observed on macOS 26.1 (X24)
        CHECK([_NSManagedObjectContextObjectsDidChangePrivateNotification isEqual: @"_NSObjectsChangedInManagingContextPrivateNotification"]);
        CHECK([NSXPCStoreType isEqual: @"NSXPCStore"] && NSCoreDataVersionNumber >= 1522.1);
        CHECK([NSStoreTypeKey isEqual: @"NSStoreType"] && [NSStoreUUIDKey isEqual: @"NSStoreUUID"]);
        CHECK([NSSQLiteStoreType isEqual: @"SQLite"] && [NSInMemoryStoreType isEqual: @"InMemory"] && [NSBinaryStoreType isEqual: @"Binary"]);
        CHECK([NSPersistentStoreRemoteChangeNotificationPostOptionKey isEqual: @"NSPersistentStoreRemoteChangeNotificationOptionKey"]);
        CHECK([NSPersistentStoreRemoteChangeNotification isEqual: @"NSPersistentStoreRemoteChangeNotification"]);
        CHECK([NSPersistentHistoryTrackingKey isEqual: @"NSPersistentHistoryTrackingKey"]);
        CHECK([NSManagedObjectContextDidSaveObjectIDsNotification isEqual: @"NSManagedObjectContextDidSaveObjectIDsNotification"]);
        CHECK([NSManagedObjectContextDidMergeChangesObjectIDsNotification isEqual: @"NSManagedObjectContextDidMergeChangesObjectIDsNotification"]);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
