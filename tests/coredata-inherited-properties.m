// CFLAGS: -framework CoreData -framework Foundation
// A sub-entity has copies of the properties its superentities declare: in the model, in objects (defaults,
// accessors, relationships from both sides, undo, validation), in the SQLite and XML stores and after archiving.
// The expectations are those of a black-box probe of the public API on macOS 15.8.3 and 26.7.3. The last case opens
// a store that has no values for inherited properties, as one written before sub-entities had them. Public API only.
// Not covered, a known bug: undo does not take back a change of a relationship, inherited or not.
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Folder : NSManagedObject
@property(nonatomic, retain) NSString *label;
@property(nonatomic, retain) NSSet *items;
@end
@implementation Folder
@dynamic label, items;
@end
@interface Note : NSManagedObject
@property(nonatomic, retain) NSString *title;
@property(nonatomic) int32_t tally;
@property(nonatomic, retain) Folder *owner;
@end
@implementation Note
@dynamic title, tally, owner;
@end
@interface Sketch : Note
@property(nonatomic, retain) NSString *extra;
@end
@implementation Sketch
@dynamic extra;
@end
// the class of a sub-entity of Note that does not inherit from Note
@interface Clipping : NSManagedObject
@end
@implementation Clipping
@end

static NSEntityDescription *Parent, *Child, *Grand, *Loose, *Other;

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type, id value, BOOL optional) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName: name];
    [a setAttributeType: type];
    [a setDefaultValue: value];
    [a setOptional: optional];
    return a;
}

static NSEntityDescription *entity(NSString *name, NSString *className) {
    NSEntityDescription *e = [[[NSEntityDescription alloc] init] autorelease];
    [e setName: name];
    [e setManagedObjectClassName: className];
    return e;
}

// flat: the same entities without the hierarchy, so that the sub-entities have only their own properties
static NSManagedObjectModel *model(BOOL flat) {
    Parent = entity(@"Parent", @"Note");
    Child = entity(@"Child", @"Sketch");
    Grand = entity(@"Grand", @"Sketch");
    Loose = entity(@"Loose", @"Clipping");
    Other = entity(@"Other", @"Folder");
    NSRelationshipDescription *owner = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
    [owner setName: @"owner"];
    [owner setDestinationEntity: Other];
    [owner setMaxCount: 1];
    [items setName: @"items"];
    [items setDestinationEntity: Parent];
    [items setMaxCount: 0];
    [owner setInverseRelationship: items];
    [items setInverseRelationship: owner];
    [Parent setProperties: @[attribute(@"title", NSStringAttributeType, @"parent-title", NO),
                             attribute(@"tally", NSInteger32AttributeType, @7, YES), owner]];
    [Child setProperties: @[attribute(@"extra", NSStringAttributeType, @"child-extra", YES)]];
    [Other setProperties: @[attribute(@"label", NSStringAttributeType, nil, YES), items]];
    if (!flat) {
        [Child setSubentities: @[Grand]];
        [Parent setSubentities: @[Child, Loose]];
    }
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities: @[Parent, Child, Grand, Loose, Other]];
    return m;
}

static NSArray *sorted(NSArray *names) { return [names sortedArrayUsingSelector: @selector(compare:)]; }

static void checkEntities(NSManagedObjectModel *m) {
    NSDictionary *entities = [m entitiesByName];
    NSEntityDescription *parent = entities[@"Parent"];
    for (NSString *name in @[@"Child", @"Grand", @"Loose"]) {
        NSEntityDescription *e = entities[name];
        NSArray *all = [name isEqual: @"Loose"] ? @[@"owner", @"tally", @"title"] : @[@"extra", @"owner", @"tally", @"title"];
        CHECK([sorted([[e propertiesByName] allKeys]) isEqual: all]);
        CHECK([sorted([[e properties] valueForKey: @"name"]) isEqual: all]);
        CHECK([[e attributesByName] count] == [all count] - 1 && [[e relationshipsByName] count] == 1);
        for (NSString *key in @[@"title", @"tally", @"owner"]) {
            NSPropertyDescription *mine = [e propertiesByName][key], *theirs = [parent propertiesByName][key];
            CHECK(mine != theirs && [mine isEqual: theirs] && [mine entity] == e);
        }
    }
    NSRelationshipDescription *owner = [entities[@"Child"] relationshipsByName][@"owner"];
    NSRelationshipDescription *inverse = [owner inverseRelationship];
    CHECK([[inverse name] isEqual: @"items"] && [inverse entity] == entities[@"Other"]);
    CHECK([inverse destinationEntity] == parent);
    CHECK([inverse inverseRelationship] == [parent relationshipsByName][@"owner"]);
    CHECK([inverse inverseRelationship] != owner);
}

// The copies follow later changes of the hierarchy, in either order, and a name declared twice is listed once.
static void checkChanges(void) {
    for (int subFirst = 0; subFirst < 2; subFirst++) {
        NSEntityDescription *p = entity(@"Parent", @"Note"), *c = entity(@"Child", @"Sketch");
        if (subFirst)
            [p setSubentities: @[c]];
        [p setProperties: @[attribute(@"title", NSStringAttributeType, nil, YES)]];
        if (!subFirst)
            [p setSubentities: @[c]];
        CHECK([sorted([[c propertiesByName] allKeys]) isEqual: @[@"title"]]);
        [p setProperties: @[attribute(@"title", NSStringAttributeType, nil, YES), attribute(@"later", NSStringAttributeType, nil, YES)]];
        CHECK([sorted([[c propertiesByName] allKeys]) isEqual: (@[@"later", @"title"])]);
        [p setSubentities: @[]];
        CHECK([[c propertiesByName] count] == 0);

        NSEntityDescription *q = entity(@"Parent", @"Note"), *d = entity(@"Child", @"Sketch");
        if (subFirst)
            [q setSubentities: @[d]];
        [q setProperties: @[attribute(@"title", NSStringAttributeType, nil, YES)]];
        [d setProperties: @[attribute(@"title", NSStringAttributeType, nil, YES)]];
        if (!subFirst)
            [q setSubentities: @[d]];
        CHECK([sorted([[d properties] valueForKey: @"name"]) isEqual: @[@"title"]]);
    }
}

// Properties of every kind, set after the sub-entity has its copies or wired by a merge, reach the copies. Looked at
// before any coordinator has the model, which would bring them up to date again.
static void checkMerge(void) {
    NSManagedObjectModel *source = model(NO);
    NSFetchedPropertyDescription *found = [[[NSFetchedPropertyDescription alloc] init] autorelease];
    [found setName: @"found"];
    // macOS refuses a request made by name here. GUESS: the "entity model mismatch" macOS 26.7.3 raises is for
    // merging a fetched property, so one is merged on Darling only.
    BOOL onDarling = [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
    NSFetchRequest *others = [[[NSFetchRequest alloc] init] autorelease];
    [others setEntity: Other];
    [found setFetchRequest: others];
    NSExpressionDescription *computed = [[[NSExpressionDescription alloc] init] autorelease];
    [computed setName: @"computed"];
    [computed setExpression: [NSExpression expressionForConstantValue: @1]];
    [Parent setProperties: [[Parent properties] arrayByAddingObjectsFromArray: onDarling ? @[found, computed] : @[computed]]];

    NSManagedObjectModel *merged = [NSManagedObjectModel modelByMergingModels: @[source]];
    NSDictionary *entities = [merged entitiesByName];
    for (NSString *name in @[@"Child", @"Grand", @"Loose"]) {
        NSDictionary *properties = [entities[name] propertiesByName];
        CHECK([properties[@"owner"] destinationEntity] == entities[@"Other"]);
        CHECK([properties[@"owner"] inverseRelationship] == [entities[@"Other"] relationshipsByName][@"items"]);
        CHECK(!onDarling || [[properties[@"found"] fetchRequest] entity] == entities[@"Other"]);
        CHECK([[properties[@"computed"] expression] isEqual: [NSExpression expressionForConstantValue: @1]]);
    }
}

static NSManagedObjectContext *contextFor(NSManagedObjectModel *m, NSString *type, NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: m] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: type configuration: nil URL: url options: nil error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static id insert(NSString *name, NSManagedObjectContext *context) {
    return [NSEntityDescription insertNewObjectForEntityForName: name inManagedObjectContext: context];
}

// A parent's property changed after the sub-entity took its copy reaches the copy when the model comes into use.
// GUESS: macOS may make the change show at once.
static void checkInUse(void) {
    NSManagedObjectModel *m = model(NO);
    [[Parent attributesByName][@"tally"] setDefaultValue: @11];
    NSManagedObjectContext *context = contextFor(m, NSInMemoryStoreType, nil);
    CHECK([[[Grand attributesByName][@"tally"] defaultValue] isEqual: @11]);
    CHECK([[insert(@"Child", context) valueForKey: @"tally"] intValue] == 11);
}

static void checkObjects(NSManagedObjectModel *m) {
    NSManagedObjectContext *context = contextFor(m, NSInMemoryStoreType, nil);
    for (NSString *name in @[@"Child", @"Grand", @"Parent", @"Loose"]) {
        NSManagedObject *object = insert(name, context);
        CHECK([[object valueForKey: @"title"] isEqual: @"parent-title"]);
        CHECK([[object valueForKey: @"tally"] intValue] == 7 && [object valueForKey: @"owner"] == nil);
        if ([name isEqual: @"Loose"])
            continue;
        Note *note = (Note *) object;
        Folder *folder = insert(@"Other", context);
        CHECK([note.title isEqual: @"parent-title"] && note.tally == 7);
        note.title = @"set";
        note.tally = 9;
        note.owner = folder;
        CHECK([[object valueForKey: @"title"] isEqual: @"set"] && [[object valueForKey: @"tally"] intValue] == 9);
        CHECK(note.owner == folder && [folder.items containsObject: note]);
        if (![name isEqual: @"Parent"])
            CHECK([[object valueForKey: @"extra"] isEqual: @"child-extra"]);
    }

    context = contextFor(m, NSInMemoryStoreType, nil);
    Sketch *child = insert(@"Child", context);
    Folder *a = insert(@"Other", context), *b = insert(@"Other", context);
    [child setValue: a forKey: @"owner"];
    CHECK([a.items containsObject: child]);
    Sketch *grand = insert(@"Grand", context);
    [[b mutableSetValueForKey: @"items"] addObject: grand];
    CHECK(grand.owner == b);

    NSError *error = nil;
    CHECK([context save: &error]);
    NSUndoManager *undo = [[[NSUndoManager alloc] init] autorelease];
    [undo setGroupsByEvent: NO];
    [context setUndoManager: undo];
    [undo beginUndoGrouping];
    child.title = @"changed";
    [context processPendingChanges];
    [undo endUndoGrouping];
    [context undo];
    CHECK([child.title isEqual: @"parent-title"]);

    child.title = nil;
    CHECK(![context save: &error]);
    CHECK([[error domain] isEqual: NSCocoaErrorDomain] && [error code] == NSValidationMissingMandatoryPropertyError);
    CHECK([[error userInfo][NSValidationKeyErrorKey] isEqual: @"title"]);
    CHECK([error userInfo][NSValidationObjectErrorKey] == child);
}

static NSArray *fetch(NSManagedObjectContext *context, NSString *name, BOOL subentities) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: name];
    [request setIncludesSubentities: subentities];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"tally" ascending: YES]]];
    return [context executeFetchRequest: request error: NULL];
}

static NSURL *temporaryStore(void) {
    return [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]]];
}

static void checkStore(NSString *type) {
    NSURL *url = temporaryStore();
    NSError *error = nil;
    @autoreleasepool {
        NSManagedObjectContext *context = contextFor(model(NO), type, url);
        Folder *folder = insert(@"Other", context);
        folder.label = @"the-other";
        int tally = 1;
        for (NSString *name in @[@"Parent", @"Child", @"Grand"]) {
            Note *note = insert(name, context);
            note.title = [name stringByAppendingString: @"-title"];
            note.tally = tally++;
            note.owner = folder;
        }
        CHECK([context save: &error]);
    }
    NSManagedObjectContext *context = contextFor(model(NO), type, url);
    NSArray *all = fetch(context, @"Parent", YES);
    CHECK([[all valueForKeyPath: @"entity.name"] isEqual: (@[@"Parent", @"Child", @"Grand"])]);
    CHECK([[all valueForKey: @"title"] isEqual: (@[@"Parent-title", @"Child-title", @"Grand-title"])]);
    for (Note *note in all)
        CHECK([note.owner.label isEqual: @"the-other"]);
    CHECK([all count] == 3 && [[all[1] valueForKey: @"extra"] isEqual: @"child-extra"]);
    CHECK([[fetch(context, @"Parent", NO) valueForKeyPath: @"entity.name"] isEqual: @[@"Parent"]]);
    CHECK([fetch(context, @"Child", YES) count] == 2 && [fetch(context, @"Child", NO) count] == 1);
    Folder *folder = [[context executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Other"] error: NULL] firstObject];
    CHECK([sorted([[folder.items allObjects] valueForKeyPath: @"entity.name"]) isEqual: (@[@"Child", @"Grand", @"Parent"])]);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Parent"];
    [request setPredicate: [NSPredicate predicateWithFormat: @"tally > 1 AND owner.label == %@", @"the-other"]];
    CHECK([context countForFetchRequest: request error: NULL] == 2);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// Without the hierarchy the sub-entities store their own properties only, which is what a store written before
// they had inherited ones holds.
static void checkOldStore(void) {
    NSURL *url = temporaryStore();
    NSError *error = nil;
    @autoreleasepool {
        NSManagedObjectContext *context = contextFor(model(YES), NSSQLiteStoreType, url);
        [insert(@"Child", context) setValue: @"kept" forKey: @"extra"];
        CHECK([context save: &error]);
    }
    NSManagedObjectContext *context = contextFor(model(NO), NSSQLiteStoreType, url);
    NSManagedObject *child = [fetch(context, @"Child", YES) firstObject];
    CHECK([[child valueForKey: @"extra"] isEqual: @"kept"]);
    CHECK(child != nil && [child valueForKey: @"title"] == nil && [child valueForKey: @"owner"] == nil);
    [child setValue: @"now" forKey: @"title"];
    CHECK([context save: &error]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// The inherited relationship leads out of a configuration with the sub-entities only, which the store refuses as it
// does for a relationship of their own. GUESS: what macOS does with such a configuration.
static void checkConfiguration(void) {
    NSManagedObjectModel *m = model(NO);
    [m setEntities: @[Child, Grand] forConfiguration: @"ChildOnly"];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: m] autorelease];
    NSURL *url = temporaryStore();
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: @"ChildOnly" URL: url
                                          options: nil error: &error] == nil);
    CHECK([error code] == NSPersistentStoreIncompatibleSchemaError);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// A store of such a configuration that exists already still opens and saves; a value it cannot hold fails the save.
static void checkExistingConfiguration(void) {
    NSURL *url = temporaryStore();
    NSError *error = nil;
    for (int flat = 1; flat >= 0; flat--) {
        @autoreleasepool {
            NSManagedObjectModel *m = model(flat);
            [Parent setProperties: [[Parent properties] arrayByAddingObject: attribute(@"amount", NSUndefinedAttributeType, nil, YES)]];
            [m setEntities: @[Child, Grand] forConfiguration: @"ChildOnly"];
            NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: m] autorelease];
            CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: @"ChildOnly" URL: url
                                                  options: nil error: &error] != nil);
            NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
            [context setPersistentStoreCoordinator: coordinator];
            NSManagedObject *child = insert(@"Child", context);
            [child setValue: @"kept" forKey: @"extra"];
            CHECK([context save: &error]);
            if (!flat) {
                [child setValue: [NSDecimalNumber one] forKey: @"amount"];
                CHECK(![context save: &error]);
            }
        }
    }
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

int main(void) {
    @autoreleasepool {
        NSManagedObjectModel *m = model(NO);
        checkEntities(m);
        checkChanges();
        checkMerge();
        checkInUse();
        checkObjects(m);
        checkEntities(m); // in use
        checkStore(NSSQLiteStoreType);
        checkStore(NSXMLStoreType);
        checkOldStore();
        checkConfiguration();
        checkExistingConfiguration();

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: model(NO) requiringSecureCoding: NO error: NULL];
        NSManagedObjectModel *copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];
        CHECK(copy != nil);
        checkEntities(copy);
        checkObjects(copy);

        if (!failures)
            puts("PASS: inherited properties");
    }
    return failures;
}
