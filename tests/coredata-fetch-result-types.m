/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The result types of a fetch request, as documented: object IDs, a count, and dictionaries. A dictionary holds the
 * propertiesToFetch (given by name or by description, all attributes when none are given), leaves nil values out,
 * gives a to-one relationship as its destination's object ID, can be made distinct, and shows the store without the
 * context's pending changes. Public API only.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *result = [[[NSAttributeDescription alloc] init] autorelease];
    [result setName:name];
    [result setAttributeType:type];
    [result setOptional:YES];
    return result;
}

int main(void) {
    @autoreleasepool {
        NSEntityDescription *group = [[[NSEntityDescription alloc] init] autorelease];
        [group setName:@"Group"];
        [group setManagedObjectClassName:@"NSManagedObject"];
        NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
        [item setName:@"Item"];
        [item setManagedObjectClassName:@"NSManagedObject"];
        NSRelationshipDescription *owner = [[[NSRelationshipDescription alloc] init] autorelease];
        NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
        [owner setName:@"group"]; [owner setDestinationEntity:group]; [owner setMaxCount:1]; [owner setOptional:YES];
        [owner setDeleteRule:NSNullifyDeleteRule]; [owner setInverseRelationship:items];
        [items setName:@"items"]; [items setDestinationEntity:item]; [items setMaxCount:0]; [items setOptional:YES];
        [items setDeleteRule:NSNullifyDeleteRule]; [items setInverseRelationship:owner];
        NSAttributeDescription *sortKey = attribute(@"sort", NSInteger32AttributeType);
        [item setProperties:[NSArray arrayWithObjects:attribute(@"name", NSStringAttributeType), sortKey, attribute(@"kind", NSStringAttributeType), owner, nil]];
        [group setProperties:[NSArray arrayWithObjects:attribute(@"title", NSStringAttributeType), items, nil]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities:[NSArray arrayWithObjects:group, item, nil]];

        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"coredata-results-%d.sqlite", getpid()]];
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
        NSError *error = nil;
        CHECK([coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path] options:nil error:&error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator:coordinator];
        NSManagedObject *g = [NSEntityDescription insertNewObjectForEntityForName:@"Group" inManagedObjectContext:context];
        [g setValue:@"G" forKey:@"title"];
        for (int i = 0; i < 4; i++) {
            NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
            [object setValue:[NSString stringWithFormat:@"n%d", i] forKey:@"name"];
            [object setValue:[NSNumber numberWithInt:3 - i] forKey:@"sort"];
            [object setValue:(i < 2 ? @"a" : @"b") forKey:@"kind"];
            if (i == 0) [object setValue:g forKey:@"group"];
        }
        CHECK([context save:&error]);

        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        [request setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:@"sort" ascending:YES]]];

        [request setResultType:NSManagedObjectIDResultType];
        NSArray *ids = [context executeFetchRequest:request error:&error];
        CHECK([ids count] == 4 && [[ids objectAtIndex:0] isKindOfClass:[NSManagedObjectID class]]);
        CHECK([[[context objectWithID:[ids objectAtIndex:0]] valueForKey:@"name"] isEqual:@"n3"]);

        [request setResultType:NSCountResultType];
        NSArray *count = [context executeFetchRequest:request error:&error];
        CHECK([count count] == 1 && [[count objectAtIndex:0] unsignedIntegerValue] == 4);

        [request setResultType:NSDictionaryResultType];
        [request setPropertiesToFetch:[NSArray arrayWithObjects:@"name", sortKey, @"group", nil]];
        NSArray *rows = [context executeFetchRequest:request error:&error];
        CHECK([rows count] == 4);
        CHECK(([[rows objectAtIndex:0] isEqual:[NSDictionary dictionaryWithObjectsAndKeys:@"n3", @"name", [NSNumber numberWithInt:0], @"sort", nil]]));
        CHECK([[[rows lastObject] objectForKey:@"group"] isEqual:[g objectID]]);

        [request setPropertiesToFetch:[NSArray arrayWithObject:@"kind"]];
        [request setReturnsDistinctResults:YES];
        [request setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:@"kind" ascending:YES]]];
        rows = [context executeFetchRequest:request error:&error];
        CHECK(([[rows valueForKey:@"kind"] isEqual:([NSArray arrayWithObjects:@"a", @"b", nil])]));
        [request setFetchLimit:1];
        [request setFetchOffset:1];
        rows = [context executeFetchRequest:request error:&error];
        CHECK([[rows valueForKey:@"kind"] isEqual:[NSArray arrayWithObject:@"b"]]);

        // All attributes without propertiesToFetch; pending changes don't show.
        NSFetchRequest *all = [NSFetchRequest fetchRequestWithEntityName:@"Group"];
        [all setResultType:NSDictionaryResultType];
        [g setValue:@"changed" forKey:@"title"];
        [NSEntityDescription insertNewObjectForEntityForName:@"Group" inManagedObjectContext:context];
        rows = [context executeFetchRequest:all error:&error];
        CHECK([rows isEqual:[NSArray arrayWithObject:[NSDictionary dictionaryWithObject:@"G" forKey:@"title"]]]);
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures ? 1 : 0;
}
