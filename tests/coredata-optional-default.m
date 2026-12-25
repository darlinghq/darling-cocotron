// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// A property is optional by default. A SQLite store written while relationships were not, from a model that never set
// them, still opens, saves and reopens. The old description is made by setting the old default on the first model.
// Prints PASS when everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSManagedObjectModel *makeModel(BOOL oldDefault) {
    NSEntityDescription *node = [[[NSEntityDescription alloc] init] autorelease];
    [node setName: @"Node"];
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName: @"name"];
    [name setAttributeType: NSStringAttributeType];
    NSRelationshipDescription *next = [[[NSRelationshipDescription alloc] init] autorelease];
    [next setName: @"next"];
    [next setDestinationEntity: node];
    [next setMaxCount: 1];
    CHECK([name isOptional] && [next isOptional]);
    if (oldDefault)
        [next setOptional: NO];
    [node setProperties: @[name, next]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[node]];
    return model;
}

static NSManagedObjectContext *openStore(NSManagedObjectModel *model, NSURL *url, NSError **failure) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    if (![coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: failure])
        return nil;
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

int main(void) {
    @autoreleasepool {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: [NSString stringWithFormat: @"cd-optional-%d.sqlite", getpid()]];
        NSURL *url = [NSURL fileURLWithPath: path];
        NSError *error = nil;

        @autoreleasepool {
            NSManagedObjectContext *context = openStore(makeModel(YES), url, &error);
            CHECK(context != nil);
            NSManagedObject *first = [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: context];
            [first setValue: first forKey: @"next"];
            CHECK([context save: &error]);
        }
        for (int round = 0; round < 2; round++) {
            @autoreleasepool {
                NSManagedObjectContext *context = openStore(makeModel(NO), url, &error);
                // macOS refuses the store (134100, the model is not the store's); Darling must open it
                if (context == nil && [error code] == NSPersistentStoreIncompatibleVersionHashError &&
                        ![[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"])
                    break;
                CHECK(context != nil);
                NSArray *nodes = [context executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Node"] error: &error];
                CHECK([nodes count] == (NSUInteger) round + 1);
                [NSEntityDescription insertNewObjectForEntityForName: @"Node" inManagedObjectContext: context];
                CHECK([context save: &error]);
            }
        }
        [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
    }
    if (failures == 0) puts("PASS");
    return failures;
}
