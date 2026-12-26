/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSManagedObjectModel's entity version hashes and isConfiguration:compatibleWithStoreMetadata:. As documented, a
 * version hash changes with the parts of a model that matter to a store (names, property types, optionality,
 * the version hash modifier) and not with the class name or user info. A store fits a configuration when its
 * metadata has the same hash for every entity of it; metadata without hashes fits nothing. A SQLite store reports
 * the hashes of the model it was made for. Public API only.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSManagedObjectModel *makeModel(NSAttributeType type, BOOL optional, NSString *className, NSString *modifier) {
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setName:@"Item"];
    [entity setManagedObjectClassName:className];
    [entity setVersionHashModifier:modifier];
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName:@"title"];
    [attribute setAttributeType:type];
    [attribute setOptional:optional];
    [entity setProperties:[NSArray arrayWithObject:attribute]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObject:entity]];
    return model;
}

int main(void) {
    @autoreleasepool {
        NSManagedObjectModel *base = makeModel(NSStringAttributeType, YES, @"NSManagedObject", nil);
        NSDictionary *hashes = [base entityVersionHashesByName];
        CHECK([hashes count] == 1);
        CHECK([[hashes objectForKey:@"Item"] isKindOfClass:[NSData class]]);
        CHECK([[hashes objectForKey:@"Item"] isEqual:[[[base entitiesByName] objectForKey:@"Item"] versionHash]]);

        // The same description gives the same hash; the class name does not count.
        CHECK([[makeModel(NSStringAttributeType, YES, @"NSManagedObject", nil) entityVersionHashesByName] isEqual:hashes]);
        CHECK([[makeModel(NSStringAttributeType, YES, @"OtherClass", nil) entityVersionHashesByName] isEqual:hashes]);
        // Type, optionality and the modifier do.
        CHECK(![[makeModel(NSInteger32AttributeType, YES, @"NSManagedObject", nil) entityVersionHashesByName] isEqual:hashes]);
        CHECK(![[makeModel(NSStringAttributeType, NO, @"NSManagedObject", nil) entityVersionHashesByName] isEqual:hashes]);
        CHECK(![[makeModel(NSStringAttributeType, YES, @"NSManagedObject", @"v2") entityVersionHashesByName] isEqual:hashes]);
        CHECK([[[[base entitiesByName] objectForKey:@"Item"] versionHashModifier] length] == 0);

        // macOS compares the hashes strictly only with their version, a key it has no public constant for.
        NSDictionary *metadata = [NSDictionary dictionaryWithObjectsAndKeys:hashes, NSStoreModelVersionHashesKey,
            [NSNumber numberWithInt:3], @"NSStoreModelVersionHashesVersion", nil];
        CHECK([base isConfiguration:nil compatibleWithStoreMetadata:metadata]);
        CHECK(![makeModel(NSDateAttributeType, YES, @"NSManagedObject", nil) isConfiguration:nil compatibleWithStoreMetadata:metadata]);
        CHECK(![base isConfiguration:nil compatibleWithStoreMetadata:[NSDictionary dictionary]]);
        CHECK(![base isConfiguration:nil compatibleWithStoreMetadata:[NSDictionary dictionaryWithObject:[NSDictionary dictionary] forKey:NSStoreModelVersionHashesKey]]);

        // A SQLite store's metadata has the hashes of the model it was made for.
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"coredata-hashes-%d.sqlite", getpid()]];
        NSURL *url = [NSURL fileURLWithPath:path];
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:base] autorelease];
        NSError *error = nil;
        NSPersistentStore *store = [coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error];
        CHECK(store != nil);
        CHECK([[[store metadata] objectForKey:NSStoreModelVersionHashesKey] isEqual:hashes]);
        NSDictionary *read = [NSPersistentStoreCoordinator metadataForPersistentStoreOfType:NSSQLiteStoreType URL:url options:nil error:&error];
        CHECK([base isConfiguration:nil compatibleWithStoreMetadata:read]);
        CHECK(![makeModel(NSInteger64AttributeType, YES, @"NSManagedObject", nil) isConfiguration:nil compatibleWithStoreMetadata:read]);
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures ? 1 : 0;
}
