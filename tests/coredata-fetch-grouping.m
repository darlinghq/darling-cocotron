#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        printf("FAIL line %d: %s\n", __LINE__, #condition); \
        failures++; \
    } \
} while (0)

// A part that raises must not hide what the later ones show.
#define BEGIN_PART @try {
#define END_PART } @catch (NSException *exception) { \
    printf("FAIL line %d: raised %s, %s\n", __LINE__, [[exception name] UTF8String], [[exception reason] UTF8String]); \
    failures++; \
}

static NSManagedObjectModel *makeModel(void) {
    NSEntityDescription *sale = [[[NSEntityDescription alloc] init] autorelease];
    [sale setName:@"Sale"];
    [sale setManagedObjectClassName:@"NSManagedObject"];
    NSAttributeDescription *city = [[[NSAttributeDescription alloc] init] autorelease];
    [city setName:@"city"];
    [city setAttributeType:NSStringAttributeType];
    NSAttributeDescription *amount = [[[NSAttributeDescription alloc] init] autorelease];
    [amount setName:@"amount"];
    [amount setAttributeType:NSInteger64AttributeType];
    [sale setProperties:[NSArray arrayWithObjects:city, amount, nil]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObject:sale]];
    return model;
}

static NSExpressionDescription *aggregate(NSString *name, NSString *function, NSString *key) {
    NSExpressionDescription *description = [[[NSExpressionDescription alloc] init] autorelease];
    [description setName:name];
    [description setExpression:[NSExpression expressionForFunction:function
            arguments:[NSArray arrayWithObject:[NSExpression expressionForKeyPath:key]]]];
    [description setExpressionResultType:NSInteger64AttributeType];
    return description;
}

static NSFetchRequest *sales(void) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Sale"];
    [request setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:@"city" ascending:YES]]];
    return request;
}

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"];
}

// What a fetch of the grouped request with this havingPredicate does.
static void printHaving(NSManagedObjectContext *context, NSFetchRequest *request, const char *label, NSPredicate *having) {
    @try {
        NSError *error = nil;
        [request setHavingPredicate:having];
        NSArray *rows = [context executeFetchRequest:request error:&error];
        if (rows == nil)
            printf("OPEN having %s: error %ld\n", label, (long)[error code]);
        else
            printf("OPEN having %s: %lu rows\n", label, (unsigned long)[rows count]);
    } @catch (NSException *exception) {
        printf("OPEN having %s: raises %s, %s\n", label, [[exception name] UTF8String], [[exception reason] UTF8String]);
    }
}

static NSPredicate *greaterThan(NSExpression *left, int number) {
    return [NSComparisonPredicate predicateWithLeftExpression:left
            rightExpression:[NSExpression expressionForConstantValue:[NSNumber numberWithInt:number]]
                   modifier:NSDirectPredicateModifier type:NSGreaterThanPredicateOperatorType options:0];
}

static NSExpression *function(NSString *name) {
    return [NSExpression expressionForFunction:name
            arguments:[NSArray arrayWithObject:[NSExpression expressionForKeyPath:@"amount"]]];
}

static void printExecute(NSFetchRequest *request, const char *where) {
    @try {
        NSError *error = nil;
        NSArray *found = [request execute:&error];
        printf("OPEN execute: outside a block, %s: %lu results, error %ld\n", where, (unsigned long)[found count],
               (long)[error code]);
    } @catch (NSException *exception) {
        printf("OPEN execute: outside a block, %s: raises %s\n", where, [[exception name] UTF8String]);
    }
}

static NSString *raisedByCount(NSManagedObjectContext *context, NSFetchRequest *request) {
    @try {
        [context countForFetchRequest:request error:NULL];
    } @catch (NSException *exception) {
        return [exception name];
    }
    return nil;
}

static int checkStore(NSString *storeType, NSString *path) {
    NSURL *url = path ? [NSURL fileURLWithPath:path] : nil;
    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:makeModel()] autorelease];
    CHECK([coordinator addPersistentStoreWithType:storeType configuration:nil URL:url options:nil error:NULL] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    NSString *cities[] = {@"Rome", @"Oslo", @"Rome", @"Oslo", @"Rome", @"Bern"};
    int amounts[] = {1, 10, 2, 20, 3, 100};
    for (int i = 0; i < 6; i++) {
        NSManagedObject *sale = [NSEntityDescription insertNewObjectForEntityForName:@"Sale" inManagedObjectContext:context];
        [sale setValue:cities[i] forKey:@"city"];
        [sale setValue:[NSNumber numberWithInt:amounts[i]] forKey:@"amount"];
    }
    CHECK([context save:NULL]);

    NSFetchRequest *request = nil;
    NSArray *rows = nil;
    NSString *name = nil;
    // macOS' in-memory store refuses GROUP BY
    BOOL groups = onDarling() || [storeType isEqual:NSSQLiteStoreType];
    BEGIN_PART
    request = sales();
    [request setResultType:NSDictionaryResultType];
    [request setPropertiesToGroupBy:[NSArray arrayWithObject:@"city"]];
    [request setPropertiesToFetch:[NSArray arrayWithObjects:@"city", aggregate(@"total", @"sum:", @"amount"),
                                                            aggregate(@"n", @"count:", @"amount"),
                                                            aggregate(@"most", @"max:", @"amount"), nil]];
    rows = groups ? [context executeFetchRequest:request error:NULL] : nil;
    if (groups) {
    CHECK([rows count] == 3);
    CHECK([[[rows objectAtIndex:1] objectForKey:@"city"] isEqual:@"Oslo"]);
    CHECK([[[rows objectAtIndex:1] objectForKey:@"total"] intValue] == 30);
    CHECK([[[rows objectAtIndex:2] objectForKey:@"total"] intValue] == 6);
    CHECK([[[rows objectAtIndex:2] objectForKey:@"n"] intValue] == 3);
    CHECK([[[rows objectAtIndex:2] objectForKey:@"most"] intValue] == 3);
    }

    END_PART

    printHaving(context, request, "sum: function > 10", greaterThan(function(@"sum:"), 10));
    printHaving(context, request, "max: function > 3", greaterThan(function(@"max:"), 3));
    printHaving(context, request, "$n > 1 from a format", [NSPredicate predicateWithFormat:@"$n > 1"]);
    BEGIN_PART
    if (onDarling()) {
        [request setHavingPredicate:greaterThan(function(@"count:"), 1)];
        CHECK([[context executeFetchRequest:request error:NULL] count] == 2);
    }

    END_PART

    BEGIN_PART
    if (groups) {
    // a grouped property by key path, and a variable that names no column
    [request setHavingPredicate:[NSPredicate predicateWithFormat:@"city == 'Oslo'"]];
    rows = [context executeFetchRequest:request error:NULL];
    CHECK([rows count] == 1 && [[[rows lastObject] objectForKey:@"total"] intValue] == 30);
    NSString *unknown = nil;
    @try {
        [request setHavingPredicate:greaterThan([NSExpression expressionForVariable:@"nothing"], 1)];
        [context executeFetchRequest:request error:NULL];
    } @catch (NSException *exception) {
        unknown = [exception name];
    }
    printf("OPEN having with an unknown variable raises %s\n", [[unknown description] UTF8String]);
    CHECK(unknown != nil);
    }

    END_PART

    BEGIN_PART
    if (groups) {
    // groups are filtered, and offset and limit count them
    [request setHavingPredicate:greaterThan([NSExpression expressionForVariable:@"n"], 1)];
    rows = [context executeFetchRequest:request error:NULL];
    CHECK([rows count] == 2);
    [request setFetchOffset:1];
    [request setFetchLimit:1];
    rows = [context executeFetchRequest:request error:NULL];
    CHECK([rows count] == 1 && [[[rows lastObject] objectForKey:@"city"] isEqual:@"Rome"]);
    CHECK([[[[request copy] autorelease] propertiesToGroupBy] count] == 1);
    CHECK([[[request copy] autorelease] havingPredicate] != nil);
    }

    END_PART

    BEGIN_PART
    // counting counts the rows, and an archived request keeps what shapes them
    if (onDarling() || [storeType isEqual:NSSQLiteStoreType]) {
        NSFetchRequest *grouped = sales();
        [grouped setResultType:NSDictionaryResultType];
        [grouped setPropertiesToGroupBy:[NSArray arrayWithObject:@"city"]];
        [grouped setPropertiesToFetch:[NSArray arrayWithObjects:@"city", aggregate(@"total", @"sum:", @"amount"), nil]];
        [grouped setHavingPredicate:[NSPredicate predicateWithFormat:@"$total > 10"]];
        [grouped setShouldRefreshRefetchedObjects:YES];
        CHECK([raisedByCount(context, grouped) isEqual:NSInvalidArgumentException]);
        NSFetchRequest *decoded = [NSKeyedUnarchiver unarchiveObjectWithData:[NSKeyedArchiver archivedDataWithRootObject:grouped]];
        CHECK([[decoded propertiesToGroupBy] count] == 1 && [decoded havingPredicate] != nil);
        CHECK([decoded shouldRefreshRefetchedObjects]);
        // macOS raises for a decoded predicate that was not allowed to be evaluated
        if (onDarling()) {
            NSArray *again = [context executeFetchRequest:decoded error:NULL];
            CHECK([again count] == 2 && [[[again lastObject] objectForKey:@"total"] intValue] == 30);
        }
    }
    END_PART

    BEGIN_PART
    // an aggregate alone is one row; macOS raises for one in its in-memory store
    if (groups) {
    request = sales();
    [request setResultType:NSDictionaryResultType];
    NSExpressionDescription *mean = aggregate(@"mean", @"average:", @"amount");
    [request setPropertiesToFetch:[NSArray arrayWithObject:mean]];
    rows = [context executeFetchRequest:request error:NULL];
    printf("OPEN average as Integer64: %s\n", [[[[rows lastObject] objectForKey:@"mean"] description] UTF8String]);
    [mean setExpressionResultType:NSDoubleAttributeType];
    rows = [context executeFetchRequest:request error:NULL];
    CHECK([rows count] == 1 && [[[rows lastObject] objectForKey:@"mean"] doubleValue] == 136.0 / 6);
    [request setPredicate:[NSPredicate predicateWithFormat:@"city == 'nowhere'"]];
    [request setPropertiesToFetch:[NSArray arrayWithObject:aggregate(@"n", @"count:", @"amount")]];
    @try {
        id counted = [context executeFetchRequest:request error:NULL];
        printf("OPEN count over no rows: %s %s\n", [NSStringFromClass([counted class]) UTF8String], [[counted description] UTF8String]);
    } @catch (NSException *exception) {
        printf("OPEN count over no rows raises %s, %s\n", [[exception name] UTF8String], [[exception reason] UTF8String]);
    }
    }

    END_PART

    BEGIN_PART
    if (groups) {
    // a property that is neither grouped nor aggregated
    request = sales();
    [request setResultType:NSDictionaryResultType];
    [request setPropertiesToGroupBy:[NSArray arrayWithObject:@"city"]];
    [request setPropertiesToFetch:[NSArray arrayWithObject:@"amount"]];
    @try {
        [context executeFetchRequest:request error:NULL];
    } @catch (NSException *exception) {
        name = [exception name];
    }
    CHECK([name isEqual:NSInvalidArgumentException]);
    // nothing to fetch, or results that are not dictionaries
    for (int objects = 0; objects < 2; objects++) {
        [request setPropertiesToFetch:objects ? [NSArray arrayWithObject:@"city"] : nil];
        [request setResultType:objects ? NSManagedObjectResultType : NSDictionaryResultType];
        name = nil;
        @try {
            [context executeFetchRequest:request error:NULL];
        } @catch (NSException *exception) {
            name = [exception name];
        }
        CHECK([name isEqual:NSInvalidArgumentException]);
    }
    }

    END_PART

    BEGIN_PART
    // refetched objects keep their values unless asked for the store's
    NSFetchRequest *bern = sales();
    [bern setPredicate:[NSPredicate predicateWithFormat:@"city == 'Bern'"]];
    CHECK(![bern shouldRefreshRefetchedObjects]);
    NSManagedObject *mine = [[context executeFetchRequest:bern error:NULL] lastObject];
    [mine valueForKey:@"amount"];
    NSManagedObjectContext *other = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [other setPersistentStoreCoordinator:coordinator];
    [[[other executeFetchRequest:bern error:NULL] lastObject] setValue:[NSNumber numberWithInt:7] forKey:@"amount"];
    CHECK([other save:NULL]);
    mine = [[context executeFetchRequest:bern error:NULL] lastObject];
    CHECK([[mine valueForKey:@"amount"] intValue] == 100);
    [bern setShouldRefreshRefetchedObjects:YES];
    mine = [[context executeFetchRequest:bern error:NULL] lastObject];
    printf("OPEN refetch with shouldRefreshRefetchedObjects: amount %d\n", [[mine valueForKey:@"amount"] intValue]);
    if (onDarling())
        CHECK([[mine valueForKey:@"amount"] intValue] == 7);
    [mine setValue:@"Basel" forKey:@"city"];
    [context executeFetchRequest:sales() error:NULL];
    CHECK([[mine valueForKey:@"city"] isEqual:@"Basel"]);
    [context rollback];

    END_PART

    BEGIN_PART
    // -execute: uses the context of the running block
    NSManagedObjectContext *queued = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSPrivateQueueConcurrencyType] autorelease];
    [queued setPersistentStoreCoordinator:coordinator];
    NSFetchRequest *all = sales();
    __block BOOL fetched = NO;
    [queued performBlockAndWait:^{
        NSArray *found = [all execute:NULL];
        fetched = [found count] == 6 && [[found lastObject] managedObjectContext] == queued;
        [context performBlockAndWait:^{
            fetched = fetched && [[[all execute:NULL] lastObject] managedObjectContext] == context;
        }];
        fetched = fetched && [[[all execute:NULL] lastObject] managedObjectContext] == queued;
    }];
    CHECK(fetched);
    printExecute(all, "main thread");
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            printExecute(all, "background thread");
        }
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    dispatch_release(done);
    NSError *outside = nil;
    CHECK([all execute:&outside] == nil);
    CHECK([[outside domain] isEqual:NSCocoaErrorDomain] && [outside code] == 134060);
    END_PART

    [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"coredata-group-%d.sqlite", (int)getpid()]];
        setvbuf(stdout, NULL, _IONBF, 0);
        BEGIN_PART
        checkStore(NSSQLiteStoreType, path);
        END_PART
        BEGIN_PART
        checkStore(NSInMemoryStoreType, nil);
        END_PART
        puts(failures == 0 ? "PASS_COREDATA_FETCH_GROUPING" : "FAIL");
    }
    return failures != 0;
}
