// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: GPL-3.0-or-later
//
// NSFetchRequestExpression, measured on macOS 26.7.3: it evaluates to the objects of its fetch, or with countOnly to
// their number, in memory and inside a fetch, and describes itself as FETCH(request, context, YES|NO).
// Prints PASS when everything holds.

#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static BOOL raises(NSExpression *expression, NSString *name, NSString *absent) {
    @try {
        [expression expressionValueWithObject: nil context: nil];
    } @catch (NSException *exception) {
        return [[exception name] isEqual: name]
                && (absent == nil || [[exception reason] rangeOfString: absent].location == NSNotFound);
    }
    return NO;
}

static NSString *titles(NSArray *objects) {
    return [[objects valueForKey: @"title"] componentsJoinedByString: @","];
}

static void run(NSManagedObjectModel *model, NSString *type) {
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
    CHECK([coordinator addPersistentStoreWithType: type configuration: nil
            URL: [type isEqual: NSInMemoryStoreType] ? nil : [NSURL fileURLWithPath: path] options: nil error: NULL] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc]
            initWithConcurrencyType: NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    NSMutableArray *items = [NSMutableArray array];
    for (int rank = 1; rank <= 3; rank++) {
        NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName: @"Item" inManagedObjectContext: context];
        [item setValue: [[NSArray arrayWithObjects: @"a", @"b", @"d", nil] objectAtIndex: rank - 1] forKey: @"title"];
        [item setValue: [NSNumber numberWithInt: rank] forKey: @"rank"];
        [items addObject: item];
    }
    CHECK([context save: NULL]);

    NSArray *byRank = [NSArray arrayWithObject: [NSSortDescriptor sortDescriptorWithKey: @"rank" ascending: YES]];
    NSFetchRequest *inner = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
    [inner setPredicate: [NSPredicate predicateWithFormat: @"rank > 1"]];
    [inner setSortDescriptors: byRank];
    NSExpression *request = [NSExpression expressionForConstantValue: inner];
    NSExpression *where = [NSExpression expressionForConstantValue: context];

    for (int countOnly = 0; countOnly < 2; countOnly++) {
        NSFetchRequestExpression *expression = (NSFetchRequestExpression *)
                [NSFetchRequestExpression expressionForFetch: request context: where countOnly: countOnly];
        CHECK([expression isKindOfClass: [NSFetchRequestExpression class]]);
        CHECK([expression expressionType] == NSFetchRequestExpressionType && NSFetchRequestExpressionType == 50);
        CHECK([expression isCountOnlyRequest] == countOnly);
        CHECK([expression requestExpression] == request && [expression contextExpression] == where);
        CHECK([[expression description] hasPrefix: @"FETCH(<NSFetchRequest: "]);
        CHECK([[expression description] hasSuffix: countOnly ? @", YES)" : @", NO)"]);

        id value = [expression expressionValueWithObject: nil context: nil];
        if (countOnly)
            CHECK([value isEqual: [NSNumber numberWithInt: 2]]);
        else
            CHECK([value isKindOfClass: [NSArray class]] && [titles(value) isEqual: @"b,d"]);

        NSExpression *same = [NSFetchRequestExpression expressionForFetch: request context: where countOnly: countOnly];
        CHECK([expression isEqual: same] && [expression hash] == [same hash]);
        CHECK(![expression isEqual: [NSFetchRequestExpression expressionForFetch: request context: where
                                                                       countOnly: !countOnly]]);
        CHECK([expression isEqual: [[expression copy] autorelease]]);
        // a context does not encode on Darling, so the archived one has a string in its place
        NSExpression *archivable = [NSFetchRequestExpression expressionForFetch: request
                context: [NSExpression expressionForConstantValue: @"context"] countOnly: countOnly];
        CHECK([NSKeyedArchiver archivedDataWithRootObject: archivable requiringSecureCoding: NO error: NULL] != nil);
        @try {
            [expression keyPath];
            CHECK(!"keyPath raised");
        } @catch (NSException *exception) {
            CHECK([[exception name] isEqual: NSInvalidArgumentException]);
        }

        NSPredicate *predicate = [NSComparisonPredicate
                predicateWithLeftExpression: countOnly ? [NSExpression expressionForKeyPath: @"rank"]
                                                       : [NSExpression expressionForEvaluatedObject]
                            rightExpression: expression
                                   modifier: NSDirectPredicateModifier
                                       type: countOnly ? NSEqualToPredicateOperatorType : NSInPredicateOperatorType
                                    options: 0];
        NSString *expected = countOnly ? @"b" : @"b,d";
        CHECK([titles([items filteredArrayUsingPredicate: predicate]) isEqual: expected]);
        NSFetchRequest *outer = [NSFetchRequest fetchRequestWithEntityName: @"Item"];
        [outer setPredicate: predicate];
        [outer setSortDescriptors: byRank];
        CHECK([titles([context executeFetchRequest: outer error: NULL]) isEqual: expected]);
    }

    // an unrecognized selector has the same name, so the reason must not be that of sending resultType to @"x"
    CHECK(raises([NSFetchRequestExpression expressionForFetch: [NSExpression expressionForConstantValue: @"x"]
                                                      context: where countOnly: NO],
                 NSInvalidArgumentException, @"resultType"));
    CHECK(raises([NSFetchRequestExpression expressionForFetch: request
                                                      context: [NSExpression expressionForConstantValue: nil] countOnly: NO],
                 NSInternalInconsistencyException, nil));
    unlink([path fileSystemRepresentation]);
}

int main(void) {
    alarm(60);
    @autoreleasepool {
        NSAttributeDescription *title = [[NSAttributeDescription new] autorelease];
        [title setName: @"title"];
        [title setAttributeType: NSStringAttributeType];
        [title setOptional: YES];
        NSAttributeDescription *rank = [[NSAttributeDescription new] autorelease];
        [rank setName: @"rank"];
        [rank setAttributeType: NSInteger32AttributeType];
        [rank setOptional: YES];
        NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
        [entity setName: @"Item"];
        [entity setManagedObjectClassName: @"NSManagedObject"];
        [entity setProperties: [NSArray arrayWithObjects: title, rank, nil]];
        NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
        [model setEntities: [NSArray arrayWithObject: entity]];

        run(model, NSSQLiteStoreType);
        run(model, NSInMemoryStoreType);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
