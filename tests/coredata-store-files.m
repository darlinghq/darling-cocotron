// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// SPDX-License-Identifier: MIT
//
// The files of a SQLite store as macOS treats them: a file with no tables opens as a new store, metadata set on a store
// is written by a save that changes no object, a removed store no longer writes its files, data of 131072 bytes stays
// in its column and 131074 bytes do not, and a context that nothing else holds is released with changes pending. Prints
// PASS when everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <sqlite3.h>
#include <stdio.h>
#include <sys/stat.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSManagedObjectModel *model(void) {
    NSAttributeDescription *data = [[NSAttributeDescription alloc] init];
    [data setName:@"data"];
    [data setAttributeType:NSBinaryDataAttributeType];
    [data setOptional:YES];
    [data setAllowsExternalBinaryDataStorage:YES];
    NSEntityDescription *thing = [[NSEntityDescription alloc] init];
    [thing setName:@"Thing"];
    [thing setProperties:[NSArray arrayWithObject:data]];
    NSManagedObjectModel *result = [[[NSManagedObjectModel alloc] init] autorelease];
    [result setEntities:[NSArray arrayWithObject:thing]];
    [data release];
    [thing release];
    return result;
}

static NSManagedObjectContext *openStore(NSString *path) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSDictionary *wal = [NSDictionary dictionaryWithObject:[NSDictionary dictionaryWithObject:@"WAL" forKey:@"journal_mode"]
                                                    forKey:NSSQLitePragmasOption];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path] options:wal error:&error]) {
        printf("open %s: %ld\n", [path UTF8String], (long)[error code]);
        return nil;
    }
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

static NSManagedObject *insert(NSManagedObjectContext *context) {
    return [NSEntityDescription insertNewObjectForEntityForName:@"Thing" inManagedObjectContext:context];
}

static NSUInteger count(NSManagedObjectContext *context) {
    return [context countForFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Thing"] error:NULL];
}

static void checkEmptyFiles(NSString *directory) {
    for (int mode = 0; mode < 2; mode++) {
        NSString *path = [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"empty%d.sqlite", mode]];
        if (mode == 0)
            [[NSData data] writeToFile:path atomically:NO];
        else {
            sqlite3 *database = NULL;
            sqlite3_open([path fileSystemRepresentation], &database);
            CHECK(sqlite3_exec(database, "PRAGMA journal_mode=WAL; CREATE TABLE t(a); DROP TABLE t", NULL, NULL, NULL) == SQLITE_OK);
            sqlite3_close(database);
        }
        NSManagedObjectContext *context = openStore(path);
        CHECK(context != nil && count(context) == 0);
        insert(context);
        CHECK([context save:NULL]);
        CHECK(count(openStore(path)) == 1);
    }
}

static void checkMetadata(NSString *directory) {
    NSString *path = [directory stringByAppendingPathComponent:@"metadata.sqlite"];
    NSManagedObjectContext *context = openStore(path);
    NSPersistentStoreCoordinator *coordinator = [context persistentStoreCoordinator];
    NSPersistentStore *store = [[coordinator persistentStores] lastObject];
    NSString *identifier = [[[store identifier] copy] autorelease];
    NSMutableDictionary *metadata = [[[coordinator metadataForPersistentStore:store] mutableCopy] autorelease];
    [metadata setObject:@"value" forKey:@"key"];
    [coordinator setMetadata:metadata forPersistentStore:store];
    CHECK([context save:NULL]);
    NSDictionary *read = [NSPersistentStoreCoordinator metadataForPersistentStoreOfType:NSSQLiteStoreType
                                                                                    URL:[NSURL fileURLWithPath:path] options:nil error:NULL];
    CHECK([[read objectForKey:@"key"] isEqual:@"value"]);
    CHECK([[read objectForKey:NSStoreUUIDKey] isEqual:identifier]);
}

static void checkRemoved(NSString *directory) {
    NSString *path = [directory stringByAppendingPathComponent:@"removed.sqlite"];
    NSManagedObjectContext *context = openStore(path);
    NSManagedObject *object = insert(context);
    CHECK([context save:NULL]);
    NSPersistentStoreCoordinator *coordinator = [context persistentStoreCoordinator];
    NSPersistentStore *store = [[[[coordinator persistentStores] lastObject] retain] autorelease];
    CHECK([coordinator removePersistentStore:store error:NULL]);
    // nothing is left in the log
    struct stat file;
    CHECK(stat([[path stringByAppendingString:@"-wal"] fileSystemRepresentation], &file) != 0 || file.st_size == 0);
    CHECK(object != nil && count(openStore(path)) == 1);
}

static void checkExternal(NSString *directory) {
    NSString *path = [directory stringByAppendingPathComponent:@"external.sqlite"];
    NSManagedObjectContext *context = openStore(path);
    [insert(context) setValue:[NSMutableData dataWithLength:131072] forKey:@"data"];
    [insert(context) setValue:[NSMutableData dataWithLength:131074] forKey:@"data"];
    CHECK([context save:NULL]);
    // the sizes between differ: macOS 26.7.3 puts 131073 bytes outside, 10.14.4 does not
    sqlite3 *database = NULL;
    sqlite3_open([path fileSystemRepresentation], &database);
    sqlite3_stmt *statement = NULL;
    CHECK(sqlite3_prepare_v2(database, "SELECT sum(length(ZDATA) > 131072), sum(length(ZDATA) < 100) FROM ZTHING", -1, &statement, NULL) == SQLITE_OK &&
          sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_int(statement, 0) == 1 && sqlite3_column_int(statement, 1) == 1);
    sqlite3_finalize(statement);
    sqlite3_close(database);
}

static int deallocated;
@interface Context : NSManagedObjectContext
@end
@implementation Context
- (void)dealloc {
    deallocated++;
    [super dealloc];
}
@end

static void checkReleased(NSString *directory) {
    NSPersistentStoreCoordinator *coordinator = [openStore([directory stringByAppendingPathComponent:@"released.sqlite"]) persistentStoreCoordinator];
    @autoreleasepool {
        Context *context = [[Context alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        [context setPersistentStoreCoordinator:coordinator];
        insert(context);
        [context release];
    }
    CHECK(deallocated == 1);
}

int main(void) {
    @autoreleasepool {
        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"coredata-files-%d", (int)getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        checkEmptyFiles(directory);
        checkMetadata(directory);
        checkRemoved(directory);
        checkExternal(directory);
        checkReleased(directory);
        [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
