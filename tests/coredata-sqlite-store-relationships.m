/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A SQLite store keeps models with relationships of every documented kind: without an inverse, many-to-many,
 * required, with a minimum count and with any delete rule, transformable attributes (with the default transformer
 * and a named one) and sub-entities. Deleting an object follows the delete rules: nullify clears the inverse,
 * cascade deletes the destination objects. Everything survives saving and reopening the store. Public API only;
 * the expectations follow the documentation.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface UppercaseDataTransformer : NSValueTransformer
@end
@implementation UppercaseDataTransformer
+ (Class)transformedValueClass { return [NSData class]; }
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)value { return [[value uppercaseString] dataUsingEncoding:NSUTF8StringEncoding]; }
- (id)reverseTransformedValue:(id)value { return [[[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding] autorelease]; }
@end

static NSEntityDescription *entityNamed(NSString *name) {
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setName:name];
    [entity setManagedObjectClassName:@"NSManagedObject"];
    return entity;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, BOOL toMany, NSDeleteRule rule) {
    NSRelationshipDescription *result = [[[NSRelationshipDescription alloc] init] autorelease];
    [result setName:name];
    [result setDestinationEntity:destination];
    [result setMaxCount:toMany ? 0 : 1];
    [result setDeleteRule:rule];
    [result setOptional:YES];
    return result;
}

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *result = [[[NSAttributeDescription alloc] init] autorelease];
    [result setName:name];
    [result setAttributeType:type];
    [result setOptional:YES];
    return result;
}

static NSManagedObjectModel *makeModel(void) {
    NSEntityDescription *folder = entityNamed(@"Folder"), *note = entityNamed(@"Note"), *tag = entityNamed(@"Tag");
    NSEntityDescription *item = entityNamed(@"Item"), *photo = entityNamed(@"Photo");
    [item setAbstract:YES];
    [item setSubentities:[NSArray arrayWithObject:photo]];

    NSRelationshipDescription *notes = relationship(@"notes", note, YES, NSCascadeDeleteRule);
    NSRelationshipDescription *folderOfNote = relationship(@"folder", folder, NO, NSNullifyDeleteRule);
    [folderOfNote setOptional:NO];
    [notes setInverseRelationship:folderOfNote]; [folderOfNote setInverseRelationship:notes];
    NSRelationshipDescription *tags = relationship(@"tags", tag, YES, NSNullifyDeleteRule);
    NSRelationshipDescription *tagged = relationship(@"notes", note, YES, NSNullifyDeleteRule);
    [tags setInverseRelationship:tagged]; [tagged setInverseRelationship:tags];
    NSRelationshipDescription *pinned = relationship(@"pinned", note, NO, NSNoActionDeleteRule); // no inverse
    NSRelationshipDescription *items = relationship(@"items", item, YES, NSNullifyDeleteRule);    // no inverse, to an abstract entity
    [items setMinCount:0];

    NSAttributeDescription *archived = attribute(@"archived", NSTransformableAttributeType);
    NSAttributeDescription *shouted = attribute(@"shouted", NSTransformableAttributeType);
    [shouted setValueTransformerName:@"UppercaseDataTransformer"];

    [folder setProperties:[NSArray arrayWithObjects:attribute(@"name", NSStringAttributeType), notes, pinned, items, nil]];
    [note setProperties:[NSArray arrayWithObjects:attribute(@"title", NSStringAttributeType), folderOfNote, tags, archived, shouted, nil]];
    [tag setProperties:[NSArray arrayWithObjects:attribute(@"label", NSStringAttributeType), tagged, nil]];
    [item setProperties:[NSArray arrayWithObject:attribute(@"caption", NSStringAttributeType)]];
    [photo setProperties:[NSArray arrayWithObjects:attribute(@"caption", NSStringAttributeType), attribute(@"pixels", NSInteger32AttributeType), nil]];

    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObjects:folder, note, tag, item, photo, nil]];
    return model;
}

static NSManagedObjectContext *openStore(NSManagedObjectModel *model, NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error]) {
        printf("open failed: %s\n", [[error description] UTF8String]);
        return nil;
    }
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

static NSArray *fetch(NSManagedObjectContext *context, NSString *entity) {
    return [context executeFetchRequest:[NSFetchRequest fetchRequestWithEntityName:entity] error:NULL];
}

int main(void) {
    @autoreleasepool {
        [NSValueTransformer setValueTransformer:[[[UppercaseDataTransformer alloc] init] autorelease] forName:@"UppercaseDataTransformer"];
        NSManagedObjectModel *model = makeModel();
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"coredata-relationships-%d.sqlite", getpid()]];
        NSURL *url = [NSURL fileURLWithPath:path];

        @autoreleasepool {
            NSManagedObjectContext *context = openStore(model, url);
            CHECK(context != nil);
            NSManagedObject *folder = [NSEntityDescription insertNewObjectForEntityForName:@"Folder" inManagedObjectContext:context];
            NSManagedObject *a = [NSEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
            NSManagedObject *b = [NSEntityDescription insertNewObjectForEntityForName:@"Note" inManagedObjectContext:context];
            NSManagedObject *t = [NSEntityDescription insertNewObjectForEntityForName:@"Tag" inManagedObjectContext:context];
            NSManagedObject *photo = [NSEntityDescription insertNewObjectForEntityForName:@"Photo" inManagedObjectContext:context];
            [folder setValue:@"F" forKey:@"name"];
            [a setValue:@"a" forKey:@"title"]; [b setValue:@"b" forKey:@"title"];
            [a setValue:folder forKey:@"folder"]; [b setValue:folder forKey:@"folder"];
            [a setValue:[NSSet setWithObject:t] forKey:@"tags"];
            [b setValue:[NSSet setWithObject:t] forKey:@"tags"];
            [a setValue:[NSArray arrayWithObjects:@"x", [NSNumber numberWithInt:2], nil] forKey:@"archived"];
            [a setValue:@"quiet" forKey:@"shouted"];
            [folder setValue:a forKey:@"pinned"];
            [photo setValue:@"cat" forKey:@"caption"];
            [folder setValue:[NSSet setWithObject:photo] forKey:@"items"];
            NSError *error = nil;
            CHECK([context save:&error]);
        }

        @autoreleasepool {
            NSManagedObjectContext *context = openStore(model, url);
            CHECK(context != nil);
            NSManagedObject *folder = [fetch(context, @"Folder") lastObject];
            CHECK([[folder valueForKey:@"notes"] count] == 2);
            NSManagedObject *a = [folder valueForKey:@"pinned"];
            CHECK([[a valueForKey:@"title"] isEqual:@"a"]);
            CHECK(([[a valueForKey:@"archived"] isEqual:([NSArray arrayWithObjects:@"x", [NSNumber numberWithInt:2], nil])]));
            CHECK([[a valueForKey:@"shouted"] isEqual:@"QUIET"]);
            NSManagedObject *t = [fetch(context, @"Tag") lastObject];
            CHECK([[t valueForKey:@"notes"] count] == 2);
            CHECK([[[folder valueForKey:@"items"] anyObject] isKindOfClass:[NSManagedObject class]]);
            CHECK([[[[[folder valueForKey:@"items"] anyObject] entity] name] isEqual:@"Photo"]);
            CHECK(([fetch(context, @"Item") count] == 1));

            // Cascade: deleting the folder deletes its notes; nullify: the tag loses them.
            [context deleteObject:folder];
            [context processPendingChanges];
            CHECK([a isDeleted]);
            CHECK([[t valueForKey:@"notes"] count] == 0);
            NSError *error = nil;
            CHECK([context save:&error]);
        }

        @autoreleasepool {
            NSManagedObjectContext *context = openStore(model, url);
            CHECK(([fetch(context, @"Folder") count] == 0));
            CHECK(([fetch(context, @"Note") count] == 0));
            CHECK(([fetch(context, @"Tag") count] == 1));
            CHECK(([[[fetch(context, @"Tag") lastObject] valueForKey:@"notes"] count] == 0));
            CHECK(([fetch(context, @"Photo") count] == 1));
        }
        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures ? 1 : 0;
}
