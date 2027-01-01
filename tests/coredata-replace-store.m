#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <sqlite3.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static sqlite3 *gOpenWalDb = NULL;

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); \
        if (gOpenWalDb) { sqlite3_close(gOpenWalDb); gOpenWalDb = NULL; } \
        [fm removeItemAtPath:dir error:nil]; \
        return 1; \
    } \
} while (0)

static NSManagedObjectModel *makeItemModel(void) {
    NSEntityDescription *item = [[NSEntityDescription alloc] init];
    [item setName:@"Item"];
    [item setManagedObjectClassName:@"NSManagedObject"];

    NSAttributeDescription *name = [[NSAttributeDescription alloc] init];
    [name setName:@"name"];
    [name setAttributeType:NSStringAttributeType];
    [name setOptional:YES];

    [item setProperties:[NSArray arrayWithObject:name]];
    NSManagedObjectModel *model = [[NSManagedObjectModel alloc] init];
    [model setEntities:[NSArray arrayWithObject:item]];
    [name release];
    [item release];
    return [model autorelease];
}

static NSString *readSingleRawValue(NSString *path) {
    sqlite3 *db = NULL;
    if (sqlite3_open_v2([path fileSystemRepresentation], &db, SQLITE_OPEN_READONLY, NULL) != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return nil;
    }
    sqlite3_stmt *stmt = NULL;
    NSString *result = nil;
    if (sqlite3_prepare_v2(db, "SELECT v FROM items WHERE k=1", -1, &stmt, NULL) == SQLITE_OK &&
        sqlite3_step(stmt) == SQLITE_ROW) {
        const unsigned char *text = sqlite3_column_text(stmt, 0);
        if (text) result = [NSString stringWithUTF8String:(const char *)text];
    }
    sqlite3_finalize(stmt);
    sqlite3_close(db);
    return result;
}

static int writeSingleRawDB(NSString *path, const char *value) {
    sqlite3 *db = NULL;
    if (sqlite3_open_v2([path fileSystemRepresentation], &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL) != SQLITE_OK) {
        if (db) sqlite3_close(db);
        return 0;
    }
    char sql[128];
    snprintf(sql, sizeof(sql), "CREATE TABLE items(k INTEGER PRIMARY KEY, v TEXT); INSERT INTO items VALUES(1, '%s');", value);
    int ok = (sqlite3_exec(db, sql, NULL, NULL, NULL) == SQLITE_OK);
    sqlite3_close(db);
    return ok;
}

static NSArray *fetchItemNamesFromPSC(NSPersistentStoreCoordinator *psc) {
    NSManagedObjectContext *ctx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
    [ctx setPersistentStoreCoordinator:psc];
    NSFetchRequest *req = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    NSError *err = nil;
    NSArray *rows = [ctx executeFetchRequest:req error:&err];
    NSMutableArray *names = [NSMutableArray array];
    for (NSManagedObject *obj in rows) {
        id val = [obj valueForKey:@"name"];
        if (val) [names addObject:val];
    }
    [names sortUsingSelector:@selector(compare:)];
    [ctx release];
    return names;
}

static NSArray *fetchItemNames(NSURL *url, NSManagedObjectModel *model) {
    NSPersistentStoreCoordinator *psc = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
    NSError *err = nil;
    id store = [psc addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&err];
    if (!store) {
        [psc release];
        return nil;
    }
    NSArray *names = fetchItemNamesFromPSC(psc);
    [psc release];
    return names;
}

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [NSString stringWithFormat:@"coredata-replace-%d", (int)getpid()]];
        [fm removeItemAtPath:dir error:nil];
        CHECK([fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil]);

        NSManagedObjectModel *model = makeItemModel();
        NSPersistentStoreCoordinator *psc =
            [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        NSError *err = nil;
        NSArray *expected = [NSArray arrayWithObjects:@"alpha", @"beta", nil];

        /* 1. Darling NSSQLitePersistentStore -> new destination */
        NSString *srcCDPath = [dir stringByAppendingPathComponent:@"src-cd.sqlite"];
        NSURL *srcCDURL = [NSURL fileURLWithPath:srcCDPath];
        NSString *srcUUID = nil;
        {
            NSPersistentStoreCoordinator *srcPSC =
                [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
            NSPersistentStore *s = [srcPSC addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:srcCDURL options:nil error:&err];
            CHECK(s != nil);
            srcUUID = [[s identifier] copy];
            NSManagedObjectContext *ctx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
            [ctx setPersistentStoreCoordinator:srcPSC];
            NSManagedObject *o1 = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:ctx];
            [o1 setValue:@"alpha" forKey:@"name"];
            NSManagedObject *o2 = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:ctx];
            [o2 setValue:@"beta" forKey:@"name"];
            CHECK([ctx save:&err]);
            [ctx release];
            [srcPSC release];
        }
        NSString *dstCDPath = [dir stringByAppendingPathComponent:@"dst-cd.sqlite"];
        NSURL *dstCDURL = [NSURL fileURLWithPath:dstCDPath];
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:dstCDURL destinationOptions:nil withPersistentStoreFromURL:srcCDURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        CHECK(err == nil);
        struct stat dstModeSt;
        CHECK(stat([dstCDPath fileSystemRepresentation], &dstModeSt) == 0 && (dstModeSt.st_mode & 0077) == 0);
        CHECK([fetchItemNames(dstCDURL, model) isEqualToArray:expected]);

        /* 2. Raw SQLite DB in WAL mode with uncheckpointed writes */
        NSString *walSrcPath = [dir stringByAppendingPathComponent:@"wal-src.sqlite"];
        NSURL *walSrcURL = [NSURL fileURLWithPath:walSrcPath];
        CHECK(sqlite3_open_v2([walSrcPath fileSystemRepresentation], &gOpenWalDb, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL) == SQLITE_OK);
        CHECK(sqlite3_exec(gOpenWalDb, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0; CREATE TABLE items(k INTEGER PRIMARY KEY, v TEXT); INSERT INTO items VALUES(1, 'from-wal');", NULL, NULL, NULL) == SQLITE_OK);
        struct stat walSt;
        CHECK(stat([[walSrcPath stringByAppendingString:@"-wal"] fileSystemRepresentation], &walSt) == 0 && walSt.st_size > 0);
        NSString *walDstPath = [dir stringByAppendingPathComponent:@"wal-dst.sqlite"];
        NSURL *walDstURL = [NSURL fileURLWithPath:walDstPath];
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:walDstURL destinationOptions:nil withPersistentStoreFromURL:walSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        sqlite3_close(gOpenWalDb);
        gOpenWalDb = NULL;
        CHECK([readSingleRawValue(walDstPath) isEqualToString:@"from-wal"]);

        /* 3. Overwrite existing destination DB (incl. mode 0444) and remove stale sidecars */
        NSString *oldDstPath = [dir stringByAppendingPathComponent:@"old-dst.sqlite"];
        NSURL *oldDstURL = [NSURL fileURLWithPath:oldDstPath];
        CHECK(writeSingleRawDB(oldDstPath, "old-value"));
        NSString *staleWal = [oldDstPath stringByAppendingString:@"-wal"];
        NSString *staleShm = [oldDstPath stringByAppendingString:@"-shm"];
        NSString *staleJournal = [oldDstPath stringByAppendingString:@"-journal"];
        CHECK([@"stale" writeToFile:staleWal atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        CHECK([@"stale" writeToFile:staleShm atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        CHECK([@"stale" writeToFile:staleJournal atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        CHECK(chmod([oldDstPath fileSystemRepresentation], 0444) == 0);
        NSString *newSrcPath = [dir stringByAppendingPathComponent:@"new-src.sqlite"];
        NSURL *newSrcURL = [NSURL fileURLWithPath:newSrcPath];
        CHECK(writeSingleRawDB(newSrcPath, "new-value"));
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        CHECK([readSingleRawValue(oldDstPath) isEqualToString:@"new-value"]);
        CHECK(stat([oldDstPath fileSystemRepresentation], &dstModeSt) == 0 && (dstModeSt.st_mode & 0777) == 0444);
        CHECK(![fm fileExistsAtPath:staleWal]);
        CHECK(![fm fileExistsAtPath:staleShm]);
        CHECK(![fm fileExistsAtPath:staleJournal]);
        CHECK(chmod([oldDstPath fileSystemRepresentation], 0644) == 0);

        /* 4. Missing, 0-byte, and corrupt sources do not create or clobber destination */
        NSURL *missingURL = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"missing.sqlite"]];
        NSURL *neverCreatedURL = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"never-created.sqlite"]];
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:neverCreatedURL destinationOptions:nil withPersistentStoreFromURL:missingURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil && [err code] == NSPersistentStoreOpenError);
        CHECK(![fm fileExistsAtPath:[neverCreatedURL path]]);
        NSString *emptyPath = [dir stringByAppendingPathComponent:@"empty.sqlite"];
        CHECK([@"" writeToFile:emptyPath atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:[NSURL fileURLWithPath:emptyPath] sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil && [err code] == NSPersistentStoreOpenError);
        CHECK([readSingleRawValue(oldDstPath) isEqualToString:@"new-value"]);
        NSString *corruptPath = [dir stringByAppendingPathComponent:@"corrupt.sqlite"];
        NSURL *corruptURL = [NSURL fileURLWithPath:corruptPath];
        CHECK([@"this is not a sqlite database at all!" writeToFile:corruptPath atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:corruptURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil && [err code] == NSPersistentStoreOpenError);
        CHECK([readSingleRawValue(oldDstPath) isEqualToString:@"new-value"]);

        /* 5. Same-file replace and symlink destination pointing to another file */
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:oldDstURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        CHECK([readSingleRawValue(oldDstPath) isEqualToString:@"new-value"]);
        NSString *symPath = [dir stringByAppendingPathComponent:@"old-dst-link.sqlite"];
        CHECK(symlink([oldDstPath fileSystemRepresentation], [symPath fileSystemRepresentation]) == 0);
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:symPath] destinationOptions:nil withPersistentStoreFromURL:oldDstURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:symPath] destinationOptions:nil withPersistentStoreFromURL:walSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        struct stat symSt;
        CHECK(lstat([symPath fileSystemRepresentation], &symSt) == 0 && S_ISLNK(symSt.st_mode));
        CHECK([readSingleRawValue(oldDstPath) isEqualToString:@"from-wal"]);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:corruptURL destinationOptions:nil withPersistentStoreFromURL:corruptURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        NSString *danglingPath = [dir stringByAppendingPathComponent:@"dangling-link.sqlite"];
        CHECK(symlink("/nonexistent/darling-target.sqlite", [danglingPath fileSystemRepresentation]) == 0);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:danglingPath] destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);

        /* 6. Invalid arguments & read-only destination option */
        NSURL *httpURL = [NSURL URLWithString:@"http://example.com/a.sqlite"];
        NSURL *dirURL = [NSURL fileURLWithPath:dir];
        NSDictionary *roOpts = [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES] forKey:NSReadOnlyPersistentStoreOption];
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:nil destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:nil sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:httpURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:httpURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:nil error:&err] && err != nil && [err code] == NSPersistentStoreInvalidTypeError);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:@"NoSuchType" error:&err] && err != nil && [err code] == NSPersistentStoreInvalidTypeError);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSInMemoryStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:roOpts withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:oldDstURL destinationOptions:nil withPersistentStoreFromURL:dirURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:dirURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        NSURL *badParentURL = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"no-such-dir/a.sqlite"]];
        err = nil;
        CHECK(![psc replacePersistentStoreAtURL:badParentURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);

        /* 7. NSXMLStoreType replace (unattached) */
        NSString *xmlSrcPath = [dir stringByAppendingPathComponent:@"src.xml"];
        NSString *xmlDstPath = [dir stringByAppendingPathComponent:@"dst.xml"];
        CHECK([@"<store><v>1</v></store>" writeToFile:xmlSrcPath atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:xmlDstPath] destinationOptions:nil withPersistentStoreFromURL:[NSURL fileURLWithPath:xmlSrcPath] sourceOptions:nil storeType:NSXMLStoreType error:&err]);
        CHECK([[NSString stringWithContentsOfFile:xmlDstPath encoding:NSUTF8StringEncoding error:nil] isEqualToString:@"<store><v>1</v></store>"]);
        CHECK([@"<store><v>2</v></store>" writeToFile:xmlSrcPath atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:xmlDstPath] destinationOptions:nil withPersistentStoreFromURL:[NSURL fileURLWithPath:xmlSrcPath] sourceOptions:nil storeType:NSXMLStoreType error:&err]);
        CHECK([[NSString stringWithContentsOfFile:xmlDstPath encoding:NSUTF8StringEncoding error:nil] isEqualToString:@"<store><v>2</v></store>"]);

        /* 8. Calling while [psc lock] is held does not deadlock */
        NSString *lockDstPath = [dir stringByAppendingPathComponent:@"lock-dst.sqlite"];
        [psc lock];
        err = nil;
        CHECK([psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:lockDstPath] destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        [psc unlock];
        CHECK([readSingleRawValue(lockDstPath) isEqualToString:@"new-value"]);

        /* 9. Attached Darling SQLite store: atomic validation, UUID refresh, read-only reject */
        NSString *attPath = [dir stringByAppendingPathComponent:@"attached.sqlite"];
        NSURL *attURL = [NSURL fileURLWithPath:attPath];
        NSPersistentStoreCoordinator *attPSC =
            [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        NSPersistentStore *attStore = [attPSC addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:attURL options:nil error:&err];
        CHECK(attStore != nil);
        NSString *oldUUID = [[attStore identifier] copy];
        {
            NSManagedObjectContext *ctx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
            [ctx setPersistentStoreCoordinator:attPSC];
            NSManagedObject *orig = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:ctx];
            [orig setValue:@"orig" forKey:@"name"];
            CHECK([ctx save:&err]);
            [ctx release];
        }
        /* Valid metadata but tables of an entity the model has not -> fails without clobbering */
        NSString *badObjPath = [dir stringByAppendingPathComponent:@"bad-obj.sqlite"];
        CHECK([psc replacePersistentStoreAtURL:[NSURL fileURLWithPath:badObjPath] destinationOptions:nil withPersistentStoreFromURL:srcCDURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        sqlite3 *badDb = NULL;
        CHECK(sqlite3_open_v2([badObjPath fileSystemRepresentation], &badDb, SQLITE_OPEN_READWRITE, NULL) == SQLITE_OK);
        CHECK(sqlite3_exec(badDb, "UPDATE Z_PRIMARYKEY SET Z_NAME='NoSuchEntity'", NULL, NULL, NULL) == SQLITE_OK);
        sqlite3_close(badDb);
        err = nil;
        CHECK(![attPSC replacePersistentStoreAtURL:attURL destinationOptions:nil withPersistentStoreFromURL:[NSURL fileURLWithPath:badObjPath] sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        CHECK([[attStore identifier] isEqualToString:oldUUID]);
        NSArray *origOnly = [NSArray arrayWithObject:@"orig"];
        CHECK([fetchItemNamesFromPSC(attPSC) isEqualToArray:origOnly]);
        /* Replace with incompatible raw SQLite DB -> fails without clobbering */
        err = nil;
        CHECK(![attPSC replacePersistentStoreAtURL:attURL destinationOptions:nil withPersistentStoreFromURL:newSrcURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil && [err code] == NSPersistentStoreIncompatibleSchemaError);
        /* Replace with compatible Darling store (different UUID) -> refreshes live cache + objectID URIs */
        err = nil;
        CHECK([attPSC replacePersistentStoreAtURL:attURL destinationOptions:nil withPersistentStoreFromURL:srcCDURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err]);
        // the coordinator has dropped the store, as on macOS; added again it is the source's
        CHECK([[attPSC persistentStores] count] == 0);
        attStore = [attPSC addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:attURL options:nil error:&err];
        CHECK([[attStore identifier] isEqualToString:srcUUID]);
        CHECK(![oldUUID isEqualToString:srcUUID]);
        NSManagedObjectContext *attCtx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        [attCtx setPersistentStoreCoordinator:attPSC];
        NSArray *attObjs = [attCtx executeFetchRequest:[NSFetchRequest fetchRequestWithEntityName:@"Item"] error:&err];
        CHECK([attObjs count] == 2);
        NSURL *firstURI = [[[attObjs objectAtIndex:0] objectID] URIRepresentation];
        CHECK([[firstURI host] isEqualToString:srcUUID]);
        CHECK([attPSC managedObjectIDForURIRepresentation:firstURI] != nil);
        [attCtx release];
        CHECK([fetchItemNamesFromPSC(attPSC) isEqualToArray:expected]);
        /* Verify the numbers refreshed by inserting and saving a new object */
        {
            NSManagedObjectContext *saveCtx = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
            [saveCtx setPersistentStoreCoordinator:attPSC];
            NSManagedObject *o3 = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:saveCtx];
            [o3 setValue:@"gamma" forKey:@"name"];
            err = nil;
            CHECK([saveCtx save:&err]);
            [saveCtx release];
        }
        NSArray *withGamma = [NSArray arrayWithObjects:@"alpha", @"beta", @"gamma", nil];
        CHECK([fetchItemNames(attURL, model) isEqualToArray:withGamma]);
        [attPSC release];

        /* Read-only attached store rejects replace */
        NSPersistentStoreCoordinator *roPSC =
            [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];
        CHECK([roPSC addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:attURL options:roOpts error:&err] != nil);
        err = nil;
        CHECK(![roPSC replacePersistentStoreAtURL:attURL destinationOptions:nil withPersistentStoreFromURL:srcCDURL sourceOptions:nil storeType:NSSQLiteStoreType error:&err] && err != nil);
        [roPSC release];

        [oldUUID release];
        [srcUUID release];
        [psc release];
        [fm removeItemAtPath:dir error:nil];
        puts("PASS_COREDATA_REPLACE_STORE");
    }
    return 0;
}
