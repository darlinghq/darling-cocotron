// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// -[NSManagedObject hasFaultForRelationshipNamed:] with an SQLite store. The expectations are what a public-API
// probe saw on macOS 26.7.3: a fault answers YES, except for a prefetched to-many relationship; a to-one
// relationship is a fault until its destination object is used, a to-many one until its set is used or prefetched;
// asking fires nothing.
// Prints PASS when everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define FAULT(object, key) [object hasFaultForRelationshipNamed:key]

static NSManagedObjectModel *model;
static NSURL *url;

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, BOOL toMany) {
    NSRelationshipDescription *result = [[[NSRelationshipDescription alloc] init] autorelease];
    result.name = name;
    result.destinationEntity = destination;
    result.maxCount = toMany ? 0 : 1;
    result.optional = YES;
    result.deleteRule = NSNullifyDeleteRule;
    return result;
}

static NSAttributeDescription *attribute(NSString *name) {
    NSAttributeDescription *result = [[[NSAttributeDescription alloc] init] autorelease];
    result.name = name;
    result.attributeType = NSStringAttributeType;
    result.optional = YES;
    return result;
}

static void makeModel(void) {
    NSEntityDescription *folder = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *note = [[[NSEntityDescription alloc] init] autorelease];
    folder.name = @"Folder";
    note.name = @"Note";
    NSRelationshipDescription *notes = relationship(@"notes", note, YES), *parent = relationship(@"folder", folder, NO);
    notes.inverseRelationship = parent;
    parent.inverseRelationship = notes;
    folder.properties = @[attribute(@"name"), notes, relationship(@"pin", note, NO)];
    note.properties = @[attribute(@"title"), parent];
    model = [[NSManagedObjectModel alloc] init];
    model.entities = @[folder, note];
}

static NSManagedObjectContext *openContext(void) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
    CHECK([coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:NULL] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    context.persistentStoreCoordinator = coordinator;
    return context;
}

static NSManagedObject *fetch(NSManagedObjectContext *context, NSString *entity, NSString *key, NSString *value) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:entity];
    request.predicate = [NSPredicate predicateWithFormat:@"%K == %@", key, value];
    return [[context executeFetchRequest:request error:NULL] lastObject];
}

#define FULL(context) fetch(context, @"Folder", @"name", @"full")
#define EMPTY(context) fetch(context, @"Folder", @"name", @"empty")

static BOOL raisesUnknownKey(NSManagedObject *object, NSString *key) {
    @try {
        [object hasFaultForRelationshipNamed:key];
    } @catch (NSException *exception) {
        return [exception.name isEqual:NSUndefinedKeyException];
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"coredata-relationship-fault-%d.sqlite", getpid()]]];
        makeModel();

        NSManagedObjectContext *context = openContext();
        NSManagedObject *full = [NSEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];
        NSManagedObject *empty = [NSEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];
        NSManagedObject *note = [NSEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
        [full setValue:@"full" forKey:@"name"];
        [empty setValue:@"empty" forKey:@"name"];
        [note setValue:@"a" forKey:@"title"];
        [note setValue:full forKey:@"folder"];
        [full setValue:note forKey:@"pin"];
        CHECK(!FAULT(full, @"notes") && !FAULT(full, @"pin") && !FAULT(empty, @"notes") && !FAULT(note, @"folder"));
        CHECK([context save:NULL]);
        CHECK(!FAULT(full, @"notes") && !FAULT(full, @"pin") && !FAULT(empty, @"pin") && !FAULT(note, @"folder"));

        /* a fault: every key, and asking does not fire it */
        context = openContext();
        full = FULL(context);
        CHECK(FAULT(full, @"notes") && FAULT(full, @"pin") && FAULT(full, @"name") && FAULT(full, @"nope"));
        CHECK(full.isFault);
        CHECK(raisesUnknownKey(full, nil));

        /* used, relationships not */
        [full valueForKey:@"name"];
        CHECK(FAULT(full, @"notes") && FAULT(full, @"pin"));
        CHECK(!FAULT(full, @"name"));
        CHECK(raisesUnknownKey(full, @"nope"));

        /* to-many: getting the set or its IDs is no use of it */
        [full primitiveValueForKey:@"notes"];
        [full objectIDsForRelationshipNamed:@"notes"];
        CHECK(FAULT(full, @"notes"));
        NSSet *notes = [full valueForKey:@"notes"];
        CHECK(FAULT(full, @"notes"));
        CHECK(notes.count == 1);
        CHECK(!FAULT(full, @"notes"));
        CHECK(FAULT(full, @"pin"));

        /* each use of a set fires it, also of the primitive one */
        NSManagedObject *member = fetch(openContext(), @"Note", @"title", @"a");
        for (int primitive = 0; primitive < 2; primitive++)
            for (int use = 0; use < 3; use++) {
                context = openContext();
                NSManagedObject *folder = FULL(context);
                [folder willAccessValueForKey:@"notes"];
                NSSet *set = primitive ? [folder primitiveValueForKey:@"notes"] : [folder valueForKey:@"notes"];
                [folder didAccessValueForKey:@"notes"];
                CHECK(FAULT(folder, @"notes"));
                if (use == 0)
                    (void)set.count;
                else if (use == 1)
                    [set member:[context objectWithID:member.objectID]];
                else
                    [set objectEnumerator];
                CHECK(!FAULT(folder, @"notes"));
            }

        /* to-one: a fault until the destination is used */
        NSManagedObject *pin = [full valueForKey:@"pin"];
        CHECK(FAULT(full, @"pin"));
        CHECK(pin.isFault);
        [pin valueForKey:@"title"];
        CHECK(!FAULT(full, @"pin"));

        /* a destination no object stands for yet, and one used while the relationship is not */
        context = openContext();
        full = FULL(context);
        [full objectIDsForRelationshipNamed:@"pin"];
        CHECK(FAULT(full, @"pin"));
        context = openContext();
        [fetch(context, @"Note", @"title", @"a") valueForKey:@"title"];
        full = FULL(context);
        [full valueForKey:@"name"];
        CHECK(FAULT(full, @"pin"));

        /* setting the same object again is no use of it */
        context = openContext();
        full = FULL(context);
        [full setValue:[full valueForKey:@"pin"] forKey:@"pin"];
        CHECK(FAULT(full, @"pin"));

        /* prefetched: the set is no fault although the object still is */
        context = openContext();
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Folder"];
        request.predicate = [NSPredicate predicateWithFormat:@"name == %@", @"full"];
        request.relationshipKeyPathsForPrefetching = @[@"notes", @"pin"];
        full = [[context executeFetchRequest:request error:NULL] lastObject];
        CHECK(!FAULT(full, @"notes"));
        CHECK(FAULT(full, @"pin") && full.isFault);

        /* without a context a to-one is no fault */
        NSManagedObject *loose = [[[NSManagedObject alloc] initWithEntity:[model.entitiesByName objectForKey:@"Folder"]
                                           insertIntoManagedObjectContext:nil] autorelease];
        NSManagedObject *looseNote = [[[NSManagedObject alloc] initWithEntity:[model.entitiesByName objectForKey:@"Note"]
                                               insertIntoManagedObjectContext:nil] autorelease];
        [loose setValue:looseNote forKey:@"pin"];
        CHECK(!FAULT(loose, @"pin"));

        /* nil and empty */
        context = openContext();
        empty = EMPTY(context);
        [empty valueForKey:@"pin"];
        CHECK(!FAULT(empty, @"pin"));
        NSSet *none = [empty valueForKey:@"notes"];
        CHECK(FAULT(empty, @"notes"));
        CHECK(none.count == 0);
        CHECK(!FAULT(empty, @"notes"));

        /* a refresh makes faults of them again */
        for (int merge = 0; merge < 2; merge++) {
            context = openContext();
            full = FULL(context);
            [[full valueForKey:@"notes"] count];
            [[full valueForKey:@"pin"] valueForKey:@"title"];
            [context refreshObject:full mergeChanges:merge];
            CHECK(FAULT(full, @"notes") && FAULT(full, @"pin") && full.isFault);
            [full valueForKey:@"name"];
            CHECK(FAULT(full, @"notes"));
        }

        /* changed here: no fault */
        context = openContext();
        full = FULL(context);
        [full setValue:nil forKey:@"pin"];
        [full setValue:[NSSet set] forKey:@"notes"];
        CHECK(!FAULT(full, @"pin") && !FAULT(full, @"notes"));

        context = openContext();
        full = FULL(context);
        note = [NSEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
        [note setValue:full forKey:@"folder"];
        CHECK(!FAULT(full, @"notes"));

        context = openContext();
        full = FULL(context);
        [context reset];
        CHECK(FAULT(full, @"notes") && FAULT(full, @"pin"));

        [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures;
}
