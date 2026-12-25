// CFLAGS: -framework CoreData -framework Foundation
// The SQLite store keeps decimal attributes with all their digits, also inherited ones with a default in a store whose
// configuration has the sub-entity without its parent. Public API only.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSString *const digits = @"12345678901234567890.123456789";

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type, id value) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName: name];
    [a setAttributeType: type];
    [a setDefaultValue: value];
    [a setOptional: YES];
    return a;
}

// Without `amount` the parent is as the model was when the store was made.
static NSManagedObjectModel *model(BOOL amount) {
    NSEntityDescription *parent = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *child = [[[NSEntityDescription alloc] init] autorelease];
    [parent setName: @"Parent"];
    [child setName: @"Child"];
    [child setProperties: @[attribute(@"extra", NSStringAttributeType, nil)]];
    if (amount)
        [parent setProperties: @[attribute(@"amount", NSDecimalAttributeType,
            [NSDecimalNumber decimalNumberWithString: digits locale: nil])]];
    [parent setSubentities: @[child]];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities: @[parent, child]];
    [m setEntities: @[child] forConfiguration: @"ChildOnly"];
    return m;
}

static NSManagedObjectContext *contextFor(NSManagedObjectModel *m, NSString *configuration, NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: m] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: configuration URL: url
                                          options: nil error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

// Saves a new child and reads its amount in a second coordinator.
static void checkStore(NSString *configuration, BOOL older) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-decimal-%d.sqlite", getpid()]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSError *error = nil;
    if (older) {
        NSManagedObjectContext *context = contextFor(model(NO), configuration, url);
        [NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context];
        CHECK([context save: &error]);
    }
    NSManagedObjectContext *context = contextFor(model(YES), configuration, url);
    NSManagedObject *child = [NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context];
    [child setValue: @"new" forKey: @"extra"];
    CHECK([context save: &error]);

    context = contextFor(model(YES), configuration, url);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Child"];
    [request setPredicate: [NSPredicate predicateWithFormat: @"extra == 'new'"]];
    NSArray *found = [context executeFetchRequest: request error: &error];
    CHECK([found count] == 1);
    id amount = [[found firstObject] valueForKey: @"amount"];
    CHECK([amount isKindOfClass: [NSDecimalNumber class]] && [[amount stringValue] isEqual: digits]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

int main(void) {
    @autoreleasepool {
        checkStore(nil, NO);
        checkStore(@"ChildOnly", YES);
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
