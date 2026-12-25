// CFLAGS: -framework Foundation -framework CoreData
// A deletion whose row is gone already succeeds, so a merged deletion does not stop the next save; an update of such
// a row, and a deletion of what another context changed, are refused. Public API only; "OPEN" lines are
// behaviour the documentation leaves open.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// Guards what macOS does otherwise: it drops a context's own change where Darling keeps it on purpose, keeps the
// abandoned changes of a failed save, and so on.
static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
}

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
    CHECK(save(second, "delete of a deleted object"));
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// takes back the merged deletion of the object in one of the ways a context offers, then changes it: there is no row
// for the change to go into
static void takeBack(NSString *way, NSString *type) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-taken-back-%d-%@-%@", getpid(), way, type]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(type, url);
    NSManagedObjectContext *first = contextOn(coordinator), *second = contextOn(coordinator);
    NSManagedObject *gone = insert(first, @"gone");
    CHECK(save(first, "setup"));
    NSManagedObject *theirs = [second objectWithID: [gone objectID]];
    CHECK([[theirs valueForKey: @"name"] isEqual: @"gone"]);
    if ([way isEqual: @"undo"]) {
        // a deletion of its own, refreshed away again, leaves its undo step behind
        [second setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
        [second deleteObject: theirs];
        [second processPendingChanges];
        [second refreshObject: theirs mergeChanges: NO];
        [second processPendingChanges];
    }
    [first deleteObject: gone];
    saveAndMerge(first, second);
    if ([way isEqual: @"rollback"])
        [second rollback];
    else if ([way isEqual: @"refresh"])
        [second refreshObject: theirs mergeChanges: NO];
    else
        [second undo];
    [second processPendingChanges];
    [theirs setValue: @"back" forKey: @"name"];
    BOOL saved = save(second, NULL);
    NSArray *names = storedNames(coordinator, type, url);
    printf("OPEN %s change after %s of a merged deletion saves: %d, stored %lu\n", [type UTF8String], [way UTF8String],
           saved, (unsigned long) [names count]);
    // macOS 26.7.3 saves after the refresh and stores nothing
    if (![way isEqual: @"refresh"])
        CHECK(!saved && [names count] == 0);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// a deletion that a child saves, merged before the parent has stored it; and one the parent stored, merged by the child
static void throughAChild(BOOL childDeletes) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-child-deletion-%d-%d", getpid(), childDeletes]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(NSSQLiteStoreType, url);
    NSManagedObjectContext *parent = contextOn(coordinator), *sibling = contextOn(coordinator);
    NSManagedObjectContext *child = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [child setParentContext: parent];
    NSManagedObject *gone = insert(parent, @"gone"), *kept = insert(parent, @"kept");
    CHECK(save(parent, "setup"));
    NSManagedObject *inChild = [child objectWithID: [gone objectID]];
    CHECK([[inChild valueForKey: @"name"] isEqual: @"gone"]);
    if (childDeletes) {
        NSManagedObject *seen = [sibling objectWithID: [gone objectID]], *other = [sibling objectWithID: [kept objectID]];
        CHECK([[seen valueForKey: @"name"] isEqual: @"gone"]);
        [child deleteObject: inChild];
        saveAndMerge(child, sibling);
        saveAndMerge(parent, sibling);
        [other setValue: @"changed" forKey: @"name"];
        CHECK(save(sibling, "save after the merge of a child's and then its parent's save"));
    } else {
        [parent deleteObject: gone];
        saveAndMerge(parent, child);
        [[child objectWithID: [kept objectID]] setValue: @"changed" forKey: @"name"];
        CHECK(save(child, "child's save after a merged deletion"));
        CHECK(save(parent, "parent's save after its child's"));
    }
    CHECK([storedNames(coordinator, NSSQLiteStoreType, url) isEqual: @[@"changed"]]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// a writer, a main context below it and a worker below that: the worker merges the main context's save, which the
// writer then stores
static void threeLevels(void) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-three-levels-%d", getpid()]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(NSSQLiteStoreType, url);
    NSManagedObjectContext *writer = contextOn(coordinator);
    NSManagedObjectContext *mainContext = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    NSManagedObjectContext *worker = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [mainContext setParentContext: writer];
    [worker setParentContext: mainContext];
    NSManagedObject *gone = insert(writer, @"gone"), *kept = insert(writer, @"kept");
    CHECK(save(writer, "setup"));
    NSManagedObject *inMain = [mainContext objectWithID: [gone objectID]], *inWorker = [worker objectWithID: [gone objectID]];
    CHECK([[inMain valueForKey: @"name"] isEqual: @"gone"]);
    CHECK([[inWorker valueForKey: @"name"] isEqual: @"gone"]);
    [mainContext deleteObject: inMain];
    saveAndMerge(mainContext, worker);
    CHECK(save(writer, "writer's save"));
    [[worker objectWithID: [kept objectID]] setValue: @"changed" forKey: @"name"];
    CHECK(save(worker, "worker's save after a merged deletion"));
    CHECK(save(mainContext, "main's save after its child's"));
    CHECK(save(writer, "writer's save after its children's"));
    CHECK([storedNames(coordinator, NSSQLiteStoreType, url) isEqual: @[@"changed"]]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

static NSManagedObjectModel *familyModel(void) {
    NSManagedObjectModel *m = model();
    NSEntityDescription *note = [[m entitiesByName] objectForKey: @"Note"];
    NSRelationshipDescription *owner = [[[NSRelationshipDescription alloc] init] autorelease],
        *items = [[[NSRelationshipDescription alloc] init] autorelease];
    for (NSRelationshipDescription *r in @[owner, items]) {
        [r setDestinationEntity: note];
        [r setOptional: YES];
        [r setDeleteRule: NSNullifyDeleteRule];
    }
    [owner setName: @"owner"];
    [owner setMaxCount: 1];
    [items setName: @"items"];
    [owner setInverseRelationship: items];
    [items setInverseRelationship: owner];
    [note setProperties: [[note properties] arrayByAddingObjectsFromArray: @[owner, items]]];
    return m;
}

// another context deletes, then undoes and saves again (same ID, new row); this one merged both, and may have
// deleted the object itself before
static void reinserted(NSString *type, BOOL ownDeletion) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-reinserted-%d-%@-%d", getpid(), type, ownDeletion]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: familyModel()] autorelease];
    CHECK([coordinator addPersistentStoreWithType: type configuration: nil URL: url options: nil error: NULL] != nil);
    NSManagedObjectContext *first = contextOn(coordinator), *second = contextOn(coordinator);
    NSManagedObject *gone = insert(first, @"gone"), *child = insert(first, @"child");
    [child setValue: gone forKey: @"owner"];
    CHECK(save(first, "setup"));
    NSManagedObject *theirs = [second objectWithID: [gone objectID]], *theirChild = [second objectWithID: [child objectID]];
    CHECK([[theirs valueForKey: @"items"] count] == 1);
    CHECK([theirChild valueForKey: @"owner"] == theirs);
    if (ownDeletion)
        [second deleteObject: theirs];
    [first setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
    [first deleteObject: gone];
    saveAndMerge(first, second);
    [first undo];
    saveAndMerge(first, second);
    BOOL deleted = [theirs isDeleted];
    // a deletion of its own stays, and deletes the new row
    BOOL back = !ownDeletion;
    [theirChild setValue: @"changed" forKey: @"name"];
    BOOL saved = save(second, "save after a deletion that was undone");
    NSPersistentStoreCoordinator *reading = coordinator;
    if (![type isEqual: NSInMemoryStoreType]) {
        reading = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: familyModel()] autorelease];
        CHECK([reading addPersistentStoreWithType: type configuration: nil URL: url options: nil error: NULL] != nil);
    }
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Note"];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
    NSArray *rows = [contextOn(reading) executeFetchRequest: request error: NULL];
    NSString *owned = [[[rows firstObject] valueForKey: @"owner"] valueForKey: @"name"];
    printf("OPEN %s deleted and undone elsewhere, own deletion %d: isDeleted %d, saves %d, rows %s, owner %s\n",
           [type UTF8String], ownDeletion, deleted, saved,
           [[[[rows valueForKey: @"name"] componentsJoinedByString: @","] description] UTF8String], [owned UTF8String]);
    if (onDarling()) {
        CHECK(deleted == !back);
        CHECK(saved);
        CHECK([[rows valueForKey: @"name"] isEqual: back ? (@[@"changed", @"gone"]) : (@[@"changed"])]);
        CHECK(back ? [owned isEqual: @"gone"] : owned == nil);
    }
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// a save that the XML store cannot write (there is a directory where its file goes) leaves the store as it was
static void failedSave(void) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-failed-save-%d", getpid()]]];
    NSFileManager *files = [NSFileManager defaultManager];
    [files removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(NSXMLStoreType, url);
    NSManagedObjectContext *context = contextOn(coordinator);
    NSManagedObject *kept = insert(context, @"kept"), *doomed = insert(context, @"doomed");
    CHECK(save(context, "setup"));
    NSURL *aside = [NSURL fileURLWithPath: [[url path] stringByAppendingString: @".aside"]];
    [files removeItemAtURL: aside error: NULL];
    CHECK([files moveItemAtURL: url toURL: aside error: NULL]);
    CHECK([files createDirectoryAtPath: [url path] withIntermediateDirectories: NO attributes: nil error: NULL]);
    insert(context, @"abandoned");
    CHECK(!save(context, NULL));
    [context rollback];
    [kept setValue: @"abandoned change" forKey: @"name"];
    CHECK(!save(context, NULL));
    [context rollback];
    [context deleteObject: doomed];
    CHECK(!save(context, NULL));
    [context rollback];
    CHECK([files removeItemAtURL: url error: NULL]);
    CHECK([files moveItemAtURL: aside toURL: url error: NULL]);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Note"];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
    NSArray *held = [[contextOn(coordinator) executeFetchRequest: request error: NULL] valueForKey: @"name"];
    printf("OPEN after failed saves the store holds %s\n", [[held componentsJoinedByString: @","] UTF8String]);
    // macOS keeps the abandoned changes in the store and writes them with the next save
    if (onDarling())
        CHECK([held isEqual: (@[@"doomed", @"kept"])]);
    insert(context, @"good");
    CHECK(save(context, "save after the failed ones"));
    if (onDarling())
        CHECK([storedNames(coordinator, NSXMLStoreType, url) isEqual: (@[@"doomed", @"good", @"kept"])]);
    [files removeItemAtURL: url error: NULL];
}

// writer, main context, worker: the main one deletes, saves to the writer, undoes and saves again, so the store's row
// never changes; the worker, which merged both, has the object again
static void undoneAbove(NSString *type) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-undone-above-%d-%@", getpid(), type]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(type, url);
    NSManagedObjectContext *writer = contextOn(coordinator);
    NSManagedObjectContext *mainContext = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    NSManagedObjectContext *worker = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [mainContext setParentContext: writer];
    [worker setParentContext: mainContext];
    NSManagedObject *gone = insert(writer, @"gone"), *kept = insert(writer, @"kept");
    CHECK(save(writer, "setup"));
    NSManagedObject *inMain = [mainContext objectWithID: [gone objectID]], *inWorker = [worker objectWithID: [gone objectID]];
    CHECK([[inMain valueForKey: @"name"] isEqual: @"gone"]);
    CHECK([[inWorker valueForKey: @"name"] isEqual: @"gone"]);
    [mainContext setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
    [mainContext deleteObject: inMain];
    saveAndMerge(mainContext, worker);
    [mainContext undo];
    saveAndMerge(mainContext, worker);
    CHECK(![inWorker isDeleted]);
    [[worker objectWithID: [kept objectID]] setValue: @"changed" forKey: @"name"];
    CHECK(save(worker, "worker's save"));
    CHECK(save(mainContext, "main's save"));
    CHECK(save(writer, "writer's save"));
    CHECK([storedNames(coordinator, type, url) isEqual: (@[@"changed", @"gone"])]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// this context moves the child away from the object (to another one, or to none) and has not saved that when the
// object is deleted and undone elsewhere: its change wins on both sides
static void movedAway(NSString *type, BOOL toAnother) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-moved-away-%d-%@-%d", getpid(), type, toAnother]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: familyModel()] autorelease];
    CHECK([coordinator addPersistentStoreWithType: type configuration: nil URL: url options: nil error: NULL] != nil);
    NSManagedObjectContext *first = contextOn(coordinator), *second = contextOn(coordinator);
    NSManagedObject *gone = insert(first, @"gone"), *child = insert(first, @"child"), *other = insert(first, @"other");
    [child setValue: gone forKey: @"owner"];
    CHECK(save(first, "setup"));
    NSManagedObject *theirs = [second objectWithID: [gone objectID]], *theirChild = [second objectWithID: [child objectID]],
        *theirOther = [second objectWithID: [other objectID]];
    CHECK([[theirs valueForKey: @"items"] count] == 1);
    [theirChild setValue: toAnother ? theirOther : nil forKey: @"owner"];
    [first setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
    [first deleteObject: gone];
    saveAndMerge(first, second);
    [first undo];
    saveAndMerge(first, second);
    CHECK(![theirs isDeleted]);
    CHECK([[theirs valueForKey: @"items"] count] == 0);
    printf("OPEN %s own move to another %d: owner %s\n", [type UTF8String], toAnother,
           [[[[theirChild valueForKey: @"owner"] valueForKey: @"name"] description] UTF8String]);
    if (onDarling())
        CHECK([theirChild valueForKey: @"owner"] == (toAnother ? theirOther : nil));
    CHECK(save(second, "save of a change made before a deletion that was undone"));
    NSPersistentStoreCoordinator *reading = coordinator;
    if (![type isEqual: NSInMemoryStoreType]) {
        reading = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: familyModel()] autorelease];
        CHECK([reading addPersistentStoreWithType: type configuration: nil URL: url options: nil error: NULL] != nil);
    }
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Note"];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
    NSArray *rows = [contextOn(reading) executeFetchRequest: request error: NULL];
    CHECK([[rows valueForKey: @"name"] isEqual: (@[@"child", @"gone", @"other"])]);
    if ([rows count] == 3) {
        printf("OPEN %s own move to another %d, stored: owner %s, items of gone %lu\n", [type UTF8String], toAnother,
               [[[[[rows objectAtIndex: 0] valueForKey: @"owner"] valueForKey: @"name"] description] UTF8String],
               (unsigned long) [[[rows objectAtIndex: 1] valueForKey: @"items"] count]);
        if (onDarling()) {
            CHECK([[rows objectAtIndex: 0] valueForKey: @"owner"] == (toAnother ? [rows objectAtIndex: 2] : nil));
            CHECK([[[rows objectAtIndex: 1] valueForKey: @"items"] count] == 0);
        }
        CHECK([[[rows objectAtIndex: 2] valueForKey: @"items"] count] == (toAnother ? 1 : 0));
    }
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// the other context's insertion is merged only after this one has read the object and deleted it (and the other has
// perhaps changed it since): the deletion stays
static void lateMerge(NSString *type, BOOL changed) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-late-merge-%d-%@-%d", getpid(), type, changed]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(type, url);
    NSManagedObjectContext *first = contextOn(coordinator), *second = contextOn(coordinator);
    NSManagedObject *made = insert(first, @"new");
    __block NSNotification *queued = nil;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextDidSaveNotification
        object: first queue: nil usingBlock: ^(NSNotification *note) { queued = [note retain]; }];
    CHECK(save(first, "insert"));
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    NSManagedObject *seen = [second objectWithID: [made objectID]];
    CHECK([[seen valueForKey: @"name"] isEqual: @"new"]);
    [second deleteObject: seen];
    if (changed) {
        [made setValue: @"newer" forKey: @"name"];
        CHECK(save(first, "change"));
    }
    [second mergeChangesFromContextDidSaveNotification: [queued autorelease]];
    BOOL deleted = [seen isDeleted];
    CHECK(save(second, "delete after a late merge"));
    NSUInteger left = [storedNames(coordinator, type, url) count];
    printf("OPEN %s delete before a late merge, changed %d: isDeleted %d, stored %lu\n", [type UTF8String], changed, deleted,
           (unsigned long) left);
    if (onDarling()) {
        CHECK(deleted);
        CHECK(left == 0);
    }
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// a model with one entity for a SQLite store and one for an XML store, on new or existing files
static NSPersistentStoreCoordinator *mixedStores(NSURL *sqlite, NSURL *xml) {
    NSManagedObjectModel *m = model();
    NSEntityDescription *note = [[m entities] firstObject], *log = [[[model() entities] firstObject] copy];
    [log setName: @"Log"];
    [m setEntities: @[note, [log autorelease]]];
    [m setEntities: @[log] forConfiguration: @"S"];
    [m setEntities: @[note] forConfiguration: @"X"];
    NSPersistentStoreCoordinator *made = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: m] autorelease];
    CHECK([made addPersistentStoreWithType: NSSQLiteStoreType configuration: @"S" URL: sqlite options: nil error: NULL] != nil);
    CHECK([made addPersistentStoreWithType: NSXMLStoreType configuration: @"X" URL: xml options: nil error: NULL] != nil);
    return made;
}

static NSArray *namesOf(NSString *entity, NSPersistentStoreCoordinator *coordinator) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: entity];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
    return [[contextOn(coordinator) executeFetchRequest: request error: NULL] valueForKey: @"name"];
}

static NSManagedObject *named(NSManagedObjectContext *context, NSString *entity, NSString *name) {
    NSManagedObject *made = [NSEntityDescription insertNewObjectForEntityForName: entity inManagedObjectContext: context];
    [made setValue: name forKey: @"name"];
    return made;
}

// a save that one of the two stores refuses writes neither, so that it can be tried again
static void bothOrNeither(void) {
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-mixed-%d", getpid()]];
    NSURL *sqlite = [NSURL fileURLWithPath: [base stringByAppendingString: @".sqlite"]],
        *xml = [NSURL fileURLWithPath: [base stringByAppendingString: @".xml"]];
    NSFileManager *files = [NSFileManager defaultManager];
    [files removeItemAtURL: sqlite error: NULL];
    [files removeItemAtURL: xml error: NULL];
    NSPersistentStoreCoordinator *coordinator = mixedStores(sqlite, xml);
    NSManagedObjectContext *context = contextOn(coordinator), *other = contextOn(coordinator);
    named(context, @"Note", @"n1");
    NSManagedObject *entry = named(context, @"Log", @"l1");
    CHECK(save(context, "setup"));
    NSURL *aside = [NSURL fileURLWithPath: [[xml path] stringByAppendingString: @".aside"]];
    [files removeItemAtURL: aside error: NULL];
    CHECK([files moveItemAtURL: xml toURL: aside error: NULL]);
    CHECK([files createDirectoryAtPath: [xml path] withIntermediateDirectories: NO attributes: nil error: NULL]);
    named(context, @"Note", @"n2");
    named(context, @"Log", @"l2");
    CHECK(!save(context, NULL));
    CHECK([files removeItemAtURL: xml error: NULL]);
    CHECK([files moveItemAtURL: aside toURL: xml error: NULL]);
    // macOS keeps the abandoned row and reports a conflict, which the rest builds on
    BOOL again = save(context, "the same save again");
    NSPersistentStoreCoordinator *reading = mixedStores(sqlite, xml);
    if (onDarling()) {
        CHECK(again);
        CHECK([namesOf(@"Note", reading) isEqual: (@[@"n1", @"n2"])]);
        CHECK([namesOf(@"Log", reading) isEqual: (@[@"l1", @"l2"])]);
    }
    // now the SQLite store refuses
    [[other objectWithID: [entry objectID]] setValue: @"theirs" forKey: @"name"];
    CHECK(save(other, "their change"));
    [entry setValue: @"mine" forKey: @"name"];
    named(context, @"Note", @"n3");
    CHECK(!save(context, NULL));
    if (onDarling())
        CHECK([namesOf(@"Note", mixedStores(sqlite, xml)) isEqual: (@[@"n1", @"n2"])]);
    [files removeItemAtURL: sqlite error: NULL];
    [files removeItemAtURL: xml error: NULL];
}

// an update of what another context deleted and saved, without a merge: the error policy refuses it in every store;
// with the overwrite policy an atomic store writes the object again, Darling's SQLite store has no such policy
static void updateOfDeleted(NSString *type, BOOL overwrite) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-update-of-deleted-%d-%@-%d", getpid(), type, overwrite]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = coordinatorFor(type, url);
    NSManagedObjectContext *first = contextOn(coordinator), *second = contextOn(coordinator);
    if (overwrite)
        [second setMergePolicy: [[[NSMergePolicy alloc] initWithMergeType: NSOverwriteMergePolicyType] autorelease]];
    NSManagedObject *gone = insert(first, @"gone");
    CHECK(save(first, "setup"));
    NSManagedObject *theirs = [second objectWithID: [gone objectID]];
    CHECK([[theirs valueForKey: @"name"] isEqual: @"gone"]);
    [first deleteObject: gone];
    CHECK(save(first, "delete"));
    [theirs setValue: @"back" forKey: @"name"];
    BOOL saved = save(second, NULL);
    NSArray *names = storedNames(coordinator, type, url);
    printf("OPEN %s update of a deleted object, overwrite %d: saves %d, stored %lu\n", [type UTF8String], overwrite, saved,
           (unsigned long) [names count]);
    CHECK(!saved || [names isEqual: @[@"back"]]);
    if (onDarling())
        CHECK(saved == (overwrite && ![type isEqual: NSSQLiteStoreType]));
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

int main(void) {
    @autoreleasepool {
        alarm(30);
        run(NSSQLiteStoreType);
        run(NSXMLStoreType);
        run(NSInMemoryStoreType);
        throughAChild(YES);
        throughAChild(NO);
        threeLevels();
        failedSave();
        bothOrNeither();
        for (NSString *type in @[NSSQLiteStoreType, NSXMLStoreType, NSInMemoryStoreType]) {
            takeBack(@"rollback", type);
            takeBack(@"refresh", type);
            takeBack(@"undo", type);
            updateOfDeleted(type, NO);
            updateOfDeleted(type, YES);
            reinserted(type, NO);
            reinserted(type, YES);
            lateMerge(type, NO);
            lateMerge(type, YES);
            undoneAbove(type);
            movedAway(type, YES);
            movedAway(type, NO);
        }
    }
    printf(failures == 0 ? "PASS\n" : "FAIL\n");
    return failures != 0;
}
