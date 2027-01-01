// CFLAGS: -framework CoreData -framework Foundation
// -existingObjectWithID:error: returns no fault, and a fetch that does not return objects as faults returns none. A
// fault that is filled from its store is sent -awakeFromFetch.
#import <CoreData/CoreData.h>
#import <stdio.h>
#import <stdlib.h>
#import <unistd.h>

static int failures;
#define CHECK(condition, ...) \
    do { \
        if (!(condition)) { \
            failures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf("%s\n", [[NSString stringWithFormat:__VA_ARGS__] UTF8String]); \
        } \
    } while (0)

static int awakes;
@interface Message : NSManagedObject
@end
@implementation Message
- (void)awakeFromFetch {
    [super awakeFromFetch];
    awakes++;
}
@end

static NSManagedObjectContext *contextOf(NSPersistentStoreCoordinator *coordinator, NSManagedObjectContext *parent) {
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    if (parent != nil)
        [context setParentContext:parent];
    else
        [context setPersistentStoreCoordinator:coordinator];
    return context;
}

// The object the context has for the ID, loaded, with one -awakeFromFetch if it was not loaded before.
static NSManagedObject *loaded(NSManagedObjectContext *context, NSManagedObjectID *objectID, int number, int sent,
                               const char *what) {
    NSError *error = nil;
    int before = awakes;
    NSManagedObject *object = [context existingObjectWithID:objectID error:&error];
    CHECK(object != nil && ![object isFault], @"%s: %@ fault %d error %@", what, object, (int)[object isFault], error);
    CHECK(sent < 0 || awakes - before == sent, @"%s: awake %d times", what, awakes - before);
    CHECK([[object valueForKey:@"n"] intValue] == number, @"%s: value %@", what, [object valueForKey:@"n"]);
    return object;
}

static void missing(NSManagedObjectContext *context, NSManagedObjectID *objectID, const char *what) {
    NSError *error = nil;
    NSManagedObject *object = [context existingObjectWithID:objectID error:&error];
    CHECK(object == nil && [error code] == NSManagedObjectReferentialIntegrityError, @"%s: %@ error %@", what, object, error);
}

static void run(NSString *type, NSString *path) {
    NSAttributeDescription *n = [[[NSAttributeDescription alloc] init] autorelease];
    [n setName:@"n"];
    [n setAttributeType:NSInteger32AttributeType];
    [n setOptional:YES];
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setName:@"Message"];
    [entity setManagedObjectClassName:@"Message"];
    [entity setProperties:[NSArray arrayWithObject:n]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObject:entity]];
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType:type configuration:nil URL:[NSURL fileURLWithPath:path] options:nil
                                            error:&error] != nil, @"open: %@", error);

    NSManagedObjectContext *writer = contextOf(coordinator, nil);
    NSMutableArray *ids = [NSMutableArray array];
    for (int i = 0; i < 10; i++) {
        NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName:@"Message" inManagedObjectContext:writer];
        [o setValue:[NSNumber numberWithInt:i] forKey:@"n"];
        [writer obtainPermanentIDsForObjects:[NSArray arrayWithObject:o] error:NULL];
        [ids addObject:[o objectID]];
    }
    CHECK([writer save:&error], @"save: %@", error);

    NSManagedObjectContext *context = contextOf(coordinator, nil);
    NSManagedObject *fault = [context objectWithID:[ids objectAtIndex:0]];
    CHECK([fault isFault], @"objectWithID: gives a fault");
    CHECK(loaded(context, [ids objectAtIndex:0], 0, 1, "registered fault") == fault, @"the registered object");
    loaded(context, [ids objectAtIndex:0], 0, 0, "loaded already");
    [context refreshObject:fault mergeChanges:NO];
    loaded(context, [ids objectAtIndex:0], 0, 1, "refreshed");
    loaded(context, [ids objectAtIndex:1], 1, 1, "unregistered");

    NSManagedObjectContext *parent = contextOf(coordinator, nil);
    loaded(contextOf(coordinator, parent), [ids objectAtIndex:2], 2, -1, "child, unknown to the parent");
    [[parent existingObjectWithID:[ids objectAtIndex:3] error:NULL] valueForKey:@"n"];
    NSManagedObjectContext *child = contextOf(coordinator, parent);
    [child objectWithID:[ids objectAtIndex:3]];
    loaded(child, [ids objectAtIndex:3], 3, -1, "child, known to the parent");

    NSManagedObject *changed = [context objectWithID:[ids objectAtIndex:4]];
    [changed setValue:[NSNumber numberWithInt:77] forKey:@"n"];
    [context refreshObject:changed mergeChanges:YES];
    loaded(context, [ids objectAtIndex:4], 77, -1, "refreshed with a change");

    NSManagedObject *deleted = [context objectWithID:[ids objectAtIndex:5]];
    [context deleteObject:deleted];
    NSManagedObject *got = [context existingObjectWithID:[ids objectAtIndex:5] error:&error];
    CHECK(got == deleted && [got isDeleted] && ![got isFault], @"deleted, not saved: %@ %@", got, error);
    CHECK([context save:&error], @"save: %@", error);
    missing(context, [ids objectAtIndex:5], "deletion saved");
    missing(contextOf(coordinator, nil), [ids objectAtIndex:5], "deletion saved, another context");

    NSManagedObject *doomed = [context objectWithID:[ids objectAtIndex:6]];
    [writer deleteObject:[writer objectWithID:[ids objectAtIndex:6]]];
    [writer deleteObject:[writer objectWithID:[ids objectAtIndex:7]]];
    CHECK([writer save:&error], @"save: %@", error);
    CHECK([doomed isFault], @"still a fault");
    missing(context, [ids objectAtIndex:6], "row gone, registered");
    missing(context, [ids objectAtIndex:7], "row gone, unregistered");

    NSManagedObjectContext *fetching = contextOf(coordinator, nil);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Message"];
    [request setReturnsObjectsAsFaults:NO];
    int before = awakes;
    NSArray *found = [fetching executeFetchRequest:request error:&error];
    CHECK([found count] > 0 && awakes - before == (int)[found count], @"%d awake of %d", awakes - before, (int)[found count]);
    for (NSManagedObject *object in found)
        CHECK(![object isFault], @"fetched as faults: %@", [object objectID]);

    // a fetch that refreshes what it finds again: loaded objects stay loaded
    NSManagedObject *kept = [found objectAtIndex:0];
    NSManagedObject *same = [writer objectWithID:[kept objectID]];
    [same setValue:[NSNumber numberWithInt:100] forKey:@"n"];
    CHECK([writer save:&error], @"save: %@", error);
    [request setReturnsObjectsAsFaults:YES];
    [request setShouldRefreshRefetchedObjects:YES];
    before = awakes;
    [fetching executeFetchRequest:request error:&error];
    CHECK(![kept isFault] && awakes == before, @"refetched: fault %d, %d awake", (int)[kept isFault], awakes - before);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char directory[] = "/tmp/coredata-existing-object.XXXXXX";
    if (mkdtemp(directory) == NULL)
        return 2;
    NSString *base = [NSString stringWithUTF8String:directory];
    run(NSSQLiteStoreType, [base stringByAppendingPathComponent:@"s.sqlite"]);
    run(NSInMemoryStoreType, [base stringByAppendingPathComponent:@"s.mem"]);
    [[NSFileManager defaultManager] removeItemAtPath:base error:NULL];
    if (failures == 0)
        printf("all coredata-existing-object checks passed\n");
    [pool drain];
    return failures ? 1 : 0;
}
