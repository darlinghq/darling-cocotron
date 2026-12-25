// CFLAGS: -framework CoreData -framework Foundation
// The primitive value of a relationship is the related object or the set of them; setting it between willChange and
// didChange keeps the inverse, without them nothing is told. The expectations are those of a black-box probe of the
// public API on macOS 26.7.3. Public API only. Prints PASS when everything holds.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Owner : NSManagedObject
@property(nonatomic, retain) NSMutableSet *primitiveItems;
- (void) attach: (NSManagedObject *) item;
@end
@implementation Owner
@dynamic primitiveItems;
- (void) attach: (NSManagedObject *) item {
    NSSet *added = [NSSet setWithObject: item];
    [self willChangeValueForKey: @"items" withSetMutation: NSKeyValueUnionSetMutation usingObjects: added];
    [[self primitiveValueForKey: @"items"] addObject: item];
    [self didChangeValueForKey: @"items" withSetMutation: NSKeyValueUnionSetMutation usingObjects: added];
}
@end

// counts the notifications of the keys it observes, and may act on the first one
@interface Counter : NSObject {
@public
    int count;
    void (^first)(void);
}
@end
@implementation Counter
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    if (count++ == 0 && first != NULL)
        first();
}
@end

// a scalar property whose primitive is an object, and an attribute named like the primitive of another
@interface Odd : NSManagedObject
@property(nonatomic) float length;
@property(nonatomic, retain) NSNumber *primitiveLength;
@end
@implementation Odd
@dynamic length, primitiveLength;
@end

@interface Item : NSManagedObject
@property(nonatomic, retain) NSString *primitiveName;
@property(nonatomic, retain) NSManagedObject *primitiveOwner;
- (void) moveTo: (NSManagedObject *) owner;
- (void) handOverTo: (NSManagedObject *) owner;
@end
@implementation Item
// takes itself out of the old owner first, inside its own pair
- (void) handOverTo: (NSManagedObject *) owner {
    [self willChangeValueForKey: @"owner"];
    [[[self valueForKey: @"owner"] mutableSetValueForKey: @"items"] removeObject: self];
    [self setPrimitiveValue: owner forKey: @"owner"];
    [self didChangeValueForKey: @"owner"];
}
@dynamic primitiveName, primitiveOwner;
- (void) moveTo: (NSManagedObject *) owner {
    [self willChangeValueForKey: @"owner"];
    [self setPrimitiveValue: owner forKey: @"owner"];
    [self didChangeValueForKey: @"owner"];
}
@end

static NSManagedObjectModel *model(void) {
    NSEntityDescription *owner = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    [owner setName: @"Owner"];
    [owner setManagedObjectClassName: @"Owner"];
    [item setName: @"Item"];
    [item setManagedObjectClassName: @"Item"];
    NSAttributeDescription *ownerName = [[[NSAttributeDescription alloc] init] autorelease];
    NSAttributeDescription *itemName = [[[NSAttributeDescription alloc] init] autorelease];
    NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *back = [[[NSRelationshipDescription alloc] init] autorelease];
    [ownerName setName: @"name"];
    [ownerName setAttributeType: NSStringAttributeType];
    [itemName setName: @"name"];
    [itemName setAttributeType: NSStringAttributeType];
    [items setName: @"items"];
    [items setDestinationEntity: item];
    [items setMaxCount: 0];
    [back setName: @"owner"];
    [back setDestinationEntity: owner];
    [back setMaxCount: 1];
    [items setInverseRelationship: back];
    [back setInverseRelationship: items];
    [owner setProperties: @[ownerName, items]];
    [item setProperties: @[itemName, back]];
    NSEntityDescription *special = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *odd = [[[NSEntityDescription alloc] init] autorelease];
    [special setName: @"Special"];
    [special setManagedObjectClassName: @"Item"];
    [item setSubentities: @[special]];
    NSAttributeDescription *length = [[[NSAttributeDescription alloc] init] autorelease];
    NSAttributeDescription *tag = [[[NSAttributeDescription alloc] init] autorelease];
    NSAttributeDescription *primitiveTag = [[[NSAttributeDescription alloc] init] autorelease];
    [length setName: @"length"];
    [length setAttributeType: NSFloatAttributeType];
    [tag setName: @"tag"];
    [tag setAttributeType: NSStringAttributeType];
    [primitiveTag setName: @"primitiveTag"];
    [primitiveTag setAttributeType: NSStringAttributeType];
    [odd setName: @"Odd"];
    [odd setManagedObjectClassName: @"Odd"];
    // Darling only: what macOS makes of an attribute named like a primitive accessor was not looked at
    [odd setProperties: [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"]
        ? @[length, tag, primitiveTag] : @[length]];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities: @[owner, item, special, odd]];
    return m;
}

static NSManagedObjectContext *contextOn(NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model()] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static id named(NSManagedObjectContext *context, NSString *entity, NSString *name) {
    NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName: entity inManagedObjectContext: context];
    [object setValue: name forKey: @"name"];
    return object;
}

static BOOL refused(NSManagedObject *object, id value) {
    @try {
        [object setPrimitiveValue: value forKey: @"owner"];
    } @catch (NSException *e) {
        return [[e name] isEqual: NSInvalidArgumentException];
    }
    return NO;
}

static void will(NSManagedObject *object, NSString *key) { [object willChangeValueForKey: key]; }
static void did(NSManagedObject *object, NSString *key) { [object didChangeValueForKey: key]; }

static BOOL holds(NSManagedObject *owner, NSManagedObject *item) {
    return [[owner valueForKey: @"items"] containsObject: item];
}

static void checkPairs(NSURL *url) {
    NSManagedObjectContext *context = contextOn(url);
    Owner *a = named(context, @"Owner", @"a"), *b = named(context, @"Owner", @"b"), *c = named(context, @"Owner", @"c");
    Item *x = named(context, @"Item", @"x"), *y = named(context, @"Item", @"y");

    // nil in a pair, to-one and to-many
    [x setValue: a forKey: @"owner"];
    will(x, @"owner");
    [x setPrimitiveValue: nil forKey: @"owner"];
    did(x, @"owner");
    CHECK(!holds(a, x));
    [y setValue: a forKey: @"owner"];
    will(a, @"items");
    [a setPrimitiveValue: nil forKey: @"items"];
    did(a, @"items");
    CHECK([y valueForKey: @"owner"] == nil);

    // a pair inside a pair
    [x setValue: a forKey: @"owner"];
    will(x, @"owner");
    [x setPrimitiveValue: b forKey: @"owner"];
    will(x, @"owner");
    did(x, @"owner");
    did(x, @"owner");
    CHECK(!holds(a, x) && holds(b, x));

    // a set after the inner pair
    [x setValue: a forKey: @"owner"];
    will(x, @"owner");
    will(x, @"owner");
    did(x, @"owner");
    [x setPrimitiveValue: b forKey: @"owner"];
    did(x, @"owner");
    CHECK(!holds(a, x) && holds(b, x));

    // an accessor that leaves the old owner's items first: each side hears once
    Counter *both = [[[Counter alloc] init] autorelease];
    for (Owner *owner in @[b, c])
        [owner addObserver: both forKeyPath: @"items" options: 0 context: NULL];
    [x handOverTo: c];
    CHECK(both->count == 2 && holds(c, x) && !holds(b, x));
    for (Owner *owner in @[b, c])
        [owner removeObserver: both forKeyPath: @"items"];

    // each side hears once, and one that keeps its members not at all
    [y setValue: a forKey: @"owner"];
    Counter *counter = [[[Counter alloc] init] autorelease];
    for (Owner *owner in @[a, b, c])
        [owner addObserver: counter forKeyPath: @"items" options: 0 context: NULL];
    [x moveTo: a];
    CHECK(counter->count == 2);
    [a setValue: [NSSet setWithObjects: x, y, nil] forKey: @"items"];
    CHECK(counter->count == 3);
    for (Owner *owner in @[a, b, c])
        [owner removeObserver: counter forKeyPath: @"items"];

    // an observer that changes the relationship again
    Counter *mover = [[[Counter alloc] init] autorelease];
    mover->first = ^{ [x setValue: c forKey: @"owner"]; };
    [x addObserver: mover forKeyPath: @"owner" options: 0 context: NULL];
    [x moveTo: b];
    [x removeObserver: mover forKeyPath: @"owner"];
    CHECK([x valueForKey: @"owner"] == c && holds(c, x) && !holds(a, x) && !holds(b, x));

    // a relationship of the superentity
    Item *special = named(context, @"Special", @"s");
    [special moveTo: b];
    CHECK([special primitiveValueForKey: @"owner"] == b && holds(b, special));

    Odd *odd = [NSEntityDescription insertNewObjectForEntityForName: @"Odd" inManagedObjectContext: context];
    odd.length = 2;
    CHECK([odd.primitiveLength floatValue] == 2);
    if ([[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"]) {
        [odd setValue: @"own" forKey: @"primitiveTag"];
        CHECK([[odd performSelector: @selector(primitiveTag)] isEqual: @"own"]);
    }

    // no object without a context gives out an ID
    NSEntityDescription *entity = [[[[context persistentStoreCoordinator] managedObjectModel] entitiesByName] objectForKey: @"Item"];
    NSEntityDescription *owners = [[[[context persistentStoreCoordinator] managedObjectModel] entitiesByName] objectForKey: @"Owner"];
    Item *loose = [[[Item alloc] initWithEntity: entity insertIntoManagedObjectContext: nil] autorelease];
    Owner *keeper = [[[Owner alloc] initWithEntity: owners insertIntoManagedObjectContext: nil] autorelease];
    [loose setValue: keeper forKey: @"owner"];
    CHECK(![[[loose changedValues] objectForKey: @"owner"] isKindOfClass: [NSManagedObjectID class]]);
}

int main(void) {
    @autoreleasepool {
        NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"cd-primitive-%d.sqlite", getpid()]]];
        [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
        NSError *error = nil;
        NSManagedObjectContext *context = contextOn(url);
        Owner *a = named(context, @"Owner", @"a"), *b = named(context, @"Owner", @"b");
        Item *x = named(context, @"Item", @"x"), *y = named(context, @"Item", @"y");
        CHECK([context save: &error]);

        // custom accessors
        [x moveTo: a];
        CHECK([x primitiveValueForKey: @"owner"] == a && [x valueForKey: @"owner"] == a);
        CHECK([[a valueForKey: @"items"] containsObject: x]);
        CHECK([[x changedValues] objectForKey: @"owner"] == a);
        CHECK([[context updatedObjects] containsObject: x] && [[context updatedObjects] containsObject: a]);
        [b attach: y];
        CHECK([[b primitiveValueForKey: @"items"] containsObject: y] && [[b primitiveValueForKey: @"items"] count] == 1);
        CHECK([y valueForKey: @"owner"] == b);
        CHECK([context save: &error]);
        CHECK([[[a committedValuesForKeys: @[@"items"]] objectForKey: @"items"] containsObject: x]);

        // without willChange and didChange: the value changes, the inverse and the change tracking do not
        [y setPrimitiveValue: a forKey: @"owner"];
        CHECK([y valueForKey: @"owner"] == a);
        CHECK([[b valueForKey: @"items"] containsObject: y] && ![[a valueForKey: @"items"] containsObject: y]);
        CHECK(![context hasChanges]);
        NSMutableSet *given = [NSMutableSet setWithObject: x];
        [b setPrimitiveValue: given forKey: @"items"];
        [given addObject: y];
        CHECK([[b valueForKey: @"items"] count] == 1 && [[b valueForKey: @"items"] containsObject: x]);
        NSMutableSet *live = [b primitiveValueForKey: @"items"];
        [live addObject: y];
        CHECK([live count] == 2 && [[b valueForKey: @"items"] containsObject: y]);
        [live removeObject: x];
        CHECK([[b valueForKey: @"items"] count] == 1);
        [a setPrimitiveValue: nil forKey: @"items"];
        CHECK([a primitiveValueForKey: @"items"] != nil && [[a primitiveValueForKey: @"items"] count] == 0);

        // the generated primitive accessors of an attribute and of relationships
        CHECK([x.primitiveName isEqual: @"x"] && x.primitiveOwner == a && [b.primitiveItems count] == 1);
        [x willChangeValueForKey: @"owner"];
        x.primitiveOwner = b;
        [x didChangeValueForKey: @"owner"];
        CHECK([x valueForKey: @"owner"] == b && [[b valueForKey: @"items"] containsObject: x]);
        x.primitiveName = @"renamed";
        CHECK([[x valueForKey: @"name"] isEqual: @"renamed"]);
        x.primitiveName = @"x";
        [x willChangeValueForKey: @"owner"];
        x.primitiveOwner = a;
        [x didChangeValueForKey: @"owner"];

        // one undo step takes back a custom accessor's change on every side
        CHECK([context save: &error]);
        NSUndoManager *undo = [[[NSUndoManager alloc] init] autorelease];
        [undo setGroupsByEvent: NO];
        [context setUndoManager: undo];
        [undo beginUndoGrouping];
        [x moveTo: b];
        [context processPendingChanges];
        [undo endUndoGrouping];
        [context undo];
        CHECK([x valueForKey: @"owner"] == a && [[a valueForKey: @"items"] containsObject: x]);
        CHECK(![[b valueForKey: @"items"] containsObject: x]);
        [context setUndoManager: nil];

        // a new object's primitive value is saved for its own side
        Item *n = named(context, @"Item", @"n");
        [n setPrimitiveValue: a forKey: @"owner"];
        CHECK([context save: &error]);

        // what cannot be resolved in this context is not stored
        NSManagedObjectContext *other = contextOn(url);
        CHECK(refused(x, named(other, @"Owner", @"elsewhere")));
        CHECK(refused(x, [b objectID]));
        CHECK(refused(x, @"text"));
        CHECK(refused(x, y));
        CHECK([x valueForKey: @"owner"] == a);

        // what was saved is read back
        NSManagedObjectContext *reopened = contextOn(url);
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        NSArray *found = [reopened executeFetchRequest: request error: &error];
        CHECK([found count] == 3);
        if ([found count] == 3) {
            NSManagedObject *added = found[0], *first = found[1], *second = found[2];
            CHECK([[[added valueForKey: @"owner"] valueForKey: @"name"] isEqual: @"a"]);
            CHECK([[[first primitiveValueForKey: @"owner"] valueForKey: @"name"] isEqual: @"a"]);
            CHECK([[[second valueForKey: @"owner"] valueForKey: @"name"] isEqual: @"b"]);
            CHECK([[[[second valueForKey: @"owner"] primitiveValueForKey: @"items"] anyObject] isEqual: second]);
        }
        NSURL *pairs = [NSURL fileURLWithPath: [[url path] stringByAppendingString: @"-pairs"]];
        [[NSFileManager defaultManager] removeItemAtURL: pairs error: NULL];
        checkPairs(pairs);
        [[NSFileManager defaultManager] removeItemAtURL: pairs error: NULL];
        [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    }
    if (failures == 0) puts("PASS");
    return failures != 0;
}
