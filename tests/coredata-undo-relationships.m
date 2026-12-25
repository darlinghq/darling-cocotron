// CFLAGS: -framework Foundation -framework CoreData
// Undo and redo of relationship changes, on both sides: every kind of relationship, the ways of changing one, together
// with insertions and deletions, after a save. What macOS does is not measured here (GUESS). Public API only.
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
@implementation Node
@end

static NSManagedObjectContext *context;
static NSUndoManager *manager;
static NSMutableArray *objects;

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
static NSManagedObjectModel *model(void) {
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

// The change, as one undo step: undone and redone it gives the states before and after it, and undone it leaves no
// changes. It ends undone.
static void step(int line, void (^change)(void)) {
    CHECK([context save: NULL]);
    [manager removeAllActions];
    NSString *before = state();
    change();
    [context processPendingChanges];
    NSString *after = state();
    for (int round = 0; round < 2; round++) {
        [context undo];
        [context processPendingChanges];
        if (![state() isEqual: before] || [manager canUndo] || [context hasChanges] || [[context updatedObjects] count] > 0) {
            printf("FAIL line %d undo %d: %s, expected %s\n", line, round, [state() UTF8String], [before UTF8String]);
            failures++;
        }
        if (round == 1)
            break;
        [context redo];
        [context processPendingChanges];
        if (![state() isEqual: after] || [manager canRedo]) {
            printf("FAIL line %d redo: %s, expected %s\n", line, [state() UTF8String], [after UTF8String]);
            failures++;
        }
    }
}

static void group(void (^change)(void)) {
    [manager beginUndoGrouping];
    change();
    [manager endUndoGrouping];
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
        NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"cd-undo-rel-%d.sqlite", getpid()]]];
        [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model()] autorelease];
        CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: NULL] != nil);
        context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: coordinator];
        manager = [[[NSUndoManager alloc] init] autorelease];
        [manager setGroupsByEvent: NO];
        [context setUndoManager: manager];

        Node *a = insert(@"a"), *b = insert(@"b"), *c = insert(@"c"), *d = insert(@"d");
        objects = [NSMutableArray arrayWithObjects: a, b, c, d, nil];
        [c setValue: a forKey: @"owner"];
        [c setValue: d forKey: @"spouse"];
        [c setValue: [NSSet setWithObject: a] forKey: @"tags"];
        [c setValue: a forKey: @"pin"];
        [a setValue: [NSSet setWithObject: c] forKey: @"stars"];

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

        // the same value records nothing, nor does a change while registration is off
        CHECK([context save: NULL]);
        [manager removeAllActions];
        [c setValue: a forKey: @"owner"];
        CHECK(![manager canUndo]);
        [manager disableUndoRegistration];
        [c setValue: b forKey: @"owner"];
        [manager enableUndoRegistration];
        CHECK(![manager canUndo]);
        [c setValue: a forKey: @"owner"];
        [manager removeAllActions];

        // one change per object in the notification
        CHECK([context save: NULL]);
        Watcher *watcher = [[[Watcher alloc] init] autorelease];
        [[NSNotificationCenter defaultCenter] addObserver: watcher selector: @selector(changed:)
                name: NSManagedObjectContextObjectsDidChangeNotification object: context];
        [c setValue: b forKey: @"owner"];
        [context processPendingChanges];
        [context undo];
        [context processPendingChanges];
        CHECK([watcher->updated containsObject: a] && [watcher->updated containsObject: b] && [watcher->updated containsObject: c]);
        [[NSNotificationCenter defaultCenter] removeObserver: watcher];

        // with a deletion or an insertion in the same event, in either order
        step(__LINE__, ^{ group(^{ [c setValue: b forKey: @"owner"]; [context deleteObject: b]; }); });
        step(__LINE__, ^{ group(^{ [context deleteObject: b]; [c setValue: d forKey: @"owner"]; }); });
        step(__LINE__, ^{ group(^{ [context deleteObject: c]; [a setValue: [NSSet setWithObject: d] forKey: @"items"]; }); });
        step(__LINE__, ^{ group(^{ Node *e = insert(@"e"); [c setValue: e forKey: @"owner"]; [e setValue: d forKey: @"pin"]; }); });

        // after the object a step would point at was deleted and saved
        CHECK([context save: NULL]);
        [manager removeAllActions];
        [c setValue: b forKey: @"owner"];
        CHECK([context save: NULL]);
        group(^{ [context deleteObject: a]; });
        CHECK([context save: NULL]);
        [context undo];
        [context undo];
        CHECK([c valueForKey: @"owner"] == nil && [[b valueForKey: @"items"] count] == 0);
        CHECK([context save: NULL]);

        // after a refresh that turned the objects back to their saved state
        [manager removeAllActions];
        [c setValue: d forKey: @"owner"];
        [context refreshObject: c mergeChanges: NO];
        [context refreshObject: d mergeChanges: NO];
        [context undo];
        CHECK([c valueForKey: @"owner"] == nil && [[d valueForKey: @"items"] count] == 0);
        CHECK([context save: NULL]);
        [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
