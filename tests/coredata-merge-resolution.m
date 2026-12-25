// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// What a resolved merge conflict leaves behind, in the store and in the saving context.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

// to lock the store's file from outside
extern int sqlite3_open(const char *path, void **database);
extern int sqlite3_exec(void *database, const char *sql, void *callback, void *context, char **message);
extern int sqlite3_close(void *database);

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        printf("FAIL line %d: %s\n", __LINE__, #condition); \
        failures++; \
    } \
} while (0)

// macOS 26.7.3 leaves some of these to disagree; Darling keeps the two sides of a relationship consistent.
static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"];
}

static NSString *text(id value) {
    return value ? [value description] : @"(nil)";
}

static NSPersistentStoreCoordinator *coordinator;
static NSURL *storeURL;

static NSAttributeDescription *string(NSString *name) {
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName:name];
    [attribute setAttributeType:NSStringAttributeType];
    [attribute setOptional:YES];
    return attribute;
}

static void openStore(int number) {
    NSEntityDescription *folder = [[[NSEntityDescription alloc] init] autorelease];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"NSManagedObject"];
    NSEntityDescription *note = [[[NSEntityDescription alloc] init] autorelease];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"NSManagedObject"];
    NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *owner = [[[NSRelationshipDescription alloc] init] autorelease];
    [items setName:@"items"];
    [items setDestinationEntity:note];
    [items setInverseRelationship:owner];
    [items setDeleteRule:NSNullifyDeleteRule];
    [items setOptional:YES];
    [owner setName:@"owner"];
    [owner setDestinationEntity:folder];
    [owner setInverseRelationship:items];
    [owner setMaxCount:1];
    [owner setOptional:YES];
    NSRelationshipDescription *links = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *linked = [[[NSRelationshipDescription alloc] init] autorelease];
    [links setName:@"links"];
    [links setDestinationEntity:note];
    [links setInverseRelationship:linked];
    [links setDeleteRule:NSNullifyDeleteRule];
    [links setOptional:YES];
    [linked setName:@"linked"];
    [linked setDestinationEntity:folder];
    [linked setInverseRelationship:links];
    [linked setDeleteRule:NSNullifyDeleteRule];
    [linked setOptional:YES];
    NSRelationshipDescription *main = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *mainOf = [[[NSRelationshipDescription alloc] init] autorelease];
    [main setName:@"main"];
    [main setDestinationEntity:note];
    [main setInverseRelationship:mainOf];
    [main setMaxCount:1];
    [main setOptional:YES];
    [mainOf setName:@"mainOf"];
    [mainOf setDestinationEntity:folder];
    [mainOf setInverseRelationship:main];
    [mainOf setMaxCount:1];
    [mainOf setOptional:YES];
    [folder setProperties:[NSArray arrayWithObjects:string(@"name"), items, links, main, nil]];
    [note setProperties:[NSArray arrayWithObjects:string(@"name"), string(@"note"), owner, linked, mainOf, nil]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObjects:folder, note, nil]];
    storeURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"coredata-mr-%d-%d.sqlite", (int)getpid(), number]]];
    [[NSFileManager defaultManager] removeItemAtURL:storeURL error:NULL];
    coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
    CHECK([coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:storeURL options:nil error:NULL] != nil);
}

static NSManagedObjectContext *contextWith(NSMergePolicyType type) {
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    [context setMergePolicy:[[[NSMergePolicy alloc] initWithMergeType:type] autorelease]];
    return context;
}

static NSManagedObject *insert(NSManagedObjectContext *context, NSString *entity, NSString *name) {
    NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:context];
    [object setValue:name forKey:@"name"];
    return object;
}

static NSManagedObject *seenBy(NSManagedObjectContext *context, NSManagedObject *object) {
    NSManagedObject *found = [context objectWithID:[object objectID]];
    [found valueForKey:@"name"];
    return found;
}

// The saving context's undo manager does not get what the other context changed.
static void undoAfterResolution(void) {
    openStore(1);
    NSManagedObjectContext *mine = contextWith(NSMergeByPropertyObjectTrumpMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
    NSManagedObject *made = insert(theirs, @"Note", @"name0");
    CHECK([theirs save:NULL]);
    NSManagedObject *note = seenBy(mine, made);
    [mine setUndoManager:[[[NSUndoManager alloc] init] autorelease]];
    [note setValue:@"mine" forKey:@"name"];
    [mine processPendingChanges];
    [made setValue:@"theirs" forKey:@"note"];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    [mine undo];
    [mine processPendingChanges];
    CHECK([[note valueForKey:@"name"] isEqual:@"name0"]);
    printf("OPEN after the undo: note %s\n", [text([note valueForKey:@"note"]) UTF8String]);
    if (onDarling())
        CHECK([[note valueForKey:@"note"] isEqual:@"theirs"]);
}

// A property of the object as a new context reads it, @"gone" without a row.
static id stored(NSManagedObject *object, NSString *key) {
    NSManagedObjectContext *reader = contextWith(NSErrorMergePolicyType);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:[[object entity] name]];
    for (NSManagedObject *found in [reader executeFetchRequest:request error:NULL])
        if ([[found objectID] isEqual:[object objectID]])
            return [found valueForKeyPath:key];
    return @"gone";
}

static NSUInteger storedCount(NSManagedObject *folder) {
    id items = stored(folder, @"items");
    return [items isKindOfClass:[NSSet class]] ? [items count] : 0;
}

static NSManagedObject *x, *z, *w, *child;

static void makeFamily(int number) {
    openStore(number);
    NSManagedObjectContext *context = contextWith(NSErrorMergePolicyType);
    x = insert(context, @"Folder", @"x");
    z = insert(context, @"Folder", @"z");
    w = insert(context, @"Folder", @"w");
    child = insert(context, @"Note", @"child");
    [child setValue:x forKey:@"owner"];
    CHECK([context save:NULL]);
}

// Both contexts move the child; both sides of the relationship agree afterwards, in the store and here.
static void movedOnBothSides(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    for (int i = 0; i < 4; i++) {
        makeFamily(10 + i);
        NSManagedObjectContext *mine = contextWith(types[i]), *theirs = contextWith(NSErrorMergePolicyType);
        NSManagedObject *myChild = seenBy(mine, child), *myZ = seenBy(mine, z);
        [myChild setValue:myZ forKey:@"owner"];
        [seenBy(theirs, child) setValue:seenBy(theirs, w) forKey:@"owner"];
        CHECK([theirs save:NULL]);
        CHECK([mine save:NULL]);
        BOOL kept = types[i] == NSMergeByPropertyObjectTrumpMergePolicyType || types[i] == NSOverwriteMergePolicyType;
        NSManagedObject *owner = kept ? z : w;
        CHECK([stored(child, @"owner.name") isEqual:[owner valueForKey:@"name"]]);
        CHECK([[myChild valueForKeyPath:@"owner.name"] isEqual:[owner valueForKey:@"name"]]);
        for (NSManagedObject *folder in [NSArray arrayWithObjects:x, z, w, nil]) {
            NSUInteger expected = folder == owner ? 1 : 0;
            NSUInteger inStore = storedCount(folder), here = [[seenBy(mine, folder) valueForKey:@"items"] count];
            printf("OPEN moved on both sides, policy %d, folder %s: stored %lu, here %lu\n", (int)types[i],
                   [[folder valueForKey:@"name"] UTF8String], (unsigned long)inStore, (unsigned long)here);
            if (onDarling())
                CHECK(inStore == expected && here == expected);
        }
        CHECK([mine save:NULL]);
    }
}

// A deletion meets a change: rollback gives the child its folder back, another policy takes it from a newer child.
static void deletedAgainstChange(void) {
    makeFamily(20);
    NSManagedObjectContext *mine = contextWith(NSRollbackMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
    NSManagedObject *myChild = seenBy(mine, child);
    [mine deleteObject:seenBy(mine, x)];
    [seenBy(theirs, x) setValue:@"renamed" forKey:@"name"];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    printf("OPEN deletion rolled back: child's folder stored %s, here %s\n", [text(stored(child, @"owner.name")) UTF8String],
           [text([myChild valueForKeyPath:@"owner.name"]) UTF8String]);
    if (onDarling()) {
        CHECK([stored(child, @"owner.name") isEqual:@"renamed"]);
        CHECK([[myChild valueForKeyPath:@"owner.name"] isEqual:@"renamed"]);
    }

    makeFamily(21);
    mine = contextWith(NSMergeByPropertyObjectTrumpMergePolicyType), theirs = contextWith(NSErrorMergePolicyType);
    [mine deleteObject:seenBy(mine, x)];
    NSManagedObject *second = insert(theirs, @"Note", @"second");
    [second setValue:seenBy(theirs, x) forKey:@"owner"];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    CHECK([stored(x, @"name") isEqual:@"gone"]);
    CHECK(stored(second, @"owner") == nil);
}

// The overwrite policy writes the child's values back, but not its folder, which was deleted elsewhere.
static void referenceToDeleted(void) {
    makeFamily(30);
    NSManagedObjectContext *mine = contextWith(NSOverwriteMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
    NSManagedObject *myChild = seenBy(mine, child);
    [myChild setValue:@"renamed" forKey:@"name"];
    [theirs deleteObject:seenBy(theirs, x)];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    CHECK([stored(child, @"name") isEqual:@"renamed"]);
    printf("OPEN folder deleted elsewhere: child's folder stored %s, here %s\n", stored(child, @"owner") ? "kept" : "none",
           [myChild valueForKey:@"owner"] ? "kept" : "none");
    if (onDarling()) {
        CHECK(stored(child, @"owner") == nil);
        CHECK([myChild valueForKey:@"owner"] == nil);
    }
    [myChild setValue:@"again" forKey:@"name"];
    CHECK([mine save:NULL]);
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        void (*parts[])(void) = {undoAfterResolution, movedOnBothSides, deletedAgainstChange, referenceToDeleted};
        for (size_t i = 0; i < sizeof(parts) / sizeof(*parts); i++) {
            @try {
                parts[i]();
            } @catch (NSException *exception) {
                printf("FAIL part %zu: raised %s, %s\n", i, [[exception name] UTF8String], [[exception reason] UTF8String]);
                failures++;
            }
        }
        puts(failures == 0 ? "PASS_COREDATA_MERGE_RESOLUTION" : "FAIL");
    }
    return failures != 0;
}
