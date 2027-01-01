// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// What an NSFetchedResultsController tells its delegate, over an in-memory store: objects and sections inserted and
// deleted, the fewest moves that explain a new order, and a reload after a reset. The order of the callbacks and the
// kinds of change are those of macOS 26.7.3; the reload after a reset is INFERRED and checked on Darling only. Prints PASS when everything holds; the exit
// code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>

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

int main(void) {
    @autoreleasepool {
        NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
        [name setName: @"name"]; [name setAttributeType: NSStringAttributeType]; [name setOptional: NO];
        NSAttributeDescription *group = [[[NSAttributeDescription alloc] init] autorelease];
        [group setName: @"group"]; [group setAttributeType: NSStringAttributeType]; [group setOptional: NO];
        NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
        [item setName: @"Item"];
        [item setProperties: @[name, group]];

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
        // the order is will, sections, objects, did (D sorts last: a new row 0 of a new section 3)
        NSArray *expected = @[@"will", @"section insert 3", @"insert - -> 3.0", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);
        CHECK([[frc fetchedObjects] count] == 5 && [[frc sections] count] == 4);

        // a change to an unrelated entity makes no callback
        [watcher->log removeAllObjects];
        NSManagedObject *unrelated = [NSEntityDescription insertNewObjectForEntityForName: @"Other" inManagedObjectContext: context];
        [unrelated setValue: @"x" forKey: @"name"];
        CHECK([context save: &error]);
        CHECK([watcher->log count] == 0);

        // a changed sort value in a sectioned controller is a move, also in place
        [added setValue: @"d0" forKey: @"name"];
        CHECK([context save: &error]);
        expected = @[@"will", @"move 3.0 -> 3.0", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);

        // a delete takes its section along, the object first
        [watcher->log removeAllObjects];
        [context deleteObject: added];
        CHECK([context save: &error]);
        expected = @[@"will", @"delete 3.0 -> -", @"section delete 3", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);

        // moves: the objects that keep their relative order do not move (a row 0 going to the end is one move), and
        // a change of section is a move
        NSFetchRequest *flatRequest = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [flatRequest setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        NSFetchedResultsController *flat = [[[NSFetchedResultsController alloc] initWithFetchRequest: flatRequest
                managedObjectContext: context sectionNameKeyPath: nil cacheName: nil] autorelease];
        Watcher *flatWatcher = [[[Watcher alloc] init] autorelease];
        [flat setDelegate: flatWatcher];
        CHECK([flat performFetch: &error]);
        NSManagedObject *(^itemNamed)(NSString *) = ^NSManagedObject *(NSString *n) {
            for (NSManagedObject *o in [flat fetchedObjects]) if ([[o valueForKey: @"name"] isEqual: n]) return o;
            return nil;
        };
        [watcher->log removeAllObjects];
        [itemNamed(@"a1") setValue: @"z" forKey: @"name"];
        CHECK([context save: &error]);
        expected = @[@"will", @"move 0.0 -> 0.3", @"did"];
        CHECK([flatWatcher->log isEqual: expected]);
        if (![flatWatcher->log isEqual: expected]) NSLog(@"%@", flatWatcher->log);
        // in the grouped controller z is still in section A, behind a2: one move in the section
        NSUInteger moves = 0;
        for (NSString *entry in watcher->log) if ([entry hasPrefix: @"move"]) moves++;
        CHECK(moves == 1 && [watcher->log count] <= 4);

        [watcher->log removeAllObjects];
        [itemNamed(@"a2") setValue: @"C" forKey: @"group"];
        CHECK([context save: &error]);
        expected = @[@"will", @"move 0.0 -> 2.0", @"did"];
        CHECK([watcher->log isEqual: expected]);
        if (![watcher->log isEqual: expected]) NSLog(@"%@", watcher->log);

        // a reset is a full reload: will, every object out and in, did (the sections keep their names)
        // macOS 26.7.3 raises inside CoreData here, so this runs on Darling only
        if ([[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"]) {
            [watcher->log removeAllObjects];
            [context reset];
            NSUInteger deletes = 0, inserts = 0, sectionDeletes = 0, sectionInserts = 0;
            for (NSString *entry in watcher->log) {
                if ([entry hasPrefix: @"delete"]) deletes++;
                if ([entry hasPrefix: @"insert"]) inserts++;
                if ([entry hasPrefix: @"section delete"]) sectionDeletes++;
                if ([entry hasPrefix: @"section insert"]) sectionInserts++;
            }
            CHECK(deletes == 4 && inserts == 4 && sectionDeletes == 0 && sectionInserts == 0);
            CHECK([[watcher->log firstObject] isEqual: @"will"] && [[watcher->log lastObject] isEqual: @"did"]);
            CHECK([[frc fetchedObjects] count] == 4);
        }

        // no section key path: one section, even for an empty result
        NSFetchRequest *none = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [none setPredicate: [NSPredicate predicateWithFormat: @"name == 'zzz'"]];
        [none setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        NSFetchedResultsController *empty = [[[NSFetchedResultsController alloc] initWithFetchRequest: none
                managedObjectContext: context sectionNameKeyPath: nil cacheName: nil] autorelease];
        CHECK([empty performFetch: &error] && [[empty sections] count] == 1 && [[empty fetchedObjects] count] == 0);
    }
    @autoreleasepool {
        // three updated rows that pass one unchanged row: they are the moves, however many they are
        NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
        [name setName: @"name"]; [name setAttributeType: NSStringAttributeType];
        NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
        [item setName: @"Item"];
        [item setProperties: @[name]];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities: @[item]];
        NSPersistentStoreCoordinator *psc = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
        NSError *error = nil;
        CHECK([psc addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: &error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: psc];
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *value in @[@"c", @"x", @"y", @"z"]) {
            NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
            [o setValue: value forKey: @"name"];
            [rows addObject: o];
        }
        CHECK([context save: &error]);
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"name" ascending: YES]]];
        NSFetchedResultsController *flat = [[[NSFetchedResultsController alloc] initWithFetchRequest: request
                managedObjectContext: context sectionNameKeyPath: nil cacheName: nil] autorelease];
        Watcher *watcher = [[[Watcher alloc] init] autorelease];
        [flat setDelegate: watcher];
        CHECK([flat performFetch: &error]);
        for (int i = 1; i < 4; i++)
            [[rows objectAtIndex: i] setValue: [NSString stringWithFormat: @"a%d", i] forKey: @"name"];
        CHECK([context save: &error]);
        // macOS 26.7.3 calls the objects of one change in no fixed order
        NSArray *expected = @[@"will", @"move 0.1 -> 0.0", @"move 0.2 -> 0.1", @"move 0.3 -> 0.2", @"did"];
        BOOL same = [[NSSet setWithArray: watcher->log] isEqual: [NSSet setWithArray: expected]] && [watcher->log count] == [expected count]
                && [[watcher->log firstObject] isEqual: @"will"] && [[watcher->log lastObject] isEqual: @"did"];
        CHECK(same);
        if (!same) NSLog(@"%@", watcher->log);
    }
    if (failures == 0) puts("PASS");
    return failures;
}
