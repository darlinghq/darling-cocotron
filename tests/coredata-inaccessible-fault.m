// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The first use of a fault whose row is gone, measured on macOS 26.7.3: the context is asked
// -shouldHandleInaccessibleFault:forObjectID:triggeredByProperty:. YES deletes the object and empties it, NO makes
// this and every later use raise NSObjectInaccessibleException. A fault is an object not used since it was fetched,
// made by -objectWithID: or refreshed: the row may go after that.
// Prints PASS when everything holds.

#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures, asked;
static int answer; // what the context answers: -1 the base class's answer, else this
static NSString *askedKey;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Context : NSManagedObjectContext
@end
@implementation Context
- (BOOL) shouldHandleInaccessibleFault: (NSManagedObject *) fault forObjectID: (NSManagedObjectID *) objectID
                   triggeredByProperty: (NSPropertyDescription *) property {
    BOOL base = [super shouldHandleInaccessibleFault: fault forObjectID: objectID triggeredByProperty: property];

    asked++;
    askedKey = [property name];
    CHECK(base == [self shouldDeleteInaccessibleFaults]);
    CHECK([fault isFault] && [[fault objectID] isEqual: objectID]);
    return answer < 0 ? base : answer;
}
@end

static NSPersistentStoreCoordinator *coordinator;

static Context *newContext(void) {
    Context *context = [[[Context alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

// The ID of a saved item that another context has deleted again.
static NSManagedObjectID *goneItem(void) {
    Context *context = newContext(), *other = newContext();
    NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
    [item setValue: @"gone" forKey: @"title"];
    CHECK([context save: NULL]);
    [other deleteObject: [other objectWithID: [item objectID]]];
    CHECK([other save: NULL]);
    return [item objectID];
}

// Whether the use raises what a fault without a row raises.
static BOOL raises(void (^use)(void)) {
    @try {
        use();
    } @catch (NSException *exception) {
        return [[exception name] isEqual: @"NSObjectInaccessibleException"]
                && [[exception reason] hasPrefix: @"CoreData could not fulfill a fault for '"]
                && [[exception userInfo] objectForKey: NSAffectedObjectsErrorKey] != nil;
    }
    return NO;
}

typedef enum { ReadMany, ReadTitle, ReadOne, SetTitle, WillAccess } Use;

static void use(NSManagedObject *item, Use first) {
    if (first == ReadMany)
        CHECK([[item valueForKey: @"many"] count] == 0);
    else if (first == ReadTitle)
        CHECK([item valueForKey: @"title"] == nil);
    else if (first == ReadOne)
        CHECK([item valueForKey: @"one"] == nil);
    else if (first == SetTitle)
        [item setValue: @"set" forKey: @"title"];
    else
        [item willAccessValueForKey: nil];
}

static void handled(Use first, BOOL flag, int reply) {
    NSManagedObjectID *gone = goneItem();
    Context *context = newContext();
    [context setShouldDeleteInaccessibleFaults: flag];
    NSManagedObject *item = [context objectWithID: gone];

    asked = 0;
    answer = reply;
    askedKey = @"not asked";
    use(item, first);
    CHECK(asked == 1);
    CHECK(first == WillAccess ? askedKey == nil
                              : [askedKey isEqual: first == ReadMany ? @"many" : first == ReadOne ? @"one" : @"title"]);
    CHECK(![item isFault] && [item isDeleted] && [item hasChanges] && [context hasChanges]);
    CHECK([[context deletedObjects] containsObject: item]);
    CHECK([[item valueForKey: @"many"] count] == 0 && [item valueForKey: @"one"] == nil);
    CHECK([[item valueForKey: @"title"] isEqual: @"set"] == (first == SetTitle));
    [item willAccessValueForKey: nil];
    CHECK([context existingObjectWithID: gone error: NULL] == item);
    CHECK([context save: NULL]);
    CHECK(asked == 1);
    CHECK([context objectRegisteredForID: gone] == nil && [item managedObjectContext] == nil);
}

static void refused(Use first, BOOL flag, int reply) {
    NSManagedObjectID *gone = goneItem();
    Context *context = newContext();
    [context setShouldDeleteInaccessibleFaults: flag];
    NSManagedObject *item = [context objectWithID: gone];
    NSError *error = nil;

    asked = 0;
    answer = reply;
    CHECK(raises(^{ use(item, first); }));
    CHECK(raises(^{ [item valueForKey: @"many"]; }));
    CHECK(raises(^{ [item valueForKey: @"title"]; }));
    CHECK(raises(^{ [item willAccessValueForKey: nil]; }));
    CHECK(asked == 4);
    CHECK([item isFault] && ![item isDeleted] && ![item hasChanges] && ![context hasChanges]);
    CHECK([context existingObjectWithID: gone error: &error] == nil);
    CHECK([error code] == NSManagedObjectReferentialIntegrityError);
    CHECK([context save: NULL]);
    CHECK([context objectRegisteredForID: gone] == item && [item managedObjectContext] == context);
}

// Nothing but a use asks: not a refresh or a fetch, and a row whose values are all nil is a row.
static void quiet(void) {
    NSManagedObjectID *gone = goneItem();
    Context *context = newContext(), *writer = newContext();
    NSManagedObject *empty = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: writer];
    CHECK([writer save: NULL]);

    asked = 0;
    answer = -1;
    NSManagedObject *item = [context objectWithID: gone];
    [context refreshObject: item mergeChanges: NO];
    CHECK([[context objectWithID: [empty objectID]] valueForKey: @"title"] == nil);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
    [request setPredicate: [NSPredicate predicateWithFormat: @"title == nil"]];
    CHECK([[context executeFetchRequest: request error: NULL] count] >= 1);
    CHECK(asked == 0 && ![context hasChanges]);
}

// How the context comes to hold b before another context deletes its row.
typedef enum { Refreshed, Merged, RefreshedTwice, FetchedAgain, Fetched, WithID, Child, ChildNew, Used } Origin;
// What is done with b then.
typedef enum { Read, Delete, Will, Primitive, Inverse } Action;

static NSManagedObject *add(NSManagedObjectContext *context, NSString *name) {
    NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
    [item setValue: name forKey: @"title"];
    return item;
}

static void after(Origin origin, Action action, BOOL handle) {
    int before = failures;
    Context *context = newContext(), *other = newContext();
    Context *used = context;
    NSManagedObject *a = add(context, @"a"), *b = add(context, @"b"), *d = add(context, @"d");
    [a setValue: b forKey: @"one"];
    CHECK([context save: NULL]);
    NSManagedObjectID *gone = [b objectID];

    if (origin == Child || origin == ChildNew) {
        used = [[[Context alloc] initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
        [used setParentContext: context];
        b = [used objectWithID: gone];
        if (origin == Child)
            [used refreshObject: b mergeChanges: NO];
        [context refreshAllObjects];
    } else if (origin == Fetched) {
        used = newContext();
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [request setPredicate: [NSPredicate predicateWithFormat: @"title == %@", @"b"]];
        b = [[used executeFetchRequest: request error: NULL] lastObject];
        CHECK([b isFault]);
    } else if (origin == WithID) {
        used = newContext();
        b = [used objectWithID: gone];
        CHECK([b isFault]);
    } else if (origin == Used) {
        CHECK([[b valueForKey: @"title"] isEqual: @"b"] && ![b isFault]);
    } else {
        [context refreshObject: b mergeChanges: origin == Merged];
        CHECK([b isFault]);
    }
    [used setShouldDeleteInaccessibleFaults: handle];
    asked = 0;
    answer = -1;
    askedKey = @"not asked";
    [other deleteObject: [other objectWithID: gone]];
    CHECK([other save: NULL]);

    if (origin == RefreshedTwice)
        [used refreshObject: b mergeChanges: YES];
    if (origin == FetchedAgain) {
        NSFetchRequest *all = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        CHECK(![[used executeFetchRequest: all error: NULL] containsObject: b]);
    }
    CHECK(asked == 0 && ![used hasChanges]);

    BOOL deleted = handle && origin != Used; // whether b ends up deleted
    if (action == Delete) {
        [used deleteObject: b];
        deleted = YES;
        CHECK(![b isFault] && [b isDeleted] && [b valueForKey: @"title"] == nil && asked == 0);
    } else if (action == Will && handle) {
        [b willChangeValueForKey: @"title"];
        CHECK(asked == 1 && [askedKey isEqual: @"title"] && [b isDeleted]);
        [b setPrimitiveValue: @"y" forKey: @"title"];
        [b didChangeValueForKey: @"title"];
        CHECK([[b valueForKey: @"title"] isEqual: @"y"]);
    } else if (action == Will) {
        CHECK(raises(^{ [b willChangeValueForKey: @"title"]; }));
        [b setPrimitiveValue: @"y" forKey: @"title"];
        [b didChangeValueForKey: @"title"];
        CHECK([[b valueForKey: @"title"] isEqual: @"y"]);
        CHECK(asked == 1 && [b isFault] && ![b isDeleted] && ![used hasChanges]);
    } else if (action == Primitive && handle) {
        CHECK([b primitiveValueForKey: @"title"] == nil);
        CHECK(asked == 1 && [askedKey isEqual: @"title"] && ![b isFault] && [b isDeleted]);
    } else if (action == Primitive) {
        CHECK(raises(^{ [b primitiveValueForKey: @"title"]; }));
        CHECK(raises(^{ [b valueForKey: @"title"]; }));
        CHECK(asked == 2 && [b isFault] && ![b isDeleted] && ![used hasChanges]);
    } else if (action == Inverse) {
        [used setStalenessInterval: 0];
        if (handle) {
            [a setValue: d forKey: @"one"];
            [d setValue: b forKey: @"one"];
            CHECK(asked == 1 && [b isDeleted] && [b valueForKey: @"title"] == nil);
        } else {
            CHECK(raises(^{ [a setValue: d forKey: @"one"]; }));
            CHECK(raises(^{ [d setValue: b forKey: @"one"]; }));
            CHECK(raises(^{ [b valueForKey: @"title"]; }));
            CHECK(asked == 3 && [b isFault] && ![b isDeleted] && [used hasChanges]);
        }
    } else if (origin == Used) {
        CHECK([[b valueForKey: @"title"] isEqual: @"b"] && asked == 0 && ![b isDeleted]);
    } else if (handle) {
        CHECK([b valueForKey: @"title"] == nil);
        CHECK(asked == 1 && [askedKey isEqual: @"title"] && ![b isFault] && [b isDeleted]);
        CHECK([used hasChanges] && [[used deletedObjects] containsObject: b]);
    } else {
        @try {
            [b valueForKey: @"title"];
            CHECK(!"the read raised");
        } @catch (NSException *exception) {
            NSError *underlying = [[exception userInfo] objectForKey: NSUnderlyingErrorKey];
            CHECK([[exception name] isEqual: @"NSObjectInaccessibleException"]);
            CHECK([[exception userInfo] objectForKey: NSAffectedObjectsErrorKey] != nil);
            CHECK(origin == Child ? underlying == nil : [underlying code] == NSManagedObjectReferentialIntegrityError);
        }
        CHECK(asked == 1 && [b isFault] && ![b isDeleted] && ![used hasChanges]);
    }

    NSError *error = nil;
    BOOL saved = [used save: &error];
    if (action == Inverse) {
        CHECK(!saved && [error code] == NSManagedObjectMergeError);
    } else {
        CHECK(saved);
        if (deleted)
            CHECK([b isFault] && ![b isDeleted] && [b managedObjectContext] == nil);
        else
            CHECK([b isFault] == (origin != Used) && [b managedObjectContext] == used);
    }
    if (failures != before)
        printf("  origin %d, action %d, handle %d\n", origin, action, handle);
}

static void measured(void) {
    for (int handle = 0; handle < 2; handle++) {
        for (Origin origin = Refreshed; origin <= Used; origin++)
            if (origin != ChildNew || handle)
                after(origin, Read, handle);
        for (Action action = Delete; action <= Inverse; action++)
            after(Refreshed, action, handle);
    }
}

int main(void) {
    alarm(60);
    @autoreleasepool {
        NSAttributeDescription *title = [[NSAttributeDescription new] autorelease];
        [title setName: @"title"];
        [title setAttributeType: NSStringAttributeType];
        [title setOptional: YES];
        NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
        [entity setName: @"Item"];
        [entity setManagedObjectClassName: @"NSManagedObject"];
        NSRelationshipDescription *one = [[NSRelationshipDescription new] autorelease];
        NSRelationshipDescription *many = [[NSRelationshipDescription new] autorelease];
        [one setName: @"one"];
        [one setDestinationEntity: entity];
        [one setMaxCount: 1];
        [one setOptional: YES];
        [many setName: @"many"];
        [many setDestinationEntity: entity];
        [many setOptional: YES];
        [one setInverseRelationship: many];
        [many setInverseRelationship: one];
        [entity setProperties: [NSArray arrayWithObjects: title, one, many, nil]];
        NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
        [model setEntities: [NSArray arrayWithObject: entity]];

        for (NSString *type in [NSArray arrayWithObjects: NSSQLiteStoreType, NSInMemoryStoreType, nil]) {
            coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
            NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                    [[NSProcessInfo processInfo] globallyUniqueString]];
            CHECK([coordinator addPersistentStoreWithType: type configuration: nil
                    URL: [type isEqual: NSInMemoryStoreType] ? nil : [NSURL fileURLWithPath: path]
                    options: nil error: NULL] != nil);
            CHECK([newContext() shouldDeleteInaccessibleFaults]);
            for (Use first = ReadMany; first <= WillAccess; first++) {
                handled(first, YES, -1);
                handled(first, NO, YES);
                refused(first, NO, -1);
                refused(first, YES, NO);
            }
            quiet();
            if ([type isEqual: NSSQLiteStoreType])
                measured();
            if (failures)
                printf("  with %s\n", [type UTF8String]);
            unlink([path fileSystemRepresentation]);
        }
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
