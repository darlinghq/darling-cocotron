// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// Contexts that share a store: what a save leaves in it when another context changed it in between.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        printf("FAIL line %d: %s\n", __LINE__, #condition); \
        failures++; \
    } \
} while (0)

static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"];
}

static NSPersistentStoreCoordinator *coordinator;

static NSAttributeDescription *nameAttribute(void) {
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName:@"name"];
    [attribute setAttributeType:NSStringAttributeType];
    [attribute setOptional:YES];
    return attribute;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *destination, BOOL toMany) {
    NSRelationshipDescription *made = [[[NSRelationshipDescription alloc] init] autorelease];
    [made setName:name];
    [made setDestinationEntity:destination];
    [made setDeleteRule:NSNullifyDeleteRule];
    [made setMaxCount:toMany ? 0 : 1];
    [made setOptional:YES];
    return made;
}

// Folder.items <-> Note.owner (one-to-many) and Folder.links <-> Note.linked (many-to-many).
static void openStore(NSString *type, int number) {
    NSEntityDescription *folder = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *note = [[[NSEntityDescription alloc] init] autorelease];
    [folder setName:@"Folder"];
    [note setName:@"Note"];
    NSRelationshipDescription *items = relationship(@"items", note, YES), *owner = relationship(@"owner", folder, NO);
    NSRelationshipDescription *links = relationship(@"links", note, YES), *linked = relationship(@"linked", folder, YES);
    [items setInverseRelationship:owner];
    [owner setInverseRelationship:items];
    [links setInverseRelationship:linked];
    [linked setInverseRelationship:links];
    [folder setProperties:[NSArray arrayWithObjects:nameAttribute(), items, links, nil]];
    [note setProperties:[NSArray arrayWithObjects:nameAttribute(), owner, linked, nil]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObjects:folder, note, nil]];
    NSURL *url = nil;
    if (![type isEqual:NSInMemoryStoreType]) {
        url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat:@"coredata-shared-%d-%d", (int)getpid(), number]]];
        [[NSFileManager defaultManager] removeItemAtURL:url error:NULL];
    }
    coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
    CHECK([coordinator addPersistentStoreWithType:type configuration:nil URL:url options:nil error:NULL] != nil);
}

static NSManagedObjectContext *contextWith(NSMergePolicyType type) {
    NSManagedObjectContext *context = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [context setPersistentStoreCoordinator:coordinator];
    [context setMergePolicy:[[[NSMergePolicy alloc] initWithMergeType:type] autorelease]];
    return context;
}

static NSManagedObject *insert(NSManagedObjectContext *context, NSString *entity, NSString *name) {
    NSManagedObject *object = [NSEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:context];
    [object setValue:name forKey:@"name"];
    return object;
}

// Reads the name only: the relationships stay unread.
static NSManagedObject *seenBy(NSManagedObjectContext *context, NSManagedObject *object) {
    NSManagedObject *found = [context objectWithID:[object objectID]];
    [found valueForKey:@"name"];
    return found;
}

static NSString *namesOf(id related) {
    NSMutableArray *names = [NSMutableArray array];
    if ([related isKindOfClass:[NSManagedObject class]])
        [names addObject:[related valueForKey:@"name"]];
    else
        for (NSManagedObject *object in related)
            [names addObject:[object valueForKey:@"name"]];
    return [[names sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","];
}

// What a new context finds in the relationship.
static NSString *stored(NSManagedObject *object, NSString *key) {
    NSManagedObjectContext *reader = contextWith(NSErrorMergePolicyType);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:[[object entity] name]];
    for (NSManagedObject *found in [reader executeFetchRequest:request error:NULL])
        if ([[found objectID] isEqual:[object objectID]])
            return namesOf([found valueForKey:key]);
    return @"gone";
}

// An end that a context read before another one changed the edge shows no change of its own when the edge is changed
// from the other end. It is written all the same, from what the store has.
static void outdatedEnd(void) {
    NSArray *types = [NSArray arrayWithObjects:NSSQLiteStoreType, NSXMLStoreType, NSInMemoryStoreType, nil];
    NSMergePolicyType policies[] = {NSErrorMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType};
    for (int t = 0; t < 3; t++)
    for (int p = 0; p < 2; p++)
    for (int many = 0; many < 2; many++)
    for (int relink = 0; relink < 2; relink++) {
        @autoreleasepool {
            openStore([types objectAtIndex:t], t * 8 + p * 4 + many * 2 + relink);
            NSString *toFolders = many ? @"linked" : @"owner", *toNotes = many ? @"links" : @"items";
            NSManagedObjectContext *seed = contextWith(NSErrorMergePolicyType);
            NSManagedObject *a = insert(seed, @"Folder", @"a"), *b = insert(seed, @"Folder", @"b");
            NSManagedObject *n = insert(seed, @"Note", @"n"), *other = insert(seed, @"Note", @"o");
            if (relink)
                [[a mutableSetValueForKey:toNotes] addObject:n];
            CHECK([seed save:NULL]);

            NSManagedObjectContext *s = contextWith(policies[p]), *m = contextWith(NSErrorMergePolicyType);
            NSManagedObject *mine = seenBy(s, a);
            CHECK([[mine valueForKey:toNotes] count] == (NSUInteger)relink);
            NSMutableSet *theirs = [seenBy(m, a) mutableSetValueForKey:toNotes];
            if (relink)
                [theirs removeObject:seenBy(m, n)];
            else
                [theirs addObject:seenBy(m, n)];
            [theirs addObject:seenBy(m, other)];
            CHECK([m save:NULL]);

            // the note is loaded now; it is linked again, or moved on to b
            NSManagedObject *note = seenBy(s, n);
            NSManagedObject *target = relink ? mine : seenBy(s, b);
            if (many) {
                NSMutableSet *folders = [note mutableSetValueForKey:toFolders];
                if (!relink)
                    [folders removeObject:mine];
                [folders addObject:target];
            } else
                [note setValue:target forKey:toFolders];
            BOOL saved = [s save:NULL];
            NSString *inA = stored(a, toNotes), *inB = stored(b, toNotes), *inNote = stored(n, toFolders);
            printf("OPEN %s %s %s, policy %d: saved %d, a [%s] b [%s] note [%s] here a [%s]\n",
                   [[types objectAtIndex:t] UTF8String], many ? "many-to-many" : "one-to-many",
                   relink ? "linked again" : "moved on", (int)policies[p], saved, [inA UTF8String], [inB UTF8String],
                   [inNote UTF8String], [namesOf([mine valueForKey:toNotes]) UTF8String]);
            if (!onDarling())
                continue;
            CHECK(saved);
            CHECK([inA isEqual:relink ? @"n,o" : @"o"]);
            CHECK([inB isEqual:relink ? @"" : @"n"]);
            CHECK([inNote isEqual:relink ? @"a" : @"b"]);
            CHECK([namesOf([mine valueForKey:toNotes]) isEqual:inA]);
            CHECK([s save:NULL]);
        }
    }
}

// A child context that reads a relationship its parent has not read makes the parent read it: what the child saves is
// merged against that value, and not against what the parent finds later.
static void childReadsFirst(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            openStore(NSSQLiteStoreType, 100 + i);
            NSManagedObjectContext *seed = contextWith(NSErrorMergePolicyType);
            NSManagedObject *x = insert(seed, @"Folder", @"x"), *w = insert(seed, @"Folder", @"w");
            NSManagedObject *one = insert(seed, @"Note", @"1");
            [one setValue:x forKey:@"owner"];
            CHECK([seed save:NULL]);

            NSManagedObjectContext *parent = contextWith(types[i]), *m = contextWith(NSErrorMergePolicyType);
            NSManagedObjectContext *child = [[[NSManagedObjectContext alloc]
                    initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
            [child setParentContext:parent];
            seenBy(parent, x);
            NSManagedObject *mine = seenBy(child, x);
            CHECK([[mine valueForKey:@"items"] count] == 1);
            [seenBy(m, one) setValue:seenBy(m, w) forKey:@"owner"];
            CHECK([m save:NULL]);

            [[mine mutableSetValueForKey:@"items"] addObject:insert(child, @"Note", @"2")];
            CHECK([child save:NULL]);
            BOOL saved = [parent save:NULL];
            NSString *inX = stored(x, @"items"), *inW = stored(w, @"items");
            printf("OPEN child read first, policy %d: saved %d, x [%s] w [%s]\n", (int)types[i], saved, [inX UTF8String],
                   [inW UTF8String]);
            if (onDarling() && types[i] != NSRollbackMergePolicyType) {
                CHECK(saved);
                CHECK([inX isEqual:@"2"]);
                CHECK([inW isEqual:@"1"]);
            }
        }
    }
}

// One context saves on a queue of its own while another reads relationships for the first time and fetches.
static void savesWhileReading(void) {
    NSArray *types = [NSArray arrayWithObjects:NSSQLiteStoreType, NSXMLStoreType, NSInMemoryStoreType, nil];
    for (int t = 0; t < 3; t++) {
        @autoreleasepool {
            openStore([types objectAtIndex:t], 200 + t);
            NSManagedObjectContext *seed = contextWith(NSErrorMergePolicyType);
            NSManagedObject *a = insert(seed, @"Folder", @"a"), *b = insert(seed, @"Folder", @"b");
            NSMutableArray *ids = [NSMutableArray array];
            NSMutableArray *notes = [NSMutableArray array];
            for (int i = 0; i < 20; i++) {
                NSManagedObject *note = insert(seed, @"Note", @"n");
                [note setValue:a forKey:@"owner"];
                [notes addObject:note];
            }
            CHECK([seed save:NULL]);
            for (NSManagedObject *note in notes)
                [ids addObject:[note objectID]];
            NSManagedObjectID *first = [a objectID], *second = [b objectID];
            NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.7];
            NSManagedObjectContext *writer = [[[NSManagedObjectContext alloc]
                    initWithConcurrencyType:NSPrivateQueueConcurrencyType] autorelease];
            [writer setPersistentStoreCoordinator:coordinator];
            __block int saves = 0, failedSaves = 0;
            [writer performBlock:^{
                while ([until timeIntervalSinceNow] > 0) {
                    @autoreleasepool {
                        NSManagedObject *note = [writer objectWithID:[ids objectAtIndex:saves % 20]];
                        NSManagedObject *to = [writer objectWithID:(saves / 20) % 2 ? first : second];
                        [note setValue:to forKey:@"owner"];
                        [to setValue:[NSString stringWithFormat:@"%d", saves] forKey:@"name"];
                        if (![writer save:NULL])
                            failedSaves++;
                        saves++;
                    }
                }
            }];
            NSManagedObjectContext *reader = contextWith(NSErrorMergePolicyType);
            int reads = 0;
            while ([until timeIntervalSinceNow] > 0) {
                @autoreleasepool {
                    [reader reset];
                    for (NSManagedObjectID *noteID in ids)
                        CHECK([[[reader objectWithID:noteID] valueForKeyPath:@"owner.items"] count] <= 20);
                    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Note"];
                    CHECK([[reader executeFetchRequest:request error:NULL] count] == 20);
                    reads++;
                }
            }
            [writer performBlockAndWait:^{}];
            CHECK(saves > 0 && reads > 0 && failedSaves == 0);
            NSManagedObjectContext *check = contextWith(NSErrorMergePolicyType);
            NSUInteger members = [[[check objectWithID:first] valueForKey:@"items"] count]
                    + [[[check objectWithID:second] valueForKey:@"items"] count];
            CHECK(members == 20);
            for (NSManagedObjectID *noteID in ids) {
                NSManagedObject *note = [check objectWithID:noteID];
                CHECK([[note valueForKeyPath:@"owner.items"] containsObject:note]);
            }
            printf("OPEN %s: %d saves beside %d reads\n", [[types objectAtIndex:t] UTF8String], saves, reads);
        }
    }
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        void (*parts[])(void) = {outdatedEnd, childReadsFirst, savesWhileReading};
        for (size_t i = 0; i < sizeof(parts) / sizeof(*parts); i++) {
            @try {
                parts[i]();
            } @catch (NSException *exception) {
                printf("FAIL part %zu: raised %s, %s\n", i, [[exception name] UTF8String], [[exception reason] UTF8String]);
                failures++;
            }
        }
        puts(failures == 0 ? "PASS_COREDATA_SHARED_STORE" : "FAIL");
    }
    return failures != 0;
}
