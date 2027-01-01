// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A dictionary fetch from a SQLite store sorts by the computed columns that it fetches, before the limit applies.
// Checked on macOS 26.7.3 (black-box). Prints PASS; the exit code is the number of failures.

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>

static NSManagedObjectContext *context;
static int failures;

static NSExpressionDescription *column(NSString *name, NSString *function, NSString *key) {
    NSExpression *path = [NSExpression expressionForKeyPath: key];
    NSExpressionDescription *result = [[NSExpressionDescription new] autorelease];
    [result setName: name];
    [result setExpression: function ? [NSExpression expressionForFunction: function
                                                                arguments: [NSArray arrayWithObject: path]] : path];
    [result setExpressionResultType: NSInteger64AttributeType];
    return result;
}

static NSSortDescriptor *by(NSString *key, BOOL ascending) {
    return [NSSortDescriptor sortDescriptorWithKey: key ascending: ascending];
}

// The rows as "name:value name:value", with expected nil for a refusal.
static void check(int line, NSArray *fetched, BOOL grouped, NSArray *sort, NSUInteger limit, NSString *value, NSString *expected) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
    [request setResultType: NSDictionaryResultType];
    [request setPropertiesToFetch: fetched];
    if (grouped)
        [request setPropertiesToGroupBy: [NSArray arrayWithObject: @"name"]];
    [request setSortDescriptors: sort];
    [request setFetchLimit: limit];
    NSString *got = nil;
    @try {
        NSMutableArray *rows = [NSMutableArray array];
        for (NSDictionary *row in [context executeFetchRequest: request error: NULL])
            [rows addObject: [NSString stringWithFormat: @"%@:%@", [row objectForKey: @"name"], [row objectForKey: value]]];
        got = [rows componentsJoinedByString: @" "];
    } @catch (NSException *exception) {
        if (![[exception name] isEqualToString: NSInvalidArgumentException])
            got = [exception name];
    }
    if (got != expected && ![got isEqualToString: expected]) {
        printf("FAIL line %d: %s, expected %s\n", line, got ? [got UTF8String] : "refused",
                expected ? [expected UTF8String] : "a refusal");
        failures++;
    }
}
#define CHECK(...) check(__LINE__, __VA_ARGS__)
#define LIST(...) [NSArray arrayWithObjects: __VA_ARGS__, nil]

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSAttributeDescription *name = [[NSAttributeDescription new] autorelease], *size = [[NSAttributeDescription new] autorelease];
    [name setName: @"name"];
    [name setAttributeType: NSStringAttributeType];
    [size setName: @"size"];
    [size setAttributeType: NSInteger32AttributeType];
    NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
    [entity setName: @"Item"];
    [entity setManagedObjectClassName: @"NSManagedObject"];
    [entity setProperties: LIST(name, size)];
    NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
    [model setEntities: LIST(entity)];
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"coredata-sort-expression-%d.sqlite", getpid()]];
    [coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil
                                        URL: [NSURL fileURLWithPath: path] options: nil error: NULL];
    context = [[NSManagedObjectContext alloc] initWithConcurrencyType: NSMainQueueConcurrencyType];
    [context setPersistentStoreCoordinator: coordinator];
    static const struct { const char *name; int size; } items[] = {
        {"a", 0}, {"b", 5}, {"b", 3}, {"c", 1}, {"c", 6}, {"c", 4}, {"d", 2}, {"d", 7}};
    for (unsigned i = 0; i < sizeof items / sizeof *items; i++) {
        NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
        [item setValue: [NSString stringWithUTF8String: items[i].name] forKey: @"name"];
        [item setValue: [NSNumber numberWithInt: items[i].size] forKey: @"size"];
    }
    if (![context save: NULL])
        failures++, printf("FAIL save\n");

    id count = column(@"count", @"count:", @"name"), total = column(@"total", @"sum:", @"size");
    CHECK(LIST(@"name", count), YES, LIST(by(@"count", NO), by(@"name", YES)), 0, @"count", @"c:3 b:2 d:2 a:1");
    CHECK(LIST(@"name", count), YES, LIST(by(@"count", YES), by(@"name", NO)), 0, @"count", @"a:1 d:2 b:2 c:3");
    CHECK(LIST(@"name", count), YES, LIST(by(@"count", NO)), 1, @"count", @"c:3");
    CHECK(LIST(@"name", count, total), YES, LIST(by(@"total", NO)), 0, @"total", @"c:11 d:9 b:8 a:0");
    CHECK(LIST(@"name", count), YES, LIST(by(@"total", NO)), 0, @"count", nil); // not fetched
    CHECK(LIST(@"name", column(@"alias", nil, @"size")), NO, LIST(by(@"alias", NO)), 3, @"alias", @"d:7 c:6 b:5");
    CHECK(LIST(@"name", count), YES,
            LIST([NSSortDescriptor sortDescriptorWithKey: @"count" ascending: YES selector: @selector(caseInsensitiveCompare:)],
                 by(@"name", YES)), 0, @"count", @"a:1 b:2 d:2 c:3");

    for (NSString *suffix in LIST(@"", @"-wal", @"-shm"))
        unlink([[path stringByAppendingString: suffix] fileSystemRepresentation]);
    if (!failures)
        printf("PASS\n");
    [pool drain];
    return failures;
}
