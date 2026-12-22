// SPDX-License-Identifier: MIT
//
// The classes CoreData gained for the clients of macOS CoreData (public API, from its documentation): the state each holds,
// the requests' types, the defaults of the migration policy, and the honest failures of what Darling has no service
// for (a store migration, CloudKit, an incremental store without a subclass). Prints PASS when everything holds; the
// exit code is the number of failed checks.

#include <sys/stat.h>
#include <unistd.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <dlfcn.h>

extern NSString *const _NSManagedObjectContextObjectsDidChangePrivateNotification;
// A store class whose metadata uses the keys earlier Darling builds wrote (the constants' names).
@interface OldKeysStore : NSPersistentStore
@end
@implementation OldKeysStore
+ (NSDictionary *) metadataForPersistentStoreWithURL: (NSURL *) url error: (NSError **) error {
    return @{@"NSStoreTypeKey": @"OldKeys", @"NSStoreUUIDKey": @"u"};
}
- (BOOL) load: (NSError **) error {
    // the store type was found; there is nothing to load
    if (error) *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFeatureUnsupportedError userInfo: nil];
    return NO;
}
@end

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
        NSExpressionDescription *expression = [[[NSExpressionDescription alloc] init] autorelease];
        [expression setName: @"total"];
        [expression setExpression: [NSExpression expressionForKeyPath: @"amount"]];
        [expression setExpressionResultType: NSDoubleAttributeType];
        CHECK([[expression name] isEqualToString: @"total"] && [expression expressionResultType] == NSDoubleAttributeType);

        NSBatchInsertRequest *insert = [NSBatchInsertRequest batchInsertRequestWithEntityName: @"Item"
                                                                                    objects: @[@{@"name": @"a"}]];
        CHECK([[insert entityName] isEqualToString: @"Item"] && [[insert objectsToInsert] count] == 1);
        CHECK([insert requestType] == NSBatchInsertRequestType);
        [insert setResultType: NSBatchInsertRequestResultTypeCount];
        CHECK([insert resultType] == NSBatchInsertRequestResultTypeCount);

        NSSaveChangesRequest *save = [[[NSSaveChangesRequest alloc] initWithInsertedObjects: [NSSet setWithObject: @"i"]
                updatedObjects: nil deletedObjects: nil lockedObjects: nil] autorelease];
        CHECK([save requestType] == NSSaveRequestType && [[save insertedObjects] count] == 1);

        NSFetchRequest *fetch = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        NSAsynchronousFetchRequest *async = [[[NSAsynchronousFetchRequest alloc] initWithFetchRequest: fetch
                completionBlock: ^(NSAsynchronousFetchResult *result) {}] autorelease];
        CHECK([async fetchRequest] == fetch && [async completionBlock] != nil);

        NSManagedObjectModelReference *ref = [[[NSManagedObjectModelReference alloc] initWithModel: [[[NSManagedObjectModel alloc] init] autorelease]
                versionChecksum: @"sum"] autorelease];
        NSCustomMigrationStage *custom = [[[NSCustomMigrationStage alloc] initMigratingFromModel: ref toModel: ref] autorelease];
        CHECK([custom currentModel] == ref && [custom nextModel] == ref);
        NSLightweightMigrationStage *light = [[[NSLightweightMigrationStage alloc] initWithVersionChecksums: @[@"a", @"b"]] autorelease];
        [light setLabel: @"stage"];
        CHECK([[light versionChecksums] count] == 2 && [[light label] isEqualToString: @"stage"]);
        NSStagedMigrationManager *staged = [[[NSStagedMigrationManager alloc] initWithMigrationStages: @[light, custom]] autorelease];
        CHECK([[staged stages] count] == 2);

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

        CHECK([NSQueryGenerationToken currentQueryGenerationToken] != nil);
        CHECK([NSPersistentHistoryChangeRequest fetchHistoryAfterDate: [NSDate date]] != nil);
        CHECK(NSCoreDataVersionNumber > 0);

        // destroy and replace: the SQLite files go and come
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent: [NSString stringWithFormat: @"cd-additions-%d", (int) getpid()]];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
        NSString *a = [dir stringByAppendingPathComponent: @"a.sqlite"], *b = [dir stringByAppendingPathComponent: @"b.sqlite"];
        [@"A" writeToFile: a atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [@"A-wal" writeToFile: [a stringByAppendingString: @"-wal"] atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [@"B" writeToFile: b atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        CHECK([psc replacePersistentStoreAtURL: [NSURL fileURLWithPath: b] destinationOptions: nil
                withPersistentStoreFromURL: [NSURL fileURLWithPath: a] sourceOptions: nil storeType: NSSQLiteStoreType error: &error]);
        CHECK([[NSString stringWithContentsOfFile: b encoding: NSUTF8StringEncoding error: NULL] isEqual: @"A"]);
        CHECK([fm fileExistsAtPath: [b stringByAppendingString: @"-wal"]]);
        CHECK([psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: a] withType: NSSQLiteStoreType options: nil error: &error]);
        CHECK(![fm fileExistsAtPath: a] && ![fm fileExistsAtPath: [a stringByAppendingString: @"-wal"]]);
        // the same file as source and destination is refused and kept
        error = nil;
        CHECK(![psc replacePersistentStoreAtURL: [NSURL fileURLWithPath: b] destinationOptions: nil
                withPersistentStoreFromURL: [NSURL fileURLWithPath: b] sourceOptions: nil storeType: NSSQLiteStoreType error: &error] && error != nil);
        CHECK([fm fileExistsAtPath: b]);
        // a directory at the store's path is not removed
        NSString *folder = [dir stringByAppendingPathComponent: @"folder.sqlite"];
        [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
        [@"keep" writeToFile: [folder stringByAppendingPathComponent: @"f"] atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        error = nil;
        CHECK(![psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: folder] withType: NSSQLiteStoreType options: nil error: &error] && error != nil);
        CHECK([fm fileExistsAtPath: [folder stringByAppendingPathComponent: @"f"]]);
        // destroying a store that is added removes it from the coordinator first
        NSError *addError = nil;
        NSString *c = [dir stringByAppendingPathComponent: @"c.sqlite"];
        NSPersistentStore *added = [psc addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: [NSURL fileURLWithPath: c]
                                                           options: nil error: &addError];
        CHECK(added != nil);
        if (added != nil) {
            CHECK([[psc persistentStores] count] == 1);
            CHECK([psc destroyPersistentStoreAtURL: [NSURL fileURLWithPath: c] withType: NSSQLiteStoreType options: nil error: &error]);
            CHECK([[psc persistentStores] count] == 0 && ![fm fileExistsAtPath: c]);
        }
        // a missing source fails before the destination is touched; the destination keeps all its files
        NSString *missing = [dir stringByAppendingPathComponent: @"missing.sqlite"];
        NSString *d = [dir stringByAppendingPathComponent: @"d.sqlite"];
        [@"D" writeToFile: d atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [@"D-wal" writeToFile: [d stringByAppendingString: @"-wal"] atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        error = nil;
        CHECK(![psc replacePersistentStoreAtURL: [NSURL fileURLWithPath: d] destinationOptions: nil
                withPersistentStoreFromURL: [NSURL fileURLWithPath: missing] sourceOptions: nil storeType: NSSQLiteStoreType error: &error] && error != nil);
        CHECK([[NSString stringWithContentsOfFile: d encoding: NSUTF8StringEncoding error: NULL] isEqual: @"D"]);
        CHECK([fm fileExistsAtPath: [d stringByAppendingString: @"-wal"]]);
        // a replacement that succeeds leaves no temporary file, and drops the destination's -wal that the source lacks
        NSString *e = [dir stringByAppendingPathComponent: @"e.sqlite"];
        [@"E" writeToFile: e atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        CHECK([psc replacePersistentStoreAtURL: [NSURL fileURLWithPath: d] destinationOptions: nil
                withPersistentStoreFromURL: [NSURL fileURLWithPath: e] sourceOptions: nil storeType: NSSQLiteStoreType error: &error]);
        CHECK([[NSString stringWithContentsOfFile: d encoding: NSUTF8StringEncoding error: NULL] isEqual: @"E"]);
        CHECK(![fm fileExistsAtPath: [d stringByAppendingString: @"-wal"]]);
        for (NSString *name in [fm contentsOfDirectoryAtPath: dir error: NULL])
            CHECK(![name hasPrefix: @".replace"]);
        // a source that is a symbolic link (absolute) is copied as the store it points to, not as a link
        NSString *real = [dir stringByAppendingPathComponent: @"real.sqlite"], *link = [dir stringByAppendingPathComponent: @"link.sqlite"];
        NSString *g = [dir stringByAppendingPathComponent: @"g.sqlite"];
        [@"R" writeToFile: real atomically: NO encoding: NSUTF8StringEncoding error: NULL];
        [@"R-wal" writeToFile: [real stringByAppendingString: @"-wal"] atomically: NO encoding: NSUTF8StringEncoding error: NULL];   // beside the target, not the link
        CHECK(symlink([real fileSystemRepresentation], [link fileSystemRepresentation]) == 0);
        CHECK([psc replacePersistentStoreAtURL: [NSURL fileURLWithPath: g] destinationOptions: nil
                withPersistentStoreFromURL: [NSURL fileURLWithPath: link] sourceOptions: nil storeType: NSSQLiteStoreType error: &error]);
        struct stat st;
        CHECK(lstat([g fileSystemRepresentation], &st) == 0 && S_ISREG(st.st_mode));
        CHECK([[NSString stringWithContentsOfFile: g encoding: NSUTF8StringEncoding error: NULL] isEqual: @"R"]);
        CHECK([[NSString stringWithContentsOfFile: [g stringByAppendingString: @"-wal"] encoding: NSUTF8StringEncoding error: NULL] isEqual: @"R-wal"]);
        [fm removeItemAtPath: dir error: NULL];

        // copying an entity keeps a nil list of indexes nil: the archive of the copy is the archive of the entity
        NSEntityDescription *plain = [[[NSEntityDescription alloc] init] autorelease];
        [plain setName: @"Plain"];
        NSEntityDescription *plainCopy = [[plain copy] autorelease];
        CHECK([[NSKeyedArchiver archivedDataWithRootObject: plain] isEqual: [NSKeyedArchiver archivedDataWithRootObject: plainCopy]]);

        // a store type is found from metadata that has the previous keys, read only
        [NSPersistentStoreCoordinator registerStoreClass: [OldKeysStore class] forStoreType: @"OldKeys"];
        NSPersistentStoreCoordinator *oldPsc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *oldError = nil;
        [oldPsc addPersistentStoreWithType: nil configuration: nil URL: [NSURL fileURLWithPath: @"/nonexistent/old-keys"] options: nil error: &oldError];
        // OldKeysStore was chosen and its load: ran
        CHECK(oldError != nil && [oldError code] == NSFeatureUnsupportedError);

        // values observed on macOS 26.1 (X24)
        CHECK([_NSManagedObjectContextObjectsDidChangePrivateNotification isEqual: @"_NSObjectsChangedInManagingContextPrivateNotification"]);
        CHECK([NSXPCStoreType isEqual: @"NSXPCStore"] && NSCoreDataVersionNumber == 1522.1);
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
