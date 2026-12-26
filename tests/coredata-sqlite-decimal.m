// CFLAGS: -framework CoreData -framework Foundation
// The SQLite store keeps decimal attributes, also inherited ones with a default in a store whose configuration has the
// sub-entity without its parent. Darling keeps all their digits and refuses what it cannot hold; macOS 26.7.3 keeps the
// precision of a double, so the exact digits and the refusals are checked on Darling only. Public API only.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>
#include <math.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSString *const digits = @"12345678901234567890.123456789";

// -stringValue of an older Foundation prints 6 digits only.
static NSString *text(id number) {
    NSDecimal decimal = [number decimalValue];
    return NSDecimalString(&decimal, nil);
}

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath: @"/Volumes/SystemRoot"];
}

// A path of its own for each store: the files of an earlier one may still be open.
static NSURL *newStore(void) {
    static int count;
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-decimal-%d-%d.sqlite", getpid(), count++]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    return url;
}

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
    // macOS opens a store made with an older model only when it may migrate it
    NSDictionary *options = @{NSMigratePersistentStoresAutomaticallyOption: @YES, NSInferMappingModelAutomaticallyOption: @YES};
    CHECK([coordinator addPersistentStoreWithType: NSSQLiteStoreType configuration: configuration URL: url
                                          options: options error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

// Saves a new child and reads its amount in a second coordinator.
static void checkStore(NSString *configuration, BOOL older) {
    NSURL *url = newStore();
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
    CHECK([amount isKindOfClass: [NSDecimalNumber class]]);
    double wanted = [digits doubleValue];
    CHECK(onDarling() ? [text(amount) isEqual: digits] : fabs([amount doubleValue] - wanted) <= wanted * 1e-12);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// Saves a row, then another with `value`, and reads that back. A value the store cannot hold (no expected one) fails the
// save with an error, and leaves the context its changes and the store its rows.
static void checkValue(NSNumber *value, NSDecimalNumber *expected) {
    NSURL *url = newStore();
    NSManagedObjectContext *context = contextFor(model(YES), nil, url);
    NSDecimalNumber *half = [NSDecimalNumber decimalNumberWithString: @"0.5" locale: nil];
    NSManagedObject *first = [NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context];
    [first setValue: half forKey: @"amount"];
    [first setValue: @"first" forKey: @"extra"];
    NSError *error = nil;
    CHECK([context save: &error]);
    NSManagedObject *child = [NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context];
    [child setValue: value forKey: @"amount"];
    [child setValue: @"second" forKey: @"extra"];
    if (expected == nil) {
        error = nil;
        CHECK(![context save: &error] && error != nil);
        CHECK([context hasChanges] && [[context insertedObjects] containsObject: child]);
    } else {
        CHECK([context save: &error]);
    }
    context = contextFor(model(YES), nil, url);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Child"];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"extra" ascending: YES]]];
    NSArray *found = [context executeFetchRequest: request error: &error];
    CHECK([found count] == (expected == nil ? 1 : 2));
    NSDecimal read = [[[found lastObject] valueForKey: @"amount"] decimalValue];
    NSDecimal wanted = [(expected ?: half) decimalValue];
    CHECK(NSDecimalCompare(&read, &wanted) == NSOrderedSame);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

// 225000000000000000030000000000000000001, one digit more than the parser keeps
static NSDecimalNumber *longMantissa(void) {
    NSDecimalNumber *value = [NSDecimalNumber decimalNumberWithMantissa: 2250000000000000000ULL exponent: 1 isNegative: NO];
    value = [value decimalNumberByAdding: [NSDecimalNumber decimalNumberWithMantissa: 3 exponent: 0 isNegative: NO]];
    value = [value decimalNumberByMultiplyingByPowerOf10: 19];
    return [value decimalNumberByAdding: [NSDecimalNumber one]];
}

static void checkSort(void) {
    NSURL *url = newStore();
    NSManagedObjectContext *context = contextFor(model(YES), nil, url);
    for (NSString *text in @[@"9", @"10", @"-1", @"0.5"])
        [[NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context]
            setValue: [NSDecimalNumber decimalNumberWithString: text locale: nil] forKey: @"amount"];
    NSError *error = nil;
    CHECK([context save: &error]);
    context = contextFor(model(YES), nil, url);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Child"];
    [request setSortDescriptors: @[[NSSortDescriptor sortDescriptorWithKey: @"amount" ascending: YES]]];
    NSArray *sorted = [[context executeFetchRequest: request error: &error] valueForKey: @"amount"];
    NSArray *expected = @[@-1, @0.5, @9, @10];
    CHECK([sorted isEqual: expected]);
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

static void checkXML(NSNumber *value) {
    NSURL *url = [NSURL fileURLWithPath: [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat: @"cd-decimal-%d.xml", getpid()]]];
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
    NSError *error = nil;
    for (int pass = 0; pass < 2; pass++) {
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc]
            initWithManagedObjectModel: model(YES)] autorelease];
        CHECK([coordinator addPersistentStoreWithType: NSXMLStoreType configuration: nil URL: url
                                              options: nil error: &error] != nil);
        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
        [context setPersistentStoreCoordinator: coordinator];
        if (pass == 0) {
            [[NSEntityDescription insertNewObjectForEntityForName: @"Child" inManagedObjectContext: context]
                setValue: value forKey: @"amount"];
            CHECK([context save: &error]);
        } else {
            NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Child"];
            id amount = [[[context executeFetchRequest: request error: &error] firstObject] valueForKey: @"amount"];
            BOOL kept = [value isKindOfClass: [NSDecimalNumber class]] ? [text(amount) isEqual: text(value)]
                                                                      : [amount doubleValue] == [value doubleValue];
            if (!kept)
                printf("XML kept %s as %s %s\n", [[value description] UTF8String],
                       [NSStringFromClass([amount class]) UTF8String], [[amount description] UTF8String]);
            CHECK(kept);
        }
    }
    [[NSFileManager defaultManager] removeItemAtURL: url error: NULL];
}

int main(void) {
    @autoreleasepool {
        checkStore(nil, NO);
        checkStore(@"ChildOnly", YES);
        NSString *wide = @"12345678901234567890123456789.012345678";
        if (onDarling()) {
            CHECK([text(longMantissa()) isEqual: @"225000000000000000030000000000000000001"]);
            NSDecimalNumber *thirds = [[[NSDecimalNumber decimalNumberWithString: @"10" locale: nil]
                decimalNumberByDividingBy: [NSDecimalNumber decimalNumberWithString: @"3" locale: nil]]
                decimalNumberByMultiplyingBy: [NSDecimalNumber decimalNumberWithString: @"4" locale: nil]];
            for (NSDecimalNumber *value in @[[NSDecimalNumber decimalNumberWithString: wide locale: nil], longMantissa(), thirds,
                                             [NSDecimalNumber maximumDecimalNumber], [NSDecimalNumber minimumDecimalNumber]])
                checkValue(value, value);
            checkValue([NSNumber numberWithDouble: 1e200], nil);
            checkValue([NSDecimalNumber notANumber], nil);
            checkValue([NSNumber numberWithDouble: 0.5], [NSDecimalNumber decimalNumberWithString: @"0.5" locale: nil]);
        }
        checkSort();
        checkXML([NSDecimalNumber decimalNumberWithString: wide locale: nil]);
        if (onDarling())    // beyond what a decimal holds. GUESS: this is the value macOS 26.7.3 does not give back
            checkXML([NSNumber numberWithDouble: 1e200]);
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
