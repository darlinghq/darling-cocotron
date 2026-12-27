// CFLAGS: -fobjc-arc -framework Foundation -framework CoreData
// Removing a store that the coordinator does not hold, another coordinator's or one already removed, is refused
// and touches nothing. Public API only; every expectation was observed on macOS 26. Prints PASS when everything holds.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static const char *where = "";
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s line %d: %s\n", where, __LINE__, #__VA_ARGS__); fflush(stdout); failures++; } } while (0)

static BOOL insertAndSave(NSManagedObjectContext *context) {
    [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
    return [context save:NULL];
}

static void refused(NSPersistentStoreCoordinator *coordinator, NSPersistentStore *store) {
    __block int posted = 0;
    id observer = [NSNotificationCenter.defaultCenter
            addObserverForName:NSPersistentStoreCoordinatorStoresDidChangeNotification
                        object:nil queue:nil usingBlock:^(NSNotification *note) { posted++; }];
    NSError *error = nil;
    CHECK(![coordinator removePersistentStore:store error:&error]);
    CHECK([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSCoreDataError);
    CHECK(![coordinator removePersistentStore:store error:NULL]);
    CHECK(posted == 0);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
}

int main(void) {
    @autoreleasepool {
        NSEntityDescription *entity = [NSEntityDescription new];
        entity.name = @"Item";
        entity.managedObjectClassName = @"NSManagedObject";
        NSManagedObjectModel *model = [NSManagedObjectModel new];
        model.entities = @[entity];
        for (NSString *type in @[NSSQLiteStoreType, NSInMemoryStoreType, NSXMLStoreType]) {
            where = type.UTF8String;
            NSURL *url = [type isEqual:NSInMemoryStoreType] ? nil :
                    [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                            [NSString stringWithFormat:@"coredata-remove-foreign-store-%d-%@", getpid(), type]]];
            NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
            NSPersistentStoreCoordinator *other = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
            NSPersistentStore *store = [coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:NULL];
            NSManagedObjectContext *context = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
            context.persistentStoreCoordinator = coordinator;
            CHECK(insertAndSave(context));

            refused(other, store);
            CHECK(store.persistentStoreCoordinator == coordinator);
            CHECK(coordinator.persistentStores.count == 1 && other.persistentStores.count == 0);
            CHECK(insertAndSave(context));

            [context reset];
            CHECK([coordinator removePersistentStore:store error:NULL]);
            refused(coordinator, store);
            CHECK(store.persistentStoreCoordinator == nil);
            if (url != nil)
                for (NSString *suffix in @[@"", @"-wal", @"-shm"])
                    [NSFileManager.defaultManager removeItemAtPath:[url.path stringByAppendingString:suffix] error:NULL];
        }
        if (failures == 0)
            printf("PASS\n");
    }
    return failures != 0;
}
