/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSFetchedResultsController: the fetched objects are divided into sections by the section name key path, index
 * paths address them, and the section index titles are the capitalized first letters of the section names. A
 * delegate that tracks changes hears about objects inserted into, changed in and deleted from the context. Public
 * API only; the expectations follow the documentation.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Tracker : NSObject <NSFetchedResultsControllerDelegate> {
    // i386 does not synthesize them by itself
    int _willChange, _didChange, _inserts, _deletes, _updates;
}
@property (nonatomic) int willChange, didChange, inserts, deletes, updates;
@end

@implementation Tracker
@synthesize willChange = _willChange, didChange = _didChange, inserts = _inserts, deletes = _deletes, updates = _updates;
- (void)controllerWillChangeContent:(NSFetchedResultsController *)controller { self.willChange++; }
- (void)controllerDidChangeContent:(NSFetchedResultsController *)controller { self.didChange++; }
- (void)controller:(NSFetchedResultsController *)controller didChangeObject:(id)object atIndexPath:(NSIndexPath *)indexPath
    forChangeType:(NSFetchedResultsChangeType)type newIndexPath:(NSIndexPath *)newIndexPath
{
    if (type == NSFetchedResultsChangeInsert) self.inserts++;
    if (type == NSFetchedResultsChangeDelete) self.deletes++;
    if (type == NSFetchedResultsChangeUpdate) self.updates++;
}
@end

static NSManagedObjectModel *makeModel(void) {
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    item.name = @"Item";
    item.managedObjectClassName = @"NSManagedObject";
    NSAttributeDescription *title = [[[NSAttributeDescription alloc] init] autorelease];
    title.name = @"title";
    title.attributeType = NSStringAttributeType;
    title.optional = YES;
    NSAttributeDescription *group = [[[NSAttributeDescription alloc] init] autorelease];
    group.name = @"group";
    group.attributeType = NSStringAttributeType;
    group.optional = YES;
    item.properties = @[title, group];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    model.entities = @[item];
    return model;
}

static NSManagedObject *insert(NSManagedObjectContext *context, NSString *group, NSString *title) {
    NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:context];
    [object setValue:group forKey:@"group"];
    [object setValue:title forKey:@"title"];
    return object;
}

static NSIndexPath *path(NSUInteger section, NSUInteger row) {
    NSUInteger indexes[2] = { section, row };
    return [NSIndexPath indexPathWithIndexes:indexes length:2];
}

int main(void) {
    @autoreleasepool {
        NSManagedObjectModel *model = makeModel();
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
        CHECK([coordinator addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil error:NULL] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
        context.persistentStoreCoordinator = coordinator;

        insert(context, @"apple", @"a1");
        insert(context, @"apple", @"a2");
        insert(context, @"banana", @"b1");
        CHECK([context save:NULL]);

        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        request.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"group" ascending:YES],
                                     [NSSortDescriptor sortDescriptorWithKey:@"title" ascending:YES] ];

        NSFetchedResultsController *sectioned = [[[NSFetchedResultsController alloc] initWithFetchRequest:request
            managedObjectContext:context sectionNameKeyPath:@"group" cacheName:nil] autorelease];
        CHECK(sectioned.fetchedObjects == nil);
        CHECK([sectioned performFetch:NULL]);
        CHECK(sectioned.fetchedObjects.count == 3);
        CHECK(sectioned.sections.count == 2);
        id<NSFetchedResultsSectionInfo> first = sectioned.sections[0];
        CHECK([first.name isEqualToString:@"apple"]);
        CHECK(first.numberOfObjects == 2);
        CHECK([first.indexTitle isEqualToString:@"A"]);
        CHECK([sectioned.sectionIndexTitles isEqualToArray:(@[ @"A", @"B" ])]);
        CHECK([sectioned sectionForSectionIndexTitle:@"B" atIndex:1] == 1);
        NSManagedObject *b1 = [sectioned objectAtIndexPath:path(1, 0)];
        CHECK([[b1 valueForKey:@"title"] isEqualToString:@"b1"]);
        CHECK([[sectioned indexPathForObject:b1] isEqual:path(1, 0)]);
        BOOL raised = NO;
        @try {
            [sectioned objectAtIndexPath:path(2, 0)];
        } @catch (NSException *exception) {
            raised = YES;
        }
        CHECK(raised);

        // Without a section key path there is one unnamed section.
        NSFetchedResultsController *flat = [[[NSFetchedResultsController alloc] initWithFetchRequest:request
            managedObjectContext:context sectionNameKeyPath:nil cacheName:@"cache"] autorelease];
        Tracker *tracker = [[Tracker new] autorelease];
        flat.delegate = tracker;
        CHECK([flat performFetch:NULL]);
        CHECK(flat.sections.count == 1);
        CHECK([flat.cacheName isEqualToString:@"cache"]);

        insert(context, @"cherry", @"c1");
        [context processPendingChanges];
        CHECK(tracker.willChange == 1);
        CHECK(tracker.didChange == 1);
        CHECK(tracker.inserts == 1);
        CHECK(flat.fetchedObjects.count == 4);

        [b1 setValue:@"b2" forKey:@"title"];
        [context processPendingChanges];
        CHECK(tracker.updates == 1);

        [context deleteObject:b1];
        [context processPendingChanges];
        CHECK(tracker.deletes == 1);
        CHECK(flat.fetchedObjects.count == 3);
        [NSFetchedResultsController deleteCacheWithName:@"cache"];
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
