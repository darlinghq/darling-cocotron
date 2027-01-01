// CFLAGS: -framework CoreData -framework Foundation
// Fetches from a SQLite store that nil, empty collections, objects and data decide: the rows found are those macOS
// finds, whether the fetch is answered by the database or matched on every row, and only rows found are read.
#import <CoreData/CoreData.h>
#import <objc/runtime.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

static int failures;
#define CHECK(condition, ...) \
    do { \
        if (!(condition)) { \
            failures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf("%s\n", [[NSString stringWithFormat:__VA_ARGS__] UTF8String]); \
        } \
    } while (0)

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName:name];
    [a setAttributeType:type];
    [a setOptional:YES];
    return a;
}

static NSEntityDescription *entity(NSString *name) {
    NSEntityDescription *e = [[[NSEntityDescription alloc] init] autorelease];
    [e setName:name];
    [e setManagedObjectClassName:@"NSManagedObject"];
    return e;
}

static NSManagedObjectModel *model(void) {
    NSEntityDescription *m = entity(@"M"), *g = entity(@"G"), *other = entity(@"Other");
    NSRelationshipDescription *to = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *back = [[[NSRelationshipDescription alloc] init] autorelease];
    [to setName:@"g"];
    [to setDestinationEntity:g];
    [to setMaxCount:1];
    [to setOptional:YES];
    [back setName:@"ms"];
    [back setDestinationEntity:m];
    [back setOptional:YES];
    [to setInverseRelationship:back];
    [back setInverseRelationship:to];
    NSAttributeDescription *large = attribute(@"large", NSBinaryDataAttributeType);
    [large setAllowsExternalBinaryDataStorage:YES];
    [m setProperties:[NSArray arrayWithObjects:attribute(@"k", NSInteger32AttributeType),
            attribute(@"s", NSStringAttributeType), attribute(@"n", NSInteger32AttributeType),
            attribute(@"d", NSDateAttributeType), attribute(@"b", NSBooleanAttributeType),
            attribute(@"x", NSBinaryDataAttributeType), attribute(@"price", NSDecimalAttributeType), large, to, nil]];
    [g setProperties:[NSArray arrayWithObjects:attribute(@"t", NSStringAttributeType), back, nil]];
    [other setProperties:[NSArray arrayWithObject:attribute(@"t", NSStringAttributeType)]];
    NSManagedObjectModel *result = [[[NSManagedObjectModel alloc] init] autorelease];
    [result setEntities:[NSArray arrayWithObjects:m, g, other, nil]];
    return result;
}

static NSManagedObjectContext *openAt(NSString *path) {
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:[NSURL fileURLWithPath:path]
                                         options:nil error:&error]) {
        printf("FAIL open: %s\n", [[error description] UTF8String]);
        exit(1);
    }
    NSManagedObjectContext *context =
            [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    return context;
}

// How many rows the store holds values of; -1 where it cannot be asked.
static long rowsRead(NSManagedObjectContext *context) {
    id store = [[[context persistentStoreCoordinator] persistentStores] objectAtIndex:0];
    Ivar ivar = class_getInstanceVariable([store class], "_loadedNodes");
    return ivar != NULL ? (long) [object_getIvar(store, ivar) count] : -1;
}

enum { Database, DatabaseAndChanges, EveryRow, modes };

static NSString *path, *base;
static NSMutableArray *rows; // of the context that wrote them, k is the index
static NSManagedObject *group;
static NSManagedObjectID *goneID, *ids[3], *gid, *deleted;
static NSMutableDictionary *indexes;

// A context that has read nothing, and its IDs of the rows.
static NSManagedObjectContext *fresh(void) {
    NSManagedObjectContext *context = openAt(path);
    NSPersistentStoreCoordinator *coordinator = [context persistentStoreCoordinator];

    for (int i = 0; i < 3; i++)
        ids[i] = [coordinator managedObjectIDForURIRepresentation:[[[rows objectAtIndex:i] objectID] URIRepresentation]];
    gid = [coordinator managedObjectIDForURIRepresentation:[[group objectID] URIRepresentation]];
    deleted = [coordinator managedObjectIDForURIRepresentation:[goneID URIRepresentation]];
    return context;
}

// expected: the k of the rows found, in order. "raise": macOS refuses the predicate; we answer what follows the colon.
static void check(NSManagedObjectContext *context, int mode, NSString *label, NSPredicate *predicate,
                  const char *expected) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"M"];
    BOOL refused = strncmp(expected, "raise:", 6) == 0;

    if (refused)
        expected += 6;
    if (mode == DatabaseAndChanges)
        [NSEntityDescription insertNewObjectForEntityForName:@"Other" inManagedObjectContext:context];
    // a term only the rows can be asked, true of every row
    if (mode == EveryRow)
        predicate = [NSCompoundPredicate andPredicateWithSubpredicates:[NSArray arrayWithObjects:predicate,
                [NSPredicate predicateWithFormat:@"s.length >= 0 OR s == nil"], nil]];
    [request setPredicate:predicate];
    [request setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:@"k" ascending:YES]]];
    NSMutableString *found = [NSMutableString string];
    @try {
        NSError *error = nil;
        long before = rowsRead(context); // those of the objects the predicate holds
        // IDs, so that the rows found are not read for objects to hold either
        [request setResultType:NSManagedObjectIDResultType];
        NSArray *objects = [context executeFetchRequest:request error:&error];
        CHECK(objects != nil, @"%@: %@", label, error);
        long read = rowsRead(context);
        // nothing is read to find the rows; with changes pending, or without the database, those found are
        if (mode == Database && read >= 0)
            CHECK(read == before, @"%@: %ld rows read", label, read - before);
        for (NSManagedObjectID *objectID in objects)
            [found appendFormat:@"%s%@", [found length] ? " " : "",
                    [indexes objectForKey:[objectID URIRepresentation]]];
        CHECK(strcmp([found UTF8String], expected) == 0, @"%@ (mode %d): \"%@\", not \"%s\"", label, mode, found,
              expected);
    } @catch (NSException *exception) {
        CHECK(refused, @"%@ (mode %d): %@", label, mode, exception);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char directory[] = "/tmp/coredata-fetch-nil.XXXXXX";
    if (mkdtemp(directory) == NULL)
        return 2;
    base = [NSString stringWithUTF8String:directory];
    path = [base stringByAppendingPathComponent:@"a.sqlite"];
    NSManagedObjectContext *writer = openAt(path), *elsewhere = openAt([base stringByAppendingPathComponent:@"b.sqlite"]);

    NSData *one = [@"one" dataUsingEncoding:NSUTF8StringEncoding], *two = [@"two" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *big = [NSMutableData dataWithLength:400000];
    ((char *) [big mutableBytes])[399999] = 1;

    group = [NSEntityDescription insertNewObjectForEntityForName:@"G" inManagedObjectContext:writer];
    rows = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        NSManagedObject *m = [NSEntityDescription insertNewObjectForEntityForName:@"M" inManagedObjectContext:writer];
        [m setValue:[NSNumber numberWithInt:i] forKey:@"k"];
        [rows addObject:m];
    }
    // 0 has nothing; 1 and 2 have values; 3 has an empty string and data
    for (int i = 1; i < 3; i++) {
        NSManagedObject *m = [rows objectAtIndex:i];
        [m setValue:i == 1 ? @"a" : @"b" forKey:@"s"];
        [m setValue:[NSNumber numberWithInt:i] forKey:@"n"];
        [m setValue:[NSDate dateWithTimeIntervalSinceReferenceDate:i * 1000] forKey:@"d"];
        [m setValue:[NSNumber numberWithBool:i == 1] forKey:@"b"];
        [m setValue:i == 1 ? one : two forKey:@"x"];
        [m setValue:i == 1 ? (id) one : (id) big forKey:@"large"];
    }
    [[rows objectAtIndex:1] setValue:group forKey:@"g"];
    [[rows objectAtIndex:3] setValue:@"" forKey:@"s"];
    [[rows objectAtIndex:3] setValue:[NSData data] forKey:@"x"];
    NSManagedObject *gone = [NSEntityDescription insertNewObjectForEntityForName:@"M" inManagedObjectContext:writer];
    [gone setValue:[NSNumber numberWithInt:9] forKey:@"k"];
    NSError *error = nil;
    CHECK([writer save:&error], @"save: %@", error);
    goneID = [[[gone objectID] retain] autorelease];
    [writer deleteObject:gone];
    CHECK([writer save:&error], @"save: %@", error);
    NSManagedObject *foreign = [NSEntityDescription insertNewObjectForEntityForName:@"M" inManagedObjectContext:elsewhere];
    CHECK([elsewhere save:&error], @"save: %@", error);
    NSManagedObject *temporary =
            [NSEntityDescription insertNewObjectForEntityForName:@"M" inManagedObjectContext:elsewhere];
    NSManagedObject *temporaryGroup =
            [NSEntityDescription insertNewObjectForEntityForName:@"G" inManagedObjectContext:elsewhere];

    id nul = [NSNull null];
    NSArray *none = [NSArray array];

    indexes = [NSMutableDictionary dictionary];
    for (int i = 0; i < 4; i++)
        [indexes setObject:[NSNumber numberWithInt:i] forKey:[[[rows objectAtIndex:i] objectID] URIRepresentation]];
    // without the ivar this is not our Core Data, and the term the rows are asked is not one macOS takes
    int runs = rowsRead(writer) >= 0 ? modes : EveryRow;

#define EXPECT(expected, ...) \
    do { \
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init]; \
        NSManagedObjectContext *context = fresh(); \
        check(context, mode, @"" #__VA_ARGS__, [NSPredicate predicateWithFormat:__VA_ARGS__], expected); \
        [inner drain]; \
    } while (0)

    for (int mode = 0; mode < runs; mode++) {
        // ordering against nil
        EXPECT("raise:0 3", @"d >= nil");
        EXPECT("raise:", @"d > nil");
        EXPECT("raise:0 3", @"d <= nil");
        EXPECT("raise:", @"d < nil");
        EXPECT("raise:0 3", @"nil <= d");
        EXPECT("raise:1 2", @"NOT d >= nil");
        EXPECT("raise:0 1 2 3", @"NOT d > nil");
        EXPECT("raise:1 2", @"NOT d <= nil");
        EXPECT("raise:0 1 2 3", @"NOT d < nil");
        EXPECT("raise:0 3", @"n >= nil");
        EXPECT("raise:0 1 2 3", @"NOT n < nil");
        EXPECT("raise:0", @"s >= nil");
        EXPECT("raise:0 1 2 3", @"NOT s > nil");
        EXPECT("raise:0 1 3", @"d >= nil OR n == 1");
        EXPECT("raise:1 2", @"NOT (d >= nil AND n == 1)");
        EXPECT("raise:", @"g == %@ AND b != nil AND d >= nil", gid);
        EXPECT("0 3", @"d == nil");
        EXPECT("1 2", @"d != nil");
        EXPECT("0 3", @"b == nil");

        // empty collections
        EXPECT("", @"s IN %@", none);
        EXPECT("0 1 2 3", @"NOT s IN %@", none);
        EXPECT("", @"n IN %@", [NSSet set]);
        EXPECT("0 1 2 3", @"NOT n IN %@", none);
        EXPECT("", @"x IN %@", none);
        EXPECT("0 1 2 3", @"NOT x IN %@", none);
        EXPECT("", @"large IN %@", none);
        EXPECT("", @"price IN %@", none);
        EXPECT("2", @"NOT (s IN %@ OR n == 1)", none);
        EXPECT("0 1 2 3", @"NOT (s IN %@ AND n == 1)", none);
        EXPECT("1", @"n == 1 AND (s IN %@ OR k < 2)", none);

        // nil among the members
        EXPECT("1", @"s IN %@", [NSArray arrayWithObjects:nul, @"a", nil]);
        EXPECT("", @"NOT s IN %@", [NSArray arrayWithObjects:nul, @"a", nil]);
        EXPECT("", @"s IN %@", [NSArray arrayWithObject:nul]);
        EXPECT("", @"NOT s IN %@", [NSArray arrayWithObject:nul]);
        EXPECT("1", @"n IN %@", [NSArray arrayWithObjects:nul, [NSNumber numberWithInt:1], nil]);
        EXPECT("", @"NOT n IN %@", [NSArray arrayWithObjects:nul, [NSNumber numberWithInt:1], nil]);

        // data, kept in the column or, for large, possibly in a file, which macOS does not compare
        EXPECT("1", @"x == %@", one);
        EXPECT("2 3", @"x != %@", one);
        EXPECT("2 3", @"NOT x == %@", one);
        EXPECT("3", @"x == %@", [NSData data]);
        EXPECT("0", @"x == nil");
        EXPECT("1 2 3", @"x != nil");
        EXPECT("1 2", @"x IN %@", [NSArray arrayWithObjects:one, two, nil]);
        EXPECT("2 3", @"NOT x IN %@", [NSArray arrayWithObject:one]);
        EXPECT("1", @"x IN %@", [NSArray arrayWithObjects:nul, one, nil]);
        EXPECT("", @"NOT x IN %@", [NSArray arrayWithObjects:nul, one, nil]);
        EXPECT("raise:1", @"large == %@", one);
        EXPECT("raise:2", @"large == %@", big);
        EXPECT("raise:2", @"large != %@", one);
        EXPECT("raise:1 2", @"large IN %@", [NSArray arrayWithObjects:one, big, nil]);
        EXPECT("raise:1", @"NOT large IN %@", [NSArray arrayWithObject:big]);
        EXPECT("0 3", @"large == nil");
        EXPECT("1 2", @"large != nil");

        // the rows themselves
        EXPECT("1", @"SELF == %@", ids[1]);
        EXPECT("1", @"SELF == %@", [context objectWithID:ids[1]]);
        EXPECT("0 2 3", @"SELF != %@", ids[1]);
        EXPECT("1", @"SELF IN %@", [NSArray arrayWithObject:ids[1]]);
        EXPECT("0 2 3", @"NOT SELF IN %@", [NSArray arrayWithObject:ids[1]]);
        EXPECT("0 2", @"SELF IN %@", [NSSet setWithObjects:ids[0], [context objectWithID:ids[2]], nil]);
        EXPECT("raise:1", @"objectID == %@", ids[1]);
        EXPECT("raise:0", @"objectID IN %@", [NSArray arrayWithObject:ids[0]]);
        NSManagedObjectID *strangers[3] = { [temporary objectID], [foreign objectID], nil };
        for (int i = 0; i < 3; i++) {
            NSManagedObjectContext *unused = fresh(); // sets deleted
            NSManagedObjectID *stranger = i < 2 ? strangers[i] : deleted;

            EXPECT("", @"SELF == %@", stranger);
            EXPECT("0 1 2 3", @"SELF != %@", stranger);
            EXPECT("", @"SELF IN %@", [NSArray arrayWithObject:stranger]);
            EXPECT("0 1 2 3", @"NOT SELF IN %@", [NSArray arrayWithObject:stranger]);
            EXPECT("2", @"SELF IN %@", [NSArray arrayWithObjects:stranger, ids[2], nil]);
        }
        EXPECT("", @"SELF == %@", temporary);
        EXPECT("", @"SELF == nil");
        EXPECT("0 1 2 3", @"SELF != nil");
        EXPECT("", @"SELF IN %@", none);
        EXPECT("0 1 2 3", @"NOT SELF IN %@", none);
        EXPECT("0", @"SELF IN %@", [NSArray arrayWithObjects:nul, ids[0], nil]);
        EXPECT("", @"NOT SELF IN %@", [NSArray arrayWithObjects:nul, ids[0], nil]);
        EXPECT("1 2 3", @"NOT SELF IN %@", [NSArray arrayWithObjects:[temporary objectID], ids[0], nil]);

        // a to-one relationship
        EXPECT("1", @"g == %@", gid);
        EXPECT("", @"g != %@", gid);
        EXPECT("", @"NOT g == %@", gid);
        EXPECT("1", @"g IN %@", [NSArray arrayWithObject:gid]);
        EXPECT("", @"NOT g IN %@", [NSArray arrayWithObject:gid]);
        EXPECT("", @"g IN %@", none);
        EXPECT("0 1 2 3", @"NOT g IN %@", none);
        EXPECT("1", @"g != nil");
        EXPECT("0 2 3", @"g == nil");
        EXPECT("1", @"g IN %@", [NSArray arrayWithObjects:nul, gid, nil]);
        EXPECT("", @"NOT g IN %@", [NSArray arrayWithObjects:nul, gid, nil]);
        NSManagedObjectID *groups[2] = { [temporaryGroup objectID], [foreign objectID] };
        for (int i = 0; i < 2; i++) {
            EXPECT("", @"g == %@", groups[i]);
            EXPECT("0 1 2 3", @"g != %@", groups[i]);
            EXPECT("0 1 2 3", @"NOT g == %@", groups[i]);
            EXPECT("", @"g IN %@", [NSArray arrayWithObject:groups[i]]);
            EXPECT("0 1 2 3", @"NOT g IN %@", [NSArray arrayWithObject:groups[i]]);
            EXPECT("1", @"g IN %@", [NSArray arrayWithObjects:groups[i], gid, nil]);
            EXPECT("", @"NOT g IN %@", [NSArray arrayWithObjects:groups[i], gid, nil]);
        }
    }

    // more members than SQLite binds values, and than a program asks at a time
    NSMutableArray *many = [NSMutableArray array];
    for (int i = 0; i < 40000; i++) {
        NSManagedObject *m = [NSEntityDescription insertNewObjectForEntityForName:@"M" inManagedObjectContext:writer];
        [m setValue:[NSNumber numberWithInt:100 + i] forKey:@"k"];
        [many addObject:m];
    }
    CHECK([writer save:&error], @"save: %@", error);
    for (int size = 105; size <= 39000; size = size == 105 ? 39000 : size + 1) {
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        NSManagedObjectContext *context = fresh();
        NSMutableSet *asked = [NSMutableSet set];
        for (int i = 0; i < size; i++)
            [asked addObject:[[context persistentStoreCoordinator]
                    managedObjectIDForURIRepresentation:[[[many objectAtIndex:i] objectID] URIRepresentation]]];
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"M"];
        [request setPredicate:[NSPredicate predicateWithFormat:@"SELF IN %@", asked]];
        [request setResultType:NSManagedObjectIDResultType];
        NSArray *objects = [context executeFetchRequest:request error:&error];
        CHECK([objects count] == (NSUInteger) size, @"%d of %d", (int) [objects count], size);
        CHECK(rowsRead(context) <= 0, @"%ld rows read for %d", rowsRead(context), size);
        [inner drain];
    }

    [[NSFileManager defaultManager] removeItemAtPath:base error:NULL];
    printf(failures ? "%d failures\n" : "passed\n", failures);
    [pool drain];
    return failures != 0;
}
