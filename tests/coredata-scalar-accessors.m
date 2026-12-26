// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
//
// The accessors generated for @dynamic scalar properties, unsigned types included, through an in-memory and a SQLite
// store; a block property works as an object, and properties of other types keep the class's accessors or get none.
// A class-written getter with a name of its own is the one key-value coding calls; generated accessors with getter=
// and setter= names work directly and through key-value coding, also when two getters have each other's names.
// set<Key>: exists for readonly properties too, and not for fetched ones. An unsigned value needs an attribute type wide
// enough for it, and a 64-bit one above INT64_MAX is kept as its bit pattern in an Integer 64 attribute. Prints
// PASS when everything holds; the exit code is the number of failed checks.

#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <limits.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static int getterCalls;
static int setterCalls;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

typedef NS_ENUM(NSUInteger, Kind) { KindNone = 0, KindLast = NSUIntegerMax };
typedef struct { int x, y; } Spot;

@interface Scalars : NSManagedObject
@property(nonatomic) signed char int8;
@property(nonatomic) short int16;
@property(nonatomic) int int32;
@property(nonatomic) long plainLong;
@property(nonatomic) long long int64;
@property(nonatomic) unsigned char uint8;
@property(nonatomic) unsigned short uint16;
@property(nonatomic) unsigned int uint32;
@property(nonatomic) unsigned long plainUlong;
@property(nonatomic) unsigned long long uint64;
@property(nonatomic) NSUInteger count;
@property(nonatomic) float single;
@property(nonatomic) double wide;
@property(nonatomic) BOOL flag;
@property(nonatomic) Kind kind;
@property(nonatomic, readonly) int fixed;
@property(nonatomic, getter=isOn) BOOL on; // written in the class
@property(nonatomic) Spot point;
@property(nonatomic) Spot unimplemented;
@property(nonatomic, copy) void (^handler)(void);
@end
@implementation Scalars
@dynamic int8, int16, int32, plainLong, int64, uint8, uint16, uint32, plainUlong, uint64, count, single, wide, flag, kind,
        fixed, unimplemented, handler;
- (BOOL) isOn {
    getterCalls++;
    return [[self primitiveValueForKey: @"on"] boolValue];
}
- (void) setOn: (BOOL) on {
    setterCalls++;
    [self setPrimitiveValue: [NSNumber numberWithBool: on] forKey: @"on"];
}
- (Spot) point {
    Spot point = {0, 0};
    [[self primitiveValueForKey: @"point"] getValue: &point];
    return point;
}
- (void) setPoint: (Spot) point {
    [self setPrimitiveValue: [NSValue valueWithBytes: &point objCType: @encode(Spot)] forKey: @"point"];
}
@end

// Prepared after its parent class: its own accessor stays.
@interface Own : Scalars
@end
@implementation Own
- (int) int32 {
    return 42;
}
@end

@interface Named : NSManagedObject
@property(nonatomic, getter=isOn, setter=turnOn:) BOOL on;
@property(nonatomic, retain, getter=fetchTitle, setter=assignTitle:) NSString *title;
@property(nonatomic, retain, getter=right, setter=setRight:) NSString *left; // each accessor has the other property's name
@property(nonatomic, retain, getter=left, setter=setLeft:) NSString *right;
@property(nonatomic, retain, setter=setCaption:) NSString *heading; // written in the class
@property(nonatomic, setter=storeLevel:) int level;                  // written in the class
@end
@implementation Named
@dynamic on, title, left, right, heading, level;
- (void) setCaption: (NSString *) value {
    [self setValue: [value stringByAppendingString: @"!"] forKey: @"heading"];
}
- (void) storeLevel: (int) value {
    [self setValue: [NSNumber numberWithInt: value + 1] forKey: @"level"];
}
@end

// macOS makes set<Key>: for object and number properties also if they are declared readonly, and never for fetched ones.
@interface Scalars (Setters)
- (void) setFixed: (int) value;
@end
@interface Named (Setters)
- (void) setTitle: (NSString *) value;
@end

@interface Linked : NSManagedObject
@property(nonatomic, readonly) Linked *next;
@property(nonatomic, readonly) NSArray *recent;
@property(nonatomic, retain) NSArray *latest;
@end
@interface Linked (Setters)
- (void) setNext: (Linked *) value;
@end
@implementation Linked
@dynamic next, recent, latest;
@end

@interface Changes : NSObject {
@public
    int count;
}
@end
@implementation Changes
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    count++;
}
@end

static void checkNamed(void) {
    NSMutableArray *properties = [NSMutableArray array];
    NSString *names[] = {@"on", @"title", @"left", @"right", @"heading", @"level"};
    for (int i = 0; i < 6; i++) {
        NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
        [attribute setName: names[i]];
        [attribute setAttributeType: i == 0 ? NSBooleanAttributeType : i == 5 ? NSInteger32AttributeType : NSStringAttributeType];
        [attribute setOptional: i != 1];
        [properties addObject: attribute];
    }
    NSEntityDescription *named = [[[NSEntityDescription alloc] init] autorelease];
    [named setName: @"Named"];
    [named setManagedObjectClassName: @"Named"];
    [named setProperties: properties];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[named]];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];

    Named *object = [NSEntityDescription insertNewObjectForEntityForName: @"Named" inManagedObjectContext: context];
    [object assignTitle: @"first"];
    [object turnOn: YES];
    CHECK([object isOn] && [[object valueForKey: @"on"] boolValue]);
    CHECK([[object fetchTitle] isEqual: @"first"] && [[object valueForKey: @"title"] isEqual: @"first"]);
    [object setValue: @"second" forKey: @"title"];
    [object setValue: @NO forKey: @"on"];
    CHECK([[object fetchTitle] isEqual: @"second"] && ![object isOn]);

    [object setTitle: @"plain"];
    CHECK([[object fetchTitle] isEqual: @"plain"]);
    [object setTitle: @"second"];

    [object setLeft: @"l"];
    [object setRight: @"r"];
    CHECK([[object right] isEqual: @"l"] && [[object left] isEqual: @"r"]); // the getters are crossed, the setters are not
    CHECK([[object valueForKey: @"left"] isEqual: @"l"] && [[object valueForKey: @"right"] isEqual: @"r"]);
    [object setValue: @"L" forKey: @"left"];
    CHECK([[object right] isEqual: @"L"] && [[object left] isEqual: @"r"]);

    [object setCaption: @"h"];
    CHECK([[object heading] isEqual: @"h!"]);
    [object setValue: @"k" forKey: @"heading"]; // setCaption: is not key-value coding's setter
    CHECK([[object heading] isEqual: @"k"]);

    Changes *changes = [[[Changes alloc] init] autorelease];
    [object addObserver: changes forKeyPath: @"on" options: 0 context: NULL];
    [object turnOn: YES];
    CHECK(changes->count == 1);
    [object setValue: @NO forKey: @"on"];
    CHECK(changes->count == 2);
    [object removeObserver: changes forKeyPath: @"on"];

    // validation reads every property
    CHECK([object validateForInsert: &error]);
    CHECK([context save: &error]);

    NSUndoManager *undoManager = [[[NSUndoManager alloc] init] autorelease];
    [undoManager setGroupsByEvent: NO];
    [context setUndoManager: undoManager];
    [object assignTitle: @"third"];
    [undoManager undo];
    CHECK([[object fetchTitle] isEqual: @"second"]);
    [object turnOn: YES];
    [undoManager undo];
    CHECK(![object isOn]);

    // undo restores the values without running the class's setters again
    [object setCaption: @"m"];
    [undoManager undo];
    CHECK([[object heading] isEqual: @"k"]);
    CHECK([object valueForKey: @"level"] == nil);
    [object storeLevel: 4];
    CHECK(object.level == 5);
    [undoManager undo];
    CHECK([object valueForKey: @"level"] == nil && object.level == 0);
}

static void checkLinked(void) {
    NSEntityDescription *linked = [[[NSEntityDescription alloc] init] autorelease];
    [linked setName: @"Linked"];
    [linked setManagedObjectClassName: @"Linked"];
    NSRelationshipDescription *next = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *previous = [[[NSRelationshipDescription alloc] init] autorelease];
    [next setName: @"next"];
    [previous setName: @"previous"];
    for (NSRelationshipDescription *each in @[next, previous]) {
        [each setDestinationEntity: linked];
        [each setMaxCount: 1];
        [each setOptional: YES];
        [each setInverseRelationship: each == next ? previous : next];
    }
    NSMutableArray *properties = [NSMutableArray arrayWithObjects: next, previous, nil];
    for (NSString *name in @[@"recent", @"latest"]) {
        NSFetchedPropertyDescription *fetched = [[[NSFetchedPropertyDescription alloc] init] autorelease];
        NSFetchRequest *request = [[[NSFetchRequest alloc] init] autorelease];
        [request setEntity: linked];
        [fetched setName: name];
        [fetched setFetchRequest: request];
        [properties addObject: fetched];
    }
    [linked setProperties: properties];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[linked]];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    CHECK([coordinator addPersistentStoreWithType: NSInMemoryStoreType configuration: nil URL: nil options: nil error: NULL] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];

    Linked *first = [NSEntityDescription insertNewObjectForEntityForName: @"Linked" inManagedObjectContext: context];
    Linked *second = [NSEntityDescription insertNewObjectForEntityForName: @"Linked" inManagedObjectContext: context];
    CHECK([first respondsToSelector: @selector(setNext:)]);
    if ([first respondsToSelector: @selector(setNext:)])
        [first setNext: second];
    CHECK([first next] == second && [second valueForKey: @"previous"] == first);
    CHECK(![first respondsToSelector: @selector(setRecent:)] && ![first respondsToSelector: @selector(setLatest:)]);
    [first setValue: @[] forKey: @"recent"]; // no exception, as on macOS
    [first setValue: @[] forKey: @"latest"];
}

static NSEntityDescription *entity(NSString *name) {
    struct { NSString *name; NSAttributeType type; } attributes[] = {
        {@"int8", NSInteger16AttributeType}, {@"int16", NSInteger16AttributeType}, {@"int32", NSInteger32AttributeType},
        {@"plainLong", NSInteger64AttributeType}, {@"int64", NSInteger64AttributeType}, {@"uint8", NSInteger16AttributeType},
        {@"uint16", NSInteger32AttributeType}, {@"uint32", NSInteger64AttributeType}, {@"plainUlong", NSInteger64AttributeType},
        {@"uint64", NSInteger64AttributeType}, {@"count", NSInteger64AttributeType}, {@"single", NSFloatAttributeType},
        {@"wide", NSDoubleAttributeType}, {@"flag", NSBooleanAttributeType}, {@"kind", NSInteger64AttributeType},
        {@"fixed", NSInteger32AttributeType}, {@"on", NSBooleanAttributeType}, {@"point", NSTransformableAttributeType},
        {@"unimplemented", NSTransformableAttributeType}, {@"handler", NSTransformableAttributeType}};
    NSMutableArray *properties = [NSMutableArray array];
    for (size_t i = 0; i < sizeof(attributes) / sizeof(*attributes); i++) {
        NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
        [attribute setName: attributes[i].name];
        [attribute setAttributeType: attributes[i].type];
        [attribute setTransient: attributes[i].type == NSTransformableAttributeType];
        [properties addObject: attribute];
    }
    NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
    [entity setName: name];
    [entity setManagedObjectClassName: name];
    [entity setProperties: properties];
    return entity;
}

static NSManagedObjectContext *openStore(NSString *type, NSURL *url) {
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities: @[entity(@"Scalars"), entity(@"Own")]];
    NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease];
    NSError *error = nil;
    CHECK([coordinator addPersistentStoreWithType: type configuration: nil URL: url options: nil error: &error] != nil);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator: coordinator];
    return context;
}

static void checkValues(Scalars *object) {
    CHECK([object int8] == SCHAR_MIN && [object int16] == SHRT_MIN && [object int32] == INT_MIN);
    CHECK([object plainLong] == LONG_MIN && [object int64] == LLONG_MIN);
    CHECK([object uint8] == UCHAR_MAX && [object uint16] == USHRT_MAX && [object uint32] == UINT_MAX);
    CHECK([object plainUlong] == ULONG_MAX && [object uint64] == ULLONG_MAX && [object count] == NSUIntegerMax);
    CHECK([object single] == 1.5f && [object wide] == 2.25 && [object flag] == YES);
    CHECK([object kind] == KindLast && [object fixed] == 7 && [object isOn] == YES);
}

int main(void) {
    @autoreleasepool {
        checkNamed();
        checkLinked();
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: [NSString stringWithFormat: @"cd-scalars-%d.sqlite", getpid()]];
        NSString *types[] = {NSInMemoryStoreType, NSSQLiteStoreType};
        for (int round = 0; round < 2; round++) {
            NSURL *url = round ? [NSURL fileURLWithPath: path] : nil;
            NSManagedObjectContext *context = openStore(types[round], url);
            Scalars *object = [NSEntityDescription insertNewObjectForEntityForName: @"Scalars" inManagedObjectContext: context];
            [object setInt8: SCHAR_MIN]; [object setInt16: SHRT_MIN]; [object setInt32: INT_MIN];
            [object setPlainLong: LONG_MIN]; [object setInt64: LLONG_MIN];
            [object setUint8: UCHAR_MAX]; [object setUint16: USHRT_MAX]; [object setUint32: UINT_MAX];
            [object setPlainUlong: ULONG_MAX]; [object setUint64: ULLONG_MAX]; [object setCount: NSUIntegerMax];
            [object setSingle: 1.5f]; [object setWide: 2.25]; [object setFlag: YES]; [object setKind: KindLast];
            [object setValue: @7 forKey: @"fixed"];
            [object setOn: YES];
            checkValues(object);
            CHECK([object respondsToSelector: @selector(setFixed:)]);
            [object setFixed: 8];
            CHECK([object fixed] == 8);
            [object setFixed: 7];
            getterCalls = 0;
            CHECK([[object valueForKey: @"on"] boolValue] && getterCalls == 1);
            setterCalls = 0;
            [object setValue: @YES forKey: @"on"]; // the class's setOn:, beside a custom getter
            CHECK(setterCalls == 1 && [object isOn]);

            Spot point = {1, 2};
            [object setPoint: point];
            CHECK([object point].x == 1 && [object point].y == 2);
            CHECK(![object respondsToSelector: @selector(unimplemented)]);
            [object setHandler: ^{ getterCalls = -1; }]; // captures nothing, so it needs no copy
            CHECK([object handler] != nil);
            [object handler]();
            CHECK(getterCalls == -1);
            [object setValue: @"kept" forKey: @"unimplemented"];
            CHECK([[object valueForKey: @"unimplemented"] isEqual: @"kept"]);
            [object setValue: nil forKey: @"unimplemented"];

            // a second object of the entity, and a subclass with an accessor of its own
            [NSEntityDescription insertNewObjectForEntityForName: @"Scalars" inManagedObjectContext: context];
            Own *own = [NSEntityDescription insertNewObjectForEntityForName: @"Own" inManagedObjectContext: context];
            [own setInt32: 1];
            CHECK([own int32] == 42);

            NSError *error = nil;
            CHECK([context save: &error]);
            NSManagedObjectContext *reread = round ? openStore(types[round], url) : context;
            NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName: @"Scalars"];
            Scalars *found = nil;
            for (Scalars *each in [reread executeFetchRequest: request error: &error])
                if ([each fixed] == 7)
                    found = each;
            CHECK(found != nil);
            checkValues(found);
        }
        [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
    }
    if (failures == 0) puts("PASS");
    return failures;
}
