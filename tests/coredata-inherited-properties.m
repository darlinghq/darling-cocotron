// CFLAGS: -framework CoreData -framework Foundation -lsqlite3
// A sub-entity has copies of the properties its superentities declare: in the model, in objects (defaults,
// accessors, relationships from both sides, undo, validation), in the SQLite and XML stores and after archiving.
// The expectations are those of a black-box probe of the public API on macOS 15.8.3 and 26.7.3. The last case opens
// a store that has no values for inherited properties, as one written before sub-entities had them. Public API only.
#import <CoreData/CoreData.h>
#include <sqlite3.h>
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
    [Parent setProperties: [[Parent properties] arrayByAddingObject: found]];
    // macOS 26.7.3 takes a request only from a property of the model that has the request's entity
    NSFetchRequest *others = [[[NSFetchRequest alloc] init] autorelease];
    [others setEntity: Other];
    [found setFetchRequest: others];

    NSManagedObjectModel *merged = [NSManagedObjectModel modelByMergingModels: @[source]];
    NSDictionary *entities = [merged entitiesByName];
    for (NSString *name in @[@"Child", @"Grand", @"Loose"]) {
        NSDictionary *properties = [entities[name] propertiesByName];
        CHECK([properties[@"owner"] destinationEntity] == entities[@"Other"]);
        CHECK([properties[@"owner"] inverseRelationship] == [entities[@"Other"] relationshipsByName][@"items"]);
        CHECK([[properties[@"found"] fetchRequest] entity] == entities[@"Other"]);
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
// they had inherited ones holds. Only Darling's earlier store layout has such stores: these are two of them, dumps
// of what that library wrote for the flat model (the second for its "ChildOnly" configuration), each with one Child.
static const char oldPlainStore[] =
    "BEGIN TRANSACTION; "
    "CREATE TABLE darling_metadata(format TEXT NOT NULL,version INTEGER NOT NULL,uuid TEXT NOT NULL,model BLOB NOT NULL,revis"
    "ion INTEGER NOT NULL); "
    "INSERT INTO darling_metadata VALUES('DarlingCoreData',1,'D3AE8262-149C-4997-9741-8F3AF3F38C42',x'62706c6973743030a5010c0"
    "f1325a3020304554368696c6456536b65746368a105a6060708090a0b5565787472610908596174747269627574651102bc5b6368696c642d6578747"
    "261a30d030e554772616e64a0a3101112554c6f6f736558436c697070696e67a0a3141516554f7468657256466f6c646572a2171fa71807081b1c1d1"
    "e556974656d7309085c72656c6174696f6e7368697056506172656e74556f776e65721000a6200708092324556c6162656c09081102bca0a31c26275"
    "44e6f7465a3282c32a71d07081b14182b09081001a62d07080930315574616c6c79090810c81007a6330808093637557469746c6508081102bc5c706"
    "172656e742d7469746c650008000e00120018001f00210028002e002f0030003a003d0049004d005300540058005e00670068006c00720079007c008"
    "4008a008b008c009900a000a600a800af00b500b600b700ba00bb00bf00c400c800d000d100d200d400db00e100e200e300e500e700ee00f400f500f"
    "600f90000000000000201000000000000003800000000000000000000000000000106',1); "
    "CREATE TABLE darling_objects(identifier TEXT PRIMARY KEY,entity TEXT NOT NULL,revision INTEGER NOT NULL); "
    "INSERT INTO darling_objects VALUES('Child/1','Child',1); "
    "CREATE TABLE darling_values(object TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,key TEXT NOT N"
    "ULL,kind INTEGER NOT NULL,integer_value INTEGER,real_value REAL,bytes_value BLOB,PRIMARY KEY(object,key)); "
    "INSERT INTO darling_values VALUES('Child/1','extra',700,NULL,NULL,x'6b657074'); "
    "CREATE TABLE darling_edges(source TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,key TEXT NOT NU"
    "LL,target TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,PRIMARY KEY(source,key,target)); "
    "CREATE TABLE darling_counters(entity TEXT PRIMARY KEY,last INTEGER NOT NULL); "
    "INSERT INTO darling_counters VALUES('Child',1); "
    "CREATE TABLE darling_version_hashes(entity TEXT PRIMARY KEY,hash BLOB NOT NULL); "
    "INSERT INTO darling_version_hashes VALUES('Other',x'a2f4f4ff01ba4752d9102b41bb310f6cc298a370a707115eb9ef80adcf1d10c7'); "
    "INSERT INTO darling_version_hashes VALUES('Parent',x'42a83680ce701c1b54fee763b9c19568b01e0fa78633741127a7797545c8b0e2'); "
    "INSERT INTO darling_version_hashes VALUES('Loose',x'9e1edae9a865756ddb2485107491d0af736e2dae0e2049ddcad0f6b189fd8edd'); "
    "INSERT INTO darling_version_hashes VALUES('Grand',x'5806a1429583bb1751104dda5d979a563ba72b9375d207887c5997258b532aca'); "
    "INSERT INTO darling_version_hashes VALUES('Child',x'4a101f5e895bd275c3997382f0cb6d122c7ae3613f9018708d3fe0ee4aa896ff'); "
    "CREATE TABLE darling_user_metadata(plist BLOB NOT NULL); "
    "INSERT INTO darling_user_metadata VALUES(x'62706c6973743030d008000000000000010100000000000000010000000000000000000000000"
    "0000009'); "
    "COMMIT; ";
static const char oldChildOnlyStore[] =
    "BEGIN TRANSACTION; "
    "CREATE TABLE darling_metadata(format TEXT NOT NULL,version INTEGER NOT NULL,uuid TEXT NOT NULL,model BLOB NOT NULL,revis"
    "ion INTEGER NOT NULL); "
    "INSERT INTO darling_metadata VALUES('DarlingCoreData',1,'BA366260-44EE-4C41-89B1-3D477AE139BD',x'62706c6973743030a2010ca"
    "3020304554368696c6456536b65746368a105a6060708090a0b5565787472610908596174747269627574651102bc5b6368696c642d6578747261a30"
    "d030e554772616e64a0080b0f151c1e252b2c2d373a464a500000000000000101000000000000000f00000000000000000000000000000051',1); "
    "CREATE TABLE darling_objects(identifier TEXT PRIMARY KEY,entity TEXT NOT NULL,revision INTEGER NOT NULL); "
    "INSERT INTO darling_objects VALUES('Child/1','Child',1); "
    "CREATE TABLE darling_values(object TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,key TEXT NOT N"
    "ULL,kind INTEGER NOT NULL,integer_value INTEGER,real_value REAL,bytes_value BLOB,PRIMARY KEY(object,key)); "
    "INSERT INTO darling_values VALUES('Child/1','extra',700,NULL,NULL,x'6b657074'); "
    "CREATE TABLE darling_edges(source TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,key TEXT NOT NU"
    "LL,target TEXT NOT NULL REFERENCES darling_objects(identifier) ON DELETE CASCADE,PRIMARY KEY(source,key,target)); "
    "CREATE TABLE darling_counters(entity TEXT PRIMARY KEY,last INTEGER NOT NULL); "
    "INSERT INTO darling_counters VALUES('Child',1); "
    "CREATE TABLE darling_version_hashes(entity TEXT PRIMARY KEY,hash BLOB NOT NULL); "
    "INSERT INTO darling_version_hashes VALUES('Child',x'4a101f5e895bd275c3997382f0cb6d122c7ae3613f9018708d3fe0ee4aa896ff'); "
    "INSERT INTO darling_version_hashes VALUES('Grand',x'5806a1429583bb1751104dda5d979a563ba72b9375d207887c5997258b532aca'); "
    "CREATE TABLE darling_user_metadata(plist BLOB NOT NULL); "
    "INSERT INTO darling_user_metadata VALUES(x'62706c6973743030d008000000000000010100000000000000010000000000000000000000000"
    "0000009'); "
    "COMMIT; ";

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
}

static NSURL *oldStore(const char *dump) {
    NSURL *url = temporaryStore();
    sqlite3 *database = NULL;
    CHECK(sqlite3_open([[url path] fileSystemRepresentation], &database) == SQLITE_OK);
    CHECK(sqlite3_exec(database, dump, NULL, NULL, NULL) == SQLITE_OK);
    sqlite3_close(database);
    return url;
}

static void checkOldStore(void) {
    NSURL *url = oldStore(oldPlainStore);
    NSError *error = nil;
    NSManagedObjectContext *context = contextFor(model(NO), NSSQLiteStoreType, url);
    NSManagedObject *child = [fetch(context, @"Child", YES) firstObject];
    CHECK([[child valueForKey: @"extra"] isEqual: @"kept"]);
    CHECK(child != nil && [child valueForKey: @"title"] == nil && [child valueForKey: @"owner"] == nil);
    [child setValue: @"now" forKey: @"title"];
    CHECK([context save: &error]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// The entities of one hierarchy share a table now, the earlier layout numbered each by itself: a number stays unless
// another entity of the hierarchy has it, so that object URIs a program has kept mostly still hold.
static void checkOldNumbers(void) {
    NSURL *url = oldStore(oldPlainStore);
    sqlite3 *database = NULL;
    CHECK(sqlite3_open([[url path] fileSystemRepresentation], &database) == SQLITE_OK);
    CHECK(sqlite3_exec(database, "INSERT INTO darling_objects VALUES('Child/5','Child',1); "
                                 "INSERT INTO darling_objects VALUES('Loose/1','Loose',1); "
                                 "INSERT INTO darling_objects VALUES('Loose/3','Loose',1)", NULL, NULL, NULL) == SQLITE_OK);
    sqlite3_close(database);
    NSManagedObjectContext *context = contextFor(model(NO), NSSQLiteStoreType, url);
    NSMutableArray *found = [NSMutableArray array];
    for (NSManagedObject *object in fetch(context, @"Parent", YES))
        [found addObject: [[[[object objectID] URIRepresentation] path] substringFromIndex: 1]];
    CHECK([sorted(found) isEqual: (@[@"Child/p1", @"Child/p5", @"Loose/p3", @"Loose/p6"])]);
    NSManagedObject *added = insert(@"Loose", context);
    [added setValue: @"new" forKey: @"title"];
    CHECK([context save: NULL]);
    CHECK([[[[added objectID] URIRepresentation] lastPathComponent] isEqual: @"p7"]);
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
    NSURL *url = oldStore(oldChildOnlyStore);
    NSError *error = nil;
    @autoreleasepool {
        NSManagedObjectModel *m = model(NO);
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
        [child setValue: [NSDecimalNumber one] forKey: @"amount"];
        CHECK(![context save: &error]);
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
        if (onDarling()) {
            checkOldStore();
            checkOldNumbers();
        }
        checkConfiguration();
        if (onDarling())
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
