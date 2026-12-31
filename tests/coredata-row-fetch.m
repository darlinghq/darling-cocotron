// CFLAGS: -framework CoreData -framework Foundation
// A SQLite store fetches on the values of its rows, a child context on managed objects. Over random data and random
// predicates, sorts, offsets and limits both give the same results, also with unsaved changes.
#import <CoreData/CoreData.h>
#import <stdio.h>
#import <stdlib.h>
#import <unistd.h>

static int failures;
#define CHECK(condition, ...) \
    do { \
        if (!(condition)) { \
            failures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf("%s\n", [[NSString stringWithFormat:__VA_ARGS__] UTF8String]); \
        } \
    } while (0)

static int raised;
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

static void relate(NSEntityDescription *from, NSString *name, BOOL toMany, NSEntityDescription *to, NSString *inverse,
                   BOOL inverseToMany, NSMutableArray *fromProperties, NSMutableArray *toProperties) {
    NSRelationshipDescription *r = [[[NSRelationshipDescription alloc] init] autorelease];
    NSRelationshipDescription *v = [[[NSRelationshipDescription alloc] init] autorelease];
    [r setName:name];
    [v setName:inverse];
    [r setDestinationEntity:to];
    [v setDestinationEntity:from];
    [r setMaxCount:toMany ? 0 : 1];
    [v setMaxCount:inverseToMany ? 0 : 1];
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
    NSEntityDescription *special = [[[NSEntityDescription alloc] init] autorelease];
    NSEntityDescription *box = [[[NSEntityDescription alloc] init] autorelease];
    [item setName:@"Item"];
    [special setName:@"Special"];
    [box setName:@"Box"];
    for (NSEntityDescription *e in [NSArray arrayWithObjects:item, special, box, nil])
        [e setManagedObjectClassName:@"NSManagedObject"];

    NSMutableArray *ip = [NSMutableArray arrayWithObjects:attribute(@"num", NSInteger64AttributeType),
            attribute(@"flags", NSInteger32AttributeType), attribute(@"name", NSStringAttributeType),
            attribute(@"score", NSDoubleAttributeType), attribute(@"when", NSDateAttributeType),
            attribute(@"on", NSBooleanAttributeType), nil];
    NSMutableArray *bp = [NSMutableArray arrayWithObjects:attribute(@"title", NSStringAttributeType),
            attribute(@"weight", NSInteger32AttributeType), nil];
    relate(item, @"box", NO, box, @"items", YES, ip, bp);
    relate(item, @"tags", YES, box, @"tagged", YES, ip, bp);
    [item setProperties:ip];
    [box setProperties:bp];
    [special setProperties:[NSArray arrayWithObject:attribute(@"extra", NSStringAttributeType)]];
    [item setSubentities:[NSArray arrayWithObject:special]];

    NSManagedObjectModel *m = [[[NSManagedObjectModel alloc] init] autorelease];
    [m setEntities:[NSArray arrayWithObjects:item, special, box, nil]];
    return m;
}

static NSArray *words(void) {
    return [NSArray arrayWithObjects:@"apple", @"Apple", @"apricot", @"banana", @"Bänana", @"cherry", @"", @"a*c", nil];
}
static id word(void) {
    return [words() objectAtIndex:rnd([words() count])];
}
static id maybe(id value) {
    return rnd(8) == 0 ? nil : value;
}

static void fill(NSManagedObject *item, long num, NSArray *boxes) {
    [item setValue:[NSNumber numberWithLong:num] forKey:@"num"];
    [item setValue:maybe([NSNumber numberWithInt:rnd(64)]) forKey:@"flags"];
    [item setValue:maybe(word()) forKey:@"name"];
    [item setValue:maybe([NSNumber numberWithDouble:(int)rnd(40) / 4.0 - 3]) forKey:@"score"];
    [item setValue:maybe([NSDate dateWithTimeIntervalSinceReferenceDate:1000.0 * rnd(30)]) forKey:@"when"];
    [item setValue:maybe([NSNumber numberWithBool:rnd(2)]) forKey:@"on"];
    [item setValue:maybe([boxes objectAtIndex:rnd([boxes count])]) forKey:@"box"];
    NSMutableSet *tags = [NSMutableSet set];
    for (unsigned i = rnd(4); i > 0; i--)
        [tags addObject:[boxes objectAtIndex:rnd([boxes count])]];
    [item setValue:tags forKey:@"tags"];
    if ([[[item entity] name] isEqual:@"Special"])
        [item setValue:maybe(word()) forKey:@"extra"];
}

static NSArray *all(NSManagedObjectContext *context, NSString *entity, NSString *key) {
    NSFetchRequest *r = [NSFetchRequest fetchRequestWithEntityName:entity];
    [r setSortDescriptors:[NSArray arrayWithObject:[NSSortDescriptor sortDescriptorWithKey:key ascending:YES]]];
    return [context executeFetchRequest:r error:NULL];
}

// Constants that are objects or IDs are taken from the context that fetches: given by their place among the boxes or
// items.
static NSPredicate *leaf(NSManagedObjectContext *context, unsigned kind, unsigned a, unsigned b) {
    NSNumber *n = [NSNumber numberWithUnsignedInt:a % 40], *m = [NSNumber numberWithUnsignedInt:a % 40 + b % 20];
    NSString *w = [words() objectAtIndex:a % [words() count]];
    NSString *prefix = [w length] > 2 ? [w substringToIndex:2] : @"a";
    NSArray *boxes = all(context, @"Box", @"title");
    NSManagedObject *box = [boxes objectAtIndex:a % [boxes count]], *box2 = [boxes objectAtIndex:b % [boxes count]];
    NSString *ops[] = {@"==", @"!=", @"<", @"<=", @">", @">="};
    NSString *op = ops[b % 6];

#define P(...) [NSPredicate predicateWithFormat:__VA_ARGS__]
#define PS(format, ...) P([NSString stringWithFormat:format, op], __VA_ARGS__)
    switch (kind) {
    case 0: return PS(@"num %@ %%@", n);
    case 1: return PS(@"flags %@ %%@", n);
    case 2: return PS(@"score %@ %%@", [NSNumber numberWithDouble:(a % 20) / 4.0]);
    case 3: return PS(@"name %@ %%@", w);
    case 4: return PS(@"when %@ %%@", [NSDate dateWithTimeIntervalSinceReferenceDate:1000.0 * (a % 30)]);
    case 5: return P(@"name == nil");
    case 6: return P(@"on == YES");
    case 7: return P(@"num BETWEEN %@", [NSArray arrayWithObjects:n, m, nil]);
    case 8: return P(@"flags IN %@", [NSArray arrayWithObjects:n, m, [NSNumber numberWithInt:b % 64], nil]);
    case 9: return P(@"(%@ & flags) == 0", n);
    case 10: return P(@"(flags | %@) > %@", n, m);
    case 11: return P(@"num + num - 1 > %@", m);
    case 12: return P(@"name BEGINSWITH[cd] %@", prefix);
    case 13: return P(@"name CONTAINS %@", prefix);
    case 14: return P(@"name LIKE[c] %@", [prefix stringByAppendingString:@"*"]);
    case 15: return P(@"name MATCHES %@", @".*an.*");
    case 16: return P(@"name ENDSWITH[d] %@", @"ana");
    case 17: return P(@"box == %@", box);
    case 18: return P(@"box != %@", [box objectID]);
    case 19: return P(@"box IN %@", [NSArray arrayWithObjects:box, box2, nil]);
    case 20: return P(@"box == nil");
    case 21: return PS(@"box.weight %@ %%@", n);
    case 22: return P(@"box.title BEGINSWITH %@", @"box 1");
    case 23: return P(@"%@ IN tags", box);
    case 24: return P(@"tags CONTAINS %@", [box objectID]);
    case 25: return P(@"ANY tags.weight > %@", n);
    case 26: return P(@"ALL tags.weight > %@", n);
    case 27: return P(@"NONE tags.weight > %@", n);
    case 28: return P(@"tags.@count == %@", [NSNumber numberWithInt:a % 4]);
    case 29: return P(@"box.items.@count > %@", [NSNumber numberWithInt:a % 8]);
    case 30: return P(@"SUBQUERY(tags, $t, $t.weight > %@ AND $t.title != nil).@count > 0", n);
    case 31: return P(@"ANY tags.items.num == %@", n);
    case 32: return P(@"tags.@sum.weight > %@", n);
    case 33: return P(@"name.length > %@", [NSNumber numberWithInt:a % 6]);
    case 34: {
        NSArray *items = all(context, @"Item", @"num");
        return P(@"SELF IN %@", [NSArray arrayWithObjects:[items objectAtIndex:a % [items count]],
                                     [[items objectAtIndex:b % [items count]] objectID], nil]);
    }
    case 35: {
        NSArray *items = all(context, @"Item", @"num");
        return P(@"objectID IN %@", [NSArray arrayWithObject:[[items objectAtIndex:a % [items count]] objectID]]);
    }
    case 36: return P(@"box IN {%@, %@}", box, box2);
    case 37: return P(@"TRUEPREDICATE");
    case 38: return P(@"name !=[cd] %@", w);
    case 39: return P(@"box.title CONTAINS[c] %@", @"OX 0");
    case 40: return P(@"name ==[c] %@", w);
    default: return P(@"box.title == %@", [box valueForKey:@"title"]);
    }
#undef P
#undef PS
}
enum { kinds = 42 };

static NSPredicate *predicate(NSManagedObjectContext *context, int depth) {
    if (depth < 2 && rnd(3) == 0) {
        unsigned type = rnd(3);
        if (type == 0)
            return [NSCompoundPredicate notPredicateWithSubpredicate:predicate(context, depth + 1)];
        NSArray *subs = [NSArray arrayWithObjects:predicate(context, depth + 1), predicate(context, depth + 1), nil];
        return type == 1 ? [NSCompoundPredicate andPredicateWithSubpredicates:subs]
                         : [NSCompoundPredicate orPredicateWithSubpredicates:subs];
    }
    unsigned kind = rnd(kinds), a = rnd(1000), b = rnd(1000);
    return leaf(context, kind, a, b);
}

// What a request made from the seed finds, as the numbers of the items; or the exception it raises.
static id found(NSManagedObjectContext *context, unsigned from, int form, NSString **format) {
    seed = from;
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:rnd(5) == 0 ? @"Special" : @"Item"];
    [request setIncludesSubentities:rnd(6) != 0];
    if (rnd(12) != 0)
        [request setPredicate:predicate(context, 0)];
    BOOL sorted = rnd(3) != 0;
    if (sorted) {
        NSString *keys[] = {@"name", @"score", @"when", @"flags", @"box.title", @"box.weight"};
        NSMutableArray *descriptors = [NSMutableArray array];
        if (rnd(4) != 0)
            [descriptors addObject:[NSSortDescriptor sortDescriptorWithKey:keys[rnd(6)] ascending:rnd(2)]];
        [descriptors addObject:[NSSortDescriptor sortDescriptorWithKey:@"num" ascending:rnd(2)]];
        [request setSortDescriptors:descriptors];
        if (rnd(3) == 0)
            [request setFetchOffset:rnd(10)];
        if (rnd(3) == 0)
            [request setFetchLimit:1 + rnd(20)];
    }
    *format = [[request predicate] predicateFormat];
    @try {
        NSError *error = nil;
        if (form == 2)
            return [NSNumber numberWithUnsignedInteger:[context countForFetchRequest:request error:&error]];
        if (form == 1)
            [request setResultType:NSManagedObjectIDResultType];
        NSArray *result = [context executeFetchRequest:request error:&error];
        if (result == nil)
            return [NSString stringWithFormat:@"error %ld", (long)[error code]];
        NSMutableArray *numbers = [NSMutableArray array];
        for (id each in result)
            [numbers addObject:[form == 1 ? [context objectWithID:each] : each valueForKey:@"num"]];
        return sorted ? (id)numbers : (id)[NSSet setWithArray:numbers];
    } @catch (NSException *exception) {
        return [exception name];
    }
}

static void compare(NSManagedObjectContext *rows, NSManagedObjectContext *objects, int rounds, NSString *phase) {
    for (int i = 0; i < rounds; i++) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        unsigned from = 7919 * i + 13;
        NSString *format = nil, *other = nil;
        int form = i % 7 == 3 ? 1 : i % 7 == 5 ? 2 : 0;
        id a = found(rows, from, form, &format), b = found(objects, from, form, &other);
        // Matching objects raises for a bitwise function of a missing number; SQL, as on macOS, takes it for unknown.
        if ([b isEqual:NSInvalidArgumentException]
                && ([format rangeOfString:@"&"].location != NSNotFound || [format rangeOfString:@"|"].location != NSNotFound)) {
            raised++;
        } else
            CHECK([a isEqual:b], @"%@ %d: %@: rows %@, objects %@", phase, i, format, a, b);
        [pool drain];
        if (failures > 10)
            return;
    }
}

// The same unsaved changes in a context.
static void change(NSManagedObjectContext *context, unsigned from) {
    seed = from;
    NSArray *boxes = all(context, @"Box", @"title"), *items = all(context, @"Item", @"num");
    for (int i = 0; i < 12; i++)
        fill([items objectAtIndex:rnd([items count])], 100000 + i, boxes);
    for (int i = 0; i < 5; i++)
        [context deleteObject:[items objectAtIndex:rnd([items count])]];
    for (int i = 0; i < 8; i++) {
        NSManagedObject *item = [NSEntityDescription insertNewObjectForEntityForName:i % 3 ? @"Item" : @"Special"
                                                              inManagedObjectContext:context];
        fill(item, 200000 + i, boxes);
    }
    [context processPendingChanges];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    char directory[] = "/tmp/coredata-row-fetch.XXXXXX";
    if (mkdtemp(directory) == NULL)
        return 2;
    NSURL *url = [NSURL fileURLWithPath:[[NSString stringWithUTF8String:directory] stringByAppendingPathComponent:@"s.sqlite"]];
    NSPersistentStoreCoordinator *coordinator =
            [[[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:model()] autorelease];
    NSError *error = nil;
    if (![coordinator addPersistentStoreWithType:NSSQLiteStoreType configuration:nil URL:url options:nil error:&error]) {
        printf("FAIL open: %s\n", [[error description] UTF8String]);
        return 1;
    }
    NSManagedObjectContext *writer = [[[NSManagedObjectContext alloc] init] autorelease];
    [writer setPersistentStoreCoordinator:coordinator];
    NSMutableArray *boxes = [NSMutableArray array];
    for (int i = 0; i < 12; i++) {
        NSManagedObject *box = [NSEntityDescription insertNewObjectForEntityForName:@"Box" inManagedObjectContext:writer];
        [box setValue:[NSString stringWithFormat:@"box %02d", i] forKey:@"title"];
        [box setValue:maybe([NSNumber numberWithInt:rnd(40)]) forKey:@"weight"];
        [boxes addObject:box];
    }
    for (int i = 0; i < 120; i++)
        fill([NSEntityDescription insertNewObjectForEntityForName:i % 4 ? @"Item" : @"Special" inManagedObjectContext:writer],
             i, boxes);
    CHECK([writer save:&error], @"save: %@", error);

    NSManagedObjectContext *rows = [[[NSManagedObjectContext alloc] init] autorelease];
    [rows setPersistentStoreCoordinator:coordinator];
    [rows setUndoManager:nil];
    NSManagedObjectContext *parent = [[[NSManagedObjectContext alloc] init] autorelease];
    [parent setPersistentStoreCoordinator:coordinator];
    NSManagedObjectContext *objects = [[[NSManagedObjectContext alloc] init] autorelease];
    [objects setParentContext:parent];
    // a parent with changes: its child matches managed objects. Writing a value anew keeps what the store has.
    for (NSString *entity in [NSArray arrayWithObjects:@"Item", @"Box", nil]) {
        NSString *key = [entity isEqual:@"Item"] ? @"num" : @"title";
        NSManagedObject *one = [all(parent, entity, key) objectAtIndex:0];
        [one setValue:[one valueForKey:key] forKey:key];
    }
    // and a child of a parent without changes, which fetches on the rows
    NSManagedObjectContext *clean = [[[NSManagedObjectContext alloc] init] autorelease];
    [clean setPersistentStoreCoordinator:coordinator];
    NSManagedObjectContext *child = [[[NSManagedObjectContext alloc] init] autorelease];
    [child setParentContext:clean];

    // a fetch makes objects for its results only, and none for a count or for IDs
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    [request setPredicate:[NSPredicate predicateWithFormat:@"num < 3"]];
    CHECK([rows countForFetchRequest:request error:NULL] == 3, @"count");
    [request setResultType:NSManagedObjectIDResultType];
    CHECK([[rows executeFetchRequest:request error:NULL] count] == 3, @"IDs");
    CHECK([[rows registeredObjects] count] == 0, @"registered after count and IDs: %lu",
          (unsigned long)[[rows registeredObjects] count]);
    [request setResultType:NSManagedObjectResultType];
    CHECK([[rows executeFetchRequest:request error:NULL] count] == 3, @"objects");
    CHECK([[rows registeredObjects] count] == 3, @"registered after a fetch: %lu",
          (unsigned long)[[rows registeredObjects] count]);

    // a missing number matches no bit test, neither way
    NSFetchRequest *bits = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    NSUInteger total = [rows countForFetchRequest:bits error:NULL];
    [bits setPredicate:[NSPredicate predicateWithFormat:@"flags == nil"]];
    NSUInteger missing = [rows countForFetchRequest:bits error:NULL];
    [bits setPredicate:[NSPredicate predicateWithFormat:@"(1 & flags) == 0"]];
    NSUInteger even = [rows countForFetchRequest:bits error:NULL];
    [bits setPredicate:[NSPredicate predicateWithFormat:@"NOT (1 & flags) == 0"]];
    NSUInteger odd = [rows countForFetchRequest:bits error:NULL];
    CHECK(missing > 0 && even > 0 && odd > 0 && even + odd + missing == total, @"%lu + %lu + %lu of %lu",
          (unsigned long)even, (unsigned long)odd, (unsigned long)missing, (unsigned long)total);

    compare(rows, objects, 500, @"saved");
    compare(child, objects, 500, @"saved, child");
    // that child makes objects for the results only, as its parent has no changes
    [child reset];
    NSFetchRequest *few = [NSFetchRequest fetchRequestWithEntityName:@"Item"];
    [few setPredicate:[NSPredicate predicateWithFormat:@"num < 3"]];
    CHECK([[child executeFetchRequest:few error:NULL] count] == 3, @"child objects");
    CHECK([[child registeredObjects] count] == 3, @"registered by the child: %lu", (unsigned long)[[child registeredObjects] count]);

    // setPrimitiveValue:forKey: alone: the object is not among the updated ones, and matches by what it holds
    for (NSManagedObjectContext *context in [NSArray arrayWithObjects:rows, objects, nil]) {
        NSManagedObject *item = [all(context, @"Item", @"num") objectAtIndex:1];
        [item setPrimitiveValue:[NSNumber numberWithLong:-7] forKey:@"num"];
        [request setPredicate:[NSPredicate predicateWithFormat:@"num == -7"]];
        CHECK([[context executeFetchRequest:request error:NULL] count] == 1, @"primitive change");
        [context rollback];
    }
    for (unsigned from = 1; from <= 3 && failures == 0; from++) {
        change(rows, from);
        change(objects, from);
        compare(rows, objects, 150, [NSString stringWithFormat:@"changed %u", from]);
        [rows rollback];
        [objects rollback];
    }

    [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:directory] error:NULL];
    if (failures == 0)
        printf("all coredata-row-fetch checks passed\n");
    [pool drain];
    return failures ? 1 : 0;
}
