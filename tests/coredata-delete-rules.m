// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// The delete rules of a relationship (NSDeleteRule, from the public documentation), applied to what -deleteObject:
// deletes (at once in Darling, at -processPendingChanges on macOS) and checked by -save:. Owner.items has the rule under test and Item.owner is its inverse: no action leaves the
// items alone, nullify clears Item.owner, cascade deletes the items, deny makes the save fail with
// NSValidationRelationshipDeniedDeleteError while an item that stays is left. Also: a save validates the inserted
// objects (a required attribute that is missing fails it, also one that only willSave would set), after
// awakeFromInsert and before willSave (macOS 26.7.3), through the overridable validateFor... methods; a batch delete runs none of this. Prints PASS when everything holds; the exit code is the
// number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>
#include <dlfcn.h>
#import <objc/runtime.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static BOOL veto;
static NSManagedObject *bystander; // changed by the validator of a Stamped object
static int awakes;

// sets its required attribute too late: validation comes before willSave
@interface Late : NSManagedObject
@end
@implementation Late
- (void) willSave {
    if ([self valueForKey: @"required"] == nil)
        [self setValue: @"late" forKey: @"required"];
}
@end

@interface Stamped : NSManagedObject
@end
@implementation Stamped
- (void) awakeFromInsert {
    [super awakeFromInsert];
    awakes++;
    [self setValue: @"awake" forKey: @"born"];
}
- (void) willSave {
    if (![self isDeleted] && [self valueForKey: @"saved"] == nil)
        [self setValue: @"saving" forKey: @"saved"];
}
- (BOOL) validateForInsert: (NSError **) error {
    if (![[bystander valueForKey: @"label"] isEqual: @"seen"])   // setting the same value again is a change too
        [bystander setValue: @"seen" forKey: @"label"];
    return [super validateForInsert: error];
}
- (BOOL) validateForDelete: (NSError **) error {
    return !veto && [super validateForDelete: error];
}
@end

static NSManagedObjectContext *makeContext(NSDeleteRule rule) {
    NSAttributeDescription *label = [[[NSAttributeDescription alloc] init] autorelease];
    [label setName: @"label"]; [label setAttributeType: NSStringAttributeType];   // optional by default
    NSAttributeDescription *itemLabel = [[[NSAttributeDescription alloc] init] autorelease];   // a property has one entity
    [itemLabel setName: @"label"]; [itemLabel setAttributeType: NSStringAttributeType];
    NSAttributeDescription *required = [[[NSAttributeDescription alloc] init] autorelease];
    [required setName: @"required"]; [required setAttributeType: NSStringAttributeType]; [required setOptional: NO];
    NSEntityDescription *owner = [[[NSEntityDescription alloc] init] autorelease];
    [owner setName: @"Owner"];
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    [item setName: @"Item"];
    NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
    [items setName: @"items"]; [items setDestinationEntity: item]; [items setMinCount: 0]; [items setMaxCount: 0];
    [items setDeleteRule: rule];
    NSRelationshipDescription *itemOwner = [[[NSRelationshipDescription alloc] init] autorelease];
    [itemOwner setName: @"owner"]; [itemOwner setDestinationEntity: owner]; [itemOwner setMinCount: 0]; [itemOwner setMaxCount: 1];
    [itemOwner setDeleteRule: NSNullifyDeleteRule];
    [items setInverseRelationship: itemOwner]; [itemOwner setInverseRelationship: items];
    [owner setProperties: @[label, items]];
    [item setProperties: @[itemLabel, itemOwner]];
    NSEntityDescription *strict = [[[NSEntityDescription alloc] init] autorelease];
    [strict setName: @"Strict"];
    [strict setManagedObjectClassName: @"Late"];
    [strict setProperties: @[required]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    NSAttributeDescription *born = [[[NSAttributeDescription alloc] init] autorelease];
    [born setName: @"born"]; [born setAttributeType: NSStringAttributeType]; [born setOptional: NO];
    NSAttributeDescription *saved = [[[NSAttributeDescription alloc] init] autorelease];
    [saved setName: @"saved"]; [saved setAttributeType: NSStringAttributeType];
    NSEntityDescription *stamped = [[[NSEntityDescription alloc] init] autorelease];
    [stamped setName: @"Stamped"];
    [stamped setManagedObjectClassName: @"Stamped"];
    [stamped setProperties: @[born, saved]];
    [model setEntities: @[owner, item, strict, stamped]];
    NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    [psc addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: NULL];
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: psc];
    return context;
}

static NSUInteger countOf(NSManagedObjectContext *context, NSString *entity) {
    return [[context executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: entity] error: NULL] count];
}

// an owner with two items, saved
static NSManagedObject *seed(NSManagedObjectContext *context, NSArray **itemsOut) {
    NSManagedObject *owner = [NSEntityDescription insertNewObjectForEntityForName: @"Owner" inManagedObjectContext: context];
    NSMutableArray *made = [NSMutableArray array];
    for (int i = 0; i < 2; i++) {
        NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
        [item setValue: owner forKey: @"owner"];
        [made addObject: item];
    }
    *itemsOut = made;
    NSError *error = nil;
    CHECK([context save: &error]);
    return owner;
}

// Makes a context on a new SQLite store at url, seeded with an owner of two items, and batch deletes the owner.
static id batchDeleteOwner(NSDeleteRule rule, NSURL *url, NSManagedObjectContext **context, NSError **error) {
    NSArray *items;
    NSPersistentStoreCoordinator *sqlite = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:
            [[makeContext(rule) persistentStoreCoordinator] managedObjectModel]] autorelease];
    // a file per rule: the coordinator of an earlier one still has its own open
    url = [NSURL fileURLWithPath: [[url path] stringByAppendingFormat: @"-%lu", (unsigned long) rule]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    CHECK([sqlite addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: error] != nil);
    *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [*context setPersistentStoreCoordinator: sqlite];
    seed(*context, &items);
    *error = nil;
    return [*context executeRequest: [[[NSBatchDeleteRequest alloc] initWithFetchRequest:
            [NSFetchRequest fetchRequestWithEntityName: @"Owner"]] autorelease] error: error];
}

// Prints the file the CoreData image was loaded from, to tell which build ran.
static void printCoreDataImage(void) {
    Dl_info info;
    void *symbol = (void *) &NSStoreTypeKey;
    void *method = (void *) class_getMethodImplementation(NSClassFromString(@"NSManagedObjectModel"), @selector(entities));
    printf("CoreData image: %s (symbol %p, method %p)\n",
           dladdr(symbol, &info) && info.dli_fname ? info.dli_fname :
           (dladdr(method, &info) && info.dli_fname ? info.dli_fname : "unknown"), symbol, method);
}

int main(void) {
    printCoreDataImage();
    @autoreleasepool {
        NSError *error = nil;
        NSArray *items;
        NSManagedObjectContext *context;
        NSManagedObject *owner;

        // the documented defaults: a property is optional
        CHECK([[[[NSAttributeDescription alloc] init] autorelease] isOptional]);
        CHECK([[[[NSRelationshipDescription alloc] init] autorelease] isOptional]);

        // nullify: the items stay and lose their owner
        context = makeContext(NSNullifyDeleteRule);
        owner = seed(context, &items);
        [context deleteObject: owner];
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 0 && countOf(context, @"Item") == 2);
        for (NSManagedObject *item in items) CHECK([item valueForKey: @"owner"] == nil);

        // cascade: the items go with the owner
        context = makeContext(NSCascadeDeleteRule);
        owner = seed(context, &items);
        [context deleteObject: owner];
        [context processPendingChanges];
        for (NSManagedObject *item in items) CHECK([item isDeleted]);
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 0 && countOf(context, @"Item") == 0);

        // no action: nothing is done to the items, and the save goes through
        context = makeContext(NSNoActionDeleteRule);
        owner = seed(context, &items);
        [context deleteObject: owner];
        for (NSManagedObject *item in items) CHECK(![item isDeleted]);
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 0);

        // deny: the save fails while an item is left, and goes through once the items are gone
        context = makeContext(NSDenyDeleteRule);
        owner = seed(context, &items);
        [context deleteObject: owner];
        error = nil;
        CHECK(![context save: &error]);
        CHECK(error != nil && [error code] == NSValidationRelationshipDeniedDeleteError);
        CHECK([[[error userInfo] objectForKey: NSValidationKeyErrorKey] isEqual: @"items"]);
        for (NSManagedObject *item in items) [context deleteObject: item];
        error = nil;
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 0 && countOf(context, @"Item") == 0);

        // a save validates what it inserts
        context = makeContext(NSNullifyDeleteRule);
        NSManagedObject *strict = [NSEntityDescription insertNewObjectForEntityForName: @"Strict" inManagedObjectContext: context];
        error = nil;
        CHECK(![context save: &error] && [error code] == NSValidationMissingMandatoryPropertyError);
        [strict setValue: @"now" forKey: @"required"];
        CHECK([context save: &error]);

        // a required value set in awakeFromInsert, an optional one in willSave; a validator that changes another object
        context = makeContext(NSNullifyDeleteRule);
        bystander = seed(context, &items);
        awakes = 0;
        NSManagedObject *stamp = [NSEntityDescription insertNewObjectForEntityForName: @"Stamped" inManagedObjectContext: context];
        CHECK(awakes == 1);
        CHECK([[stamp valueForKey: @"born"] isEqual: @"awake"]);
        CHECK([context save: &error]);
        CHECK([[stamp valueForKey: @"saved"] isEqual: @"saving"]);
        CHECK([[bystander valueForKey: @"label"] isEqual: @"seen"]);
        bystander = nil;

        // validateForDelete: can refuse a deletion
        veto = YES;
        [context deleteObject: stamp];
        error = nil;
        CHECK(![context save: &error] && error == nil);
        veto = NO;
        CHECK([context save: &error]);

        // an object made without a context is sent awakeFromInsert each time it is inserted
        context = makeContext(NSNullifyDeleteRule);
        NSEntityDescription *stampedEntity = [[[[context persistentStoreCoordinator] managedObjectModel] entitiesByName]
                objectForKey: @"Stamped"];
        awakes = 0;
        NSManagedObject *loose = [[[NSManagedObject alloc] initWithEntity: stampedEntity insertIntoManagedObjectContext: nil] autorelease];
        CHECK(awakes == 0);
        [context insertObject: loose];
        CHECK(awakes == 1 && [loose managedObjectContext] == context && [[loose valueForKey: @"born"] isEqual: @"awake"]);
        [context insertObject: loose];
        CHECK(awakes == 2);

        // undo and redo of the insertion send no awakeFromInsert
        NSUndoManager *undo = [[[NSUndoManager alloc] init] autorelease];
        [undo setGroupsByEvent: NO];
        [context processPendingChanges];
        [context setUndoManager: undo];
        NSManagedObject *again = [[[NSManagedObject alloc] initWithEntity: stampedEntity insertIntoManagedObjectContext: nil] autorelease];
        [undo beginUndoGrouping];
        [context insertObject: again];
        [context processPendingChanges];
        [undo endUndoGrouping];
        CHECK(awakes == 3);
        [context undo];
        [context redo];
        CHECK(awakes == 3 && [[context insertedObjects] containsObject: again]);
        // nor does the undo of a saved deletion, which keeps the values the object had
        [again setValue: @"later" forKey: @"born"];
        CHECK([context save: &error]);
        [undo removeAllActions];
        [undo beginUndoGrouping];
        [context deleteObject: again];
        [context processPendingChanges];
        [undo endUndoGrouping];
        CHECK([context save: &error]);
        [context undo];
        CHECK(awakes == 3 && [[again valueForKey: @"born"] isEqual: @"later"]);

        // a batch delete of an entity with a deny rule is refused and deletes nothing; it needs a SQLite store
        NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat: @"cd-delete-rules-%d.sqlite", getpid()]]];
        CHECK(batchDeleteOwner(NSDenyDeleteRule, url, &context, &error) == nil);
        CHECK([[error domain] isEqual: NSCocoaErrorDomain] && [error code] == 134060);
        CHECK([[[error userInfo] objectForKey: @"Relationship"] isEqual: @"Owner.items"]);
        CHECK(countOf(context, @"Owner") == 1 && countOf(context, @"Item") == 2);

        // what the other rules make of it is not known yet on macOS: logged, not checked
        for (NSNumber *rule in @[@(NSNullifyDeleteRule), @(NSCascadeDeleteRule), @(NSNoActionDeleteRule)]) {
            id result = batchDeleteOwner([rule unsignedIntegerValue], url, &context, &error);
            // counted in a new context: this one still has the owner it registered
            NSManagedObjectContext *fresh = [[[NSManagedObjectContext alloc] init] autorelease];
            [fresh setPersistentStoreCoordinator: [context persistentStoreCoordinator]];
            NSLog(@"batch delete, rule %@: result %d, error %@ %ld %@, left %lu owners %lu items", rule, result != nil,
                    [error domain], (long) [error code], [error userInfo], (unsigned long) countOf(fresh, @"Owner"),
                    (unsigned long) countOf(fresh, @"Item"));
        }
        for (int rule = 0; rule < 4; rule++)
            [[NSFileManager defaultManager] removeItemAtPath: [[url path] stringByAppendingFormat: @"-%d", rule] error: NULL];
    }
    if (failures == 0) puts("PASS");
    return failures;
}
