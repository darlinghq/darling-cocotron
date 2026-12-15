// SPDX-License-Identifier: MIT
//
// NSFetchedResultsController (class and delegate protocol from the public documentation) over an
// in-memory store, and the fetch index descriptions of an entity. Documented: sections are the values
// of sectionNameKeyPath in the sort order of the request, objectAtIndexPath: and indexPathForObject:
// map between a path (section, row) and an object, the request needs a sort descriptor, and the
// delegate is told of a content change. INFERRED (not pinned against macOS): this implementation
// re-fetches on an objects-did-change notification and sends only the two content callbacks.
// Prints PASS when everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <dlfcn.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Watcher : NSObject <NSFetchedResultsControllerDelegate> {
@public
    int will, did;
    NSMutableArray *log;
}
@end
@implementation Watcher
- (id) init { if ((self = [super init])) log = [[NSMutableArray alloc] init]; return self; }
- (void) controllerWillChangeContent: (NSFetchedResultsController *) c { will++; [log addObject: @"will"]; }
- (void) controllerDidChangeContent: (NSFetchedResultsController *) c { did++; [log addObject: @"did"]; }
- (void) controller: (NSFetchedResultsController *) c didChangeObject: (id) o atIndexPath: (NSIndexPath *) from
      forChangeType: (NSFetchedResultsChangeType) type newIndexPath: (NSIndexPath *) to {
    static const char *kinds[] = { "", "insert", "delete", "move", "update" };
    [log addObject: [NSString stringWithFormat: @"%s %@ -> %@", kinds[type], from ? [NSString stringWithFormat: @"%lu.%lu", (unsigned long) [from indexAtPosition: 0], (unsigned long) [from indexAtPosition: 1]] : @"-",
        to ? [NSString stringWithFormat: @"%lu.%lu", (unsigned long) [to indexAtPosition: 0], (unsigned long) [to indexAtPosition: 1]] : @"-"]];
}
- (void) controller: (NSFetchedResultsController *) c didChangeSection: (id<NSFetchedResultsSectionInfo>) info atIndex: (NSUInteger) i
      forChangeType: (NSFetchedResultsChangeType) type {
    [log addObject: [NSString stringWithFormat: @"section %s %lu", type == NSFetchedResultsChangeInsert ? "insert" : "delete", (unsigned long) i]];
}
@end

// Prints the file the CoreData image was loaded from, to tell which build ran.
static void printCoreDataImage(void) {
    Dl_info info;
    if (dladdr((const void *) &NSStoreTypeKey, &info) && info.dli_fname)
        printf("CoreData image: %s\n", info.dli_fname);
    else
        printf("CoreData image: unknown\n");
}

int main(void) {
    printCoreDataImage();
    @autoreleasepool {
        NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
        [name setName: @"name"]; [name setAttributeType: NSStringAttributeType]; [name setOptional: NO];
        NSAttributeDescription *group = [[[NSAttributeDescription alloc] init] autorelease];
        [group setName: @"group"]; [group setAttributeType: NSStringAttributeType]; [group setOptional: NO];
        NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
        [item setName: @"Item"];
        [item setProperties: @[name, group]];

        // indexes
        CHECK([[item indexes] count] == 0);
        NSFetchIndexElementDescription *element =
                [[[NSFetchIndexElementDescription alloc] initWithProperty: name collationType: NSFetchIndexElementTypeBinary] autorelease];
        CHECK([[element propertyName] isEqualToString: @"name"] && [element isAscending]);
        NSFetchIndexDescription *index = [[[NSFetchIndexDescription alloc] initWithName: @"byName" elements: @[element]] autorelease];
        [item setIndexes: @[index]];
        CHECK([[item indexes] count] == 1 && [[[item indexes] objectAtIndex: 0] entity] == item);
        CHECK([element indexDescription] == index);
        NSEntityDescription *itemCopy = [[item copy] autorelease];
        CHECK([[[itemCopy indexes] objectAtIndex: 0] entity] == itemCopy && [index entity] == item);

        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        NSAttributeDescription *otherName = [[[NSAttributeDescription alloc] init] autorelease];
        [otherName setName: @"name"]; [otherName setAttributeType: NSStringAttributeType]; [otherName setOptional: YES];
        NSEntityDescription *other = [[[NSEntityDescription alloc] init] autorelease];
        [other setName: @"Other"];
        [other setProperties: @[otherName]];
        [model setEntities: @[item, other]];
        NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;
        CHECK([psc addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: &error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: psc];

        NSString *rows[][2] = { {@"b1", @"B"}, {@"a1", @"A"}, {@"a2", @"A"}, {@"c1", @"C"} };
        for (int i = 0; i < 4; i++) {
            NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
            [o setValue: rows[i][0] forKey: @"name"];
            [o setValue: rows[i][1] forKey: @"group"];
        }
        CHECK([context save: &error]);

        NSFetchRequest *bad = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        BOOL raised = NO;
        @try { [[NSFetchedResultsController alloc] initWithFetchRequest: bad managedObjectContext: context sectionNameKeyPath: nil cacheName: nil]; }
        @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
        CHECK(raised);

        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"group" ascending: YES],
                                       [NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        NSFetchedResultsController *frc = [[[NSFetchedResultsController alloc] initWithFetchRequest: request
                managedObjectContext: context sectionNameKeyPath: @"group" cacheName: nil] autorelease];
        Watcher *watcher = [[[Watcher alloc] init] autorelease];
        [frc setDelegate: watcher];
        CHECK([frc fetchedObjects] == nil);
        CHECK([frc performFetch: &error]);
        CHECK([[frc fetchedObjects] count] == 4);
        CHECK([[frc sections] count] == 3);
        id<NSFetchedResultsSectionInfo> a = [[frc sections] objectAtIndex: 0];
        CHECK([[a name] isEqualToString: @"A"] && [a numberOfObjects] == 2);
        CHECK([[[a indexTitle] description] isEqualToString: @"A"]);
        NSManagedObject *second = [frc objectAtIndexPath: [NSIndexPath indexPathWithIndexes: (NSUInteger[]){0, 1} length: 2]];
        CHECK([[second valueForKey: @"name"] isEqualToString: @"a2"]);
        NSIndexPath *path = [frc indexPathForObject: second];
        CHECK([path indexAtPosition: 0] == 0 && [path indexAtPosition: 1] == 1);
        CHECK([[frc sectionIndexTitles] isEqual: (@[@"A", @"B", @"C"])]);

        NSManagedObject *added = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
        [added setValue: @"d1" forKey: @"name"]; [added setValue: @"D" forKey: @"group"];
        CHECK([context save: &error]);
        // the order is will, objects, sections, did (D sorts last: a new row 0 of a new section 3)
        NSArray *expected = @[@"will", @"insert - -> 3.0", @"section insert 3", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);
        CHECK([[frc fetchedObjects] count] == 5 && [[frc sections] count] == 4);

        // a change to an unrelated entity makes no callback
        [watcher->log removeAllObjects];
        NSManagedObject *unrelated = [NSEntityDescription insertNewObjectForEntityForName: @"Other" inManagedObjectContext: context];
        [unrelated setValue: @"x" forKey: @"name"];
        CHECK([context save: &error]);
        CHECK([watcher->log count] == 0);

        // an update in place
        [added setValue: @"d0" forKey: @"name"];
        CHECK([context save: &error]);
        expected = @[@"will", @"update 3.0 -> -", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);

        // a delete takes its section along
        [watcher->log removeAllObjects];
        [context deleteObject: added];
        CHECK([context save: &error]);
        expected = @[@"will", @"delete 3.0 -> -", @"section delete 3", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);

        // no section key path: one section, even for an empty result
        NSFetchRequest *none = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [none setPredicate: [NSPredicate predicateWithFormat: @"name == 'zzz'"]];
        [none setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        NSFetchedResultsController *empty = [[[NSFetchedResultsController alloc] initWithFetchRequest: none
                managedObjectContext: context sectionNameKeyPath: nil cacheName: nil] autorelease];
        CHECK([empty performFetch: &error] && [[empty sections] count] == 1 && [[empty fetchedObjects] count] == 0);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
