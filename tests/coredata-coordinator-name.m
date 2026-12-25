#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <pthread.h>
#include <stdio.h>

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); \
        return 1; \
    } \
} while (0)

static NSPersistentStoreCoordinator *gConcurrentPSC = nil;
static volatile int gConcurrentFailed = 0;

static void *writerThread(void *arg) {
    (void)arg;
    for (int i = 0; i < 400; i++) {
        @autoreleasepool {
            if ((i & 3) == 0) {
                [gConcurrentPSC setName:nil];
            } else {
                NSString *s = [NSString stringWithFormat:@"CoordinatorNameValue_%08d_extra_bytes", i];
                [gConcurrentPSC setName:s];
            }
        }
    }
    return NULL;
}

static void *readerThread(void *arg) {
    (void)arg;
    for (int i = 0; i < 400; i++) {
        @autoreleasepool {
            NSString *s = [gConcurrentPSC name];
            if (s != nil && ![s hasPrefix:@"CoordinatorNameValue_"]) {
                gConcurrentFailed = 1;
            }
        }
    }
    return NULL;
}

int main(void) {
    @autoreleasepool {
        NSManagedObjectModel *model = [[NSManagedObjectModel alloc] init];
        NSPersistentStoreCoordinator *psc =
            [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model];

        CHECK([psc name] == nil);
        CHECK(psc.name == nil);

        NSString *literal = @"MainCoordinator";
        [psc setName:literal];
        CHECK([[psc name] isEqualToString:@"MainCoordinator"]);
        CHECK([psc.name isEqualToString:@"MainCoordinator"]);

        NSMutableString *mutableName = [NSMutableString stringWithString:@"Initial"];
        [psc setName:mutableName];
        [mutableName appendString:@"Mutated"];
        CHECK([[psc name] isEqualToString:@"Initial"]);
        CHECK((id)[psc name] != (id)mutableName);

        psc.name = @"Secondary";
        CHECK([[psc name] isEqualToString:@"Secondary"]);

        /* Heap-allocated dynamic string with sole ownership in _name to catch UAF
           if setName: releases before copy or name forgets to retain+autorelease. */
        @autoreleasepool {
            NSMutableString *dyn = [[NSMutableString alloc] initWithString:@"DynamicCoordinatorName_LongEnoughForHeap"];
            [psc setName:dyn];
            [dyn release];
        }
        NSString *unowned = nil;
        @autoreleasepool {
            unowned = [psc name];
        }
        [psc setName:unowned];
        CHECK([[psc name] isEqualToString:@"DynamicCoordinatorName_LongEnoughForHeap"]);
        @autoreleasepool {
            NSString *returned = [psc name];
            [psc setName:nil];
            CHECK([psc name] == nil);
            CHECK([returned isEqualToString:@"DynamicCoordinatorName_LongEnoughForHeap"]);
        }

        [psc lock];
        [psc setName:@"Locked"];
        CHECK([[psc name] isEqualToString:@"Locked"]);
        [psc unlock];

        [psc setName:nil];
        CHECK([psc name] == nil);
        CHECK(psc.name == nil);

        gConcurrentPSC = psc;
        gConcurrentFailed = 0;
        pthread_t writer, reader;
        CHECK(pthread_create(&writer, NULL, writerThread, NULL) == 0);
        CHECK(pthread_create(&reader, NULL, readerThread, NULL) == 0);
        CHECK(pthread_join(writer, NULL) == 0);
        CHECK(pthread_join(reader, NULL) == 0);
        gConcurrentPSC = nil;
        CHECK(gConcurrentFailed == 0);

        [psc release];
        [model release];

        NSPersistentStoreCoordinator *plain = [[NSPersistentStoreCoordinator alloc] init];
        CHECK(plain != nil);
        CHECK([plain name] == nil);
        [plain setName:@"Plain"];
        CHECK([[plain name] isEqualToString:@"Plain"]);
        [plain setName:nil];
        CHECK([plain name] == nil);
        [plain release];

        puts("PASS_COREDATA_COORDINATOR_NAME");
    }
    return 0;
}
