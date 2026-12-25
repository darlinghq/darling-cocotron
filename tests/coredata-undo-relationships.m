// CFLAGS: -framework Foundation -framework CoreData
// Undo and redo of relationship changes, on both sides: every kind of relationship, the ways of changing one, together
// with insertions and deletions, after a save, a merge or a refresh. The same value set again, a registration that is
// off, a merge and a change of a pending deletion are as measured on macOS 26.7.3. Every change is in an explicit
// group: without one, a manager that does not group by event raises on macOS. Public API only.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Node : NSManagedObject
@end
@interface Node (CoreDataGeneratedAccessors)
- (void) addItemsObject: (NSManagedObject *) object;
- (void) removeItemsObject: (NSManagedObject *) object;
@end
static BOOL refuseDeletion;

@implementation Node
- (BOOL) validateForDelete: (NSError **) error {
    return !refuseDeletion && [super validateForDelete: error];
}
@end

// the name of what object refers to; a reference to an object that is gone may raise on macOS
static NSString *named(NSManagedObject *object, NSString *key) {
    @try {
        NSManagedObject *target = [object valueForKey: key];

        return target == nil ? @"nil" : [target valueForKey: @"name"] ?: @"unnamed";
    } @catch (NSException *exception) {
        return [exception name];
    }
}

static NSManagedObjectContext *context;
static NSUndoManager *manager;
static NSMutableArray *objects;
static NSURL *url;
static Node *a, *b, *c, *d;

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, BOOL toMany) {
    NSRelationshipDescription *r = [[[NSRelationshipDescription alloc] init] autorelease];
    [r setName: name];
    [r setDestinationEntity: destination];
    [r setMaxCount: toMany ? 0 : 1];
    [r setOptional: YES];
    [r setDeleteRule: NSNullifyDeleteRule];
    return r;
}

static void invert(NSRelationshipDescription *a, NSRelationshipDescription *b) {
    [a setInverseRelationship: b];
    [b setInverseRelationship: a];
}

// One entity that refers to itself in every way.
static NSManagedObjectModel *model(NSDeleteRule itemsRule) {
    NSEntityDescription *node = [[[NSEntityDescription alloc] init] autorelease];
    [node setName: @"Node"];
    [node setManagedObjectClassName: @"Node"];
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName: @"name"];
    [name setAttributeType: NSStringAttributeType];
    NSRelationshipDescription *owner = relationship(@"owner", node, NO), *items = relationship(@"items", node, YES),
        *spouse = relationship(@"spouse", node, NO), *tags = relationship(@"tags", node, YES),
        *tagged = relationship(@"tagged", node, YES), *pin = relationship(@"pin", node, NO),
        *stars = relationship(@"stars", node, YES);
    [items setDeleteRule: itemsRule];
    invert(owner, items);
    [spouse setInverseRelationship: spouse];
    invert(tags, tagged);
    [node setProperties: @[name, owner, items, spouse, tags, tagged, pin, stars]];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities: @[node]];
    return m;
}

static Node *insert(NSString *name) {
    Node *node = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: context];
    [node setValue: name forKey: @"name"];
    return node;
}

// four nodes are stored or pending
static void checkFour(int line) {
    NSArray *nodes = [context executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL];

    if ([nodes count] != 4) {
        NSMutableArray *names = [NSMutableArray array];
        for (NSManagedObject *node in nodes) {
            @try {
                [names addObject: [node valueForKey: @"name"] ?: @"unnamed"];
            } @catch (NSException *exception) {
                [names addObject: [exception name]];
            }
        }
        printf("FAIL line %d: %lu nodes: %s\n", line, (unsigned long) [nodes count],
               [[names componentsJoinedByString: @" "] UTF8String]);
        failures++;
    }
}

// Every relationship of the objects the test made before the change.
static NSString *state(void) {
    NSMutableString *text = [NSMutableString string];
    for (NSManagedObject *object in objects)
        for (NSString *key in @[@"owner", @"items", @"spouse", @"tags", @"tagged", @"pin", @"stars"]) {
            id value = [object valueForKey: key];
            NSArray *names = [value isKindOfClass: [NSSet class]]
                ? [[[value allObjects] valueForKey: @"name"] sortedArrayUsingSelector: @selector(compare:)]
                : value != nil ? @[[value valueForKey: @"name"]] : @[];
            if ([names count] > 0)
                [text appendFormat: @"%@.%@=%@;", [object valueForKey: @"name"], key, [names componentsJoinedByString: @","]];
        }
    return text;
}

static void group(void (^change)(void)) {
    [manager beginUndoGrouping];
    change();
    [context processPendingChanges];
    [manager endUndoGrouping];
}

static void undo(void) {
    [context undo];
    [context processPendingChanges];
}

static void redo(void) {
    [context redo];
    [context processPendingChanges];
}

// A save that leaves nothing to undo.
static void saveAll(void) {
    CHECK([context save: NULL]);
    [manager removeAllActions];
}

static NSManagedObjectContext *queueContext(void) {
    return [[[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
}

// A new SQLite store with c.owner=a c.spouse=d c.tags={a} c.pin=a a.stars={c}, saved; then the undo manager.
static void openStore(NSDeleteRule itemsRule) {
    static int count;
    url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-undo-rel-%d-%d.sqlite", getpid(), count++]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(itemsRule)] autorelease];
    CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: NULL] != nil);
    context = queueContext();
    [context setPersistentStoreCoordinator: coordinator];
    [context setUndoManager: nil];
    a = insert(@"a"); b = insert(@"b"); c = insert(@"c"); d = insert(@"d");
    objects = [NSMutableArray arrayWithObjects: a, b, c, d, nil];
    [c setValue: a forKey: @"owner"];
    [c setValue: d forKey: @"spouse"];
    [c setValue: [NSSet setWithObject: a] forKey: @"tags"];
    [c setValue: a forKey: @"pin"];
    [a setValue: [NSSet setWithObject: c] forKey: @"stars"];
    CHECK([context save: NULL]);
    manager = [[[NSUndoManager alloc] init] autorelease];
    [manager setGroupsByEvent: NO];
    [context setUndoManager: manager];
}

// The change, as one undo step: undone and redone it gives the states before and after it, and undone it leaves no
// changes. It ends undone.
static void step(int line, void (^change)(void)) {
    saveAll();
    NSString *before = state();
    group(change);
    NSString *after = state();
    for (int round = 0; round < 2; round++) {
        undo();
        if (![state() isEqual: before] || [manager canUndo] || [context hasChanges] || [[context updatedObjects] count] > 0) {
            printf("FAIL line %d undo %d: %s, expected %s\n", line, round, [state() UTF8String], [before UTF8String]);
            failures++;
        }
        if (round == 1)
            break;
        redo();
        if (![state() isEqual: after] || [manager canRedo]) {
            printf("FAIL line %d redo: %s, expected %s\n", line, [state() UTF8String], [after UTF8String]);
            failures++;
        }
    }
}

@interface Watcher : NSObject {
@public
    NSSet *updated;
}
@end
@implementation Watcher
- (void) changed: (NSNotification *) note {
    [updated release];
    updated = [[[note userInfo] objectForKey: NSUpdatedObjectsKey] copy];
}
@end

int main(void) {
    @autoreleasepool {
        openStore(NSNullifyDeleteRule);

        step(__LINE__, ^{ [c setValue: b forKey: @"owner"]; });
        step(__LINE__, ^{ [c setValue: nil forKey: @"owner"]; });
        step(__LINE__, ^{ [b setValue: [NSSet setWithObjects: c, d, nil] forKey: @"items"]; });
        step(__LINE__, ^{ [[b mutableSetValueForKey: @"items"] addObject: c]; });
        step(__LINE__, ^{ [[a mutableSetValueForKey: @"items"] removeObject: c]; });
        step(__LINE__, ^{ [b addItemsObject: c]; });
        step(__LINE__, ^{ [a removeItemsObject: c]; });
        step(__LINE__, ^{ [a setValue: d forKey: @"spouse"]; });             // one-to-one, takes d from c
        step(__LINE__, ^{ [b setValue: b forKey: @"owner"]; });              // itself
        step(__LINE__, ^{ [b setValue: [NSSet setWithObjects: a, d, nil] forKey: @"tags"]; });
        step(__LINE__, ^{ [[a mutableSetValueForKey: @"tagged"] removeObject: c]; });
        step(__LINE__, ^{ [c setValue: b forKey: @"pin"]; });
        step(__LINE__, ^{ [a setValue: [NSSet setWithObjects: b, d, nil] forKey: @"stars"]; });

        // the same value set again is a step, and marks the object it was set on alone
        saveAll();
        group(^{ [c setValue: a forKey: @"owner"]; });
        CHECK([manager canUndo] && [context hasChanges] && [[context updatedObjects] isEqual: [NSSet setWithObject: c]]);
        undo();
        CHECK(![manager canUndo] && ![context hasChanges] && [[context updatedObjects] count] == 0);
        CHECK([c valueForKey: @"owner"] == a);
        redo();
        CHECK([manager canUndo] && [context hasChanges] && [[context updatedObjects] isEqual: [NSSet setWithObject: c]]);

        // a change made while registration is off stays
        saveAll();
        group(^{
            [manager disableUndoRegistration];
            [c setValue: b forKey: @"owner"];
            [context processPendingChanges];
            [manager enableUndoRegistration];
        });
        undo();
        CHECK([c valueForKey: @"owner"] == b);
        group(^{ [c setValue: a forKey: @"owner"]; });

        // the notification of an undo lists every side
        saveAll();
        Watcher *watcher = [[[Watcher alloc] init] autorelease];
        [[NSNotificationCenter defaultCenter] addObserver: watcher selector: @selector(changed:)
                name: NSManagedObjectContextObjectsDidChangeNotification object: context];
        group(^{ [c setValue: b forKey: @"owner"]; });
        undo();
        CHECK([watcher->updated containsObject: a] && [watcher->updated containsObject: b] && [watcher->updated containsObject: c]);
        [[NSNotificationCenter defaultCenter] removeObserver: watcher];

        // with a deletion or an insertion in the same step, in either order
        step(__LINE__, ^{ [c setValue: b forKey: @"owner"]; [context deleteObject: b]; });
        step(__LINE__, ^{ [context deleteObject: b]; [c setValue: d forKey: @"owner"]; });
        step(__LINE__, ^{ [context deleteObject: c]; [a setValue: [NSSet setWithObject: d] forKey: @"items"]; });
        step(__LINE__, ^{ Node *e = insert(@"e"); [c setValue: e forKey: @"owner"]; [e setValue: d forKey: @"pin"]; });

        // the undo of a saved deletion inserts the object again with every side, and a save stores all of it
        openStore(NSNullifyDeleteRule);
        saveAll();
        NSString *saved = state();
        group(^{ [c setValue: b forKey: @"owner"]; });
        CHECK([context save: NULL]);
        NSString *moved = state();
        group(^{ [context deleteObject: a]; });
        CHECK([context save: NULL]);
        [context objectWithID: [a objectID]]; // a read of the deleted object does not keep it from coming back
        undo();
        CHECK([[context insertedObjects] containsObject: a] && [state() isEqual: moved]);
        undo();
        CHECK([state() isEqual: saved] && ![manager canUndo]);
        CHECK([context save: NULL]);
        NSPersistentStoreCoordinator *again = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(NSNullifyDeleteRule)] autorelease];
        CHECK([again addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: NULL] != nil);
        NSManagedObjectContext *reader = queueContext();
        [reader setPersistentStoreCoordinator: again];
        NSFetchRequest *all = [NSFetchRequest fetchRequestWithEntityName: @"Node"];
        [all setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        objects = [NSMutableArray arrayWithArray: [reader executeFetchRequest: all error: NULL]];
        CHECK([objects count] == 4 && [state() isEqual: saved]);
        objects = [NSMutableArray arrayWithObjects: a, b, c, d, nil];
        // redo deletes it again
        redo();
        redo();
        CHECK([a isDeleted] || [a managedObjectContext] == nil);
        CHECK([context save: NULL]);
        CHECK([context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL] == 3);

        // after a refresh that turned the objects back to their saved state (not measured on macOS)
        saveAll();
        id owner = [c valueForKey: @"owner"];
        group(^{ [c setValue: d forKey: @"owner"]; });
        [context refreshObject: c mergeChanges: NO];
        [context refreshObject: d mergeChanges: NO];
        undo();
        CHECK([c valueForKey: @"owner"] == owner && [[d valueForKey: @"items"] count] == 0);
        CHECK([context save: NULL]);

        // undo takes back the difference: what a merge added since stays
        openStore(NSNullifyDeleteRule);
        group(^{ [c setValue: b forKey: @"owner"]; });
        CHECK([context save: NULL]);
        NSManagedObjectContext *other = [[[NSManagedObjectContext alloc] init] autorelease];
        [other setPersistentStoreCoordinator: [context persistentStoreCoordinator]];
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Node"];
        [request setPredicate: [NSPredicate predicateWithFormat: @"name == 'a'"]];
        Node *f = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: other];
        [f setValue: @"f" forKey: @"name"];
        [f setValue: [[other executeFetchRequest: request error: NULL] firstObject] forKey: @"owner"];
        id token = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextDidSaveNotification
            object: other queue: nil usingBlock: ^(NSNotification *note) { [context mergeChangesFromContextDidSaveNotification: note]; }];
        CHECK([other save: NULL]);
        [[NSNotificationCenter defaultCenter] removeObserver: token];
        undo();
        NSArray *names = [[[[a valueForKey: @"items"] allObjects] valueForKey: @"name"] sortedArrayUsingSelector: @selector(compare:)];
        CHECK([names isEqual: (@[@"c", @"f"])]);
        CHECK([c valueForKey: @"owner"] == a && [[b valueForKey: @"items"] count] == 0);
        CHECK([context save: NULL]);

        // a change of a pending deletion under the deny and no action rules: its undo also takes the deletion back
        // (changed from either side)
        for (int variant = 0; variant < 4; variant++) {
            int noAction = variant & 1, fromOwner = variant & 2;
            openStore(noAction ? NSNoActionDeleteRule : NSDenyDeleteRule);
            group(^{ [c setValue: b forKey: @"owner"]; });
            saveAll();
            group(^{ [context deleteObject: b]; });
            group(^{
                if (fromOwner)
                    [b setValue: [NSSet set] forKey: @"items"];
                else
                    [c setValue: nil forKey: @"owner"];
            });
            for (int undone = 0; undone < 2; undone++) {
                undo();
                CHECK(![b isDeleted] && [c valueForKey: @"owner"] == b && [[b valueForKey: @"items"] containsObject: c]);
            }
            CHECK(![manager canUndo]);
            redo();
            CHECK(([b isDeleted] || [b managedObjectContext] == nil) && [c valueForKey: @"owner"] == b);
            redo();
            CHECK([c valueForKey: @"owner"] == nil && ![manager canRedo]);
        }

        // references among objects deleted together come back, in one step or in two
        for (int twoSteps = 0; twoSteps < 2; twoSteps++) {
            openStore(NSCascadeDeleteRule);
            Node *e = insert(@"e");
            [e setValue: a forKey: @"owner"];
            [e setValue: c forKey: @"pin"];
            [c setValue: e forKey: @"pin"];
            [objects addObject: e];
            saveAll();
            NSString *before = state();
            if (twoSteps) {
                group(^{ [context deleteObject: c]; });
                group(^{ [context deleteObject: e]; });
                undo();
                undo();
                CHECK([state() isEqual: before] && ![context hasChanges]);
            } else {
                step(__LINE__, ^{ [context deleteObject: a]; });
            }
        }

        // so do references among insertions that a child saved, when they are undone and redone here
        openStore(NSNullifyDeleteRule);
        NSManagedObjectContext *maker = queueContext();
        [maker setParentContext: context];
        Node *one = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: maker];
        Node *two = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: maker];
        [one setValue: two forKey: @"pin"];
        [two setValue: one forKey: @"pin"];
        group(^{ CHECK([maker save: NULL]); });
        CHECK([context save: NULL]);
        undo();
        redo();
        Node *made = (Node *) [context objectWithID: [one objectID]], *other2 = (Node *) [context objectWithID: [two objectID]];
        CHECK([made valueForKey: @"pin"] == other2 && [other2 valueForKey: @"pin"] == made);
        CHECK([context save: NULL]);
        __block Node *first;

        // an insertion that a refresh forgot was never stored: its undo deletes nothing
        openStore(NSNullifyDeleteRule);
        group(^{ first = insert(@"forgotten"); });
        [context refreshObject: first mergeChanges: NO];
        [context processPendingChanges];
        undo();
        // macOS 26.7.3 refuses this save
        if ([[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"]) {
            CHECK([context save: NULL]);
            checkFour(__LINE__);
        }

        // a reference made while registration was off to an insertion that is undone is left out of the save, also
        // after a read of it, here and from a child (unmeasured on macOS)
        for (int fromChild = 0; fromChild < 2; fromChild++) {
            openStore(NSNullifyDeleteRule);
            group(^{ first = insert(@"undone"); });
            NSManagedObjectContext *holder = context;
            if (fromChild) {
                holder = queueContext();
                [holder setParentContext: context];
            }
            Node *referrer = (Node *) [holder objectWithID: [c objectID]];
            if (!fromChild)
                [manager disableUndoRegistration];
            [referrer setValue: [holder objectWithID: [first objectID]] forKey: @"owner"];
            [holder processPendingChanges];
            if (!fromChild)
                [manager enableUndoRegistration];
            undo();
            named(referrer, @"owner");
            CHECK(!fromChild || [holder save: NULL]);
            CHECK([context save: NULL]);
            checkFour(__LINE__);
        }

        // a save that fails leaves memory as it was
        openStore(NSNullifyDeleteRule);
        group(^{ [c setValue: b forKey: @"pin"]; });
        saveAll();
        group(^{ [context deleteObject: b]; });
        group(^{ [c setValue: nil forKey: @"pin"]; });
        undo();
        refuseDeletion = YES;
        CHECK(![context save: NULL]);
        refuseDeletion = NO;
        CHECK([c valueForKey: @"pin"] == b);
        undo();
        CHECK([c valueForKey: @"pin"] == b && ![b isDeleted]);

        // a one-way reference that the save of a deletion drops comes back with it, also when nothing else of its
        // object changes, and no store keeps one to a deleted object, also when its object is written again
        for (NSString *type in @[NSSQLiteStoreType, NSXMLStoreType]) {
            for (int edited = 0; edited < 2; edited++) {
                NSURL *file = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
                    [NSString stringWithFormat: @"cd-undo-pin-%d-%@-%d", getpid(), type, edited]]];
                [[NSFileManager defaultManager] removeItemAtURL: file error: NULL];
                NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(NSNullifyDeleteRule)] autorelease];
                CHECK([psc addPersistentStoreWithType: type configuration: nil URL: file options: nil error: NULL] != nil);
                context = queueContext();
                [context setPersistentStoreCoordinator: psc];
                [context setUndoManager: nil];
                b = insert(@"b"); c = insert(@"c");
                [c setValue: b forKey: @"pin"];
                CHECK([context save: NULL]);
                manager = [[[NSUndoManager alloc] init] autorelease];
                [manager setGroupsByEvent: NO];
                [context setUndoManager: manager];
                group(^{ [context deleteObject: b]; });
                if (edited) {
                    [manager disableUndoRegistration];
                    [c setValue: @"edited" forKey: @"name"];
                    [context processPendingChanges];
                    [manager enableUndoRegistration];
                }
                CHECK([context save: NULL]);
                // nor does a later save of the object write what the deletion dropped
                [manager disableUndoRegistration];
                [c setValue: @"later" forKey: @"name"];
                [context processPendingChanges];
                [manager enableUndoRegistration];
                NSError *failed = nil;
                if (![context save: &failed]) {
                    // macOS refuses this save (1550) for the one-way reference; here the reference is left out
                    printf("save (%s, edited %d): %s\n", [type UTF8String], edited, [[failed description] UTF8String]);
                    if ([[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"]) {
                        printf("FAIL line %d\n", __LINE__);
                        failures++;
                    }
                }
                NSPersistentStoreCoordinator *again = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(NSNullifyDeleteRule)] autorelease];
                CHECK([again addPersistentStoreWithType: type configuration: nil URL: file options: nil error: NULL] != nil);
                NSManagedObjectContext *reader = queueContext();
                [reader setPersistentStoreCoordinator: again];
                NSArray *stored = [reader executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL];
                CHECK([stored count] == 1 && [named([stored firstObject], @"pin") isEqual: @"nil"]);
                undo();
                CHECK([c valueForKey: @"pin"] == b);
                CHECK([context save: NULL]);
                again = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(NSNullifyDeleteRule)] autorelease];
                CHECK([again addPersistentStoreWithType: type configuration: nil URL: file options: nil error: NULL] != nil);
                reader = queueContext();
                [reader setPersistentStoreCoordinator: again];
                NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Node"];
                [request setPredicate: [NSPredicate predicateWithFormat: @"name != 'b'"]];
                stored = [reader executeFetchRequest: request error: NULL];
                CHECK([stored count] == 1 && [named([stored firstObject], @"pin") isEqual: @"b"]);
                [[NSFileManager defaultManager] removeItemAtURL: file error: NULL];
            }
        }

        // without an open group, a change of either kind is still one step
        openStore(NSNullifyDeleteRule);
        NSString *unchanged = state();
        for (int primitive = 0; primitive < 2; primitive++) {
            if (primitive) {
                [c willChangeValueForKey: @"owner"];
                [c setPrimitiveValue: b forKey: @"owner"];
                [c didChangeValueForKey: @"owner"];
            } else
                [c setValue: b forKey: @"owner"];
            [context processPendingChanges];
            undo();
            CHECK([state() isEqual: unchanged] && ![manager canUndo]);
        }

        // not measured on macOS: printed, not checked
        openStore(NSDenyDeleteRule);
        group(^{ [c setValue: b forKey: @"pin"]; });
        saveAll();
        group(^{ [context deleteObject: b]; });
        group(^{ [c setValue: nil forKey: @"pin"]; });
        undo();
        printf("b still deleted after undoing c.pin=nil: %d\n", [b isDeleted]);

        // a child's save is one step in the parent, with every side: an insertion and a deletion
        for (int deletion = 0; deletion < 2; deletion++) {
            openStore(NSNullifyDeleteRule);
            if (deletion) {
                group(^{ [c setValue: b forKey: @"owner"]; });
                saveAll();
            }
            NSString *before = state();
            NSManagedObjectContext *child = queueContext();
            [child setParentContext: context];
            if (deletion) {
                [child deleteObject: [child objectWithID: [b objectID]]];
            } else {
                Node *e = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: child];
                [e setValue: @"e" forKey: @"name"];
                [e setValue: [child objectWithID: [a objectID]] forKey: @"owner"];
            }
            group(^{ CHECK([child save: NULL]); });
            NSString *after = state();
            CHECK(![after isEqual: before] && (deletion ? [b isDeleted] : [[context insertedObjects] count] == 1));
            undo();
            CHECK([state() isEqual: before] && ![manager canUndo] && ![context hasChanges]);
            redo();
            CHECK([state() isEqual: after] && ![manager canRedo]);
            undo();
            CHECK([context save: NULL]);
            CHECK([state() isEqual: before]);
            CHECK([context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL] == 4);
        }

        // the undo of an insertion that the child and then this context saved deletes the object, on every side
        openStore(NSNullifyDeleteRule);
        NSManagedObjectContext *child = queueContext();
        [child setParentContext: context];
        Node *e = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: child];
        [e setValue: @"e" forKey: @"name"];
        [e setValue: [child objectWithID: [a objectID]] forKey: @"owner"];
        group(^{ CHECK([child save: NULL]); });
        Node *pe = [[context insertedObjects] anyObject];
        CHECK([context save: NULL]);
        undo();
        CHECK([[context deletedObjects] isEqual: [NSSet setWithObject: pe]] && [[context updatedObjects] isEqual: [NSSet setWithObject: a]]);
        CHECK([pe valueForKey: @"owner"] == nil && [[a valueForKey: @"items"] isEqual: [NSSet setWithObject: c]]);
        redo();
        CHECK(![pe isDeleted] && [pe valueForKey: @"owner"] == a && [[a valueForKey: @"items"] count] == 2);
        undo();
        CHECK([context save: NULL]);
        CHECK([context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL] == 4);

        // a child that undoes a deletion it saved takes it back here: nothing is inserted, and later edits are stored
        openStore(NSNullifyDeleteRule);
        NSManagedObjectContext *deleter = queueContext();
        [deleter setParentContext: context];
        [deleter setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
        [[deleter undoManager] setGroupsByEvent: NO];
        NSManagedObject *gone = [deleter objectWithID: [d objectID]];
        [[deleter undoManager] beginUndoGrouping];
        [deleter deleteObject: gone];
        [deleter processPendingChanges];
        [[deleter undoManager] endUndoGrouping];
        CHECK([deleter save: NULL] && [d isDeleted]);
        [deleter undo];
        [deleter processPendingChanges];
        CHECK([deleter save: NULL]);
        CHECK(![d isDeleted] && [[context deletedObjects] count] == 0 && [[context insertedObjects] count] == 0 && [context hasChanges]);
        [gone setValue: @"edited" forKey: @"name"];
        CHECK([deleter save: NULL] && [context save: NULL]);
        CHECK([[d valueForKey: @"name"] isEqual: @"edited"]);
        CHECK([context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL] == 4);

        // undo restores a reference to an object pending deletion, and the save leaves it out, so no store gets it
        // (macOS 26.7.3 keeps it dangling in SQLite; what it does here is printed, and checked on Darling only)
        BOOL onDarling = [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
        for (NSString *type in @[NSSQLiteStoreType, NSXMLStoreType]) {
            NSURL *file = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"cd-undo-gone-%d-%@", getpid(), type]]];
            [[NSFileManager defaultManager] removeItemAtURL: file error: NULL];
            NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(NSNullifyDeleteRule)] autorelease];
            CHECK([psc addPersistentStoreWithType: type configuration: nil URL: file options: nil error: NULL] != nil);
            context = queueContext();
            [context setPersistentStoreCoordinator: psc];
            [context setUndoManager: nil];
            a = insert(@"a"); b = insert(@"b"); c = insert(@"c");
            [c setValue: b forKey: @"owner"];
            [c setValue: b forKey: @"pin"];
            CHECK([context save: NULL]);
            manager = [[[NSUndoManager alloc] init] autorelease];
            [manager setGroupsByEvent: NO];
            [context setUndoManager: manager];
            group(^{ [c setValue: a forKey: @"owner"]; [c setValue: a forKey: @"pin"]; });
            [manager disableUndoRegistration];
            [context deleteObject: b];
            [context processPendingChanges];
            [manager enableUndoRegistration];
            while ([manager canUndo])
                undo();
            printf("%s after undo: b deleted=%d owner=%s pin=%s\n", [type UTF8String], [b isDeleted],
                   [named(c, @"owner") UTF8String], [named(c, @"pin") UTF8String]);
            CHECK(!onDarling || ([b isDeleted] && [c valueForKey: @"owner"] == b && [c valueForKey: @"pin"] == b));
            CHECK(!onDarling || [context save: NULL]);
            if (!onDarling)
                printf("%s save: %d\n", [type UTF8String], [context save: NULL]);
            printf("%s after save: b deleted=%d owner=%s pin=%s\n", [type UTF8String], [b isDeleted],
                   [named(c, @"owner") UTF8String], [named(c, @"pin") UTF8String]);
            // a later save of the object does not write what that save left out
            if (onDarling) {
                [manager disableUndoRegistration];
                [c setValue: @"later" forKey: @"name"];
                [context processPendingChanges];
                [manager enableUndoRegistration];
                CHECK([context save: NULL]);
            }
            psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model(NSNullifyDeleteRule)] autorelease];
            CHECK([psc addPersistentStoreWithType: type configuration: nil URL: file options: nil error: NULL] != nil);
            NSManagedObjectContext *reader = queueContext();
            [reader setPersistentStoreCoordinator: psc];
            NSArray *stored = [reader executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: NULL];
            CHECK(!onDarling || [stored count] == 2);
            for (NSManagedObject *node in stored) {
                printf("%s stored %s: owner=%s pin=%s\n", [type UTF8String], [[node valueForKey: @"name"] UTF8String],
                       [named(node, @"owner") UTF8String], [named(node, @"pin") UTF8String]);
                CHECK(!onDarling || ([named(node, @"owner") isEqual: @"nil"] && [named(node, @"pin") isEqual: @"nil"]));
            }
            [[NSFileManager defaultManager] removeItemAtURL: file error: NULL];
        }

        for (int i = 0; i < 20; i++)
            [[NSFileManager defaultManager] removeItemAtPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"cd-undo-rel-%d-%d.sqlite", getpid(), i]] error: NULL];
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
