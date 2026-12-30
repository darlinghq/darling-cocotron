// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A fetch without pending changes finds and orders what the store has. The objects are those of the context, with their
// changes, also the deleted ones; new objects are not found. A child context does not see the changes of its parent then.
// Checked on macOS 26.7.3 (black-box) with a SQLite and an in-memory store. Prints PASS.

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static NSString *describe(NSArray *objects) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSManagedObject *object in objects)
        [parts addObject: [NSString stringWithFormat: @"%@%@", [object valueForKey: @"title"],
                [object isDeleted] ? @"-" : [object isInserted] ? @"+" : [object isUpdated] ? @"*" : @""]];
    return [parts componentsJoinedByString: @" "];
}

static void check(int line, NSManagedObjectContext *context, NSString *title, NSUInteger limit, BOOL pending, NSString *expected) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Note"];
    [request setSortDescriptors: [NSArray arrayWithObject: [NSSortDescriptor sortDescriptorWithKey: @"title" ascending: YES]]];
    [request setPredicate: title ? [NSPredicate predicateWithFormat: @"title == %@", title] : nil];
    [request setFetchLimit: limit];
    [request setIncludesPendingChanges: pending];
    NSArray *found = [context executeFetchRequest: request error: NULL];
    if (found == nil || ![describe(found) isEqualToString: expected]
            || [context countForFetchRequest: request error: NULL] != [found count]) {
        printf("FAIL line %d: %s, expected %s\n", line, found ? [describe(found) UTF8String] : "nil", [expected UTF8String]);
        failures++;
    }
    [request setResultType: NSManagedObjectIDResultType];
    if (!pending && ![[context executeFetchRequest: request error: NULL] isEqual: [found valueForKey: @"objectID"]]) {
        printf("FAIL line %d: object IDs\n", line);
        failures++;
    }
}
#define CHECK(...) check(__LINE__, __VA_ARGS__)

static NSManagedObject *insert(NSManagedObjectContext *context, NSString *title) {
    NSManagedObject *note = [NSEntityDescription insertNewObjectForEntityForName: @"Note" inManagedObjectContext: context];
    [note setValue: title forKey: @"title"];
    return note;
}

static void run(NSString *type, NSURL *url) {
    NSAttributeDescription *title = [[NSAttributeDescription new] autorelease];
    [title setName: @"title"];
    [title setAttributeType: NSStringAttributeType];
    NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
    [entity setName: @"Note"];
    [entity setManagedObjectClassName: @"NSManagedObject"];
    [entity setProperties: [NSArray arrayWithObject: title]];
    NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
    [model setEntities: [NSArray arrayWithObject: entity]];
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    [coordinator addPersistentStoreWithType: type configuration: nil URL: url options: nil error: NULL];
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc]
            initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator: coordinator];

    insert(context, @"a");
    NSManagedObject *b = insert(context, @"b"), *c = insert(context, @"c");
    insert(context, @"d");
    if (![context save: NULL])
        failures++, printf("FAIL save\n");
    [b setValue: @"z" forKey: @"title"];
    [context deleteObject: c];
    insert(context, @"n");

    CHECK(context, nil, 0, YES, @"a d n+ z*");
    CHECK(context, nil, 0, NO, @"a z* c- d");
    CHECK(context, nil, 2, NO, @"a z*");
    CHECK(context, @"b", 0, NO, @"z*");
    CHECK(context, @"z", 0, NO, @"");
    CHECK(context, @"c", 0, NO, @"c-");
    CHECK(context, @"n", 0, NO, @"");

    NSManagedObjectContext *child = [[[NSManagedObjectContext alloc]
            initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [child setParentContext: context];
    insert(child, @"m");
    CHECK(child, nil, 0, NO, @"a z c d");
    CHECK(child, nil, 0, YES, @"a d m+ n z");
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"coredata-no-pending-%d.sqlite", getpid()]];
    run(NSSQLiteStoreType, [NSURL fileURLWithPath: path]);
    run(NSInMemoryStoreType, nil);
    for (NSString *suffix in [NSArray arrayWithObjects: @"", @"-wal", @"-shm", nil])
        unlink([[path stringByAppendingString: suffix] fileSystemRepresentation]);
    if (!failures)
        printf("PASS\n");
    [pool drain];
    return failures;
}
