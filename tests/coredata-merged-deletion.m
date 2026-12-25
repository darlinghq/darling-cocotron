// CFLAGS: -framework Foundation -framework CoreData
// A deletion that another context saved and this one merged is not written again, so the next save goes through;
// a deletion of this context's own still conflicts with what another saved. Public API only; "OPEN" lines are
// behaviour the documentation leaves open.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSManagedObjectModel *model(void) {
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName: @"name"];
    [name setAttributeType: NSStringAttributeType];
    NSEntityDescription *note = [[[NSEntityDescription alloc] init] autorelease];
    [note setName: @"Note"];
    [note setProperties: @[name]];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities: @[note]];
    return m;
}

static NSPersistentStoreCoordinator *coordinatorFor(NSString *type, NSURL *url) {
    NSPersistentStoreCoordinator *made = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model()] autorelease];
    CHECK([made addPersistentStoreWithType: type configuration: nil URL: url options: nil error: NULL] != nil);
    return made;
}

static NSManagedObjectContext *contextOn(NSPersistentStoreCoordinator *coordinator) {
    NSManagedObjectContext *made = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [made setPersistentStoreCoordinator: coordinator];
    return made;
}

static NSManagedObject *insert(NSManagedObjectContext *context, NSString *name) {
    NSManagedObject *note = [NSEntityDescription insertNewObjectForEntityForName: @"Note" inManagedObjectContext: context];
    [note setValue: name forKey: @"name"];
    return note;
}

static BOOL save(NSManagedObjectContext *context, const char *what) {
    NSError *error = nil;
    BOOL saved = [context save: &error];
    if (!saved && what != NULL)
        printf("%s: %s\n", what, [[error description] UTF8String]);
    return saved;
}

// saves a context and merges what it saved into another
static void saveAndMerge(NSManagedObjectContext *from, NSManagedObjectContext *into) {
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextDidSaveNotification
        object: from queue: nil usingBlock: ^(NSNotification *note) { [into mergeChangesFromContextDidSaveNotification: note]; }];
    CHECK(save(from, "the other context's save"));
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
}

static NSArray *storedNames(NSPersistentStoreCoordinator *coordinator, NSString *type, NSURL *url) {
    // the XML and SQLite files are read again; what is in memory is only in the coordinator
    NSManagedObjectContext *reader = contextOn([type isEqual: NSInMemoryStoreType] ? coordinator : coordinatorFor(type, url));
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Note"];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
    return [[reader executeFetchRequest: request error: NULL] valueForKey: @"name"];
}

static void run(NSString *type) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-merged-deletion-%d-%@", getpid(), type]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(type, url);
    NSManagedObjectContext *first = contextOn(coordinator), *second = contextOn(coordinator);
    NSManagedObject *gone = insert(first, @"gone"), *kept = insert(first, @"kept");
    CHECK(save(first, "setup"));
    NSManagedObject *theirs = [second objectWithID: [gone objectID]], *other = [second objectWithID: [kept objectID]];
    CHECK([[theirs valueForKey: @"name"] isEqual: @"gone"]);
    [second setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
    // a change of its own to the object, to be undone after the merge
    [theirs setValue: @"mine" forKey: @"name"];
    [second processPendingChanges];

    [first deleteObject: gone];
    saveAndMerge(first, second);
    printf("OPEN %s after the merge: deletedObjects %lu, updatedObjects %lu, hasChanges %d, isDeleted %d\n", [type UTF8String],
           (unsigned long) [[second deletedObjects] count], (unsigned long) [[second updatedObjects] count],
           [second hasChanges], [theirs isDeleted]);
    [second undo];
    [second processPendingChanges];
    printf("OPEN %s after an undo: isDeleted %d, hasChanges %d\n", [type UTF8String], [theirs isDeleted], [second hasChanges]);
    [other setValue: @"changed" forKey: @"name"];
    CHECK(save(second, "save after a merged deletion"));
    CHECK([storedNames(coordinator, type, url) isEqual: @[@"changed"]]);

    // a deletion of its own of what another context changed is a conflict
    NSManagedObject *both = insert(first, @"both");
    CHECK(save(first, "insert"));
    NSManagedObject *seen = [second objectWithID: [both objectID]];
    CHECK([[seen valueForKey: @"name"] isEqual: @"both"]);
    [second deleteObject: seen];
    [both setValue: @"theirs" forKey: @"name"];
    CHECK(save(first, "their change"));
    BOOL saved = save(second, NULL);
    printf("OPEN %s delete of a changed object saves: %d\n", [type UTF8String], saved);
    if ([type isEqual: NSSQLiteStoreType])
        CHECK(!saved);
    [second rollback];

    // and of what another context deleted and saved, merged or not
    NSManagedObject *twice = insert(first, @"twice");
    CHECK(save(first, "insert"));
    NSManagedObject *again = [second objectWithID: [twice objectID]];
    CHECK([[again valueForKey: @"name"] isEqual: @"twice"]);
    [second deleteObject: again];
    [first deleteObject: twice];
    saveAndMerge(first, second);
    printf("OPEN %s delete of a deleted object saves: %d\n", [type UTF8String], save(second, NULL));
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

int main(void) {
    @autoreleasepool {
        alarm(30);
        run(NSSQLiteStoreType);
        run(NSXMLStoreType);
        run(NSInMemoryStoreType);
    }
    printf(failures == 0 ? "PASS\n" : "FAIL\n");
    return failures != 0;
}
