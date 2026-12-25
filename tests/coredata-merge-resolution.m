// CFLAGS: -framework Foundation -framework CoreData -lsqlite3
// What a resolved merge conflict leaves behind, in the store and in the saving context.
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

// to lock the store's file from outside
extern int sqlite3_open(const char *path, void **database);
extern int sqlite3_exec(void *database, const char *sql, void *callback, void *context, char **message);
extern int sqlite3_close(void *database);

static int failures;
#define CHECK(condition) do { \
    if (!(condition)) { \
        printf("FAIL line %d: %s\n", __LINE__, #condition); \
        failures++; \
    } \
} while (0)

// macOS 26.7.3 leaves some of these to disagree; Darling keeps the two sides of a relationship consistent.
static BOOL onDarling(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"];
}

static NSString *text(id value) {
    return value ? [value description] : @"(nil)";
}

static NSPersistentStoreCoordinator *coordinator;
static NSURL *storeURL;

static NSAttributeDescription *string(NSString *name) {
    NSAttributeDescription *attribute = [[[NSAttributeDescription alloc] init] autorelease];
    [attribute setName:name];
    [attribute setAttributeType:NSStringAttributeType];
    [attribute setOptional:YES];
    return attribute;
}

static void openStore(int number) {
    NSEntityDescription *folder = [[[NSEntityDescription alloc] init] autorelease];
    [folder setName:@"Folder"];
    [folder setManagedObjectClassName:@"NSManagedObject"];
    NSEntityDescription *note = [[[NSEntityDescription alloc] init] autorelease];
    [note setName:@"Note"];
    [note setManagedObjectClassName:@"NSManagedObject"];
    NSRelationshipDescription *items = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *owner = [[[NSRelationshipDescription alloc] init] autorelease];
    [items setName:@"items"];
    [items setDestinationEntity:note];
    [items setInverseRelationship:owner];
    [items setDeleteRule:NSNullifyDeleteRule];
    [items setOptional:YES];
    [owner setName:@"owner"];
    [owner setDestinationEntity:folder];
    [owner setInverseRelationship:items];
    [owner setMaxCount:1];
    [owner setOptional:YES];
    NSRelationshipDescription *links = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *linked = [[[NSRelationshipDescription alloc] init] autorelease];
    [links setName:@"links"];
    [links setDestinationEntity:note];
    [links setInverseRelationship:linked];
    [links setDeleteRule:NSNullifyDeleteRule];
    [links setOptional:YES];
    [linked setName:@"linked"];
    [linked setDestinationEntity:folder];
    [linked setInverseRelationship:links];
    [linked setDeleteRule:NSNullifyDeleteRule];
    [linked setOptional:YES];
    NSRelationshipDescription *main = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *mainOf = [[[NSRelationshipDescription alloc] init] autorelease];
    [main setName:@"main"];
    [main setDestinationEntity:note];
    [main setInverseRelationship:mainOf];
    [main setMaxCount:1];
    [main setOptional:YES];
    [mainOf setName:@"mainOf"];
    [mainOf setDestinationEntity:folder];
    [mainOf setInverseRelationship:main];
    [mainOf setMaxCount:1];
    [mainOf setOptional:YES];
    [folder setProperties:[NSArray arrayWithObjects:string(@"name"), items, links, main, nil]];
    [note setProperties:[NSArray arrayWithObjects:string(@"name"), string(@"note"), owner, linked, mainOf, nil]];
    NSManagedObjectModel *model = [[[NSManagedObjectModel alloc] init] autorelease];
    [model setEntities:[NSArray arrayWithObjects:folder, note, nil]];
    storeURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"coredata-mr-%d-%d.sqlite", (int)getpid(), number]]];
    [[NSFileManager defaultManager] removeItemAtURL:storeURL error:NULL];
    coordinator = [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model] autorelease];
    CHECK([coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:storeURL options:nil error:NULL] != nil);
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

static NSManagedObject *seenBy(NSManagedObjectContext *context, NSManagedObject *object) {
    NSManagedObject *found = [context objectWithID:[object objectID]];
    [found valueForKey:@"name"];
    return found;
}

// The saving context's undo manager does not get what the other context changed.
static void undoAfterResolution(void) {
    openStore(1);
    NSManagedObjectContext *mine = contextWith(NSMergeByPropertyObjectTrumpMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
    NSManagedObject *made = insert(theirs, @"Note", @"name0");
    CHECK([theirs save:NULL]);
    NSManagedObject *note = seenBy(mine, made);
    [mine setUndoManager:[[[NSUndoManager alloc] init] autorelease]];
    [note setValue:@"mine" forKey:@"name"];
    [mine processPendingChanges];
    [made setValue:@"theirs" forKey:@"note"];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    [mine undo];
    [mine processPendingChanges];
    CHECK([[note valueForKey:@"name"] isEqual:@"name0"]);
    printf("OPEN after the undo: note %s\n", [text([note valueForKey:@"note"]) UTF8String]);
    if (onDarling())
        CHECK([[note valueForKey:@"note"] isEqual:@"theirs"]);
}

// A property of the object as a new context reads it, @"gone" without a row.
static id stored(NSManagedObject *object, NSString *key) {
    NSManagedObjectContext *reader = contextWith(NSErrorMergePolicyType);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:[[object entity] name]];
    for (NSManagedObject *found in [reader executeFetchRequest:request error:NULL])
        if ([[found objectID] isEqual:[object objectID]])
            return [found valueForKeyPath:key];
    return @"gone";
}

static NSUInteger storedCount(NSManagedObject *folder) {
    id items = stored(folder, @"items");
    return [items isKindOfClass:[NSSet class]] ? [items count] : 0;
}

static NSManagedObject *x, *z, *w, *child;

static void makeFamily(int number) {
    openStore(number);
    NSManagedObjectContext *context = contextWith(NSErrorMergePolicyType);
    x = insert(context, @"Folder", @"x");
    z = insert(context, @"Folder", @"z");
    w = insert(context, @"Folder", @"w");
    child = insert(context, @"Note", @"child");
    [child setValue:x forKey:@"owner"];
    CHECK([context save:NULL]);
}

// Both contexts move the child; both sides of the relationship agree afterwards, in the store and here.
static void movedOnBothSides(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    for (int i = 0; i < 4; i++) {
        makeFamily(10 + i);
        NSManagedObjectContext *mine = contextWith(types[i]), *theirs = contextWith(NSErrorMergePolicyType);
        NSManagedObject *myChild = seenBy(mine, child), *myZ = seenBy(mine, z);
        [myChild setValue:myZ forKey:@"owner"];
        [seenBy(theirs, child) setValue:seenBy(theirs, w) forKey:@"owner"];
        CHECK([theirs save:NULL]);
        CHECK([mine save:NULL]);
        BOOL kept = types[i] == NSMergeByPropertyObjectTrumpMergePolicyType || types[i] == NSOverwriteMergePolicyType;
        NSManagedObject *owner = kept ? z : w;
        CHECK([stored(child, @"owner.name") isEqual:[owner valueForKey:@"name"]]);
        CHECK([[myChild valueForKeyPath:@"owner.name"] isEqual:[owner valueForKey:@"name"]]);
        for (NSManagedObject *folder in [NSArray arrayWithObjects:x, z, w, nil]) {
            NSUInteger expected = folder == owner ? 1 : 0;
            NSUInteger inStore = storedCount(folder), here = [[seenBy(mine, folder) valueForKey:@"items"] count];
            printf("OPEN moved on both sides, policy %d, folder %s: stored %lu, here %lu\n", (int)types[i],
                   [[folder valueForKey:@"name"] UTF8String], (unsigned long)inStore, (unsigned long)here);
            if (onDarling())
                CHECK(inStore == expected && here == expected);
        }
        CHECK([mine save:NULL]);
    }
}

// A deletion meets a change: rollback gives the child its folder back, another policy takes it from a newer child.
static void deletedAgainstChange(void) {
    makeFamily(20);
    NSManagedObjectContext *mine = contextWith(NSRollbackMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
    NSManagedObject *myChild = seenBy(mine, child);
    [mine deleteObject:seenBy(mine, x)];
    [seenBy(theirs, x) setValue:@"renamed" forKey:@"name"];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    printf("OPEN deletion rolled back: child's folder stored %s, here %s\n", [text(stored(child, @"owner.name")) UTF8String],
           [text([myChild valueForKeyPath:@"owner.name"]) UTF8String]);
    if (onDarling()) {
        CHECK([stored(child, @"owner.name") isEqual:@"renamed"]);
        CHECK([[myChild valueForKeyPath:@"owner.name"] isEqual:@"renamed"]);
    }

    makeFamily(21);
    mine = contextWith(NSMergeByPropertyObjectTrumpMergePolicyType), theirs = contextWith(NSErrorMergePolicyType);
    [mine deleteObject:seenBy(mine, x)];
    NSManagedObject *second = insert(theirs, @"Note", @"second");
    [second setValue:seenBy(theirs, x) forKey:@"owner"];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    CHECK([stored(x, @"name") isEqual:@"gone"]);
    CHECK(stored(second, @"owner") == nil);
}

// The overwrite policy writes the child's values back, but not its folder, which was deleted elsewhere.
static void referenceToDeleted(void) {
    makeFamily(30);
    NSManagedObjectContext *mine = contextWith(NSOverwriteMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
    NSManagedObject *myChild = seenBy(mine, child);
    [myChild setValue:@"renamed" forKey:@"name"];
    [theirs deleteObject:seenBy(theirs, x)];
    CHECK([theirs save:NULL]);
    CHECK([mine save:NULL]);
    CHECK([stored(child, @"name") isEqual:@"renamed"]);
    printf("OPEN folder deleted elsewhere: child's folder stored %s, here %s\n", stored(child, @"owner") ? "kept" : "none",
           [myChild valueForKey:@"owner"] ? "kept" : "none");
    if (onDarling()) {
        CHECK(stored(child, @"owner") == nil);
        CHECK([myChild valueForKey:@"owner"] == nil);
    }
    [myChild setValue:@"again" forKey:@"name"];
    CHECK([mine save:NULL]);
}

// Folders x, z, w and notes 1, 2, 3; a note not made yet is nil.
static NSManagedObject *folders[3], *notes[3];

static NSString *namesIn(NSManagedObjectContext *context, id related) {
    NSMutableArray *names = [NSMutableArray array];
    if ([related isKindOfClass:[NSManagedObject class]])
        [names addObject:text([related valueForKey:@"name"])];
    else
        for (NSManagedObject *object in related)
            [names addObject:text([object valueForKey:@"name"])];
    return [[names sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","];
}

// The relationship of a kind, from a folder or from a note.
enum { OneToMany, ManyToMany, OneToOne };
static const char *kinds[] = {"one-to-many", "many-to-many", "one-to-one"};

static NSString *keyOf(int kind, BOOL folder) {
    NSString *keys[3][2] = {{@"owner", @"items"}, {@"linked", @"links"}, {@"mainOf", @"main"}};
    return keys[kind][folder];
}

// Both sides of the relationship as a context has them, of the objects the store has.
static NSString *state(NSManagedObjectContext *context, int kind, NSSet *present) {
    NSMutableString *result = [NSMutableString string];
    for (int i = 0; i < 6; i++) {
        NSManagedObject *object = i < 3 ? folders[i] : notes[i - 3];
        if (object == nil || ![present containsObject:[object objectID]])
            continue;
        NSManagedObject *here = [context objectWithID:[object objectID]];
        NSString *key = keyOf(kind, i < 3);
        [result appendFormat:@"%@:%@ ", [here valueForKey:@"name"], namesIn(context, [here valueForKey:key])];
    }
    return result;
}

// macOS 26.7.3 differs in what the contexts hold, so those are compared on Darling only. With macStore the store is
// compared there too, except under rollback, where it drops this context's own many-to-many change. No expected: print.
static void checkSides(const char *label, int kind, int policy, NSManagedObjectContext *s, NSManagedObjectContext *m,
                       NSString *expected, BOOL macStore) {
    NSPersistentStoreCoordinator *again = [[[NSPersistentStoreCoordinator alloc]
            initWithManagedObjectModel:[coordinator managedObjectModel]] autorelease];
    CHECK([again addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:storeURL options:nil error:NULL] != nil);
    NSManagedObjectContext *reader = [[[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType] autorelease];
    [reader setPersistentStoreCoordinator:again];
    NSMutableSet *present = [NSMutableSet set];
    NSMutableArray *found = [NSMutableArray array];
    for (NSString *entity in [NSArray arrayWithObjects:@"Folder", @"Note", nil])
        [found addObjectsFromArray:[reader executeFetchRequest:[NSFetchRequest fetchRequestWithEntityName:entity] error:NULL]];
    // the objects of this run by name, as the new coordinator's IDs are not equal to the old ones
    NSMutableDictionary *byURI = [NSMutableDictionary dictionary];
    for (NSManagedObject *object in found)
        [byURI setObject:object forKey:[[object objectID] URIRepresentation]];
    NSMutableString *inStore = [NSMutableString string];
    for (int i = 0; i < 6; i++) {
        NSManagedObject *object = i < 3 ? folders[i] : notes[i - 3];
        NSManagedObject *there = object ? [byURI objectForKey:[[object objectID] URIRepresentation]] : nil;
        if (there == nil)
            continue;
        [present addObject:[object objectID]];
        NSString *key = keyOf(kind, i < 3);
        [inStore appendFormat:@"%@:%@ ", [there valueForKey:@"name"], namesIn(reader, [there valueForKey:key])];
    }
    NSString *here = state(s, kind, present), *merged = state(m, kind, present);
    printf("OPEN %s, %s, policy %d: store [%s] here [%s] other [%s]\n", label, kinds[kind], policy,
           [inStore UTF8String], [here UTF8String], [merged UTF8String]);
    if (expected == nil)
        return;
    BOOL storeToo = onDarling() || (macStore && !(kind == ManyToMany && policy == NSRollbackMergePolicyType));
    if ((storeToo && ![inStore isEqual:expected]) || (onDarling() && (![here isEqual:expected] || ![merged isEqual:expected]))) {
        printf("FAIL %s, %s, policy %d: expected [%s]\n", label, kinds[kind], policy, [expected UTF8String]);
        failures++;
    }
}

static void add(NSManagedObject *folder, NSManagedObject *note, BOOL many) {
    [[folder mutableSetValueForKey:many ? @"links" : @"items"] addObject:note];
}

static void take(NSManagedObject *folder, NSManagedObject *note, BOOL many) {
    [[folder mutableSetValueForKey:many ? @"links" : @"items"] removeObject:note];
}

// Changes lost in a merge would show on macOS as well, so these run on both.
static void toManyMemberByMember(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    const char *labels[] = {"both add", "moved away there", "both remove", "both move", "deleted there", "deleted here"};
    for (int sequence = 0; sequence < 6; sequence++)
    for (int many = 0; many < 2; many++)
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            openStore(100 + sequence * 8 + many * 4 + i);
            NSManagedObjectContext *seed = contextWith(NSErrorMergePolicyType);
            NSString *names[] = {@"x", @"z", @"w"};
            for (int f = 0; f < 3; f++)
                folders[f] = insert(seed, @"Folder", names[f]);
            notes[0] = insert(seed, @"Note", @"1");
            notes[1] = sequence == 2 ? insert(seed, @"Note", @"2") : nil;
            notes[2] = nil;
            add(folders[0], notes[0], many);
            if (notes[1])
                add(folders[0], notes[1], many);
            CHECK([seed save:NULL]);
            NSManagedObjectContext *s = contextWith(types[i]), *m = contextWith(NSErrorMergePolicyType);
            // both contexts have read everything before either changes it
            NSManagedObject *mine[6], *theirs[6];
            for (int o = 0; o < 6; o++) {
                NSManagedObject *object = o < 3 ? folders[o] : notes[o - 3];
                mine[o] = object ? seenBy(s, object) : nil;
                theirs[o] = object ? seenBy(m, object) : nil;
                if (object) {
                    NSString *key = o < 3 ? (many ? @"links" : @"items") : (many ? @"linked" : @"owner");
                    namesIn(s, [mine[o] valueForKey:key]);
                    namesIn(m, [theirs[o] valueForKey:key]);
                }
            }
            NSString *expected = nil;
            BOOL objectWins = types[i] == NSMergeByPropertyObjectTrumpMergePolicyType || types[i] == NSOverwriteMergePolicyType;
            switch (sequence) {
            case 0:
                add(theirs[0], notes[2] = insert(m, @"Note", @"3"), many);
                add(mine[0], notes[1] = insert(s, @"Note", @"2"), many);
                expected = @"x:1,2,3 z: w: 1:x 2:x 3:x ";
                break;
            case 1:
                take(theirs[0], theirs[3], many);
                add(theirs[2], theirs[3], many);
                [mine[0] setValue:@"X" forKey:@"name"];
                break;
            case 2:
                take(theirs[0], theirs[3], many);
                take(mine[0], mine[4], many);
                expected = @"x: z: w: 1: 2: ";
                break;
            case 3:
                take(theirs[0], theirs[3], many);
                add(theirs[2], theirs[3], many);
                take(mine[0], mine[3], many);
                add(mine[1], mine[3], many);
                expected = many ? @"x: z:1 w:1 1:w,z " : objectWins ? @"x: z:1 w: 1:z " : @"x: z: w:1 1:w ";
                break;
            case 4:
                [m deleteObject:theirs[3]];
                add(mine[0], notes[1] = insert(s, @"Note", @"2"), many);
                expected = @"x:2 z: w: 2:x ";
                break;
            case 5:
                add(theirs[0], notes[2] = insert(m, @"Note", @"3"), many);
                [s deleteObject:mine[3]];
                expected = @"x:3 z: w: 3:x ";
                break;
            }
            CHECK([m save:NULL]);
            id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSManagedObjectContextDidSaveNotification
                    object:s queue:nil usingBlock:^(NSNotification *note) { [m mergeChangesFromContextDidSaveNotification:note]; }];
            NSError *error = nil;
            CHECK([s save:&error]);
            [[NSNotificationCenter defaultCenter] removeObserver:observer];
            if (sequence == 1) {
                // x has the name of whichever side the policy keeps
                NSString *x = [seenBy(s, folders[0]) valueForKey:@"name"];
                expected = [NSString stringWithFormat:@"%@: z: w:1 1:w ", x];
            }
            checkSides(labels[sequence], many, (int)types[i], s, m, expected, YES);
            CHECK([s save:NULL]);
        }
    }
}

static void relate(NSManagedObject *folder, NSManagedObject *note, int kind, BOOL related) {
    if (kind == OneToOne)
        [folder setValue:related ? note : nil forKey:@"main"];
    else if (related)
        add(folder, note, kind == ManyToMany);
    else
        take(folder, note, kind == ManyToMany);
}

static NSManagedObjectContext *seedContext, *sContext, *mContext;
static NSManagedObject *mine[6], *theirs[6];

// Folders x, z, w and notes 1, 2, not related yet; the two contexts have read nothing.
static void openPair(int number, int policy) {
    openStore(number);
    seedContext = contextWith(NSErrorMergePolicyType);
    NSString *names[] = {@"x", @"z", @"w"};
    for (int i = 0; i < 3; i++) {
        folders[i] = insert(seedContext, @"Folder", names[i]);
        notes[i] = i < 2 ? insert(seedContext, @"Note", i ? @"2" : @"1") : nil;
    }
    sContext = contextWith(policy);
    mContext = contextWith(NSErrorMergePolicyType);
}

static void readObject(NSManagedObjectContext *context, NSManagedObject **seen, int index, int kind) {
    seen[index] = seenBy(context, index < 3 ? folders[index] : notes[index - 3]);
    namesIn(context, [seen[index] valueForKey:keyOf(kind, index < 3)]);
}

// The same from the note's end.
static void relateFromNote(NSManagedObject *folder, NSManagedObject *note, int kind, BOOL related) {
    if (kind != ManyToMany)
        [note setValue:related ? folder : nil forKey:keyOf(kind, NO)];
    else if (related)
        [[note mutableSetValueForKey:@"linked"] addObject:folder];
    else
        [[note mutableSetValueForKey:@"linked"] removeObject:folder];
}

// x in expected stands for the folder's name, which is that of whichever side the policy keeps.
static void saveAndCheck(const char *label, int kind, int policy, NSString *expected, BOOL macStore) {
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSManagedObjectContextDidSaveNotification
            object:sContext queue:nil usingBlock:^(NSNotification *note) { [mContext mergeChangesFromContextDidSaveNotification:note]; }];
    CHECK([sContext save:NULL]);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    checkSides(label, kind, policy, sContext, mContext,
               [expected stringByReplacingOccurrencesOfString:@"x" withString:stored(folders[0], @"name")], macStore);
}

// One end of x-1 is read before the other context links or unlinks them, the other end after, and this context changes
// them back at that end. The note, the folder or both are in conflict.
static void endsOfDifferentAge(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    for (int kind = 0; kind < 3; kind++)
    for (int adds = 0; adds < 2; adds++)
    for (int staleFolder = 0; staleFolder < 2; staleFolder++)
    for (int conflicting = 1; conflicting < 4; conflicting++)
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            openPair(1000 + kind * 100 + adds * 48 + staleFolder * 24 + conflicting * 4 + i, types[i]);
            if (adds)
                relate(folders[0], notes[0], kind, YES);
            CHECK([seedContext save:NULL]);
            int stale = staleFolder ? 0 : 3, fresh = 3 - stale;
            for (int o = 0; o < 6; o++)
                if (o != 5)
                    readObject(mContext, theirs, o, kind);
            readObject(sContext, mine, stale, kind);
            relate(theirs[0], theirs[3], kind, !adds);
            CHECK([mContext save:NULL]);
            readObject(sContext, mine, fresh, kind);
            // bit 0 puts the note in conflict, bit 1 the folder
            for (int end = 0; end < 2; end++)
                if (conflicting & (1 << end))
                    [theirs[end ? 0 : 3] setValue:@"theirs" forKey:end ? @"name" : @"note"];
            CHECK([mContext save:NULL]);
            if (staleFolder)
                relateFromNote(mine[0], mine[3], kind, adds);
            else
                relate(mine[0], mine[3], kind, adds);
            if (conflicting & 1)
                [mine[3] setValue:@"mine" forKey:@"note"];
            if (conflicting & 2)
                [mine[0] setValue:@"X" forKey:@"name"];
            NSString *label = [NSString stringWithFormat:@"%s, stale %s, conflicts %d", adds ? "added back" : "removed again",
                    staleFolder ? "folder" : "note", conflicting];
            // the other end already listed what is added back
            BOOL linked = adds && (types[i] == NSOverwriteMergePolicyType
                                   || (kind == ManyToMany && types[i] != NSRollbackMergePolicyType));
            saveAndCheck([label UTF8String], kind, (int)types[i], linked ? @"x:1 z: w: 1:x 2: " : @"x: z: w: 1: 2: ", NO);
        }
    }
}

// a one-to-one relationship x-1 moved to x-2 by the other context, by this one, or to x-2 and z-1 by both
static void oneToOneMoved(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    const char *labels[] = {"moved there", "moved here", "moved on both"};
    for (int mover = 0; mover < 3; mover++)
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            openPair(2000 + mover * 4 + i, types[i]);
            relate(folders[0], notes[0], OneToOne, YES);
            CHECK([seedContext save:NULL]);
            for (int o = 0; o < 5; o++) {
                readObject(sContext, mine, o, OneToOne);
                readObject(mContext, theirs, o, OneToOne);
            }
            BOOL objectWins = types[i] == NSMergeByPropertyObjectTrumpMergePolicyType || types[i] == NSOverwriteMergePolicyType;
            NSString *expected;
            if (mover == 0) {
                relate(theirs[0], theirs[4], OneToOne, YES);
                [mine[3] setValue:@"mine" forKey:@"note"];
                [mine[4] setValue:@"mine" forKey:@"note"];
                expected = @"x:2 z: w: 1: 2:x ";
            } else if (mover == 1) {
                relate(mine[0], mine[4], OneToOne, YES);
                [theirs[0] setValue:@"theirs" forKey:@"name"];
                [theirs[3] setValue:@"theirs" forKey:@"note"];
                expected = @"x:2 z: w: 1: 2:x ";
            } else {
                relate(theirs[0], theirs[4], OneToOne, YES);
                relate(mine[1], mine[3], OneToOne, YES);
                expected = objectWins ? @"x: z:1 w: 1:z 2: " : @"x:2 z: w: 1: 2:x ";
            }
            CHECK([mContext save:NULL]);
            saveAndCheck(labels[mover], OneToOne, (int)types[i], expected, NO);
            CHECK([sContext save:NULL]);
        }
    }
}

// The merge reloads w, which the other context gave notes 1 and 2: note 2 and its folder z are reloaded with it, so
// that taking note 2 out of w here reaches both ends.
static void reloadedEndsAgree(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    for (int kind = 0; kind < 2; kind++)
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            openPair(3000 + kind * 4 + i, types[i]);
            relate(folders[0], notes[0], kind, YES);
            relate(folders[1], notes[1], kind, YES);
            CHECK([seedContext save:NULL]);
            for (int o = 0; o < 5; o++) {
                readObject(sContext, mine, o, kind);
                readObject(mContext, theirs, o, kind);
            }
            for (int note = 3; note < 5; note++) {
                relate(theirs[note - 3], theirs[note], kind, NO);
                relate(theirs[2], theirs[note], kind, YES);
            }
            [theirs[0] setValue:@"theirs" forKey:@"name"];
            CHECK([mContext save:NULL]);
            [mine[0] setValue:@"X" forKey:@"name"];
            saveAndCheck("reloaded", kind, (int)types[i], @"x: z: w:1,2 1:w 2:w ", YES);
            relate(mine[2], mine[4], kind, NO);
            saveAndCheck("removed after the reload", kind, (int)types[i], @"x: z: w:1 1:w 2: ", NO);
        }
    }
}

// The second is checked against what macOS stores; the others are printed only, to compare with it.
static void openSequences(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSMergeByPropertyObjectTrumpMergePolicyType,
                                 NSOverwriteMergePolicyType, NSRollbackMergePolicyType};
    const char *labels[] = {"no conflict, stale note", "added at a stale folder, then moved", "removed, then deletion"};
    for (int sequence = 0; sequence < 3; sequence++)
    for (int kind = 0; kind < 2; kind++)
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            openPair(20000 + sequence * 8 + kind * 4 + i, types[i]);
            if (sequence != 1)
                relate(folders[0], notes[0], kind, YES);
            if (sequence == 2)
                relate(folders[0], notes[1], kind, YES);
            CHECK([seedContext save:NULL]);
            for (int o = 0; o < 5; o++)
                readObject(mContext, theirs, o, kind);
            if (sequence == 0) {
                readObject(sContext, mine, 3, kind);
                relate(theirs[0], theirs[3], kind, NO);
                CHECK([mContext save:NULL]);
                readObject(sContext, mine, 0, kind);
                relate(mine[0], mine[3], kind, YES);
            } else if (sequence == 1) {
                readObject(sContext, mine, 0, kind);
                relate(theirs[0], theirs[3], kind, YES);
                CHECK([mContext save:NULL]);
                readObject(sContext, mine, 2, kind);
                readObject(sContext, mine, 3, kind);
                relate(theirs[0], theirs[3], kind, NO);
                relate(theirs[2], theirs[3], kind, YES);
                CHECK([mContext save:NULL]);
                relate(mine[0], mine[3], kind, YES);
            } else {
                for (int o = 0; o < 5; o++)
                    readObject(sContext, mine, o, kind);
                relate(mine[0], mine[3], kind, NO);
                [sContext processPendingChanges];
                [sContext deleteObject:mine[0]];
                [theirs[0] setValue:@"theirs" forKey:@"name"];
                CHECK([mContext save:NULL]);
            }
            id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSManagedObjectContextDidSaveNotification
                    object:sContext queue:nil usingBlock:^(NSNotification *note) { [mContext mergeChangesFromContextDidSaveNotification:note]; }];
            BOOL saved = [sContext save:NULL];
            [[NSNotificationCenter defaultCenter] removeObserver:observer];
            printf("OPEN %s, %s, policy %d: saved %d\n", labels[sequence], kinds[kind], (int)types[i], saved);
            NSString *expected = nil;
            if (sequence == 1) {
                BOOL linked = types[i] == NSOverwriteMergePolicyType
                        || (kind == ManyToMany && types[i] != NSRollbackMergePolicyType);
                expected = !linked ? @"x: z: w:1 1:w 2: " : kind == ManyToMany ? @"x:1 z: w:1 1:w,x 2: " : @"x:1 z: w: 1:x 2: ";
                CHECK(saved);
            }
            checkSides(labels[sequence], kind, (int)types[i], sContext, mContext, expected, YES);
        }
    }
}

// Time to settle a rename conflict of a folder with that many notes.
static double renameConflict(int count, NSMergePolicyType type) {
    openStore(4000 + count + (int)type);
    NSManagedObjectContext *seed = contextWith(NSErrorMergePolicyType);
    NSManagedObject *folder = insert(seed, @"Folder", @"x");
    // set once: each single addition would copy the set
    NSMutableSet *members = [NSMutableSet set];
    for (int i = 0; i < count; i++)
        [members addObject:insert(seed, @"Note", @"n")];
    [folder setValue:members forKey:@"items"];
    CHECK([seed save:NULL]);
    NSManagedObjectContext *s = contextWith(type), *m = contextWith(NSErrorMergePolicyType);
    NSManagedObject *here = seenBy(s, folder);
    CHECK([[here valueForKey:@"items"] count] == (NSUInteger)count);
    [seenBy(m, folder) setValue:@"theirs" forKey:@"name"];
    CHECK([m save:NULL]);
    [here setValue:@"mine" forKey:@"name"];
    NSDate *start = [NSDate date];
    CHECK([s save:NULL]);
    double seconds = -[start timeIntervalSinceNow];
    CHECK(storedCount(folder) == (NSUInteger)count);
    printf("OPEN rename conflict, policy %d, %d members: %.3f s\n", (int)type, count, seconds);
    return seconds;
}

static void manyMembers(void) {
    NSMergePolicyType types[] = {NSMergeByPropertyStoreTrumpMergePolicyType, NSRollbackMergePolicyType};
    for (int i = 0; i < 2; i++) {
        double few, many;
        @autoreleasepool {
            few = renameConflict(1000, types[i]);
        }
        @autoreleasepool {
            many = renameConflict(10000, types[i]);
        }
        // ten times the members: a quadratic merge takes a hundred times as long
        if (onDarling())
            CHECK(many < 40 * few + 1);
    }
}

// A store that cannot be read is no deleted row: the save fails and the change stays. Darling only.
static void unreadableStore(void) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"])
        return;
    makeFamily(40);
    NSManagedObjectContext *mine = contextWith(NSMergeByPropertyStoreTrumpMergePolicyType);
    NSManagedObject *myChild = seenBy(mine, child);
    [myChild setValue:@"renamed" forKey:@"name"];
    void *other = NULL;
    CHECK(sqlite3_open([[storeURL path] fileSystemRepresentation], &other) == 0);
    CHECK(sqlite3_exec(other, "BEGIN EXCLUSIVE", NULL, NULL, NULL) == 0);
    NSError *error = nil;
    CHECK(![mine save:&error]);
    CHECK([error code] == NSPersistentStoreSaveError);
    CHECK(sqlite3_exec(other, "COMMIT", NULL, NULL, NULL) == 0);
    sqlite3_close(other);
    CHECK([mine hasChanges] && [[myChild valueForKey:@"name"] isEqual:@"renamed"]);
    CHECK([mine save:NULL]);
    CHECK([stored(child, @"name") isEqual:@"renamed"]);
}

// Another save of the row lands after the policy resolved and before the resolving save writes.
static NSManagedObject *lateChild;
static int lateWrites, resolutions;

@interface LateWriter : NSMergePolicy
@end
@implementation LateWriter
- (BOOL) resolveConflicts:(NSArray *)list error:(NSError **)error {
    BOOL resolved = [super resolveConflicts:list error:error];
    resolutions++;
    if (lateWrites > 0) {
        lateWrites--;
        [lateChild setValue:[NSString stringWithFormat:@"late%d", resolutions] forKey:@"note"];
        CHECK([[lateChild managedObjectContext] save:NULL]);
    }
    return resolved;
}
@end

// Resolved again, and refused only when the row keeps changing. Darling only: the other save runs inside the policy.
static void writtenWhileResolving(void) {
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/Volumes/SystemRoot"])
        return;
    int writes[] = {1, 100};
    for (int i = 0; i < 2; i++) {
        makeFamily(50 + i);
        NSManagedObjectContext *mine = contextWith(NSErrorMergePolicyType), *theirs = contextWith(NSErrorMergePolicyType);
        [mine setMergePolicy:[[[LateWriter alloc] initWithMergeType:NSMergeByPropertyObjectTrumpMergePolicyType] autorelease]];
        NSManagedObject *myChild = seenBy(mine, child);
        lateChild = seenBy(theirs, child);
        [myChild setValue:@"mine" forKey:@"name"];
        [lateChild setValue:@"first" forKey:@"note"];
        CHECK([theirs save:NULL]);
        lateWrites = writes[i];
        resolutions = 0;
        NSError *error = nil;
        BOOL saved = [mine save:&error];
        if (writes[i] == 1) {
            CHECK(saved && resolutions == 2);
            CHECK([stored(child, @"name") isEqual:@"mine"]);
            CHECK([stored(child, @"note") isEqual:@"late1"]);
        } else {
            CHECK(!saved && [error code] == NSManagedObjectMergeError && resolutions == 3);
            CHECK([stored(child, @"name") isEqual:@"child"]);
            CHECK([mine hasChanges]);
        }
    }
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        void (*parts[])(void) = {undoAfterResolution, movedOnBothSides, deletedAgainstChange, referenceToDeleted, toManyMemberByMember,
                                 endsOfDifferentAge, oneToOneMoved, reloadedEndsAgree, openSequences, manyMembers, unreadableStore,
                                 writtenWhileResolving};
        for (size_t i = 0; i < sizeof(parts) / sizeof(*parts); i++) {
            @try {
                parts[i]();
            } @catch (NSException *exception) {
                printf("FAIL part %zu: raised %s, %s\n", i, [[exception name] UTF8String], [[exception reason] UTF8String]);
                failures++;
            }
        }
        puts(failures == 0 ? "PASS_COREDATA_MERGE_RESOLUTION" : "FAIL");
    }
    return failures != 0;
}
