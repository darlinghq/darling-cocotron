// CFLAGS: -framework Foundation -framework CoreData
// Objects of one entity are made on one thread while another reads and writes them through their context's queue:
// making an object must not disturb the entity's accessors.
/* Copyright (C) 2026 Lubos Dolezel */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *keyNumber(int i) {
    return [NSString stringWithFormat:@"attribute%d", i];
}

int main(int argc, char **argv) {
    if (!getenv("MallocScribble")) { setenv("MallocScribble", "1", 1); execv(argv[0], argv); return 1; }
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
        [entity setName:@"Wide"];
        NSMutableArray *properties = [NSMutableArray array];
        for (int i = 0; i < 100; i++) {
            NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
            [attribute setName:keyNumber(i)];
            [attribute setAttributeType:NSStringAttributeType];
            [attribute setOptional:YES];
            [properties addObject:attribute];
        }
        [entity setProperties:properties];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities:[NSArray arrayWithObject:entity]];
        NSPersistentStoreCoordinator *coordinator =
                [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
        if (![coordinator addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil error:NULL])
            return 1;

        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:20];
        __block int wrong = 0;
        NSMutableArray *workers = [NSMutableArray array];
        for (int w = 0; w < 48; w++) {
            NSManagedObjectContext *worker = [[[NSManagedObjectContext alloc]
                    initWithConcurrencyType:NSPrivateQueueConcurrencyType] autorelease];
            [worker setPersistentStoreCoordinator:coordinator];
            [workers addObject:worker];
            dispatch_block_t work = ^{
                NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Wide"
                                                                        inManagedObjectContext:worker];
                for (int i = 0; [until timeIntervalSinceNow] > 0; i++) {
                    @autoreleasepool {
                        NSString *key = keyNumber(i % 100);
                        [object setValue:key forKey:key];
                        if (![[object valueForKey:key] isEqual:key])
                            __sync_fetch_and_add(&wrong, 1);
                    }
                }
            };
            [worker performBlock:work];
        }
        NSManagedObjectContext *maker = [[[NSManagedObjectContext alloc]
                initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
        [maker setPersistentStoreCoordinator:coordinator];
        while ([until timeIntervalSinceNow] > 0) {
            @autoreleasepool {
                [NSEntityDescription insertNewObjectForEntityForName:@"Wide" inManagedObjectContext:maker];
                [maker reset];
            }
        }
        for (NSManagedObjectContext *worker in workers)
            [worker performBlockAndWait:^{}];
        printf("%s coredata-accessor-race\n", wrong ? "FAIL" : "PASS");
        return wrong != 0;
    }
}
