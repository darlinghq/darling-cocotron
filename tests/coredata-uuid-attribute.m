// CFLAGS: -fobjc-arc -framework Foundation -framework CoreData
// Attributes of NSUUIDAttributeType in the SQLite, XML and in-memory stores. Public API only.
// Expectations are what macOS 26.7.3 does. Inferred, not measured: the dynamic setter refuses another class as
// setValue:forKey: does, and NSNull clears the value in an XML store too, and
// an expression in a batch update reads the values from before the update. Not checked, because Darling differs: in a
// saved SQLite store macOS matches a UUID string in a predicate, raises for NSData in one and leaves nil values out
// of "!="; it sorts fetches by the UUID; SQLite takes a string as the default of a UUID attribute and reads a UUID
// back; a batch update whose expression gives nil writes it even into a non-optional attribute.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface UUIDItem : NSManagedObject
@property (nonatomic, retain) NSUUID *uuid;
@end
@implementation UUIDItem
@dynamic uuid;
@end

static NSUUID *first, *second, *fallback;

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type, BOOL optional, id value) {
    NSAttributeDescription *a = [NSAttributeDescription new];
    a.name = name;
    a.attributeType = type;
    a.optional = optional;
    a.defaultValue = value;
    return a;
}

static NSManagedObjectModel *model(void) {
    NSEntityDescription *entity = [NSEntityDescription new];
    entity.name = @"Item";
    entity.managedObjectClassName = @"UUIDItem";
    entity.properties = @[ attribute(@"name", NSStringAttributeType, YES, nil), attribute(@"uuid", NSUUIDAttributeType, YES, nil),
                           attribute(@"preset", NSUUIDAttributeType, NO, fallback) ];
    NSManagedObjectModel *m = [NSManagedObjectModel new];
    m.entities = @[ entity ];
    return m;
}

static NSManagedObjectContext *context(NSPersistentStoreCoordinator *coordinator) {
    NSManagedObjectContext *c = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
    c.persistentStoreCoordinator = coordinator;
    return c;
}

static NSPersistentStoreCoordinator *openStore(NSManagedObjectModel *m, NSString *type, NSURL *url) {
    NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:m];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:&error]) {
        printf("FAIL no %s store: %ld\n", type.UTF8String, (long)error.code);
        failures++;
        return nil;
    }
    return coordinator;
}

static NSArray *fetch(NSManagedObjectContext *c, NSString *format, id argument) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    if (format)
        request.predicate = [NSPredicate predicateWithFormat:format argumentArray:argument ? @[ argument ] : @[]];
    request.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES] ];
    NSError *error = nil;
    NSArray *found = [c executeFetchRequest:request error:&error];
    CHECK(found != nil);
    return found;
}

static NSArray *names(NSManagedObjectContext *c, NSString *format, id argument) {
    return [fetch(c, format, argument) valueForKey:@"name"];
}

static BOOL raises(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [exception.name isEqual:NSInvalidArgumentException];
    }
    return NO;
}

static void checkPredicates(NSManagedObjectContext *c, BOOL stringNeverMatches) {
    CHECK([names(c, @"uuid == %@", first) isEqual:@[ @"a" ]]);
    CHECK([names(c, @"uuid > %@", first) isEqual:@[ @"b" ]]);
    CHECK([names(c, @"uuid IN %@", @[ first, second ]) isEqual:(@[ @"a", @"b" ])]);
    CHECK([names(c, @"uuid == nil", nil) isEqual:@[ @"c" ]]);
    CHECK([names(c, @"uuid != nil", nil) isEqual:(@[ @"a", @"b" ])]);
    if (stringNeverMatches) {
        CHECK([names(c, @"uuid != %@", first) isEqual:(@[ @"b", @"c" ])]);
        CHECK([names(c, @"uuid == %@", first.UUIDString) isEqual:@[]]);
    }
}

static NSBatchUpdateRequest *batchUpdate(NSString *key, id value) {
    NSBatchUpdateRequest *request = [NSBatchUpdateRequest batchUpdateRequestWithEntityName:@"Item"];
    request.propertiesToUpdate = @{key : value};
    request.resultType = NSUpdatedObjectsCountResultType;
    return request;
}

static void checkBatchValue(NSURL *url, NSString *key, id value, id expected) {
    NSManagedObjectContext *c = context(openStore(model(), NSSQLiteStoreType, url));
    NSError *error = nil;
    NSBatchUpdateResult *result = (NSBatchUpdateResult *)[c executeRequest:batchUpdate(key, value) error:&error];
    CHECK([result.result isEqual:@3]);
    for (NSManagedObject *item in fetch(context(openStore(model(), NSSQLiteStoreType, url)), nil, nil))
        CHECK(expected ? [[item valueForKey:key] isEqual:expected] : [item valueForKey:key] == nil);
}

static void checkBatchUpdates(NSURL *url) {
    NSString *string = second.UUIDString;
    checkBatchValue(url, @"uuid", first, first);
    checkBatchValue(url, @"uuid", string, second);
    checkBatchValue(url, @"uuid", [NSExpression expressionForConstantValue:first], first);
    checkBatchValue(url, @"uuid", [NSExpression expressionForConstantValue:string], second);
    checkBatchValue(url, @"uuid", [NSExpression expressionForKeyPath:@"preset"], fallback);
    checkBatchValue(url, @"uuid", [NSNull null], nil);
    checkBatchValue(url, @"uuid", first, first);
    checkBatchValue(url, @"uuid", [NSExpression expressionForConstantValue:nil], nil);
    NSManagedObjectContext *c = context(openStore(model(), NSSQLiteStoreType, url));
    for (id wrong in @[ @"junk", [NSData dataWithBytes:"0123456789abcdef" length:16], @5 ])
        CHECK(raises(^{ [c executeRequest:batchUpdate(@"uuid", wrong) error:NULL]; }));
    CHECK(raises(^{ [c executeRequest:batchUpdate(@"preset", [NSNull null]) error:NULL]; }));

    // the expression reads what the other key had before the update
    NSBatchUpdateRequest *both = batchUpdate(@"preset", first);
    both.propertiesToUpdate = @{@"preset" : first, @"uuid" : [NSExpression expressionForKeyPath:@"preset"]};
    CHECK([[(NSBatchUpdateResult *)[c executeRequest:both error:NULL] result] isEqual:@3]);
    for (NSManagedObject *item in fetch(context(openStore(model(), NSSQLiteStoreType, url)), nil, nil))
        CHECK([[item valueForKey:@"preset"] isEqual:first] && [[item valueForKey:@"uuid"] isEqual:fallback]);
}

static void checkStore(NSString *type) {
    BOOL memory = [type isEqual:NSInMemoryStoreType], sqlite = [type isEqual:NSSQLiteStoreType];
    NSURL *url = memory ? nil : [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"cd-uuid-%d-%@", getpid(), type]]];
    if (url)
        [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    NSPersistentStoreCoordinator *coordinator = openStore(model(), type, url);
    if (!coordinator)
        return;
    NSManagedObjectContext *c = context(coordinator);
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *name in @[ @"a", @"b", @"c" ]) {
        UUIDItem *item = [NSEntityDescription insertNewObjectForEntityForName:@"Item" inManagedObjectContext:c];
        [item setValue:name forKey:@"name"];
        CHECK([[item valueForKey:@"preset"] isEqual:fallback]);
        [items addObject:item];
    }
    UUIDItem *a = items[0], *b = items[1], *last = items[2];
    [a setValue:first forKey:@"uuid"];
    b.uuid = second;
    CHECK([b.uuid isEqual:second] && [[b valueForKey:@"uuid"] isEqual:second]);

    for (id wrong in @[ first.UUIDString, [NSData dataWithBytes:"0123456789abcdef" length:16], @5 ]) {
        CHECK(raises(^{ [last setValue:wrong forKey:@"uuid"]; }));
        CHECK(raises(^{ last.uuid = wrong; }));
        id value = wrong;
        CHECK([last validateValue:&value forKey:@"uuid" error:NULL]);
    }
    CHECK(last.uuid == nil);
    last.uuid = first;
    [last setValue:[NSNull null] forKey:@"uuid"];
    CHECK([last valueForKey:@"uuid"] == nil);
    checkPredicates(c, YES);
    NSError *error = nil;
    CHECK([c save:&error]);

    NSManagedObjectContext *again = context(memory ? coordinator : openStore(model(), type, url));
    if (!again.persistentStoreCoordinator)
        return;
    NSArray *found = fetch(again, nil, nil);
    CHECK(found.count == 3);
    if (found.count != 3)
        return;
    CHECK([[found[0] valueForKey:@"uuid"] isKindOfClass:[NSUUID class]]);
    CHECK([[found[0] valueForKey:@"uuid"] isEqual:first] && [[found[1] valueForKey:@"uuid"] isEqual:second]);
    CHECK([found[2] valueForKey:@"uuid"] == nil && [[found[2] valueForKey:@"preset"] isEqual:fallback]);
    checkPredicates(again, !sqlite);

    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    request.resultType = NSDictionaryResultType;
    request.propertiesToFetch = @[ @"uuid" ];
    request.predicate = [NSPredicate predicateWithFormat:@"name == 'b'"];
    CHECK([[again executeFetchRequest:request error:&error] isEqual:@[ @{@"uuid" : second} ]]);

    [found[0] setValue:nil forKey:@"uuid"];
    CHECK([again save:&error]);
    NSManagedObjectContext *third = context(memory ? coordinator : openStore(model(), type, url));
    CHECK([names(third, @"uuid == nil", nil) isEqual:(@[ @"a", @"c" ])]);
    if (sqlite)
        checkBatchUpdates(url);
    if (url)
        [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
}

static void checkModel(void) {
    NSAttributeDescription *uuid = attribute(@"uuid", NSUUIDAttributeType, YES, nil);
    CHECK(NSUUIDAttributeType == 1100);
    CHECK([uuid.attributeValueClassName isEqual:@"NSUUID"]);
    CHECK(![uuid.versionHash isEqual:attribute(@"uuid", NSStringAttributeType, YES, nil).versionHash]);

    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:model() requiringSecureCoding:NO error:NULL];
    NSKeyedUnarchiver *unarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:archive error:NULL];
    unarchiver.requiresSecureCoding = NO;
    NSManagedObjectModel *back = [unarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
    NSDictionary *attributes = [back.entitiesByName[@"Item"] attributesByName];
    CHECK([attributes[@"uuid"] attributeType] == NSUUIDAttributeType);
    CHECK([[attributes[@"uuid"] attributeValueClassName] isEqual:@"NSUUID"]);
    CHECK([[attributes[@"preset"] defaultValue] isEqual:fallback]);
    CHECK([back.entityVersionHashesByName isEqual:model().entityVersionHashesByName]);
}

int main(void) {
    @autoreleasepool {
        first = [[NSUUID alloc] initWithUUIDString:@"11111111-1111-1111-1111-111111111111"];
        second = [[NSUUID alloc] initWithUUIDString:@"22222222-ABCD-2222-2222-222222222222"];
        fallback = [[NSUUID alloc] initWithUUIDString:@"33333333-3333-3333-3333-333333333333"];
        for (NSString *type in @[ NSSQLiteStoreType, NSXMLStoreType, NSInMemoryStoreType ]) {
            @try {
                checkStore(type);
            } @catch (NSException *exception) {
                printf("FAIL %s: %s\n", type.UTF8String, exception.description.UTF8String);
                failures++;
            }
        }
        checkModel();
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
