// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// SPDX-License-Identifier: MIT
//
// Ordered to-many relationships, as observed on macOS 10.14.4 and 26.7.3 (public API and the SQLite files macOS
// writes): the value is a live mutable ordered set, the generated and ordered-set accessors change it and keep the
// inverse, mutableSetValueForKey: is refused, the store keeps the order in Z_FOK_ columns and reads it back, as do the
// other store types, undo restores the order, and a mapping may be inferred between ordered and unordered. Prints PASS
// when everything holds.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <sqlite3.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Folder : NSManagedObject
@end
@implementation Folder
@end
@interface Folder (Generated)
- (void)insertObject:(NSManagedObject *)object inItemsAtIndex:(NSUInteger)index;
- (void)removeObjectFromItemsAtIndex:(NSUInteger)index;
- (void)removeItemsAtIndexes:(NSIndexSet *)indexes;
- (void)replaceObjectInItemsAtIndex:(NSUInteger)index withObject:(NSManagedObject *)object;
- (void)insertItems:(NSArray *)objects atIndexes:(NSIndexSet *)indexes;
- (void)addItemsObject:(NSManagedObject *)object;
- (void)removeItemsObject:(NSManagedObject *)object;
- (void)addItems:(id)objects;
- (void)removeItems:(id)objects;
@end

static NSAttributeDescription *string(NSString *name) {
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName:name];
    [attribute setAttributeType:NSStringAttributeType];
    [attribute setOptional:YES];
    return attribute;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, NSUInteger max,
                                               BOOL ordered) {
    NSRelationshipDescription *result = [[[NSRelationshipDescription alloc] init] autorelease];
    [result setName:name];
    [result setDestinationEntity:destination];
    [result setMaxCount:max];
    [result setOptional:YES];
    [result setOrdered:ordered];
    return result;
}

static void inverse(NSRelationshipDescription *a, NSRelationshipDescription *b) {
    [a setInverseRelationship:b];
    [b setInverseRelationship:a];
}

// Folder.items (ordered) - Item.folder; Folder.tags (ordered) - Tag.folders; Folder.marks (ordered, no inverse).
static NSManagedObjectModel *model(BOOL ordered) {
    NSEntityDescription *folder = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *tag = [[[NSEntityDescription alloc] init] autorelease];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"Folder"];
    [item setName:@"Item"];
    [tag setName:@"Tag"];
    NSRelationshipDescription *items = relationship(@"items", item, 0, ordered);
    NSRelationshipDescription *owner = relationship(@"folder", folder, 1, NO);
    NSRelationshipDescription *tags = relationship(@"tags", tag, 0, ordered);
    NSRelationshipDescription *folders = relationship(@"folders", folder, 0, NO);
    inverse(items, owner);
    inverse(tags, folders);
    [folder setProperties:[NSArray arrayWithObjects:string(@"name"), items, tags,
                           relationship(@"marks", item, 0, ordered), nil]];
    [item setProperties:[NSArray arrayWithObjects:string(@"name"), owner, nil]];
    [tag setProperties:[NSArray arrayWithObjects:string(@"name"), folders, nil]];
    NSManagedObjectModel *result = [[[NSManagedObjectModel alloc] init] autorelease];
    [result setEntities:[NSArray arrayWithObjects:folder, item, tag, nil]];
    return result;
}

static NSManagedObjectContext *openStore(NSString *path, NSString *type, BOOL ordered) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model(ordered)] autorelease];
    NSDictionary *options = [NSDictionary dictionaryWithObjectsAndKeys:@YES, NSMigratePersistentStoresAutomaticallyOption,
                             @YES, NSInferMappingModelAutomaticallyOption, nil];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:type configuration:nil URL:path ? [NSURL fileURLWithPath:path] : nil
                                         options:options error:&error]) {
        printf("open %s: %ld\n", [type UTF8String], (long)[error code]);
        return nil;
    }
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

static id insert(NSManagedObjectContext *context, NSString *entity, NSString *name) {
    NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:context];
    [object setValue:name forKey:@"name"];
    return object;
}

static NSString *names(id objects) {
    NSMutableString *result = [NSMutableString string];
    for (NSManagedObject *object in objects)
        [result appendString:[object valueForKey:@"name"]];
    return result;
}

static id folderNamed(NSManagedObjectContext *context, NSString *name) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Folder"];
    [request setPredicate:[NSPredicate predicateWithFormat:@"name == %@", name]];
    return [[context executeFetchRequest:request error:NULL] firstObject];
}

static NSString *rows(NSString *path, NSString *sql) {
    sqlite3 *database = NULL;
    sqlite3_stmt *statement = NULL;
    NSMutableString *result = [NSMutableString string];
    sqlite3_open([path fileSystemRepresentation], &database);
    if (sqlite3_prepare_v2(database, [sql UTF8String], -1, &statement, NULL) != SQLITE_OK)
        [result appendFormat:@"%s", sqlite3_errmsg(database)];
    else
        while (sqlite3_step(statement) == SQLITE_ROW) {
            for (int i = 0; i < sqlite3_column_count(statement); i++)
                [result appendFormat:@"%s%s", i ? ":" : "", sqlite3_column_type(statement, i) == SQLITE_NULL ? "-"
                                     : (const char *)sqlite3_column_text(statement, i)];
            [result appendString:@" "];
        }
    sqlite3_finalize(statement);
    sqlite3_close(database);
    return result;
}

#define RAISES(...) do { BOOL raised = NO; @try { __VA_ARGS__; } @catch (NSException *e) { \
    raised = [[e name] isEqual:NSInvalidArgumentException]; } CHECK(raised && #__VA_ARGS__); } while (0)

@interface Observer : NSObject {
@public
    NSMutableString *log;
}
@end
@implementation Observer
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    NSInteger kind = [[change objectForKey:NSKeyValueChangeKindKey] integerValue];
    NSIndexSet *indexes = [change objectForKey:NSKeyValueChangeIndexesKey];
    [log appendFormat:@"%ld", (long)kind];
    for (NSUInteger i = [indexes firstIndex]; indexes && i != NSNotFound; i = [indexes indexGreaterThanIndex:i])
        [log appendFormat:@"@%lu", (unsigned long)i];
    id old = [change objectForKey:NSKeyValueChangeOldKey], new = [change objectForKey:NSKeyValueChangeNewKey];
    [log appendFormat:@"[%@>%@]", names(old), names(new)];
}
@end

static void checkValues(NSManagedObjectContext *context) {
    Folder *folder = insert(context, @"Folder", @"F");
    id value = [folder valueForKey:@"items"];
    CHECK([value isKindOfClass:[NSMutableOrderedSet class]] && ![value isKindOfClass:[NSSet class]] && [value count] == 0);
    CHECK([[folder primitiveValueForKey:@"items"] isKindOfClass:[NSOrderedSet class]]);
    CHECK([[folder mutableOrderedSetValueForKey:@"items"] isKindOfClass:[NSMutableOrderedSet class]]);
    RAISES([folder mutableSetValueForKey:@"items"]);
    RAISES([folder mutableArrayValueForKey:@"items"]);
    NSManagedObject *tag = insert(context, @"Tag", @"t");
    CHECK([[tag valueForKey:@"folders"] isKindOfClass:[NSSet class]]);
    RAISES([tag mutableOrderedSetValueForKey:@"folders"]);
    NSManagedObject *a = insert(context, @"Item", @"a"), *b = insert(context, @"Item", @"b"),
                    *c = insert(context, @"Item", @"c"), *d = insert(context, @"Item", @"d");

    Observer *observer = [[[Observer alloc] init] autorelease];
    observer->log = [NSMutableString string];
    [folder addObserver:observer forKeyPath:@"items" options:NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld context:NULL];
#define AFTER(order, seen, ...) do { [observer->log setString:@""]; __VA_ARGS__; \
    CHECK([names([folder valueForKey:@"items"]) isEqual:order] && #__VA_ARGS__); \
    if (seen && ![observer->log isEqual:seen]) { printf("FAIL line %d: %s\n", __LINE__, [observer->log UTF8String]); failures++; } } while (0)
    AFTER(@"a", @"2@0[>a]", [folder addItemsObject:a]);
    CHECK([names(value) isEqual:@"a"]); // the value given out before is a view
    AFTER(@"ab", @"2@1[>b]", [folder addItemsObject:b]);
    AFTER(@"ab", (NSString *)nil, [folder addItemsObject:a]);
    AFTER(@"acb", @"2@1[>c]", [folder insertObject:c inItemsAtIndex:1]);
    AFTER(@"cb", @"3@0[a>]", [folder removeObjectFromItemsAtIndex:0]);
    AFTER(@"db", @"4@0[c>d]", [folder replaceObjectInItemsAtIndex:0 withObject:d]);
    AFTER(@"b", @"3@0[d>]", [folder removeItemsAtIndexes:[NSIndexSet indexSetWithIndex:0]]);
    AFTER(@"bcd", @"2@1@2[>cd]", [folder addItems:[NSOrderedSet orderedSetWithObjects:c, d, nil]]);
    AFTER(@"bcda", @"2@3[>a]", [folder addItems:[NSSet setWithObject:a]]);
    AFTER(@"bda", @"3@1[c>]", [folder removeItemsObject:c]);
    AFTER(@"d", @"3@0@2[ba>]", [folder removeItems:[NSSet setWithObjects:b, a, nil]]);

    NSMutableOrderedSet *view = [folder mutableOrderedSetValueForKey:@"items"];
    AFTER(@"ad", @"2@0[>a]", [view insertObject:a atIndex:0]);
    AFTER(@"ad", (NSString *)nil, [view insertObject:a atIndex:1]);
    AFTER(@"adb", @"2@2[>b]", [view addObject:b]);
    AFTER(@"dab", (NSString *)nil, [view exchangeObjectAtIndex:0 withObjectAtIndex:1]);
    AFTER(@"abd", (NSString *)nil, [view moveObjectsAtIndexes:[NSIndexSet indexSetWithIndex:0] toIndex:2]);
    AFTER(@"ad", @"3@1[b>]", [view removeObjectAtIndex:1]);
    AFTER(@"adc", (NSString *)nil, [(NSMutableOrderedSet *)value addObject:c]);

    AFTER(@"abc", @"1[adc>abc]", [folder setValue:[NSOrderedSet orderedSetWithObjects:a, b, c, nil] forKey:@"items"]);
    AFTER(@"cab", @"1[abc>cab]", [folder setValue:[NSOrderedSet orderedSetWithObjects:c, a, b, nil] forKey:@"items"]);
    CHECK([b valueForKey:@"folder"] == folder && [d valueForKey:@"folder"] == nil);
    RAISES([folder setValue:[NSSet setWithObject:d] forKey:@"items"]);
    RAISES([folder setValue:[NSArray arrayWithObject:d] forKey:@"items"]);
    AFTER(@"", @"1[cab>]", [folder setValue:nil forKey:@"items"]);

    // through the inverse an object comes at the end; setting its owner again leaves it where it is
    [c setValue:folder forKey:@"folder"];
    [a setValue:folder forKey:@"folder"];
    [b setValue:folder forKey:@"folder"];
    AFTER(@"cab", (NSString *)nil, [c setValue:folder forKey:@"folder"]);
    Folder *other = insert(context, @"Folder", @"G");
    [other addItemsObject:d];
    AFTER(@"cb", @"3@1[a>]", [a setValue:other forKey:@"folder"]);
    AFTER(@"b", @"3@0[c>]", [other addItemsObject:c]);
    CHECK([names([other valueForKey:@"items"]) isEqual:@"dac"]);
    [folder removeObserver:observer forKeyPath:@"items"];

    // predicates over an ordered relationship
    [context processPendingChanges];
    CHECK([[NSPredicate predicateWithFormat:@"items.@count == 3 AND ANY items.name == 'a'"] evaluateWithObject:other]);
}

static void checkStore(NSString *directory) {
    NSString *path = [directory stringByAppendingPathComponent:@"ordered.sqlite"];
    NSManagedObjectContext *context = openStore(path, NSSQLiteStoreType, YES);
    Folder *folder = insert(context, @"Folder", @"F");
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    for (NSString *name in [NSArray arrayWithObjects:@"a", @"b", @"c", @"d", @"e", nil])
        [items setObject:insert(context, @"Item", name) forKey:name];
    for (NSString *name in [NSArray arrayWithObjects:@"b", @"a", @"d", nil])
        [folder addItemsObject:[items objectForKey:name]];
    for (NSString *name in [NSArray arrayWithObjects:@"y", @"x", @"z", nil])
        [[folder mutableOrderedSetValueForKey:@"tags"] addObject:insert(context, @"Tag", name)];
    [[folder mutableOrderedSetValueForKey:@"marks"] addObject:[items objectForKey:@"d"]];
    [[folder mutableOrderedSetValueForKey:@"marks"] addObject:[items objectForKey:@"a"]];
    CHECK([context save:NULL]);
    NSString *keys = @"SELECT ZNAME, Z_FOK_FOLDER FROM ZITEM WHERE ZFOLDER IS NOT NULL ORDER BY Z_FOK_FOLDER";
    CHECK([rows(path, keys) isEqual:@"b:2048 a:3072 d:4096 "]);
    CHECK([rows(path, @"SELECT ZNAME FROM Z_1TAGS JOIN ZTAG ON ZTAG.Z_PK = Z_3TAGS ORDER BY Z_FOK_3TAGS") isEqual:@"y x z "]);
    CHECK([rows(path, @"SELECT ZNAME FROM ZITEM WHERE Z1MARKS IS NOT NULL ORDER BY Z_FOK_1MARKS") isEqual:@"d a "]);
    CHECK([names([folder committedValuesForKeys:[NSArray arrayWithObject:@"items"]][@"items"]) isEqual:@"bad"]);

    // a reorder is a change of the folder alone
    [[folder mutableOrderedSetValueForKey:@"items"] exchangeObjectAtIndex:0 withObjectAtIndex:1];
    CHECK([context hasChanges] && [[context updatedObjects] count] == 1);
    CHECK([names([[folder changedValues] objectForKey:@"items"]) isEqual:@"abd"]);
    CHECK([names([[folder committedValuesForKeys:[NSArray arrayWithObject:@"items"]] objectForKey:@"items"]) isEqual:@"bad"]);
    CHECK([context save:NULL]);
    CHECK([rows(path, keys) isEqual:@"a:3072 b:3584 d:4096 "]);
    [folder insertObject:[items objectForKey:@"c"] inItemsAtIndex:0];
    [folder addItemsObject:[items objectForKey:@"e"]];
    CHECK([context save:NULL]);
    CHECK([rows(path, keys) isEqual:@"c:2048 a:3072 b:3584 d:4096 e:5120 "]);
    [folder removeObjectFromItemsAtIndex:1];
    CHECK([context save:NULL]);
    CHECK([rows(path, @"SELECT ZFOLDER, Z_FOK_FOLDER FROM ZITEM WHERE ZNAME = 'a'") isEqual:@"-:- "]);
    // insertions at one place until there is no key between two
    NSMutableString *expected = [NSMutableString stringWithString:@"c"];
    for (int i = 0; i < 16; i++) {
        NSString *name = [NSString stringWithFormat:@"%c", 'A' + i];
        [folder insertObject:insert(context, @"Item", name) inItemsAtIndex:1];
        [expected insertString:name atIndex:1];
        CHECK([context save:NULL]);
    }
    [expected appendString:@"bde"];
    NSManagedObjectContext *again = openStore(path, NSSQLiteStoreType, YES);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Folder"];
    [request setRelationshipKeyPathsForPrefetching:[NSArray arrayWithObject:@"items"]];
    Folder *read = [[again executeFetchRequest:request error:NULL] lastObject];
    CHECK([[read valueForKey:@"items"] isKindOfClass:[NSOrderedSet class]]);
    CHECK([names([read valueForKey:@"items"]) isEqual:expected]);
    CHECK([names([read valueForKey:@"tags"]) isEqual:@"yxz"] && [names([read valueForKey:@"marks"]) isEqual:@"da"]);
    [again refreshObject:read mergeChanges:NO];
    CHECK([names([read valueForKey:@"items"]) isEqual:expected]);

    [again setUndoManager:[[[NSUndoManager alloc] init] autorelease]];
    NSString *tags = names([read valueForKey:@"tags"]);
    [again processPendingChanges];
    [[read mutableOrderedSetValueForKey:@"tags"] exchangeObjectAtIndex:0 withObjectAtIndex:2];
    [again processPendingChanges];
    CHECK([names([read valueForKey:@"tags"]) isEqual:@"zxy"]);
    [again undo];
    CHECK([names([read valueForKey:@"tags"]) isEqual:tags]);
    [again redo];
    CHECK([names([read valueForKey:@"tags"]) isEqual:@"zxy"]);
    [again rollback];
    CHECK([names([read valueForKey:@"tags"]) isEqual:tags]);
    [again deleteObject:[[read valueForKey:@"items"] objectAtIndex:0]];
    [again processPendingChanges];
    CHECK([names([read valueForKey:@"items"]) isEqual:[expected substringFromIndex:1]]);
    [again undo];
    CHECK([names([read valueForKey:@"items"]) isEqual:expected]);
    [again redo];
    CHECK([names([read valueForKey:@"items"]) isEqual:[expected substringFromIndex:1]]);
    CHECK([again save:NULL]);
    CHECK([names([folderNamed(openStore(path, NSSQLiteStoreType, YES), @"F") valueForKey:@"items"]) isEqual:[expected substringFromIndex:1]]);

    // to unordered and back: the members stay; their order is that of the numbers the save gave them
    @autoreleasepool {
        id unordered = folderNamed(openStore(path, NSSQLiteStoreType, NO), @"F");
        CHECK([[unordered valueForKey:@"items"] isKindOfClass:[NSSet class]] && [[unordered valueForKey:@"tags"] count] == 3);
    }
    id back = folderNamed(openStore(path, NSSQLiteStoreType, YES), @"F");
    CHECK([[back valueForKey:@"items"] count] == [expected length] - 1 && [[back valueForKey:@"marks"] count] == 2);
}

// (Darling has no binary store.)
static void checkOtherStores(NSString *directory) {
    for (NSString *type in [NSArray arrayWithObjects:NSInMemoryStoreType, NSXMLStoreType, nil]) {
        NSString *path = [type isEqual:NSInMemoryStoreType] ? nil : [directory stringByAppendingPathComponent:type];
        NSManagedObjectContext *context = openStore(path, type, YES);
        Folder *folder = insert(context, @"Folder", @"F");
        for (NSString *name in [NSArray arrayWithObjects:@"c", @"a", @"d", @"b", nil])
            [folder addItemsObject:insert(context, @"Item", name)];
        CHECK([context save:NULL]);
        [[folder mutableOrderedSetValueForKey:@"items"] exchangeObjectAtIndex:0 withObjectAtIndex:3];
        CHECK([context save:NULL]);
        if (path)
            context = openStore(path, type, YES);
        else
            [context reset];
        id value = [folderNamed(context, @"F") valueForKey:@"items"];
        CHECK([value isKindOfClass:[NSOrderedSet class]] && [names(value) isEqual:@"badc"]);
    }
}

// Validation, delete rules, fetches and copies of the model.
static void checkRules(NSString *directory) {
    NSManagedObjectModel *source = model(YES);
    NSRelationshipDescription *items = [[[source entitiesByName] objectForKey:@"Folder"] relationshipsByName][@"items"];
    CHECK([[[items copy] autorelease] isOrdered]);
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:source];
    NSManagedObjectModel *unarchived = [NSKeyedUnarchiver unarchiveObjectWithData:archive];
    CHECK([[[[unarchived entitiesByName] objectForKey:@"Folder"] relationshipsByName][@"items"] isOrdered]);
    CHECK(![[[[unarchived entitiesByName] objectForKey:@"Item"] relationshipsByName][@"folder"] isOrdered]);
    CHECK(![[[[model(NO) entitiesByName] objectForKey:@"Folder"] versionHash]
            isEqual:[[[source entitiesByName] objectForKey:@"Folder"] versionHash]]);

    [items setMinCount:2];
    [items setMaxCount:2];
    [items setDeleteRule:NSCascadeDeleteRule];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:source] autorelease];
    NSString *path = [directory stringByAppendingPathComponent:@"rules.sqlite"];
    CHECK([coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path]
                                          options:nil error:NULL] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    Folder *folder = insert(context, @"Folder", @"F");
    NSError *error = nil;
    [folder addItemsObject:insert(context, @"Item", @"c")];
    CHECK(![context save:&error] && [error code] == NSValidationRelationshipLacksMinimumCountError);
    for (NSString *name in [NSArray arrayWithObjects:@"a", @"b", nil])
        [folder addItemsObject:insert(context, @"Item", name)];
    error = nil;
    CHECK(![context save:&error] && [error code] == NSValidationRelationshipExceedsMaximumCountError);
    [folder removeObjectFromItemsAtIndex:2];
    CHECK([context save:NULL]);

    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    [request setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES]]];
    [request setFetchBatchSize:1];
    CHECK([names([context executeFetchRequest:request error:NULL]) isEqual:@"abc"]);
    [request setFetchBatchSize:0];
    [request setResultType:NSDictionaryResultType];
    [request setPropertiesToFetch:[NSArray arrayWithObject:@"name"]];
    NSArray *results = [context executeFetchRequest:request error:NULL];
    CHECK([results count] == 3 && [[[results firstObject] objectForKey:@"name"] isEqual:@"a"]);

    [context deleteObject:folder];
    CHECK([context save:NULL]);
    CHECK([rows(path, @"SELECT ZNAME FROM ZITEM") isEqual:@"b "]);
}

// "make <store>" writes a store, "show <store>" prints the order it reads and then changes it, for another system.
static int exchange(const char *mode, NSString *path) {
    NSManagedObjectContext *context = openStore(path, NSSQLiteStoreType, YES);
    if (strcmp(mode, "make") == 0) {
        Folder *folder = insert(context, @"Folder", @"F");
        for (NSString *name in [NSArray arrayWithObjects:@"c", @"a", @"e", @"b", @"d", nil])
            [folder addItemsObject:insert(context, @"Item", name)];
        for (NSString *name in [NSArray arrayWithObjects:@"z", @"x", @"y", nil])
            [[folder mutableOrderedSetValueForKey:@"tags"] addObject:insert(context, @"Tag", name)];
        for (id item in [[[folder valueForKey:@"items"] array] reverseObjectEnumerator])
            [[folder mutableOrderedSetValueForKey:@"marks"] addObject:item];
        CHECK([context save:NULL]);
        [[folder mutableOrderedSetValueForKey:@"items"] exchangeObjectAtIndex:0 withObjectAtIndex:4];
        [[folder mutableOrderedSetValueForKey:@"tags"] exchangeObjectAtIndex:0 withObjectAtIndex:1];
        CHECK([context save:NULL]);
    }
    Folder *folder = folderNamed(context, @"F");
    printf("items %s tags %s marks %s\n", [names([folder valueForKey:@"items"]) UTF8String],
           [names([folder valueForKey:@"tags"]) UTF8String], [names([folder valueForKey:@"marks"]) UTF8String]);
    if (strcmp(mode, "show") == 0) {
        [[folder mutableOrderedSetValueForKey:@"items"] exchangeObjectAtIndex:1 withObjectAtIndex:2];
        CHECK([context save:NULL]);
        printf("now %s\n", [names([folder valueForKey:@"items"]) UTF8String]);
    }
    return failures != 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 2)
            return exchange(argv[1], [NSString stringWithUTF8String:argv[2]]);
        NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"coredata-ordered-%d", (int)getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        checkValues(openStore(nil, NSInMemoryStoreType, YES));
        checkStore(directory);
        checkOtherStores(directory);
        checkRules(directory);
        [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
