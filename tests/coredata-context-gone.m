// CFLAGS: -fobjc-arc -framework Foundation -framework CoreData
// Managed objects that are still held when their context has been deallocated, in the SQLite and in-memory stores.
// Public API only; every expectation was observed on macOS 26. Prints PASS when everything holds.
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static const char *where = "";
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s line %d: %s\n", where, __LINE__, #__VA_ARGS__); fflush(stdout); failures++; } } while (0)

static NSString *storeType;
static BOOL noAction; // delete rule of the next models
static int serial;

@interface Item : NSManagedObject
@end
@implementation Item
// reads while the object goes, also as part of its context's deallocation
- (void)didTurnIntoFault {
    [self valueForKey:[self.entity.name isEqual:@"Par"] ? @"kids" : @"owner"];
    [self valueForKey:@"name"];
}
@end

static NSAttributeDescription *named(void) {
    NSAttributeDescription *a = [NSAttributeDescription new];
    a.name = @"name";
    a.attributeType = NSStringAttributeType;
    a.optional = YES;
    return a;
}

static NSManagedObjectModel *model(void) {
    NSEntityDescription *par = [NSEntityDescription new], *kid = [NSEntityDescription new];
    par.name = @"Par";
    kid.name = @"Kid";
    NSRelationshipDescription *kids = [NSRelationshipDescription new], *owner = [NSRelationshipDescription new];
    kids.name = @"kids";
    kids.destinationEntity = kid;
    kids.optional = YES;
    owner.name = @"owner";
    owner.destinationEntity = par;
    owner.optional = YES;
    owner.maxCount = 1;
    if (noAction)
        kids.deleteRule = owner.deleteRule = NSNoActionDeleteRule;
    par.managedObjectClassName = kid.managedObjectClassName = @"Item";
    kids.inverseRelationship = owner;
    owner.inverseRelationship = kids;
    par.properties = @[ named(), kids ];
    kid.properties = @[ named(), owner ];
    NSManagedObjectModel *m = [NSManagedObjectModel new];
    m.entities = @[ par, kid ];
    return m;
}

static NSManagedObjectContext *context(NSPersistentStoreCoordinator *coordinator, NSManagedObjectContextConcurrencyType type) {
    NSManagedObjectContext *c = [[NSManagedObjectContext alloc] initWithConcurrencyType:type];
    c.persistentStoreCoordinator = coordinator;
    return c;
}

static NSManagedObject *insert(NSManagedObjectContext *c, NSString *entity, NSString *name) {
    NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:c];
    [o setValue:name forKey:@"name"];
    return o;
}

// a new store with one Par that has one Kid
static NSPersistentStoreCoordinator *store(void) {
    NSPersistentStoreCoordinator *coordinator = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()];
    NSURL *url = [storeType isEqual:NSInMemoryStoreType] ? nil : [NSURL fileURLWithPath:[NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"cd-gone-%d-%d", getpid(), serial++]]];
    CHECK([coordinator addPersistentStoreWithType:storeType configuration:nil URL:url options:nil error:NULL] != nil);
    @autoreleasepool {
        NSManagedObjectContext *c = context(coordinator, NSMainQueueConcurrencyType);
        [insert(c, @"Kid", @"kid") setValue:insert(c, @"Par", @"par") forKey:@"owner"];
        CHECK([c save:NULL]);
    }
    return coordinator;
}

static NSArray *fetch(NSManagedObjectContext *c, NSString *entity, BOOL faults) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:entity];
    request.returnsObjectsAsFaults = faults;
    return [c executeFetchRequest:request error:NULL];
}

static BOOL inaccessible(void (^block)(void)) {
    @try {
        @autoreleasepool {
            block();
        }
    } @catch (NSException *exception) {
        return [exception.name isEqual:NSObjectInaccessibleException];
    }
    return NO;
}

// macOS keeps a context that has fetched or saved until the run loop turns
static void spin(void) {
    @autoreleasepool {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}

static void checkDetached(NSManagedObject *o) {
    CHECK(o.managedObjectContext == nil);
    CHECK([o isFault] && ![o hasChanges] && ![o isInserted] && ![o isUpdated] && ![o isDeleted]);
    NSString *relationship = [o.entity.name isEqual:@"Par"] ? @"kids" : @"owner";
    @autoreleasepool {
        CHECK([o valueForKey:@"name"] == nil);
        CHECK([o valueForKey:relationship] == nil);
        CHECK([o primitiveValueForKey:@"name"] == nil);
        CHECK([o primitiveValueForKey:relationship] == nil);
        CHECK([o changedValues].count == 0);
    }
}

// for an object that had a row
static void checkUnwritable(NSManagedObject *o) {
    checkDetached(o);
    BOOL par = [o.entity.name isEqual:@"Par"];
    CHECK(inaccessible(^{ [o setValue:@"set" forKey:@"name"]; }));
    CHECK(inaccessible(^{ [o setValue:(par ? [NSSet set] : nil) forKey:(par ? @"kids" : @"owner")]; }));
    CHECK(inaccessible(^{ [o committedValuesForKeys:nil]; }));
    CHECK(inaccessible(^{ [o committedValuesForKeys:@[ @"name" ]]; }));
    CHECK(inaccessible(^{ [o willAccessValueForKey:nil]; }));
    @autoreleasepool {
        [o setPrimitiveValue:@"set" forKey:@"name"];
        CHECK([[o valueForKey:@"name"] isEqual:@"set"]);
    }
}

enum { Realized, Fault, Changed, Deleted, Related, SavedInsert, CaseCount };

static void checkFetched(void) {
    static const char *names[] = { "realized", "fault", "changed", "deleted", "related", "saved insert" };
    for (int i = 0; i < CaseCount; i++) {
        for (NSString *entity in @[ @"Par", @"Kid" ]) {
            where = names[i];
            @autoreleasepool {
                NSPersistentStoreCoordinator *coordinator = store();
                NSManagedObject *o = nil, *other = nil;
                __weak NSManagedObjectContext *gone = nil;
                @autoreleasepool {
                    NSManagedObjectContext *c = context(coordinator, NSMainQueueConcurrencyType);
                    gone = c;
                    if (i == SavedInsert) {
                        o = insert(c, entity, @"new");
                        CHECK([c save:NULL]);
                    } else {
                        o = fetch(c, entity, i == Fault).firstObject;
                        if (i == Changed)
                            [o setValue:@"changed" forKey:@"name"];
                        if (i == Deleted)
                            [c deleteObject:o];
                        if (i == Related) {
                            id value = [o valueForKey:[entity isEqual:@"Par"] ? @"kids" : @"owner"];
                            other = [entity isEqual:@"Par"] ? [value anyObject] : value;
                            CHECK([other valueForKey:@"name"] != nil);
                        }
                    }
                }
                spin();
                CHECK(gone == nil); // the object does not keep its context
                checkUnwritable(o);
                if (other)
                    checkUnwritable(other);
                o = other = nil; // released after their context
            }
        }
    }
}

static void checkUnsaved(void) {
    where = "unsaved";
    for (NSString *entity in @[ @"Par", @"Kid" ]) {
        NSPersistentStoreCoordinator *coordinator = store();
        NSManagedObject *o = nil;
        __weak NSManagedObjectContext *gone = nil;
        @autoreleasepool {
            NSManagedObjectContext *c = context(coordinator, NSMainQueueConcurrencyType);
            gone = c;
            o = insert(c, entity, @"new");
        }
        spin();
        CHECK(gone == nil);
        checkDetached(o);
        CHECK([o.objectID isTemporaryID]);
        [o setValue:@"set" forKey:@"name"];
        CHECK([[o valueForKey:@"name"] isEqual:@"set"] && ![o isFault]);
    }
}

// objects the context dropped before it went
static void checkDropped(void) {
    where = "saved deletion";
    NSManagedObject *o = nil;
    __weak NSManagedObjectContext *gone = nil;
    NSPersistentStoreCoordinator *coordinator = store(); // keeps the model, and so the entity of the object
    @autoreleasepool {
        NSManagedObjectContext *c = context(coordinator, NSMainQueueConcurrencyType);
        gone = c;
        o = fetch(c, @"Kid", NO).firstObject;
        [c deleteObject:o];
        CHECK([c save:NULL]);
    }
    spin();
    CHECK(gone == nil);
    CHECK(o.managedObjectContext == nil && [o valueForKey:@"name"] == nil && [o valueForKey:@"owner"] == nil);
    CHECK([o isFault] && ![o hasChanges] && ![o isDeleted] && ![o isInserted] && ![o isUpdated]);

    where = "undo holds a saved deletion";
    noAction = YES;
    @autoreleasepool {
        NSManagedObjectContext *c = context(store(), NSMainQueueConcurrencyType); // the only owner of its coordinator
        gone = c;
        c.undoManager = [NSUndoManager new];
        NSManagedObject *kid = fetch(c, @"Kid", NO).firstObject;
        CHECK([kid valueForKey:@"owner"] != nil);
        [c deleteObject:kid];
        CHECK([c save:NULL]);
    }
    spin();
    CHECK(gone == nil);
    noAction = NO;

    where = "rolled back insert";
    @autoreleasepool {
        NSManagedObjectContext *c = context(coordinator, NSMainQueueConcurrencyType);
        gone = c;
        o = insert(c, @"Kid", @"new");
        [c rollback];
    }
    spin();
    CHECK(gone == nil);
    CHECK(o.managedObjectContext == nil && [o valueForKey:@"name"] == nil);
}

static void checkChild(void) {
    where = "child";
    NSManagedObjectContext *parent = context(store(), NSMainQueueConcurrencyType);
    NSManagedObject *o = nil;
    __weak NSManagedObjectContext *gone = nil;
    @autoreleasepool {
        NSManagedObjectContext *child = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
        child.parentContext = parent;
        gone = child;
        o = fetch(child, @"Kid", NO).firstObject;
    }
    spin();
    CHECK(gone == nil);
    checkUnwritable(o);
    CHECK([[fetch(parent, @"Kid", NO).firstObject valueForKey:@"name"] isEqual:@"kid"]);
}

static void checkOtherThread(void) {
    where = "other thread";
    NSPersistentStoreCoordinator *coordinator = store();
    __block NSManagedObjectContext *c = nil;
    __block NSManagedObject *o = nil;
    __weak NSManagedObjectContext *gone = nil;
    @autoreleasepool {
        c = context(coordinator, NSPrivateQueueConcurrencyType);
        gone = c;
        [c performBlockAndWait:^{ o = fetch(c, @"Kid", NO).firstObject; }];
    }
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        @autoreleasepool {
            c = nil;
        }
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    for (int i = 0; i < 50 && (gone != nil || [o managedObjectContext] != nil); i++) // macOS detaches later, on the queue
        spin();
    CHECK(gone == nil);
    checkUnwritable(o);
}

// deleted or rolled back objects are not held by the context that lives on
static void checkReleased(void) {
    where = "released";
    for (int rollback = 0; rollback < 2; rollback++) {
        NSManagedObjectContext *c = context(store(), NSMainQueueConcurrencyType);
        c.undoManager = nil;
        NSManagedObject *o = nil;
        __weak NSManagedObject *released = nil;
        @autoreleasepool {
            if (rollback) {
                o = insert(c, @"Kid", @"new");
                [c rollback];
            } else {
                o = fetch(c, @"Kid", NO).firstObject;
                [c deleteObject:o];
                CHECK([c save:NULL]);
            }
        }
        spin();
        @autoreleasepool {
            released = o;
            o = nil;
        }
        spin();
        CHECK(released == nil);
    }
}

// An object made without a context and taken by a second one is left alone when the first is deallocated. macOS
// raises on the second insert, so only the first context is checked there.
static void checkSecondContext(void) {
    where = "second context";
    for (int rollback = 0; rollback < 2; rollback++) {
        NSPersistentStoreCoordinator *coordinator = store();
        NSManagedObjectContext *second = context(coordinator, NSMainQueueConcurrencyType);
        NSManagedObject *o = [[NSManagedObject alloc] initWithEntity:coordinator.managedObjectModel.entitiesByName[@"Kid"]
                                      insertIntoManagedObjectContext:nil];
        __weak NSManagedObjectContext *gone = nil;
        BOOL taken = NO;
        @autoreleasepool {
            NSManagedObjectContext *first = context(coordinator, NSMainQueueConcurrencyType);
            gone = first;
            [first insertObject:o];
            if (rollback)
                [first rollback];
            @try {
                [second insertObject:o];
                taken = YES;
            } @catch (NSException *exception) {
            }
        }
        spin();
        CHECK(gone == nil);
        if (!taken)
            continue;
        CHECK(o.managedObjectContext == second);
        [o setValue:@"second" forKey:@"name"];
        CHECK([second save:NULL]);
        CHECK(o.managedObjectContext == second && [[o valueForKey:@"name"] isEqual:@"second"]);
    }
}

// a temporary context that fetched can still be read from until the pool drains
static void checkTemporaryContext(void) {
    where = "temporary context";
    NSPersistentStoreCoordinator *coordinator = store();
    @autoreleasepool {
        for (NSManagedObject *o in fetch(context(coordinator, NSMainQueueConcurrencyType), @"Kid", NO))
            CHECK([[o valueForKey:@"name"] isEqual:@"kid"]);
        for (NSManagedObject *o in fetch(context(coordinator, NSMainQueueConcurrencyType), @"Kid", YES))
            CHECK([[o valueForKey:@"name"] isEqual:@"kid"]);
    }
}

int main(void) {
    @autoreleasepool {
        for (NSString *type in @[ NSSQLiteStoreType, NSInMemoryStoreType ]) {
            storeType = type;
            @try {
                checkFetched();
                checkUnsaved();
                checkDropped();
                checkChild();
                checkOtherThread();
                checkReleased();
                checkSecondContext();
                checkTemporaryContext();
            } @catch (NSException *exception) {
                printf("FAIL %s: %s\n", where, exception.name.UTF8String);
                failures++;
            }
        }
    }
    if (!failures)
        printf("PASS\n");
    return failures != 0;
}
