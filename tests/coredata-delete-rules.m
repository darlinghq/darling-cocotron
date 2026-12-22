// SPDX-License-Identifier: MIT
//
// The delete rules of a relationship (NSDeleteRule, from the public documentation), applied by -deleteObject: and
// checked by -save:. Owner.items has the rule under test and Item.owner is its inverse: no action leaves the
// items alone, nullify clears Item.owner, cascade deletes the items, deny makes the save fail with
// NSValidationRelationshipDeniedDeleteError while an item that stays is left. Also: a save validates the inserted
// objects (a required attribute that is missing fails it). Prints PASS when everything holds; the exit code is the
// number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <dlfcn.h>
#import <objc/runtime.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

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
    [strict setProperties: @[required]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[owner, item, strict]];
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
        for (NSManagedObject *item in items) CHECK(![item isDeleted]);   // propagated by processPendingChanges, not by deleteObject:
        [context processPendingChanges];
        for (NSManagedObject *item in items) CHECK([item isDeleted]);
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 0 && countOf(context, @"Item") == 0);

        // an item moved to another owner in the event its owner is deleted in is not cascaded (the rules run at
        // processPendingChanges). The undo manager is a fresh one after the seeding, whose inserts leave a group open,
        // so that the insert after the deletion would checkpoint (and cascade) if a registration did.
        context = makeContext(NSCascadeDeleteRule);
        owner = seed(context, &items);
        [context setUndoManager: [[[NSUndoManager alloc] init] autorelease]];
        [context deleteObject: owner];
        NSManagedObject *newOwner = [NSEntityDescription insertNewObjectForEntityForName: @"Owner" inManagedObjectContext: context];
        [[items objectAtIndex: 0] setValue: newOwner forKey: @"owner"];
        [context processPendingChanges];
        CHECK(![[items objectAtIndex: 0] isDeleted] && [[items objectAtIndex: 1] isDeleted]);
        CHECK([[[items objectAtIndex: 0] valueForKey: @"owner"] isEqual: newOwner]);
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 1 && countOf(context, @"Item") == 1);

        // a deletion that a rollback dropped propagates again when it is made again
        context = makeContext(NSCascadeDeleteRule);
        owner = seed(context, &items);
        [context deleteObject: owner];
        [[context undoManager] beginUndoGrouping];
        [[context undoManager] endUndoGrouping];   // a bare checkpoint propagates (processPendingChanges would also clear the marks)
        for (NSManagedObject *item in items) CHECK([item isDeleted]);
        [context rollback];
        for (NSManagedObject *item in items) CHECK(![item isDeleted]);
        [context deleteObject: owner];
        [context processPendingChanges];
        for (NSManagedObject *item in items) CHECK([item isDeleted]);
        CHECK([context save: &error]);
        CHECK(countOf(context, @"Owner") == 0 && countOf(context, @"Item") == 0);

        // a context whose undo manager does not group by event: the registrations of an insert and of a reassignment
        // (each in a group of its own) do not run the rules before the processing
        context = makeContext(NSCascadeDeleteRule);
        owner = seed(context, &items);
        NSUndoManager *manual = [[[NSUndoManager alloc] init] autorelease];
        [manual setGroupsByEvent: NO];
        [context setUndoManager: manual];
        [context deleteObject: owner];
        newOwner = [NSEntityDescription insertNewObjectForEntityForName: @"Owner" inManagedObjectContext: context];
        [[items objectAtIndex: 0] setValue: newOwner forKey: @"owner"];
        [context processPendingChanges];
        CHECK(![[items objectAtIndex: 0] isDeleted] && [[items objectAtIndex: 1] isDeleted]);

        // the rules run once per deletion: a nullified item that is given the deleted owner back before the next
        // processing is not cleared again by a second checkpoint
        context = makeContext(NSNullifyDeleteRule);
        owner = seed(context, &items);
        NSUndoManager *grouped = [[[NSUndoManager alloc] init] autorelease];
        [grouped setGroupsByEvent: NO];
        [context setUndoManager: grouped];
        [grouped beginUndoGrouping];
        [context deleteObject: owner];
        [grouped endUndoGrouping];   // a checkpoint runs the nullify rule
        for (NSManagedObject *item in items) CHECK([item valueForKey: @"owner"] == nil);
        [[items objectAtIndex: 0] setValue: owner forKey: @"owner"];
        [grouped beginUndoGrouping];
        [grouped endUndoGrouping];   // another checkpoint: the deletion is already propagated
        CHECK([[items objectAtIndex: 0] valueForKey: @"owner"] == owner);

        // no action: nothing is done to the items, and the save goes through
        context = makeContext(NSNoActionDeleteRule);
        owner = seed(context, &items);
        [context deleteObject: owner];
        [context processPendingChanges];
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

        // one undo restores a deleted object with what the delete rules did to others, whatever group they ran in
        for (int cascade = 0; cascade < 2; cascade++) {
            context = makeContext(cascade ? NSCascadeDeleteRule : NSNullifyDeleteRule);
            owner = seed(context, &items);
            NSUndoManager *undoManager = [[[NSUndoManager alloc] init] autorelease];
            [undoManager setGroupsByEvent: NO];
            [context setUndoManager: undoManager];
            [undoManager beginUndoGrouping];
            [context deleteObject: owner];
            [undoManager endUndoGrouping];   // the checkpoint processes the pending changes into this group
            CHECK([owner isDeleted]);
            for (NSManagedObject *item in items) CHECK(cascade ? [item isDeleted] : [item valueForKey: @"owner"] == nil);
            CHECK([undoManager canUndo]);
            [undoManager undo];
            CHECK(![owner isDeleted]);
            for (NSManagedObject *item in items) {
                CHECK(![item isDeleted]);
                CHECK([item valueForKey: @"owner"] == owner);
            }
            CHECK([[owner valueForKey: @"items"] count] == 2);
            CHECK(![undoManager canUndo] && [undoManager canRedo]);
            [undoManager redo];
            CHECK([owner isDeleted]);
            for (NSManagedObject *item in items) CHECK(cascade ? [item isDeleted] : [item valueForKey: @"owner"] == nil);
        }

        // an undo manager checkpoint posts no change notification, and processPendingChanges posts nothing when nothing
        // is pending
        context = makeContext(NSNullifyDeleteRule);
        __block int posted = 0;
        id token = [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextObjectsDidChangeNotification
                object: context queue: nil usingBlock: ^(NSNotification *n) { posted++; }];
        [context processPendingChanges];
        CHECK(posted == 0);
        NSUndoManager *quiet = [[[NSUndoManager alloc] init] autorelease];
        [quiet setGroupsByEvent: NO];
        [context setUndoManager: quiet];
        NSManagedObject *pendingOwner = [NSEntityDescription insertNewObjectForEntityForName: @"Owner" inManagedObjectContext: context];
        (void) pendingOwner;
        [quiet beginUndoGrouping];
        [quiet endUndoGrouping];
        CHECK(posted == 0);
        [context processPendingChanges];
        CHECK(posted == 1);
        [context processPendingChanges];
        CHECK(posted == 1);
        [[NSNotificationCenter defaultCenter] removeObserver: token];

        // a context that is gone while its undo manager lives on: later checkpoints must not reach it
        NSUndoManager *outliving = [[NSUndoManager alloc] init];
        [outliving setGroupsByEvent: NO];
        NSManagedObjectContext *gone = [[NSManagedObjectContext alloc] init];
        [gone setUndoManager: outliving];
        [gone release];
        [outliving beginUndoGrouping];
        [outliving endUndoGrouping];
        [outliving release];

        // the undo manager checkpoints inside a change of a to-many relationship (its undo registration), with a delete
        // pending: the delete rules must wait until the change has returned, and the inverse sets stay right. Run it with
        // MallocScribble=1 to make a use of freed memory show.
        for (int round = 0; round < 3; round++) {
            context = makeContext(round == 0 ? NSNullifyDeleteRule : (round == 1 ? NSCascadeDeleteRule : NSNoActionDeleteRule));
            NSUndoManager *live = [[[NSUndoManager alloc] init] autorelease];
            [live setGroupsByEvent: round == 2];   // an explicit group, and the group that an event opens
            [context setUndoManager: live];
            if (round != 2) [live beginUndoGrouping];
            owner = seed(context, &items);
            NSManagedObject *other = [NSEntityDescription insertNewObjectForEntityForName: @"Owner" inManagedObjectContext: context];
            NSManagedObject *spare = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
            [context deleteObject: [items objectAtIndex: 0]];   // a pending delete
            [spare setValue: owner forKey: @"owner"];            // to-one change: the inverse set of owner grows
            [[owner mutableSetValueForKey: @"items"] addObject: [items objectAtIndex: 1]];
            [spare setValue: other forKey: @"owner"];            // moves it: owner's set shrinks, other's grows
            CHECK([[other valueForKey: @"items"] containsObject: spare]);
            CHECK(![[owner valueForKey: @"items"] containsObject: spare]);
            CHECK([[owner valueForKey: @"items"] containsObject: [items objectAtIndex: 1]]);
            if (round != 2) [live endUndoGrouping];
            [context processPendingChanges];
            CHECK([[items objectAtIndex: 0] isDeleted]);
        }

        // a save validates what it inserts
        context = makeContext(NSNullifyDeleteRule);
        NSManagedObject *strict = [NSEntityDescription insertNewObjectForEntityForName: @"Strict" inManagedObjectContext: context];
        error = nil;
        CHECK(![context save: &error] && [error code] == NSValidationMissingMandatoryPropertyError);
        [strict setValue: @"now" forKey: @"required"];
        CHECK([context save: &error]);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
