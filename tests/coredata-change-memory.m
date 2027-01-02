// CFLAGS: -framework Foundation -framework CoreData
// Many changes of the same values before the pending changes are processed, in a context with an undo manager, take no
// memory that grows with their number, and undo still takes back all of them. Passes on macOS 10.14.4 and 26.7.3.
/* Copyright (C) 2026 Lubos Dolezel */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <sys/resource.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// ru_maxrss is in bytes
static long peakMegabytes(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_maxrss >> 20;
}

static void change(NSManagedObject *object, int count) {
    for (int i = 0; i < count; i++) {
        @autoreleasepool {
            [object setValue:[NSString stringWithFormat:@"value number %d", i]
                      forKey:[NSString stringWithFormat:@"attribute%d", i % 4]];
        }
    }
}

int main(void) {
    @autoreleasepool {
        NSEntityDescription *entity = [[[NSEntityDescription alloc] init] autorelease];
        [entity setName:@"Wide"];
        NSMutableArray *properties = [NSMutableArray array];
        for (int i = 0; i < 4; i++) {
            NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
            [attribute setName:[NSString stringWithFormat:@"attribute%d", i]];
            [attribute setAttributeType:NSStringAttributeType];
            [attribute setOptional:YES];
            [properties addObject:attribute];
        }
        [entity setProperties:properties];
        NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
        [model setEntities:[NSArray arrayWithObject:entity]];
        NSPersistentStoreCoordinator *coordinator =
                [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
        [coordinator addPersistentStoreWithType:NSInMemoryStoreType configuration:nil URL:nil options:nil error:NULL];

        NSManagedObjectContext *context = [[[NSManagedObjectContext alloc]
                initWithConcurrencyType:NSPrivateQueueConcurrencyType] autorelease];
        [context setPersistentStoreCoordinator:coordinator];
        [context setUndoManager:[[[NSUndoManager alloc] init] autorelease]];
        [context performBlockAndWait:^{
            NSUndoManager *manager = [context undoManager];
            NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:@"Wide"
                                                                    inManagedObjectContext:context];
            [object setValue:@"first" forKey:@"attribute0"];
            CHECK([context save:NULL]);
            [manager removeAllActions];

            change(object, 20000);
            long before = peakMegabytes();
            change(object, 300000);
            // a record of each change would be several hundred megabytes
            printf("300000 changes: peak grew by %ld MB\n", peakMegabytes() - before);
            CHECK(peakMegabytes() - before < 100);

            [context processPendingChanges];
            CHECK([manager canUndo]);
            [context undo];
            CHECK([[object valueForKey:@"attribute0"] isEqual:@"first"]);
            CHECK([object valueForKey:@"attribute1"] == nil);
            [context redo];
            CHECK([[object valueForKey:@"attribute0"] isEqual:@"value number 299996"]);

            // a change after the actions were taken out, or after the changes were processed, can be undone
            [manager removeAllActions];
            [object setValue:@"second" forKey:@"attribute0"];
            [context processPendingChanges];
            CHECK([manager canUndo]);
            [context undo];
            CHECK([[object valueForKey:@"attribute0"] isEqual:@"value number 299996"]);
        }];
        printf("%s coredata-change-memory\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
