// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// The tables of a SQLite store, as applications read and write them with SQL of their own: the layout of macOS 10.14.4
// and 26.7.3. Public API and sqlite3 only. "make <path>" writes a store, "open <path>" opens one written by another
// system, checks it and changes it, "show <path>" lists what one holds.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <sqlite3.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"];
}

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName:name];
    [a setAttributeType:type];
    [a setOptional:YES];
    return a;
}

static NSEntityDescription *entity(NSString *name, NSArray *properties) {
    NSEntityDescription *e = [[[NSEntityDescription alloc] init] autorelease];
    [e setName:name];
    [e setManagedObjectClassName:@"NSManagedObject"];
    [e setProperties:properties];
    return e;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *to, NSUInteger max) {
    NSRelationshipDescription *r = [[[NSRelationshipDescription alloc] init] autorelease];
    [r setName:name];
    [r setDestinationEntity:to];
    [r setMaxCount:max];
    [r setOptional:YES];
    return r;
}

static void add(NSEntityDescription *e, NSRelationshipDescription *r, NSRelationshipDescription *inverse,
                NSEntityDescription *to) {
    [r setInverseRelationship:inverse];
    [inverse setInverseRelationship:r];
    [e setProperties:[[e properties] arrayByAddingObject:r]];
    [to setProperties:[[to properties] arrayByAddingObject:inverse]];
}

static NSManagedObjectModel *model(void) {
    NSAttributeDescription *blob = attribute(@"blob", NSBinaryDataAttributeType);
    [blob setAllowsExternalBinaryDataStorage:YES];
    NSEntityDescription *person = entity(@"Person", @[attribute(@"name", NSStringAttributeType),
        attribute(@"age", NSInteger32AttributeType), attribute(@"born", NSDateAttributeType),
        attribute(@"uuid", NSUUIDAttributeType), attribute(@"link", NSURIAttributeType),
        attribute(@"score", NSDoubleAttributeType), attribute(@"amount", NSDecimalAttributeType),
        attribute(@"flag", NSBooleanAttributeType), blob]);
    NSEntityDescription *employee = entity(@"Employee", @[attribute(@"salary", NSFloatAttributeType)]);
    NSEntityDescription *pet = entity(@"Pet", @[attribute(@"name", NSStringAttributeType)]);
    NSEntityDescription *club = entity(@"Club", @[attribute(@"title", NSStringAttributeType)]);
    add(person, relationship(@"pets", pet, 0), relationship(@"owner", person, 1), pet);
    add(person, relationship(@"clubs", club, 0), relationship(@"members", person, 0), club);
    NSRelationshipDescription *toys = relationship(@"toys", pet, 0);
    [toys setOrdered:YES];
    add(club, toys, relationship(@"holder", club, 1), pet);
    [person setSubentities:@[employee]];
    [club setUniquenessConstraints:@[@[@"title"]]];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities:@[person, employee, pet, club]];
    return m;
}

static NSManagedObjectContext *openStore(NSString *path) {
    NSPersistentStoreCoordinator *c = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSError *error = nil;
    if (![c addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path] options:nil error:&error]) {
        printf("open failed: %ld\n", (long)[error code]);
        return nil;
    }
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:c];
    return context;
}

static NSManagedObject *insert(NSManagedObjectContext *context, NSString *name) {
    return [NSEntityDescription insertNewObjectForEntityForName:name inManagedObjectContext:context];
}

static NSArray *all(NSManagedObjectContext *context, NSString *name, NSString *key) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:name];
    [request setSortDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:key ascending:YES]]];
    return [context executeFetchRequest:request error:NULL];
}

static NSData *bytes(NSUInteger length, int value) {
    NSMutableData *data = [NSMutableData dataWithLength:length];
    memset([data mutableBytes], value, length);
    return data;
}

static NSString *const uuidText = @"00112233-4455-6677-8899-AABBCCDDEEFF";

static void fill(NSManagedObjectContext *context) {
    NSManagedObject *ada = insert(context, @"Person"), *bob = insert(context, @"Employee");
    [ada setValue:@"Ada" forKey:@"name"];
    [ada setValue:@36 forKey:@"age"];
    [ada setValue:[NSDate dateWithTimeIntervalSinceReferenceDate:1000.5] forKey:@"born"];
    [ada setValue:[[[NSUUID alloc] initWithUUIDString:uuidText] autorelease] forKey:@"uuid"];
    [ada setValue:[NSURL URLWithString:@"https://example.org/a"] forKey:@"link"];
    [ada setValue:@2.25 forKey:@"score"];
    [ada setValue:[NSDecimalNumber decimalNumberWithString:@"123.456" locale:nil] forKey:@"amount"];
    [ada setValue:@YES forKey:@"flag"];
    [ada setValue:bytes(200000, 7) forKey:@"blob"];
    [bob setValue:@"Bob" forKey:@"name"];
    [bob setValue:@1.5f forKey:@"salary"];
    [bob setValue:bytes(3, 'x') forKey:@"blob"];
    NSManagedObject *cat = insert(context, @"Pet"), *dog = insert(context, @"Pet");
    [cat setValue:@"cat" forKey:@"name"];
    [dog setValue:@"dog" forKey:@"name"];
    [cat setValue:ada forKey:@"owner"];
    [dog setValue:bob forKey:@"owner"];
    NSManagedObject *club = insert(context, @"Club");
    [club setValue:@"chess" forKey:@"title"];
    [[club mutableSetValueForKey:@"members"] addObjectsFromArray:@[ada, bob]];
    [club setValue:[NSOrderedSet orderedSetWithArray:@[dog, cat]] forKey:@"toys"];
    NSError *error = nil;
    CHECK([context save:&error]);
}

// The first column of the first row, "" without one.
static NSString *query(sqlite3 *database, const char *sql) {
    sqlite3_stmt *statement = NULL;
    NSString *result = @"";
    if (sqlite3_prepare_v2(database, sql, -1, &statement, NULL) != SQLITE_OK)
        result = [NSString stringWithFormat:@"error: %s", sqlite3_errmsg(database)];
    else if (sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_text(statement, 0))
        result = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(statement, 0)];
    sqlite3_finalize(statement);
    return result;
}

#define SQL(sql, expected) do { NSString *got = query(database, sql); \
    if (![got isEqual:expected]) { printf("FAIL line %d: %s gave %s\n", __LINE__, sql, [got UTF8String]); failures++; } } while (0)

static void checkTables(sqlite3 *database) {
    SQL("SELECT group_concat(Z_ENT||':'||Z_NAME||':'||Z_SUPER||':'||Z_MAX, ',') FROM (SELECT * FROM Z_PRIMARYKEY ORDER BY Z_ENT)",
        @"1:Club:0:1,2:Person:0:2,3:Employee:2:0,4:Pet:0:2");
    SQL("SELECT group_concat(name) FROM (SELECT name FROM sqlite_master WHERE type='table' ORDER BY name)",
        @"ZCLUB,ZPERSON,ZPET,Z_1MEMBERS,Z_METADATA,Z_MODELCACHE,Z_PRIMARYKEY");
    SQL("SELECT count(*) FROM Z_METADATA WHERE Z_VERSION=1 AND length(Z_UUID)=36 AND length(Z_PLIST)>0", @"1");
    SQL("SELECT group_concat(name||' '||type) FROM (SELECT name,type FROM pragma_table_info('ZPERSON') ORDER BY name)",
        @"ZAGE INTEGER,ZAMOUNT DECIMAL,ZBLOB BLOB,ZBORN TIMESTAMP,ZFLAG INTEGER,ZLINK VARCHAR,ZNAME VARCHAR,ZSALARY FLOAT,"
        @"ZSCORE FLOAT,ZUUID BLOB,Z_ENT INTEGER,Z_OPT INTEGER,Z_PK INTEGER");
    SQL("SELECT group_concat(name) FROM (SELECT name FROM pragma_table_info('ZPET') ORDER BY name)",
        @"Z2_OWNER,ZHOLDER,ZNAME,ZOWNER,Z_ENT,Z_FOK_HOLDER,Z_OPT,Z_PK");
    SQL("SELECT Z_ENT||'|'||Z_OPT||'|'||ZAGE||'|'||ZBORN||'|'||ZSCORE||'|'||ZAMOUNT||'|'||ZFLAG||'|'||ZLINK||'|'||hex(ZUUID) "
        "FROM ZPERSON WHERE ZNAME='Ada'", @"2|1|36|1000.5|2.25|123.456|1|https://example.org/a|00112233445566778899AABBCCDDEEFF");
    SQL("SELECT Z_ENT||'|'||ZSALARY||'|'||hex(ZBLOB) FROM ZPERSON WHERE ZNAME='Bob'", @"3|1.5|01787878");
    SQL("SELECT substr(hex(ZBLOB),1,2)||' '||length(ZBLOB) FROM ZPERSON WHERE ZNAME='Ada'", @"02 38");
    SQL("SELECT group_concat(x, ',') FROM (SELECT t.ZNAME||'>'||p.ZNAME||':'||t.Z2_OWNER x FROM ZPET t JOIN ZPERSON p ON p.Z_PK=t.ZOWNER ORDER BY t.ZNAME)",
        @"cat>Ada:2,dog>Bob:3");
    if (!onDarling()) // Darling does not keep the order of an ordered relationship yet
        SQL("SELECT group_concat(ZNAME, ',') FROM (SELECT ZNAME FROM ZPET ORDER BY Z_FOK_HOLDER)", @"dog,cat");
    SQL("SELECT group_concat(x, ',') FROM (SELECT c.ZTITLE||'>'||p.ZNAME x FROM Z_1MEMBERS j JOIN ZCLUB c ON c.Z_PK=j.Z_1CLUBS "
        "JOIN ZPERSON p ON p.Z_PK=j.Z_2MEMBERS ORDER BY p.ZNAME)", @"chess>Ada,chess>Bob");
    SQL("SELECT count(*) FROM sqlite_master WHERE type='index' AND name IN ('ZPERSON_Z_ENT_INDEX','ZPET_ZOWNER_INDEX',"
        "'ZPET_ZHOLDER_INDEX','Z_1MEMBERS_Z_2MEMBERS_INDEX','Z_Club_UNIQUE_title')", @"5");
    SQL("PRAGMA journal_mode", @"wal");
}

static NSString *externalFile(NSString *path, sqlite3 *database) {
    NSString *name = query(database, "SELECT CAST(substr(ZBLOB,2,36) AS TEXT) FROM ZPERSON WHERE ZNAME='Ada'");
    return [NSString stringWithFormat:@"%@/.%@_SUPPORT/_EXTERNAL_DATA/%@", [path stringByDeletingLastPathComponent],
        [[path lastPathComponent] stringByDeletingPathExtension], name];
}

// What fill() saved, as the objects show it.
static void checkObjects(NSManagedObjectContext *context) {
    NSArray *people = all(context, @"Person", @"name");
    CHECK([people count] == 2);
    if ([people count] != 2)
        return;
    NSManagedObject *ada = [people objectAtIndex:0], *bob = [people objectAtIndex:1];
    CHECK([[ada valueForKey:@"age"] intValue] == 36 && [[ada valueForKey:@"score"] doubleValue] == 2.25);
    CHECK([[ada valueForKey:@"born"] timeIntervalSinceReferenceDate] == 1000.5);
    CHECK([[[ada valueForKey:@"uuid"] UUIDString] isEqual:uuidText]);
    CHECK([[[ada valueForKey:@"link"] absoluteString] isEqual:@"https://example.org/a"]);
    CHECK(fabs([[ada valueForKey:@"amount"] doubleValue] - 123.456) < 1e-9 && [[ada valueForKey:@"flag"] boolValue]);
    CHECK([[ada valueForKey:@"blob"] isEqual:bytes(200000, 7)]);
    CHECK([[[bob entity] name] isEqual:@"Employee"] && [[bob valueForKey:@"salary"] floatValue] == 1.5f);
    CHECK([[bob valueForKey:@"blob"] isEqual:bytes(3, 'x')]);
    CHECK([[[[ada valueForKey:@"pets"] anyObject] valueForKey:@"name"] isEqual:@"cat"]);
    NSManagedObject *club = [all(context, @"Club", @"title") lastObject];
    CHECK([[club valueForKey:@"members"] count] == 2 && [[ada valueForKey:@"clubs"] containsObject:club]);
    if (onDarling()) // a set yet, without order
        CHECK([[club valueForKey:@"toys"] count] == 2);
    else
        CHECK([[[[club valueForKey:@"toys"] array] valueForKey:@"name"] isEqual:@[@"dog", @"cat"]]);
}

// Rows written by another connection of the process are read, and its numbers not handed out again.
static void checkDirectWrites(NSManagedObjectContext *context, sqlite3 *database) {
    CHECK(sqlite3_exec(database, "BEGIN; UPDATE ZPERSON SET ZAGE=37, Z_OPT=Z_OPT+1 WHERE ZNAME='Ada';"
        "UPDATE Z_PRIMARYKEY SET Z_MAX=Z_MAX+1 WHERE Z_NAME='Person';"
        "INSERT INTO ZPERSON (Z_PK,Z_ENT,Z_OPT,ZNAME) VALUES ((SELECT Z_MAX FROM Z_PRIMARYKEY WHERE Z_NAME='Person'),2,1,'Cid');"
        "COMMIT", NULL, NULL, NULL) == SQLITE_OK);
    [context reset];
    NSArray *people = all(context, @"Person", @"name");
    CHECK([people count] == 3 && [[[people objectAtIndex:0] valueForKey:@"age"] intValue] == 37);
    NSManagedObject *dee = insert(context, @"Person");
    [dee setValue:@"Dee" forKey:@"name"];
    CHECK([context save:NULL]);
    SQL("SELECT Z_PK FROM ZPERSON WHERE ZNAME='Dee'", @"4");
    SQL("SELECT Z_MAX FROM Z_PRIMARYKEY WHERE Z_NAME='Person'", @"4");
    [dee setValue:@5 forKey:@"age"];
    CHECK([context save:NULL]);
    SQL("SELECT Z_OPT||'|'||ZAGE FROM ZPERSON WHERE ZNAME='Dee'", @"2|5");
}

// What a store holds, for a look at one after another system changed it.
static void show(NSString *path) {
    NSManagedObjectContext *context = openStore(path);
    CHECK(context != nil);
    for (NSManagedObject *person in context ? all(context, @"Person", @"name") : nil)
        printf("%s %s age %d, %lu pets, %lu clubs\n", [[[person entity] name] UTF8String],
            [[person valueForKey:@"name"] UTF8String], [[person valueForKey:@"age"] intValue],
            (unsigned long)[[person valueForKey:@"pets"] count], (unsigned long)[[person valueForKey:@"clubs"] count]);
}

static void checkNewStore(NSString *directory) {
    NSString *path = [directory stringByAppendingPathComponent:@"new.sqlite"];
    NSManagedObjectContext *context = openStore(path);
    CHECK(context != nil);
    fill(context);
    sqlite3 *database = NULL;
    CHECK(sqlite3_open([path fileSystemRepresentation], &database) == SQLITE_OK);
    checkTables(database);
    NSString *file = externalFile(path, database);
    CHECK([[NSData dataWithContentsOfFile:file] isEqual:bytes(200000, 7)]);
    checkObjects(openStore(path));
    checkDirectWrites(context, database);
    sqlite3_close(database);
}

// A store written by another system: read, changed, and what Z_METADATA held still there.
static void checkForeignStore(NSString *path) {
    sqlite3 *database = NULL;
    CHECK(sqlite3_open([path fileSystemRepresentation], &database) == SQLITE_OK);
    NSString *plist = query(database, "SELECT hex(Z_PLIST) FROM Z_METADATA");
    NSString *uuid = query(database, "SELECT Z_UUID FROM Z_METADATA");
    NSManagedObjectContext *context = openStore(path);
    CHECK(context != nil);
    if (context == nil) {
        sqlite3_close(database);
        return;
    }
    NSString *order = @"SELECT group_concat(ZNAME) FROM (SELECT ZNAME FROM ZPET ORDER BY Z_FOK_HOLDER)";
    NSString *toys = query(database, [order UTF8String]);
    checkObjects(context);
    NSManagedObject *ada = [all(context, @"Person", @"name") objectAtIndex:0];
    [ada setValue:@40 forKey:@"age"];
    NSManagedObject *eve = insert(context, @"Person");
    [eve setValue:@"Eve" forKey:@"name"];
    CHECK([context save:NULL]);
    SQL("SELECT ZAGE FROM ZPERSON WHERE ZNAME='Ada'", @"40");
    SQL("SELECT Z_PK FROM ZPERSON WHERE ZNAME='Eve'", @"3");
    SQL("SELECT hex(Z_PLIST) FROM Z_METADATA", plist);
    SQL("SELECT Z_UUID FROM Z_METADATA", uuid);
    SQL([order UTF8String], toys);
    sqlite3_close(database);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2) {
            NSString *path = [NSString stringWithUTF8String:argv[2]];
            if (strcmp(argv[1], "make") == 0) {
                NSManagedObjectContext *context = openStore(path);
                CHECK(context != nil);
                fill(context);
            } else if (strcmp(argv[1], "show") == 0)
                show(path);
            else
                checkForeignStore(path);
        } else {
            NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat:@"coredata-schema-%d", (int)getpid()]];
            [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
            checkNewStore(directory);
            [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
        }
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
