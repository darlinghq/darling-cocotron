// CFLAGS: -framework Foundation -framework CoreData
// What an NSManagedObject tells about its own changes and the callbacks around undo, refresh, rollback and deletion.
// Public API only. "OPEN" lines are behaviour the documentation leaves open: they are printed, not checked.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSMutableArray *prepared, *intact;
static NSMutableDictionary *events;
// what the next -prepareForDeletion renames, and one that deletes another when it is prepared
static NSManagedObject *renamedOnDeletion, *deletingWith, *deletedWithIt;

@interface Node : NSManagedObject {
    NSString *note;
}
- (void) setNote: (NSString *) value;
@end

@implementation Node
- (void) setNote: (NSString *) value {
    [self willChangeValueForKey: @"note"];
    [note autorelease];
    note = [value copy];
    [self didChangeValueForKey: @"note"];
}
- (void) prepareForDeletion {
    [super prepareForDeletion];
    // an insertion that is undone may have lost its values by now
    NSString *name = [self valueForKey: @"name"] ?: @"gone";
    [prepared addObject: name];
    [renamedOnDeletion setValue: @"told" forKey: @"name"];
    renamedOnDeletion = nil;
    if (self == deletingWith) {
        deletingWith = nil;
        [[self managedObjectContext] deleteObject: deletedWithIt];
    }
    if ([self valueForKey: @"owner"] != nil || [[self valueForKey: @"items"] count] > 0)
        [intact addObject: name];
}
- (void) awakeFromSnapshotEvents: (NSSnapshotEventType) flags {
    [super awakeFromSnapshotEvents: flags];
    NSString *name = [self primitiveValueForKey: @"name"] ?: @"gone";
    [events setObject: @([[events objectForKey: name] unsignedIntegerValue] | flags) forKey: name];
}
@end

@interface Loud : Node
@end
@implementation Loud
+ (BOOL) contextShouldIgnoreUnmodeledPropertyChanges {
    return NO;
}
@end

static NSAttributeDescription *attribute(NSString *name, BOOL transient) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName: name];
    [a setAttributeType: NSStringAttributeType];
    [a setOptional: YES];
    [a setTransient: transient];
    return a;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, BOOL toMany, NSDeleteRule rule) {
    NSRelationshipDescription *r = [[[NSRelationshipDescription alloc] init] autorelease];
    [r setName: name];
    [r setDestinationEntity: destination];
    [r setMaxCount: toMany ? 0 : 1];
    [r setOptional: YES];
    [r setDeleteRule: rule];
    return r;
}

static NSManagedObjectContext *context;
static NSUndoManager *manager;

static Node *insert(NSString *entity, NSString *name) {
    Node *node = [NSEntityDescription insertNewObjectForEntityForName: entity inManagedObjectContext: context];
    [node setValue: name forKey: @"name"];
    return node;
}

static void begin(void) {
    [events removeAllObjects];
    [manager beginUndoGrouping];
}

static void end(void) {
    [context processPendingChanges];
    [manager endUndoGrouping];
}

static void save(void) {
    NSError *error = nil;
    CHECK([context save: &error]);
    if (error != nil)
        printf("%s\n", [[error description] UTF8String]);
}

static NSUInteger flagsOf(NSString *name) {
    return [[events objectForKey: name] unsignedIntegerValue];
}

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
}

// what the observer of the next change notification renames
static Node *renamedByObserver;

static NSManagedObjectContext *contextOn(NSPersistentStoreCoordinator *coordinator, NSManagedObjectContextConcurrencyType type) {
    NSManagedObjectContext *made = [[[NSManagedObjectContext alloc] initWithConcurrencyType: type] autorelease];
    if (coordinator != nil)
        [made setPersistentStoreCoordinator: coordinator];
    return made;
}

static void laterChecks(NSPersistentStoreCoordinator *coordinator, NSManagedObjectModel *model) {
    // a fresh main queue context, without an undo manager until one is needed
    context = contextOn(coordinator, NSMainQueueConcurrencyType);
    Node *p = insert(@"Node", @"p"), *q = insert(@"Node", @"q"), *l = insert(@"Loud", @"l2");
    [q setValue: p forKey: @"owner"];
    [q setValue: l forKey: @"owner"];
    save();
    CHECK([[l objectIDsForRelationshipNamed: @"items"] isEqual: @[[q objectID]]]);
    NSString *raised = nil;
    @try {
        [p objectIDsForRelationshipNamed: @"nothing"];
    } @catch (NSException *exception) {
        raised = [exception name];
    }
    CHECK([raised isEqual: NSUndefinedKeyException]);

    // a change made by an observer is one of the next event
    [p setValue: @"p1" forKey: @"name"];
    renamedByObserver = q;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextObjectsDidChangeNotification
        object: context queue: nil usingBlock: ^(NSNotification *note) {
            [renamedByObserver setValue: @"q1" forKey: @"name"];
            renamedByObserver = nil;
        }];
    [context processPendingChanges];
    printf("OPEN event values of an observer's change: %s\n", [[[q changedValuesForCurrentEvent] description] UTF8String]);
    if (onDarling())
        CHECK([[[q changedValuesForCurrentEvent] objectForKey: @"name"] isEqual: @"q"]);
    CHECK([[p changedValuesForCurrentEvent] count] == 0);
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    [context processPendingChanges];

    // an observer may end the event it observes: what it changed is then the current one
    __block BOOL nested = NO;
    observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextObjectsDidChangeNotification
        object: context queue: nil usingBlock: ^(NSNotification *note) {
            if (!nested) {
                nested = YES;
                [q setValue: @"q2" forKey: @"name"];
                [context processPendingChanges];
            } else {
                printf("OPEN event values in a nested notification: %s\n", [[[q changedValuesForCurrentEvent] description] UTF8String]);
                if (onDarling())
                    CHECK([[[q changedValuesForCurrentEvent] objectForKey: @"name"] isEqual: @"q1"]);
            }
        }];
    [p setValue: @"p1a" forKey: @"name"];
    [context processPendingChanges];
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    [p setValue: @"p1" forKey: @"name"];
    [context processPendingChanges];

    // a refresh that keeps the changes
    [p setValue: @"p2" forKey: @"name"];
    [context refreshObject: p mergeChanges: YES];
    printf("OPEN event values after a refresh that keeps changes: %s\n", [[[p changedValuesForCurrentEvent] description] UTF8String]);
    if (onDarling())
        CHECK([[[p changedValuesForCurrentEvent] objectForKey: @"name"] isEqual: @"p1"]);
    save();

    // the undo of a deletion keeps an earlier change
    manager = [[[NSUndoManager alloc] init] autorelease];
    [manager setGroupsByEvent: NO];
    [context setUndoManager: manager];
    begin(); [p setValue: @"p3" forKey: @"name"]; end();
    begin(); [context deleteObject: p]; end();
    [context undo];
    [context processPendingChanges];
    CHECK([p hasChanges] && [context hasChanges] && [[context updatedObjects] containsObject: p]);

    // an insertion deleted without an undo step is told once; saved first, so that a rollback below loses nothing
    save();
    [prepared removeAllObjects];
    begin();
    Node *unrecorded = insert(@"Node", @"unrecorded");
    [context processPendingChanges];
    [manager disableUndoRegistration];
    [context deleteObject: unrecorded];
    [context processPendingChanges];
    [manager enableUndoRegistration];
    end();
    [context undo];
    [context processPendingChanges];
    printf("OPEN prepared for an insertion deleted without undo: %s\n", [[prepared description] UTF8String]);
    if (onDarling())
        CHECK([prepared count] == 1);
    [context setUndoManager: nil];
    // macOS 26.7.3 cannot save what the undo leaves of an insertion deleted like this (134030): that is dropped there
    NSError *leftover = nil;
    if (![context save: &leftover]) {
        printf("OPEN save after it: %s\n", [[leftover description] UTF8String]);
        if (onDarling())
            CHECK(leftover == nil);
        [context rollback];
    }

    // a merged deletion
    NSManagedObjectContext *other = contextOn(coordinator, NSMainQueueConcurrencyType);
    Node *theirs = (Node *) [other objectWithID: [q objectID]];
    __block NSNotification *saved = nil;
    observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextDidSaveNotification
        object: other queue: nil usingBlock: ^(NSNotification *note) { saved = [note retain]; }];
    [other deleteObject: theirs];
    CHECK([other save: NULL]);
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    CHECK([q valueForKey: @"name"] != nil);
    [prepared removeAllObjects];
    [events removeAllObjects];
    renamedOnDeletion = p;
    [context mergeChangesFromContextDidSaveNotification: saved];
    CHECK([prepared count] == 1);
    // what the hook changed is a change of this context, to be saved
    CHECK([p hasChanges] && [[context updatedObjects] containsObject: p]);
    // macOS also sends 256 here, a flag that no public header names.
    printf("OPEN events of a merged deletion: %s\n", [[events description] UTF8String]);
    [saved release];
    NSManagedObjectID *loudID = [l objectID];
    [context reset];
    l = (Node *) [context objectWithID: loudID];

    // two merged deletions, one of which deletes the other when prepared: each is told once
    context = contextOn(coordinator, NSMainQueueConcurrencyType);
    Node *m = insert(@"Node", @"m"), *n = insert(@"Node", @"n");
    save();
    other = contextOn(coordinator, NSMainQueueConcurrencyType);
    NSManagedObject *otherM = [other objectWithID: [m objectID]], *otherN = [other objectWithID: [n objectID]];
    observer = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextDidSaveNotification
        object: other queue: nil usingBlock: ^(NSNotification *note) { saved = [note retain]; }];
    [other deleteObject: otherM];
    [other deleteObject: otherN];
    CHECK([other save: NULL]);
    [[NSNotificationCenter defaultCenter] removeObserver: observer];
    CHECK([m valueForKey: @"name"] != nil && [n valueForKey: @"name"] != nil);
    [prepared removeAllObjects];
    deletingWith = m;
    deletedWithIt = n;
    [context mergeChangesFromContextDidSaveNotification: saved];
    printf("OPEN prepared for two merged deletions: %s\n", [[prepared description] UTF8String]);
    // macOS 26.7.3 prepares n twice
    if (onDarling())
        CHECK([prepared count] == 2);
    [saved release];
    context = contextOn(coordinator, NSMainQueueConcurrencyType);
    l = (Node *) [context objectWithID: loudID];

    // a deletion that a child saves
    NSManagedObjectContext *child = contextOn(nil, NSPrivateQueueConcurrencyType);
    [child setParentContext: context];
    __block Node *inChild = nil;
    [child performBlockAndWait: ^{
        inChild = (Node *) [child objectWithID: [l objectID]];
        [child deleteObject: inChild];
        [prepared removeAllObjects];
        CHECK([child save: NULL]);
    }];
    // the parent's object is told as well
    CHECK([prepared isEqual: @[@"l2"]]);
    save();

    // an insertion in a child, with a default value, while the private-queue parent waits for it: a call back to the
    // parent would deadlock (the alarm ends it)
    NSManagedObjectContext *parent = contextOn(coordinator, NSPrivateQueueConcurrencyType);
    child = contextOn(nil, NSPrivateQueueConcurrencyType);
    [child setParentContext: parent];
    [parent performBlockAndWait: ^{
        [child performBlockAndWait: ^{
            Node *node = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: child];
            CHECK([[node valueForKey: @"kind"] isEqual: @"plain"]);
        }];
    }];

    // a batch delete does not load the objects, so they are not told
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-object-state-%d.sqlite", getpid()]]];
    NSPersistentStoreCoordinator *stored = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    CHECK([stored addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: NULL] != nil);
    context = contextOn(stored, NSMainQueueConcurrencyType);
    insert(@"Node", @"batched");
    save();
    [prepared removeAllObjects];
    NSBatchDeleteRequest *batch = [[[NSBatchDeleteRequest alloc] initWithFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"]] autorelease];
    CHECK([context executeRequest: batch error: NULL] != nil);
    CHECK([prepared count] == 0);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

int main(void) {
    alarm(30);
    @autoreleasepool {
        prepared = [NSMutableArray array];
        intact = [NSMutableArray array];
        events = [NSMutableDictionary dictionary];

        NSEntityDescription *node = [[[NSEntityDescription alloc] init] autorelease];
        [node setName: @"Node"];
        [node setManagedObjectClassName: @"Node"];
        NSEntityDescription *loud = [[[NSEntityDescription alloc] init] autorelease];
        [loud setName: @"Loud"];
        [loud setManagedObjectClassName: @"Loud"];
        NSRelationshipDescription *owner = relationship(@"owner", node, NO, NSNullifyDeleteRule),
            *items = relationship(@"items", node, YES, NSCascadeDeleteRule);
        [owner setInverseRelationship: items];
        [items setInverseRelationship: owner];
        NSAttributeDescription *kind = attribute(@"kind", NO);
        [kind setDefaultValue: @"plain"];
        [node setProperties: @[attribute(@"name", NO), attribute(@"scratch", YES), kind, owner, items]];
        [node setSubentities: @[loud]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities: @[node, loud]];
        CHECK([loud isKindOfEntity: node] && [node isKindOfEntity: node] && ![node isKindOfEntity: loud]);

        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        CHECK([coordinator addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: NULL] != nil);
        context = [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
        [context setPersistentStoreCoordinator: coordinator];
        manager = [[[NSUndoManager alloc] init] autorelease];
        [manager setGroupsByEvent: NO];
        [context setUndoManager: manager];

        CHECK([Node contextShouldIgnoreUnmodeledPropertyChanges]);
        CHECK(![Loud contextShouldIgnoreUnmodeledPropertyChanges]);

        begin();
        Node *a = insert(@"Node", @"a"), *b = insert(@"Node", @"b"), *l = insert(@"Loud", @"l");
        [b setValue: a forKey: @"owner"];
        CHECK([a hasChanges] && [a faultingState] == 0);
        printf("OPEN inserted: persistent %d, event values %s\n", [a hasPersistentChangedValues],
               [[[a changedValuesForCurrentEvent] description] UTF8String]);
        CHECK([[[a changedValuesForCurrentEvent] objectForKey: @"name"] isEqual: [NSNull null]]);
        CHECK([[[a changedValuesForCurrentEvent] objectForKey: @"items"] isEqual: [NSSet set]]);
        end();
        CHECK([[a changedValuesForCurrentEvent] count] == 0);
        save();
        CHECK(![a hasChanges] && ![a hasPersistentChangedValues]);
        CHECK([[a objectIDsForRelationshipNamed: @"items"] isEqual: @[[b objectID]]]);
        CHECK([[b objectIDsForRelationshipNamed: @"owner"] isEqual: @[[a objectID]]]);
        CHECK([[b objectIDsForRelationshipNamed: @"items"] count] == 0);

        begin();
        [a setValue: @"a" forKey: @"name"];
        printf("OPEN same value: hasChanges %d\n", [a hasChanges]);
        CHECK(![a hasPersistentChangedValues]);
        [a setValue: @"x" forKey: @"scratch"];
        CHECK([a hasChanges] && ![a hasPersistentChangedValues]);
        [b setValue: @"b2" forKey: @"name"];
        [b setValue: @"b3" forKey: @"name"];
        CHECK([b hasChanges] && [b hasPersistentChangedValues]);
        CHECK([[a changedValuesForCurrentEvent] objectForKey: @"name"] == nil);
        CHECK([[a changedValuesForCurrentEvent] objectForKey: @"scratch"] != nil);
        CHECK([[[b changedValuesForCurrentEvent] objectForKey: @"name"] isEqual: @"b"]);
        printf("OPEN event values of the transient change: %s\n", [[[a changedValuesForCurrentEvent] description] UTF8String]);
        end();
        CHECK([[b changedValuesForCurrentEvent] count] == 0);

        [events removeAllObjects];
        [context undo];
        [context processPendingChanges];
        CHECK([[b valueForKey: @"name"] isEqual: @"b"]);
        CHECK(flagsOf(@"b") & NSSnapshotEventUndoUpdate);
        printf("OPEN undo of an update: flags %lu, hasChanges %d, persistent %d\n",
               (unsigned long) flagsOf(@"b"), [b hasChanges], [b hasPersistentChangedValues]);
        [events removeAllObjects];
        [context redo];
        [context processPendingChanges];
        printf("OPEN redo of an update: flags %lu\n", (unsigned long) flagsOf(@"b3"));
        save();

        // unmodeled changes
        begin();
        [a setNote: @"quiet"];
        [l setNote: @"loud"];
        end();
        CHECK(![a hasChanges]);
        CHECK([l hasChanges] && [l isUpdated] && ![l hasPersistentChangedValues]);
        save();

        begin();
        [b setValue: @"draft" forKey: @"name"];
        end();
        [context refreshObject: b mergeChanges: NO];
        [context processPendingChanges];
        printf("OPEN refresh events: %s\n", [[events description] UTF8String]);
        NSUInteger refreshed = 0;
        for (NSNumber *flags in [events allValues])
            refreshed |= [flags unsignedIntegerValue];
        CHECK(refreshed & NSSnapshotEventRefresh);

        begin();
        [a setValue: @"draft" forKey: @"name"];
        end();
        [context rollback];
        [context processPendingChanges];
        printf("OPEN rollback events: %s\n", [[events description] UTF8String]);
        CHECK([[a valueForKey: @"name"] isEqual: @"a"]);

        [context reset];
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Node"];
        [request setPredicate: [NSPredicate predicateWithFormat: @"name == 'a'"]];
        a = [[context executeFetchRequest: request error: NULL] firstObject];
        NSArray *itemIDs = [a objectIDsForRelationshipNamed: @"items"];
        CHECK([itemIDs count] == 1);
        printf("OPEN destination registered after objectIDs: %d\n",
               [context objectRegisteredForID: [itemIDs firstObject]] != nil);

        // cascade: a -> b
        begin();
        [context deleteObject: a];
        end();
        b = (Node *) [context objectRegisteredForID: [itemIDs firstObject]];
        CHECK([a isDeleted] && [a hasChanges] && [b isDeleted]);
        CHECK([prepared isEqual: (@[@"a", @"b3"])]);
        printf("OPEN prepareForDeletion saw relationships of: %s\n", [[intact description] UTF8String]);
        CHECK([intact containsObject: @"a"]);

        [events removeAllObjects];
        [context undo];
        [context processPendingChanges];
        CHECK(![a isDeleted]);
        CHECK(flagsOf(@"a") == NSSnapshotEventUndoDeletion && flagsOf(@"b3") == NSSnapshotEventUndoDeletion);
        printf("OPEN undo of a deletion: %s\n", [[events description] UTF8String]);

        [events removeAllObjects];
        [prepared removeAllObjects];
        [context redo];
        [context processPendingChanges];
        CHECK(flagsOf(@"a") == NSSnapshotEventUndoInsertion && flagsOf(@"b3") == NSSnapshotEventUndoInsertion);
        printf("OPEN redo of a deletion: %s, prepared %s\n", [[events description] UTF8String],
               [[prepared description] UTF8String]);
        save();

        [prepared removeAllObjects];
        [events removeAllObjects];
        begin();
        Node *c = insert(@"Node", @"c");
        end();
        [context undo];
        [context processPendingChanges];
        CHECK([prepared count] == 1);
        printf("OPEN undo of an insertion: %s, hasChanges %d\n", [[events description] UTF8String], [c hasChanges]);
        [events removeAllObjects];
        [context redo];
        [context processPendingChanges];
        printf("OPEN redo of an insertion: %s\n", [[events description] UTF8String]);
        save();
        laterChecks(coordinator, model);
    }
    printf(failures == 0 ? "PASS\n" : "FAIL\n");
    return failures != 0;
}
