// CFLAGS: -framework CoreData -framework Foundation
// A save of a SQLite store reads back only the rows it changes. After saves of random changes to attributes and to
// relationships of every kind, the coordinator that saved answers like one that reads the store anew.
#import <CoreData/CoreData.h>
#import <stdio.h>
#import <stdlib.h>

static int failures;
#define CHECK(condition, ...) \
    do { \
        if (!(condition)) { \
            failures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf("%s\n", [[NSString stringWithFormat:__VA_ARGS__] UTF8String]); \
        } \
    } while (0)

static unsigned seed = 1;
static unsigned rnd(unsigned n) {
    seed = seed * 1103515245u + 12345u;
    return (seed >> 8) % n;
}

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *a = [[[NSAttributeDescription alloc] init] autorelease];
    [a setName:name];
    [a setAttributeType:type];
    [a setOptional:YES];
    return a;
}

static void relate(NSEntityDescription *from, NSString *name, BOOL toMany, BOOL ordered, NSEntityDescription *to,
                   NSString *inverse, BOOL inverseToMany, NSMutableArray *fromProperties, NSMutableArray *toProperties) {
    NSRelationshipDescription *r = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *v = [[[NSRelationshipDescription alloc] init] autorelease];
    [r setName:name];
    [v setName:inverse];
    [r setDestinationEntity:to];
    [v setDestinationEntity:from];
    [r setMaxCount:toMany ? 0 : 1];
    [v setMaxCount:inverseToMany ? 0 : 1];
    [r setOrdered:ordered];
    [r setOptional:YES];
    [v setOptional:YES];
    [r setDeleteRule:NSNullifyDeleteRule];
    [v setDeleteRule:NSNullifyDeleteRule];
    [r setInverseRelationship:v];
    [v setInverseRelationship:r];
    [fromProperties addObject:r];
    [toProperties addObject:v];
}

static NSManagedObjectModel *model(void) {
    NSEntityDescription *item = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *box = [[[NSEntityDescription alloc] init] autorelease];
    [item setName:@"Item"];
    [box setName:@"Box"];
    [item setManagedObjectClassName:@"NSManagedObject"];
    [box setManagedObjectClassName:@"NSManagedObject"];
    NSMutableArray *ip = [NSMutableArray arrayWithObject:attribute(@"num", NSInteger64AttributeType)];
    NSMutableArray *bp = [NSMutableArray arrayWithObject:attribute(@"title", NSStringAttributeType)];
    relate(item, @"box", NO, NO, box, @"items", YES, ip, bp);
    relate(item, @"tags", YES, NO, box, @"tagged", YES, ip, bp);
    relate(box, @"queue", YES, YES, item, @"queuedIn", NO, bp, ip);
    relate(item, @"partner", NO, NO, item, @"partnerOf", NO, ip, ip);
    [item setProperties:ip];
    [box setProperties:bp];
    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities:[NSArray arrayWithObjects:item, box, nil]];
    return m;
}

static NSArray *all(NSManagedObjectContext *context, NSString *entity, NSString *key) {
    NSFetchRequest *r = [NSFetchRequest fetchRequestWithEntityName:entity];
    [r setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:key ascending:YES]]];
    return [context executeFetchRequest:r error:NULL];
}

static NSString *numbers(id items, BOOL sorted) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSManagedObject *item in items)
        [result addObject:[item valueForKey:@"num"]];
    if (sorted)
        [result sortUsingSelector:@selector(compare:)];
    return [result componentsJoinedByString:@","];
}

static NSString *contents(NSPersistentStoreCoordinator *coordinator) {
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    NSMutableString *text = [NSMutableString string];
    for (NSManagedObject *item in all(context, @"Item", @"num")) {
        NSMutableArray *tags = [NSMutableArray array];
        for (NSManagedObject *tag in [item valueForKey:@"tags"])
            [tags addObject:[tag valueForKey:@"title"]];
        [tags sortUsingSelector:@selector(compare:)];
        [text appendFormat:@"%@ box=%@ queued=%@ tags=%@ partner=%@ of=%@\n", [item valueForKey:@"num"],
                [item valueForKeyPath:@"box.title"], [item valueForKeyPath:@"queuedIn.title"],
                [tags componentsJoinedByString:@","], [item valueForKeyPath:@"partner.num"],
                [item valueForKeyPath:@"partnerOf.num"]];
    }
    for (NSManagedObject *box in all(context, @"Box", @"title"))
        [text appendFormat:@"%@ items=%@ tagged=%@ queue=%@\n", [box valueForKey:@"title"],
                numbers([box valueForKey:@"items"], YES), numbers([box valueForKey:@"tagged"], YES),
                numbers([box valueForKey:@"queue"], NO)];
    // predicates that follow relationships to rows this save may not have read again
    NSArray *formats = [NSArray arrayWithObjects:@"box.title ENDSWITH '*'", @"ANY tags.title ENDSWITH '*'",
            @"partner.box.title ENDSWITH '*'", @"box.queue.@count > 2", nil];
    for (NSString *format in formats) {
        NSFetchRequest *r = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
        [r setPredicate:[NSPredicate predicateWithFormat:format]];
        [text appendFormat:@"%@: %@\n", format, numbers([context executeFetchRequest:r error:NULL], YES)];
    }
    return text;
}

static NSPersistentStoreCoordinator *open_(NSURL *url) {
    NSPersistentStoreCoordinator *c =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSError *error = nil;
    if (![c addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error]) {
        printf("FAIL open: %s\n", [[error description] UTF8String]);
        exit(1);
    }
    return c;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char directory[] = "/tmp/coredata-save-rows.XXXXXX";
    if (mkdtemp(directory) == NULL)
        return 2;
    NSURL *url = [NSURL fileURLWithPath:[[NSString stringWithUTF8String:directory] stringByAppendingPathComponent:@"s.sqlite"]];
    NSPersistentStoreCoordinator *coordinator = open_(url);
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] init] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    long next = 0;
    int stars = 0;

    for (int i = 0; i < 6; i++)
        [[NSEntityDescription insertNewObjectForEntityForName:@"Box" inManagedObjectContext:context]
                setValue:[NSString stringWithFormat:@"box %d", i] forKey:@"title"];
    NSError *error = nil;
    CHECK([context save:&error], @"first save: %@", error);

    for (int round = 0; round < 80 && failures == 0; round++) {
        NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
        NSArray *boxes = all(context, @"Box", @"title");
        NSMutableArray *items = [NSMutableArray arrayWithArray:all(context, @"Item", @"num")];

        for (unsigned changes = 1 + rnd(4); changes > 0; changes--) {
            unsigned kind = rnd(10);
            NSManagedObject *box = [boxes objectAtIndex:rnd([boxes count])];
            if (kind <= 1 || [items count] < 3) {
                NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName:@"Item"
                                                                      inManagedObjectContext:context];
                [item setValue:[NSNumber numberWithLong:next++] forKey:@"num"];
                [item setValue:box forKey:@"box"];
                [items addObject:item];
                continue;
            }
            unsigned which = rnd([items count]);
            NSManagedObject *item = [items objectAtIndex:which];
            NSManagedObject *other = [items objectAtIndex:rnd([items count])];
            switch (kind) {
            case 2:
                [context deleteObject:item];
                [context processPendingChanges];
                [items removeObjectAtIndex:which];
                break;
            case 3: [item setValue:rnd(5) ? box : nil forKey:@"box"]; break;
            case 4: [[item mutableSetValueForKey:@"tags"] addObject:box]; break;
            case 5: [[item mutableSetValueForKey:@"tags"] removeObject:box]; break;
            case 6: [[box mutableOrderedSetValueForKey:@"queue"] insertObject:item atIndex:0]; break;
            case 7: [item setValue:rnd(5) && other != item ? other : nil forKey:@"partner"]; break;
            case 8: [box setValue:[NSString stringWithFormat:@"%@*", [box valueForKey:@"title"]] forKey:@"title"];
                    stars++; break;
            default: [item setValue:[NSNumber numberWithLong:next++] forKey:@"num"]; break;
            }
        }
        CHECK([context save:&error], @"save %d: %@", round, error);
        NSString *kept = contents(coordinator), *read = contents(open_(url));
        CHECK([kept isEqual:read], @"after save %d:\n%@\nread anew:\n%@", round, kept, read);
        [context reset];
        [inner drain];
    }
    CHECK(stars > 0, @"no box was renamed");

    [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:directory] error:NULL];
    if (failures == 0)
        printf("all coredata-save-rows checks passed\n");
    [pool drain];
    return failures ? 1 : 0;
}
