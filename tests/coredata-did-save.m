// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: GPL-3.0-or-later
//
// What -[NSManagedObject didSave] sees and may do, measured on macOS 26.7.3: it goes to inserted, updated and
// deleted objects before the did-save notification, when the context has no more changes; an inserted object still
// says that it is inserted. An object that was inserted and deleted again gets none and is not in the notification. Saving another context of the same coordinator, saving again and inserting work in it.
// Prints PASS when everything holds.

#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures, calls, notes;
static NSString *mode = @"";
static NSManagedObjectContext *other;
static NSMutableArray *seen;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSManagedObject *add(NSManagedObjectContext *context, NSString *title) {
    NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
    [item setValue: title forKey: @"title"];
    return item;
}

@interface Item : NSManagedObject
@end
@implementation Item
- (void) didSave {
    [super didSave];
    NSManagedObjectContext *context = [self managedObjectContext];
    BOOL first = calls++ == 0;

    [seen addObject: [NSString stringWithFormat: @"%@ %d%d%d", [self valueForKey: @"title"], [self isInserted],
                                                 [self isUpdated], [self isDeleted]]];
    if (!first)
        return;
    CHECK(context != nil && ![context hasChanges] && notes == 0);
    CHECK([[context insertedObjects] count] + [[context updatedObjects] count] + [[context deletedObjects] count] == 0);
    if ([mode isEqual: @"insert"])
        add(context, @"new");
    if ([mode isEqual: @"again"])
        CHECK([context save: NULL]);
    if ([mode isEqual: @"other"]) {
        add(other, @"second");
        CHECK([other save: NULL]);
    }
    if ([mode isEqual: @"raise"])
        [NSException raise: @"Mine" format: @"from didSave"];
}
@end

static NSManagedObjectContext *contextOf(NSPersistentStoreCoordinator *coordinator, NSManagedObjectContext *parent) {
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc]
            initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    if (parent != nil)
        [context setParentContext: parent];
    else
        [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static void run(NSManagedObjectModel *model, NSString *name, NSString *type, BOOL child) {
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
    CHECK([coordinator addPersistentStoreWithType: type configuration: nil
            URL: [type isEqual: NSInMemoryStoreType] ? nil : [NSURL fileURLWithPath: path] options: nil error: NULL] != nil);
    NSManagedObjectContext *root = contextOf(coordinator, nil);
    NSManagedObjectContext *context = child ? contextOf(nil, root) : root;

    mode = @"";
    seen = nil; // the last run's is gone
    NSManagedObject *kept = add(context, @"kept"), *gone = add(context, @"gone");
    CHECK([context save: NULL]);

    mode = name;
    calls = notes = 0;
    other = contextOf(coordinator, nil);
    seen = [NSMutableArray array];
    [kept setValue: @"changed" forKey: @"title"];
    [context deleteObject: gone];
    add(context, @"added");
    [context deleteObject: add(context, @"never saved")];
    BOOL raised = NO;
    @try {
        CHECK([context save: NULL]);
    } @catch (NSException *exception) {
        raised = [[exception name] isEqual: @"Mine"];
    }
    CHECK(raised == [name isEqual: @"raise"]);
    if (!raised) {
        [seen removeObject: @"second 100"];
        NSArray *expected = [NSArray arrayWithObjects: @"added 100", @"changed 000", @"gone 001", nil];
        CHECK([[seen sortedArrayUsingSelector: @selector(compare:)] isEqual: expected]);
    }
    CHECK([context hasChanges] == [name isEqual: @"insert"]);
    CHECK([[context insertedObjects] count] == ([name isEqual: @"insert"] ? 1 : 0));

    mode = @"";
    CHECK([context save: NULL] && [root save: NULL]);
    NSUInteger rows = [[contextOf(coordinator, nil)
            executeFetchRequest: [NSFetchRequest fetchRequestWithEntityName: @"Item"] error: NULL] count];
    CHECK(rows == ([name isEqual: @"insert"] || [name isEqual: @"other"] ? 3 : 2));
    if (failures)
        printf("  after %s, %s, child %d\n", [name UTF8String], [type UTF8String], child);
    unlink([path fileSystemRepresentation]);
}

int main(void) {
    alarm(60); // saving under the coordinator's lock used to wait forever
    @autoreleasepool {
        NSAttributeDescription *title = [[NSAttributeDescription new] autorelease];
        [title setName: @"title"];
        [title setAttributeType: NSStringAttributeType];
        [title setOptional: YES];
        NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
        [entity setName: @"Item"];
        [entity setManagedObjectClassName: @"Item"];
        [entity setProperties: [NSArray arrayWithObject: title]];
        NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
        [model setEntities: [NSArray arrayWithObject: entity]];

        [[NSNotificationCenter defaultCenter] addObserverForName: NSManagedObjectContextDidSaveNotification object: nil
                queue: nil usingBlock: ^(NSNotification *note) {
            notes++;
            CHECK([[[note userInfo] objectForKey: NSDeletedObjectsKey] count] <= 1);
        }];
        for (NSString *name in [NSArray arrayWithObjects: @"none", @"insert", @"again", @"other", @"raise", nil])
            for (NSString *type in [NSArray arrayWithObjects: NSSQLiteStoreType, NSInMemoryStoreType, nil])
                for (int child = 0; child < 2; child++)
                    @autoreleasepool { run(model, name, type, child); }
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
