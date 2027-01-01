// CFLAGS: -fobjc-arc -framework Foundation -framework CoreData
// Object IDs that are still held when their store is gone, and a store held after its coordinator or removal,
// with the SQLite, in-memory and XML stores. Public API only; every expectation was observed on macOS 26.
// The store of a temporary ID is only checked once the store is gone: macOS reports nil for it before that, we do not.
// Prints PASS when everything holds.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static const char *where = "";
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s line %d: %s\n", where, __LINE__, #__VA_ARGS__); fflush(stdout); failures++; } } while (0)

static NSManagedObjectID *permanent, *temporary;
static NSURL *permanentURI, *temporaryURI;
static NSUInteger permanentHash, temporaryHash;
static __weak NSPersistentStoreCoordinator *weakCoordinator;
static __weak NSPersistentStore *weakStore;

// Builds a stack, keeps one saved and one unsaved ID, and lets go of everything that the flags do not keep.
static void run(NSString *type, BOOL keepStore, BOOL removeStore) {
    NSPersistentStore *keptStore = nil;
    NSPersistentStoreCoordinator *keptCoordinator = nil;
    NSURL *url = nil;
    where = type.UTF8String;
    @autoreleasepool {
        NSEntityDescription *entity = [NSEntityDescription new];
        entity.name = @"Item";
        entity.managedObjectClassName = @"NSManagedObject";
        NSManagedObjectModel *model = [NSManagedObjectModel new];
        model.entities = @[entity];
        NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        if (![type isEqual:NSInMemoryStoreType])
            url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"coredata-object-id-gone-%d-%@", getpid(), type]]];
        NSPersistentStore *store = [coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:NULL];
        NSManagedObjectContext *context = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        context.persistentStoreCoordinator = coordinator;

        NSManagedObject *saved = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
        CHECK([context save:NULL]);
        permanent = saved.objectID;
        permanentURI = permanent.URIRepresentation;
        permanentHash = permanent.hash;
        CHECK(!permanent.isTemporaryID && permanent.persistentStore == store);
        temporary = [[NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context] objectID];
        temporaryURI = temporary.URIRepresentation;
        temporaryHash = temporary.hash;
        CHECK(temporary.isTemporaryID);

        weakCoordinator = coordinator;
        weakStore = store;
        if (keepStore)
            keptStore = store;
        [context reset];
        if (removeStore) {
            keptCoordinator = coordinator;
            CHECK([coordinator removePersistentStore:store error:NULL]);
            CHECK(store.persistentStoreCoordinator == nil);
        }
    }
    // macOS may finish the teardown a moment later
    for (int i = 0; i < 100 && !removeStore && weakCoordinator != nil; i++)
        @autoreleasepool {
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
    @autoreleasepool {
        CHECK((weakCoordinator == nil) == !removeStore);
        CHECK((weakStore == nil) == !keepStore);
        CHECK(permanent.persistentStore == keptStore);
        if (!keepStore)
            CHECK(temporary.persistentStore == nil);
        CHECK(keptStore.persistentStoreCoordinator == nil);
        CHECK([permanent.URIRepresentation isEqual:permanentURI]);
        CHECK([temporary.URIRepresentation isEqual:temporaryURI]);
        CHECK(!permanent.isTemporaryID && temporary.isTemporaryID);
        CHECK([permanent.entity.name isEqual:@"Item"] && [temporary.entity.name isEqual:@"Item"]);
        CHECK([permanent isEqual:[permanent copy]] && permanent.hash == permanentHash);
        CHECK(temporary.hash == temporaryHash && ![temporary isEqual:permanent]);
    }
    keptCoordinator = nil;
    keptStore = nil;
    permanent = temporary = nil;
    if (url != nil)
        for (NSString *suffix in @[@"", @"-wal", @"-shm"])
            [NSFileManager.defaultManager removeItemAtPath:[url.path stringByAppendingString:suffix] error:NULL];
}

// Removal through another coordinator, then removal while the context still has the object registered.
static void removeRegistered(NSString *type) {
    where = type.UTF8String;
    NSURL *url = nil;
    @autoreleasepool {
        NSEntityDescription *entity = [NSEntityDescription new];
        entity.name = @"Item";
        entity.managedObjectClassName = @"NSManagedObject";
        NSManagedObjectModel *model = [NSManagedObjectModel new];
        model.entities = @[entity];
        NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        NSPersistentStoreCoordinator *other = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        if (![type isEqual:NSInMemoryStoreType])
            url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                    [NSString stringWithFormat:@"coredata-object-id-removed-%d-%@", getpid(), type]]];
        NSPersistentStore *store = [coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:NULL];
        NSManagedObjectContext *context = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        context.persistentStoreCoordinator = coordinator;
        NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
        CHECK([context save:NULL]);
        NSURL *uri = object.objectID.URIRepresentation;

        @try {
            [other removePersistentStore:store error:NULL];
        } @catch (NSException *exception) {
        }
        CHECK(store.persistentStoreCoordinator == coordinator);

        weakStore = store;
        CHECK([coordinator removePersistentStore:store error:NULL]);
        CHECK(store.persistentStoreCoordinator == nil);
        CHECK(object.objectID.persistentStore == weakStore);
        CHECK([object.objectID.URIRepresentation isEqual:uri]);
        CHECK(!object.objectID.isTemporaryID);
        [context reset];
    }
    if (url != nil)
        for (NSString *suffix in @[@"", @"-wal", @"-shm"])
            [NSFileManager.defaultManager removeItemAtPath:[url.path stringByAppendingString:suffix] error:NULL];
}

int main(void) {
    @autoreleasepool {
        for (NSString *type in @[NSSQLiteStoreType, NSInMemoryStoreType, NSXMLStoreType]) {
            for (int flags = 0; flags < 4; flags++)
                run(type, flags & 1, flags & 2);
            removeRegistered(type);
        }
        if (failures == 0)
            printf("PASS\n");
    }
    return failures != 0;
}
