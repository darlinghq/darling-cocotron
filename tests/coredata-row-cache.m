// CFLAGS: -framework CoreData -framework Foundation
// A SQLite store with more rows than it keeps values of: objects, fetches matched on every row and saves see the same
// data whichever rows have been forgotten and read again.
#import <CoreData/CoreData.h>
#import <stdio.h>
#import <stdlib.h>

static int failures;
#define CHECK(condition, ...) \
    do { \
        if (!(condition)) { \
            failures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf("%s\n", [[NSString stringWithFormat:__VA_ARGS__] UTF8String]); \
        } \
    } while (0)

enum { rows = 25000 };

static NSManagedObjectModel *model(void) {
    NSAttributeDescription *number = [[[NSAttributeDescription alloc] init] autorelease];
    [number setName:@"n"];
    [number setAttributeType:NSInteger64AttributeType];
    [number setOptional:YES];
    NSAttributeDescription *name = [[[NSAttributeDescription alloc] init] autorelease];
    [name setName:@"name"];
    [name setAttributeType:NSStringAttributeType];
    [name setOptional:YES];
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setName:@"Row"];
    [entity setManagedObjectClassName:@"NSManagedObject"];
    [entity setProperties:[NSArray arrayWithObjects:number, name, nil]];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities:[NSArray arrayWithObject:entity]];
    return m;
}

static NSManagedObjectContext *open_(NSURL *url) {
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error]) {
        printf("FAIL open: %s\n", [[error description] UTF8String]);
        exit(1);
    }
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

static NSArray *fetch(NSManagedObjectContext *context, NSString *format) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Row"];
    [request setPredicate:format ? [NSPredicate predicateWithFormat:format] : nil];
    [request setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:@"n" ascending:YES]]];
    NSError *error = nil;
    NSArray *found = [context executeFetchRequest:request error:&error];
    CHECK(found != nil, @"%@: %@", format, error);
    return found;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char directory[] = "/tmp/coredata-row-cache.XXXXXX";
    if (mkdtemp(directory) == NULL)
        return 2;
    NSURL *url = [NSURL fileURLWithPath:[[NSString stringWithUTF8String:directory] stringByAppendingPathComponent:@"s.sqlite"]];
    NSManagedObjectContext *writer = open_(url);
    for (int i = 0; i < rows; i++) {
        NSManagedObject *row = [NSEntityDescription insertNewObjectForEntityForName:@"Row" inManagedObjectContext:writer];
        [row setValue:[NSNumber numberWithInt:i] forKey:@"n"];
        [row setValue:[NSString stringWithFormat:@"row %d", i] forKey:@"name"];
    }
    NSError *error = nil;
    CHECK([writer save:&error], @"save: %@", error);

    NSManagedObjectContext *context = open_(url);
    NSArray *first = fetch(context, @"n < 3");
    NSManagedObject *held = [first objectAtIndex:1];
    CHECK([[held valueForKey:@"name"] isEqual:@"row 1"], @"%@", [held valueForKey:@"name"]);
    // a predicate on the length of a string is matched on every row
    CHECK([fetch(context, @"name.length > 8") count] == rows - 10000, @"long names");
    CHECK([[held valueForKey:@"name"] isEqual:@"row 1"], @"after reading all rows");
    CHECK([[[first objectAtIndex:2] valueForKey:@"name"] isEqual:@"row 2"], @"a row forgotten before its first use");

    [held setValue:@"changed" forKey:@"name"];
    CHECK([context save:&error], @"save: %@", error);
    CHECK([fetch(context, @"name.length == 7 AND n < 10") count] == 1, @"the saved name");

    // what another connection writes and deletes
    NSManagedObjectContext *other = open_(url);
    NSArray *theirs = fetch(other, @"n < 3");
    [[theirs objectAtIndex:0] setValue:@"theirs" forKey:@"name"];
    [other deleteObject:[theirs objectAtIndex:2]];
    CHECK([other save:&error], @"save: %@", error);
    CHECK([fetch(context, @"name.length == 6 AND n < 10") count] == 1, @"their name");
    CHECK([fetch(context, @"name.length > 0") count] == rows - 1, @"after their deletion");
    CHECK([fetch(context, nil) count] == rows - 1, @"all");

    [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:directory] error:NULL];
    if (failures == 0)
        printf("all coredata-row-cache checks passed\n");
    [pool drain];
    return failures ? 1 : 0;
}
