/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A fetch request for managed objects may set propertiesToFetch, returnsDistinctResults and
 * relationshipKeyPathsForPrefetching. As documented, the first two apply to dictionary results only and prefetching
 * only saves faulting later, so the fetch returns the same objects as without them. Public API only.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
        [entity setName:@"Element"];
        [entity setManagedObjectClassName:@"NSManagedObject"];
        NSAttributeDescription *key = [[[NSAttributeDescription alloc] init] autorelease];
        [key setName:@"key"];
        [key setAttributeType:NSStringAttributeType];
        NSAttributeDescription *value = [[[NSAttributeDescription alloc] init] autorelease];
        [value setName:@"value"];
        [value setAttributeType:NSStringAttributeType];
        [entity setProperties:[NSArray arrayWithObjects:key, value, nil]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities:[NSArray arrayWithObject:entity]];

        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"coredata-hints-%d.sqlite", getpid()]];
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
        NSError *error = nil;
        CHECK([coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path] options:nil error:&error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator:coordinator];
        for (int i = 0; i < 3; i++) {
            NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Element" inManagedObjectContext:context];
            [object setValue:[NSString stringWithFormat:@"k%d", i] forKey:@"key"];
            [object setValue:@"v" forKey:@"value"];
        }
        CHECK([context save:&error]);

        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Element"];
        [request setPredicate:[NSPredicate predicateWithFormat:@"key IN %@", [NSArray arrayWithObjects:@"k0", @"k2", nil]]];
        [request setPropertiesToFetch:[NSArray arrayWithObjects:@"key", @"value", nil]];
        [request setReturnsDistinctResults:YES];
        [request setRelationshipKeyPathsForPrefetching:[NSArray array]];
        error = nil;
        NSArray *results = [context executeFetchRequest:request error:&error];
        CHECK(results != nil && error == nil);
        CHECK([results count] == 2);
        CHECK(([[NSSet setWithArray:[results valueForKey:@"key"]] isEqual:[NSSet setWithObjects:@"k0", @"k2", nil]]));
        CHECK([[results lastObject] isKindOfClass:[NSManagedObject class]]);
        CHECK([context countForFetchRequest:request error:&error] == 2);
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures ? 1 : 0;
}
