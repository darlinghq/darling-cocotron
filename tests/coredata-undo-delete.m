// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// Undoing a delete over a SQLite store: before a save it restores what the delete rules cleared, leaves nothing
// updated and reports the changes, also to a fetched results controller; after a save it points nothing at the deleted row, so later saves and a reopen work. Prints PASS when
// everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Watcher : NSObject <NSFetchedResultsControllerDelegate> {
@public
    NSDictionary *changes; // of the last ObjectsDidChange notification
}
@end
@implementation Watcher
- (void) changed: (NSNotification *) note {
    [changes release];
    changes = [[note userInfo] retain];
}
- (void) controllerDidChangeContent: (NSFetchedResultsController *) controller {
}
@end

static NSManagedObjectModel *makeModel(NSDeleteRule rule) {
    NSEntityDescription *owner = [[[NSEntityDescription alloc] init] autorelease];
    [owner setName: @"Owner"];
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    [item setName: @"Item"];
    NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *of = [[[NSRelationshipDescription alloc] init] autorelease];
    [items setName: @"items"]; [items setDestinationEntity: item]; [items setMaxCount: 0];
    [of setName: @"owner"]; [of setDestinationEntity: owner]; [of setMaxCount: 1];
    [items setDeleteRule: rule];
    [of setDeleteRule: NSNullifyDeleteRule];
    [items setInverseRelationship: of];
    [of setInverseRelationship: items];
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName: @"name"];
    [name setAttributeType: NSStringAttributeType];
    [owner setProperties: @[items, name]];
    [item setProperties: @[of]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[owner, item]];
    return model;
}

static NSManagedObjectContext *openStore(NSManagedObjectModel *model, NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: nil URL: url options: nil error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static NSUInteger countOf(NSManagedObjectContext *context, NSString *entity) {
    return [context countForFetchRequest: [NSFetchRequest fetchRequestWithEntityName: entity] error: NULL];
}

int main(void) {
    @autoreleasepool {
        for (int cascade = 0; cascade < 2; cascade++) {
            NSManagedObjectModel *model = makeModel(cascade ? NSCascadeDeleteRule : NSNullifyDeleteRule);
            NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                    [NSString stringWithFormat: @"cd-undo-%d-%d.sqlite", getpid(), cascade]];
            NSURL *url = [NSURL fileURLWithPath: path];
            NSManagedObjectContext *context = openStore(model, url);
            NSManagedObject *owner = [NSEntityDescription insertNewObjectForEntityForName: @"Owner" inManagedObjectContext: context];
            NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
            [item setValue: owner forKey: @"owner"];
            NSError *error = nil;
            CHECK([context save: &error]);

            NSUndoManager *undoManager = [[[NSUndoManager alloc] init] autorelease];
            [undoManager setGroupsByEvent: NO];
            [context setUndoManager: undoManager];
            Watcher *watcher = [[[Watcher alloc] init] autorelease];
            [[NSNotificationCenter defaultCenter] addObserver: watcher selector: @selector(changed:)
                    name: NSManagedObjectContextObjectsDidChangeNotification object: context];
            NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Owner"];
            [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
            NSFetchedResultsController *frc = [[[NSFetchedResultsController alloc] initWithFetchRequest: request
                    managedObjectContext: context sectionNameKeyPath: nil cacheName: nil] autorelease];
            [frc setDelegate: watcher];
            CHECK([frc performFetch: &error] && [[frc fetchedObjects] count] == 1);
            [context deleteObject: owner];
            [context processPendingChanges];
            CHECK([[frc fetchedObjects] count] == 0);
            [undoManager undo];
            [context processPendingChanges];
            CHECK([[frc fetchedObjects] count] == 1);
            CHECK([[watcher->changes objectForKey: NSInsertedObjectsKey] containsObject: owner]);
            // the item comes back as inserted after a cascade, and as updated after a nullify
            CHECK([[watcher->changes objectForKey: cascade ? NSInsertedObjectsKey : NSUpdatedObjectsKey] containsObject: item]);
            [frc setDelegate: nil];
            [[NSNotificationCenter defaultCenter] removeObserver: watcher];
            CHECK([item valueForKey: @"owner"] == owner && ![item isDeleted]);
            CHECK([[context updatedObjects] count] == 0 && ![context hasChanges]);

            [context deleteObject: owner];
            CHECK([context save: &error]);
            [undoManager undo];
            CHECK(cascade || [item valueForKey: @"owner"] == nil);
            CHECK([context save: &error]);
            NSManagedObjectContext *reopened = openStore(model, url);
            CHECK(countOf(reopened, @"Owner") == 0 && countOf(reopened, @"Item") == (cascade ? 0 : 1));
            [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
        }
    }
    if (failures == 0) puts("PASS");
    return failures;
}
