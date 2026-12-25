// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// A SQLite file of another program is refused without a byte written to it, or a log left beside it.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <sqlite3.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        printf("FAIL line %d: %s\n", __LINE__, #condition); \
        failures++; \
    } \
} while (0)

static NSManagedObjectModel *model(void) {
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    [item setName:@"Item"];
    [item setManagedObjectClassName:@"NSManagedObject"];
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName:@"name"];
    [name setAttributeType:NSStringAttributeType];
    [name setOptional:YES];
    [item setProperties:[NSArray arrayWithObject:name]];
    NSManagedObjectModel *result = [[[NSManagedObjectModel alloc] init] autorelease];
    [result setEntities:[NSArray arrayWithObject:item]];
    return result;
}

static NSURL *temporary(NSString *name) {
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"coredata foreign %d %@.sqlite", (int)getpid(), name]]];
    for (NSString *suffix in [NSArray arrayWithObjects:@"", @"-wal", @"-shm", @"-journal", nil])
        [[NSFileManager defaultManager] removeItemAtPath:[[url path] stringByAppendingString:suffix] error:NULL];
    return url;
}

static void run(sqlite3 *database, const char *sql) {
    CHECK(sqlite3_exec(database, sql, NULL, NULL, NULL) == SQLITE_OK);
}

static BOOL beside(NSURL *url, NSString *suffix) {
    return [[NSFileManager defaultManager] fileExistsAtPath:[[url path] stringByAppendingString:suffix]];
}

// The error of adding the file as a store, 0 when it opens.
static NSInteger openStore(NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSError *error = nil;
    NSPersistentStore *store = [coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error];
    if (store == nil)
        return [error code];
    CHECK([coordinator removePersistentStore:store error:NULL]);
    return 0;
}

// A file as another program leaves it: with a rollback journal, with a closed log, or with a log still to be moved.
static void foreign(int mode) {
    NSURL *url = temporary([NSString stringWithFormat:@"%d", mode]);
    sqlite3 *other = NULL;
    CHECK(sqlite3_open([[url path] fileSystemRepresentation], &other) == SQLITE_OK);
    if (mode > 0)
        run(other, "PRAGMA journal_mode=WAL");
    run(other, "CREATE TABLE Z_METADATA(Z_VERSION INTEGER); CREATE TABLE ZACCOUNT(ZNAME TEXT); INSERT INTO ZACCOUNT VALUES('a')");
    if (mode < 2) {
        sqlite3_close(other);
        other = NULL;
    }
    NSData *before = [NSData dataWithContentsOfURL:url];

    CHECK(openStore(url) == NSPersistentStoreIncompatibleSchemaError);
    CHECK([NSPersistentStoreCoordinator metadataForPersistentStoreOfType:NSSQLiteStoreType URL:url options:nil error:NULL] == nil);
    CHECK(![NSPersistentStoreCoordinator setMetadata:[NSDictionary dictionaryWithObject:@"v" forKey:@"k"]
                             forPersistentStoreOfType:NSSQLiteStoreType URL:url options:nil error:NULL]);
    CHECK([[NSData dataWithContentsOfURL:url] isEqual:before]);
    if (mode < 2)
        CHECK(!beside(url, @"-wal") && !beside(url, @"-shm") && !beside(url, @"-journal"));
    sqlite3_close(other);
}

static void storeWithoutCounters(void) {
    NSURL *url = temporary(@"old");
    CHECK(openStore(url) == 0);
    sqlite3 *database = NULL;
    CHECK(sqlite3_open([[url path] fileSystemRepresentation], &database) == SQLITE_OK);
    run(database, "DROP TABLE darling_counters");
    sqlite3_close(database);
    CHECK(openStore(url) == 0);
}

// What Notes calls after a failed load: the backup is a copy of the foreign file's content.
static void backup(void) {
    NSURL *source = temporary(@"source"), *destination = temporary(@"backup");
    sqlite3 *database = NULL;
    CHECK(sqlite3_open([[source path] fileSystemRepresentation], &database) == SQLITE_OK);
    run(database, "CREATE TABLE ZACCOUNT(ZNAME TEXT); INSERT INTO ZACCOUNT VALUES('a')");
    sqlite3_close(database);
    NSData *before = [NSData dataWithContentsOfURL:source];

    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    SEL selector = NSSelectorFromString(@"_replacePersistentStoreAtURL:destinationOptions:withPersistentStoreFromURL:"
                                        @"sourceOptions:storeType:error:");
    CHECK([coordinator respondsToSelector:selector]);
    if (![coordinator respondsToSelector:selector])
        return;
    NSInvocation *call = [NSInvocation invocationWithMethodSignature:[coordinator methodSignatureForSelector:selector]];
    NSDictionary *options = nil;
    NSString *type = NSSQLiteStoreType;
    NSError **error = NULL;
    [call setSelector:selector];
    [call setArgument:&destination atIndex:2];
    [call setArgument:&options atIndex:3];
    [call setArgument:&source atIndex:4];
    [call setArgument:&options atIndex:5];
    [call setArgument:&type atIndex:6];
    [call setArgument:&error atIndex:7];
    [call invokeWithTarget:coordinator];
    BOOL replaced = NO;
    [call getReturnValue:&replaced];
    CHECK(replaced);

    CHECK([[NSData dataWithContentsOfURL:source] isEqual:before]);
    sqlite3_stmt *statement = NULL;
    CHECK(sqlite3_open([[destination path] fileSystemRepresentation], &database) == SQLITE_OK);
    CHECK(sqlite3_prepare_v2(database, "SELECT ZNAME FROM ZACCOUNT", -1, &statement, NULL) == SQLITE_OK
          && sqlite3_step(statement) == SQLITE_ROW);
    sqlite3_finalize(statement);
    sqlite3_close(database);
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        for (int mode = 0; mode < 3; mode++)
            foreign(mode);
        storeWithoutCounters();
        backup();
        puts(failures == 0 ? "PASS_COREDATA_FOREIGN_STORE" : "FAIL");
    }
    return failures != 0;
}
