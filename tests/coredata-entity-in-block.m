// CFLAGS: -framework Foundation -framework CoreData
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// Two coordinators use models that both have an entity of the class Note. +entity and +fetchRequest cannot tell them apart,
// but in a block of a context they find the one in the model of that context. If only one model has the class it is used
// everywhere. Checked on macOS 26.7.3 (black-box). Prints PASS; the exit code is the number of failures.

#import <CoreData/CoreData.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

@interface Note : NSManagedObject
@end
@implementation Note
@end

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static NSManagedObjectModel *makeModel(NSString *name) {
    NSEntityDescription *entity = [[NSEntityDescription new] autorelease];
    [entity setName: name];
    [entity setManagedObjectClassName: name];
    NSManagedObjectModel *model = [[NSManagedObjectModel new] autorelease];
    [model setEntities: [NSArray arrayWithObject: entity]];
    return model;
}

static NSManagedObjectContext *makeContext(NSManagedObjectModel *model, NSManagedObjectContextConcurrencyType type) {
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType: type] autorelease];
    if (model != nil)
        [context setPersistentStoreCoordinator:
                [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel: model] autorelease]];
    return context;
}

// Whether the class stands for the entity of the model, nil for none.
static BOOL standsFor(NSManagedObjectModel *model) {
    NSEntityDescription *expected = [[model entities] lastObject], *found = nil;
    NSFetchRequest *request = [Note fetchRequest];
    @try {
        found = [request entity];
    } @catch (NSException *exception) {
        if (![[exception name] isEqualToString: @"NSObjectInaccessibleException"])
            return NO;
    }
    return [Note entity] == expected && found == expected && [[request entityName] isEqualToString: @"Note"];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSManagedObjectModel *a = makeModel(@"Note"), *b = makeModel(@"Note"), *other = makeModel(@"Other");
    NSManagedObjectContext *inA = makeContext(a, NSPrivateQueueConcurrencyType);
    NSManagedObjectContext *mainA = makeContext(a, NSMainQueueConcurrencyType);
    NSManagedObjectContext *inOther = makeContext(other, NSPrivateQueueConcurrencyType);
    [inOther performBlockAndWait: ^{ CHECK(standsFor(a)); }]; // the only one
    NSManagedObjectContext *inB = makeContext(b, NSPrivateQueueConcurrencyType);
    CHECK(standsFor(nil));
    [inA performBlockAndWait: ^{ CHECK(standsFor(a)); }];
    [inB performBlockAndWait: ^{
        CHECK(standsFor(b));
        [mainA performBlockAndWait: ^{ CHECK(standsFor(a)); }];
        CHECK(standsFor(b));
    }];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [inB performBlock: ^{
        CHECK(standsFor(b));
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    NSManagedObjectContext *child = makeContext(nil, NSPrivateQueueConcurrencyType);
    [child performBlockAndWait: ^{ CHECK(standsFor(nil)); }]; // no coordinator yet
    [child setParentContext: inB];
    [child performBlockAndWait: ^{ CHECK(standsFor(b)); }];
    CHECK(standsFor(nil));
    if (!failures)
        printf("PASS\n");
    [pool drain];
    return failures;
}
