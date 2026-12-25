// CFLAGS: -framework Foundation -framework CoreData
// What an NSManagedObject tells about its own changes and the callbacks around undo, refresh, rollback and deletion.
// Public API only. "OPEN" lines are behaviour the documentation leaves open: they are printed, not checked.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSMutableArray *prepared, *intact;
static NSMutableDictionary *events;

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
    NSString *name = [self valueForKey: @"name"];
    [prepared addObject: name];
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

int main(void) {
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
        [node setProperties: @[attribute(@"name", NO), attribute(@"scratch", YES), owner, items]];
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
        CHECK([prepared isEqual: (@[@"a", @"b"])]);
        printf("OPEN prepareForDeletion saw relationships of: %s\n", [[intact description] UTF8String]);
        CHECK([intact containsObject: @"a"]);

        [events removeAllObjects];
        [context undo];
        [context processPendingChanges];
        CHECK(![a isDeleted]);
        CHECK(flagsOf(@"a") & NSSnapshotEventUndoDeletion);
        printf("OPEN undo of a deletion: %s\n", [[events description] UTF8String]);

        [events removeAllObjects];
        [prepared removeAllObjects];
        [context redo];
        [context processPendingChanges];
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
        printf("OPEN undo of an insertion: %s, hasChanges %d\n", [[events description] UTF8String], [c hasChanges]);
    }
    printf(failures == 0 ? "PASS\n" : "FAIL\n");
    return failures != 0;
}
