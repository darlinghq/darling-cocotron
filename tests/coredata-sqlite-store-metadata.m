/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Metadata of a SQLite store. +[NSPersistentStoreCoordinator setMetadata:forPersistentStoreOfType:URL:options:error:]
 * keeps the application's own keys, and +metadataForPersistentStoreOfType:URL:options:error: returns them along with
 * the store type and UUID, which the store manages itself. Metadata set on an open store with
 * -setMetadata:forPersistentStore: is written with the next save. Public API only; the expectations follow the
 * documentation.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSManagedObjectModel *makeModel(void) {
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setName:@"Item"];
    [entity setManagedObjectClassName:@"NSManagedObject"];
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName:@"title"];
    [attribute setAttributeType:NSStringAttributeType];
    [entity setProperties:[NSArray arrayWithObject:attribute]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObject:entity]];
    return model;
}

int main(void) {
    @autoreleasepool {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"coredata-metadata-%d.sqlite", getpid()]];
        NSURL *url = [NSURL fileURLWithPath:path];
        NSManagedObjectModel *model = makeModel();
        NSError *error = nil;
        NSString *uuid = nil;
        @autoreleasepool {
            NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
            NSPersistentStore *store = [coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error];
            CHECK(store != nil);
            uuid = [[[store metadata] objectForKey:NSStoreUUIDKey] retain];
            [coordinator removePersistentStore:store error:NULL];
        }

        // The class method keeps the application's keys; the store's own ones stay as they were.
        NSDictionary *mine = [NSDictionary dictionaryWithObjectsAndKeys:@"one", @"AppKey", @"bogus", NSStoreUUIDKey, nil];
        CHECK([NSPersistentStoreCoordinator setMetadata:mine forPersistentStoreOfType:NSSQLiteStoreType URL:url options:nil error:&error]);
        NSDictionary *read = [NSPersistentStoreCoordinator metadataForPersistentStoreOfType:NSSQLiteStoreType URL:url options:nil error:&error];
        CHECK([[read objectForKey:@"AppKey"] isEqual:@"one"]);
        CHECK([[read objectForKey:NSStoreUUIDKey] isEqual:uuid]);
        CHECK([[read objectForKey:NSStoreTypeKey] isEqual:NSSQLiteStoreType]);

        // Metadata of an open store is saved with the context.
        @autoreleasepool {
            NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
            NSPersistentStore *store = [coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error];
            CHECK([[[store metadata] objectForKey:@"AppKey"] isEqual:@"one"]);
            NSMutableDictionary *updated = [[[coordinator metadataForPersistentStore:store] mutableCopy] autorelease];
            [updated setObject:@"two" forKey:@"AppKey"];
            [coordinator setMetadata:updated forPersistentStore:store];
            NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
            [context setPersistentStoreCoordinator:coordinator];
            [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
            CHECK([context save:&error]);
            [coordinator removePersistentStore:store error:NULL];
        }
        read = [NSPersistentStoreCoordinator metadataForPersistentStoreOfType:NSSQLiteStoreType URL:url options:nil error:&error];
        CHECK([[read objectForKey:@"AppKey"] isEqual:@"two"]);
        CHECK([[read objectForKey:NSStoreUUIDKey] isEqual:uuid]);

        // A file that isn't a store is refused.
        NSURL *missing = [NSURL fileURLWithPath:[path stringByAppendingString:@".missing"]];
        error = nil;
        CHECK(![NSPersistentStoreCoordinator setMetadata:mine forPersistentStoreOfType:NSSQLiteStoreType URL:missing options:nil error:&error]);
        CHECK(error != nil);
        [[NSFileManager defaultManager] removeItemAtPath:[missing path] error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        [uuid release];
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures ? 1 : 0;
}
