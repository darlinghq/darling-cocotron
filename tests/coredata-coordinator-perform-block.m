/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSPersistentStoreCoordinator's performBlock: and performBlockAndWait: run blocks one at a time on the
 * coordinator's queue. performBlockAndWait: returns after its block has run, and may be called again from inside
 * a block. Public API only; the expectations follow the documentation.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <dispatch/dispatch.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        NSPersistentStoreCoordinator *coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];

        __block int ran = 0;
        [coordinator performBlockAndWait:^{
            ran++;
            // Reentrant: the inner block runs before the outer one goes on.
            [coordinator performBlockAndWait:^{ ran += 10; }];
            CHECK(ran == 11);
        }];
        CHECK(ran == 11);

        // Blocks run one after another, in order.
        __block NSMutableArray *order = [NSMutableArray array];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        for (int i = 0; i < 5; i++)
            [coordinator performBlock:^{ [order addObject:@(i)]; }];
        [coordinator performBlock:^{ dispatch_semaphore_signal(done); }];
        CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
        CHECK([order isEqualToArray:(@[ @0, @1, @2, @3, @4 ])]);

        dispatch_release(done);
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
