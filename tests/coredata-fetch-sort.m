// CFLAGS: -fobjc-arc -framework Foundation -framework CoreData
/*
 * Sort descriptors of a fetch: key paths through to-one relationships, the string selectors, and
 * what an SQLite store refuses but an in-memory store sorts. Public API only. Run against macOS 26.7.3,
 * this test differs only where it expects "error 134070" (Darling cannot sort by that; macOS sorts or
 * raises), and it stops at the in-memory count ordered by self, which raises there.
 * An optional argument names the directory for the store files.
 */
#import <Foundation/Foundation.h>
#import <CoreData/CoreData.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSString (TestOrder)
- (NSComparisonResult)testReverse:(NSString *)other;
@end
@implementation NSString (TestOrder)
- (NSComparisonResult)testReverse:(NSString *)other { return [other compare:self]; }
@end

static NSAttributeDescription *attribute(NSString *name, NSAttributeType type) {
    NSAttributeDescription *a = [[NSAttributeDescription alloc] init];
    a.name = name;
    a.attributeType = type;
    a.optional = YES;
    return a;
}

static NSRelationshipDescription *relationship(NSString *name, NSEntityDescription *to, NSUInteger max) {
    NSRelationshipDescription *r = [[NSRelationshipDescription alloc] init];
    r.name = name;
    r.destinationEntity = to;
    r.maxCount = max;
    r.optional = YES;
    return r;
}

static NSManagedObjectModel *makeModel(void) {
    NSEntityDescription *note = [[NSEntityDescription alloc] init];
    NSEntityDescription *folder = [[NSEntityDescription alloc] init];
    NSEntityDescription *tag = [[NSEntityDescription alloc] init];
    note.name = @"Note";
    folder.name = @"Folder";
    tag.name = @"Tag";
    NSRelationshipDescription *inFolder = relationship(@"folder", folder, 1);
    NSRelationshipDescription *notes = relationship(@"notes", note, 0);
    NSRelationshipDescription *tags = relationship(@"tags", tag, 0);
    NSRelationshipDescription *tagged = relationship(@"note", note, 1);
    inFolder.inverseRelationship = notes;
    notes.inverseRelationship = inFolder;
    tags.inverseRelationship = tagged;
    tagged.inverseRelationship = tags;
    NSAttributeDescription *temp = attribute(@"temp", NSStringAttributeType);
    temp.transient = YES;
    note.properties = @[ attribute(@"ident", NSStringAttributeType), attribute(@"name", NSStringAttributeType),
        attribute(@"num", NSInteger32AttributeType), attribute(@"group", NSInteger16AttributeType),
        attribute(@"uri", NSURIAttributeType), attribute(@"blob", NSBinaryDataAttributeType),
        attribute(@"boxed", NSTransformableAttributeType), temp, inFolder, tags ];
    folder.properties = @[ attribute(@"title", NSStringAttributeType), attribute(@"rank", NSInteger32AttributeType), notes ];
    tag.properties = @[ attribute(@"label", NSStringAttributeType), tagged ];
    NSManagedObjectModel *model = [[NSManagedObjectModel alloc] init];
    model.entities = @[ note, folder, tag ];
    return model;
}

static NSManagedObject *make(NSManagedObjectContext *c, NSString *entity, NSDictionary *values) {
    NSManagedObject *o = [NSEntityDescription insertNewObjectForEntityForName:entity inManagedObjectContext:c];
    for (NSString *k in values)
        if (values[k] != [NSNull null])
            [o setValue:values[k] forKey:k];
    return o;
}

enum { Saved, Mixed, Unsaved };

static NSManagedObjectContext *makeContext(NSString *type, NSString *dir, int state) {
    static int serial;
    NSPersistentStoreCoordinator *psc = [[NSPersistentStoreCoordinator alloc] initWithManagedObjectModel:makeModel()];
    NSURL *url = [type isEqualToString:NSSQLiteStoreType]
        ? [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.sqlite", serial++]]] : nil;
    NSError *error = nil;
    if (![psc addPersistentStoreWithType:type configuration:nil URL:url options:nil error:&error]) {
        printf("FAIL no store: %s\n", error.description.UTF8String);
        failures++;
    }
    NSManagedObjectContext *c = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
    c.persistentStoreCoordinator = psc;

    id none = [NSNull null];
    NSManagedObject *beta = make(c, @"Folder", @{ @"title": @"beta", @"rank": @1 });
    NSManagedObject *alpha = make(c, @"Folder", @{ @"title": @"Alpha", @"rank": @2 });
    NSManagedObject *untitled = make(c, @"Folder", @{ @"rank": @3 });
    NSArray *names = @[ @"item10", @"Item2", @"\u00e9clair", @"zeta", @"Eclair", none, @"apple", @"item9" ];
    NSArray *nums = @[ @5, @3, none, @8, @1, @7, @2, @6 ];
    NSArray *folders = @[ beta, alpha, untitled, none, beta, none, alpha, untitled ];
    NSManagedObject *first = nil;
    for (int i = 0; i < 8; i++) {
        NSManagedObject *n = make(c, @"Note", @{ @"ident": [NSString stringWithFormat:@"n%d", i + 1], @"name": names[i],
            @"num": nums[i], @"boxed": nums[i], @"group": @(i % 2), @"folder": folders[i], @"uri": [NSURL URLWithString:@"x:1"],
            @"blob": [NSData dataWithBytes:"1" length:1] });
        make(c, @"Tag", @{ @"label": [NSString stringWithFormat:@"t%d", i], @"note": n });
        if (i == 0)
            first = n;
        // in the mixed state the last three notes stay unsaved
        if (state == Mixed && i == 4 && ![c save:&error])
            failures++;
    }
    if (state == Saved && ![c save:&error])
        failures++;
    if (state == Mixed) {
        [first setValue:@"yak" forKey:@"name"];
        [first setValue:@0 forKey:@"num"];
        [beta setValue:@"Gamma" forKey:@"title"];
    }
    return c;
}

static NSSortDescriptor *by(NSString *key, BOOL ascending, NSString *selector) {
    if (selector == nil)
        return [NSSortDescriptor sortDescriptorWithKey:key ascending:ascending];
    return [NSSortDescriptor sortDescriptorWithKey:key ascending:ascending selector:NSSelectorFromString(selector)];
}

/* The idents in fetch order, the exception name or the error code. */
static NSString *fetch(NSManagedObjectContext *c, NSArray *descriptors, NSUInteger offset, NSUInteger limit) {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Note"];
    request.sortDescriptors = descriptors;
    request.fetchOffset = offset;
    request.fetchLimit = limit;
    @try {
        NSError *error = nil;
        NSArray *result = [c executeFetchRequest:request error:&error];
        if (!result)
            return [NSString stringWithFormat:@"error %ld", (long)error.code];
        return [[result valueForKey:@"ident"] componentsJoinedByString:@" "];
    } @catch (NSException *e) {
        return e.name;
    }
}

static void expect(int line, NSString *type, int state, NSString *got, NSString *expected) {
    if ([got isEqualToString:expected])
        return;
    printf("FAIL %s state %d line %d: %s (expected %s)\n", type.UTF8String, state, line, got.UTF8String, expected.UTF8String);
    failures++;
}

#define EXPECT(descriptors, offset, limit, expected) \
    expect(__LINE__, type, state, fetch(c, descriptors, offset, limit), expected)
#define SORT(key, up, selector, expected) EXPECT((@[ by(key, up, selector), by(@"ident", YES, nil) ]), 0, 0, expected)

static void exercise(NSString *type, NSString *dir, int state) {
    NSManagedObjectContext *c = makeContext(type, dir, state);
    BOOL sql = [type isEqualToString:NSSQLiteStoreType];

    for (NSString *selector in @[ @"compare:", @"caseInsensitiveCompare:", @"localizedCompare:",
            @"localizedCaseInsensitiveCompare:", @"localizedStandardCompare:" ]) {
        SORT(@"folder.title", YES, selector, @"n3 n4 n6 n8 n2 n7 n1 n5");
        SORT(@"folder.title", NO, selector, @"n1 n5 n2 n7 n3 n4 n6 n8");
    }
    SORT(@"name", YES, @"localizedStandardCompare:", @"n6 n7 n5 n3 n2 n8 n1 n4");
    SORT(@"name", NO, @"localizedStandardCompare:", @"n4 n1 n8 n2 n3 n5 n7 n6");
    for (NSString *selector in @[ @"caseInsensitiveCompare:", @"localizedCaseInsensitiveCompare:" ]) {
        // macOS orders a saved SQLite fetch in SQL, which differs for caseInsensitiveCompare:
        if (sql && state == Saved && [selector isEqualToString:@"caseInsensitiveCompare:"])
            continue;
        SORT(@"name", YES, selector, state == Mixed ? @"n6 n7 n5 n3 n2 n8 n1 n4" : @"n6 n7 n5 n3 n1 n2 n8 n4");
    }
    SORT(@"folder.rank", YES, nil, @"n4 n6 n1 n5 n2 n7 n3 n8");
    SORT(@"folder.rank", NO, nil, @"n3 n8 n2 n7 n1 n5 n4 n6");
    SORT(@"num", YES, nil, state == Mixed ? @"n3 n1 n5 n7 n2 n8 n6 n4" : @"n3 n5 n7 n2 n1 n8 n6 n4");
    EXPECT((@[ by(@"group", YES, nil), by(@"folder.title", NO, nil), by(@"name", YES, @"localizedStandardCompare:") ]),
        0, 0, @"n5 n1 n7 n3 n2 n6 n8 n4");
    if (state != Unsaved)
        EXPECT((@[ by(@"folder.title", YES, @"localizedStandardCompare:"), by(@"ident", YES, nil) ]), 2, 3, @"n6 n8 n2");

    NSSortDescriptor *block = [NSSortDescriptor sortDescriptorWithKey:@"folder.title" ascending:YES
        comparator:^NSComparisonResult(id a, id b) { return [b compare:a]; }];
    NSString *refused = NSInvalidArgumentException, *unsortable = @"error 134070";
    SORT(@"folder.title", YES, @"testReverse:", sql ? refused : @"n3 n4 n6 n8 n1 n5 n2 n7");
    EXPECT((@[ block, by(@"ident", YES, nil) ]), 0, 0, sql ? refused : @"n3 n4 n6 n8 n1 n5 n2 n7");
    SORT(@"num", YES, @"testReverse:", sql ? refused : unsortable);
    NSSortDescriptor *unknown = [NSSortDescriptor sortDescriptorWithKey:@"bogus" ascending:YES comparator:block.comparator];
    EXPECT(@[ unknown ], 0, 0, sql ? refused : unsortable);
    SORT(@"boxed", YES, nil, @"n3 n5 n7 n2 n1 n8 n6 n4");
    if (!sql)
        SORT(@"name.length", YES, nil, state == Mixed ? @"n6 n1 n4 n2 n7 n8 n3 n5" : @"n6 n4 n2 n7 n8 n1 n3 n5");
    SORT(@"self.name", YES, nil, sql ? refused : state == Mixed ? @"n6 n5 n2 n7 n3 n8 n1 n4" : @"n6 n5 n2 n7 n3 n1 n8 n4");
    SORT(@"folder.self.title", YES, nil, sql ? refused : @"n3 n4 n6 n8 n2 n7 n1 n5");
    SORT(@"tags.@count", YES, nil, sql ? refused : @"n1 n2 n3 n4 n5 n6 n7 n8");
    SORT(@"folder.notes.@count", YES, nil, sql ? refused : @"n4 n6 n1 n2 n3 n5 n7 n8");
    SORT(@"tags.label", YES, nil, sql ? refused : unsortable);
    SORT(@"tags", YES, nil, sql ? refused : unsortable);
    SORT(@"bogus", YES, nil, sql ? refused : unsortable);
    SORT(@"folder.bogus", YES, nil, sql ? refused : unsortable);
    for (NSString *key in @[ @"self", @"folder", @"uri", @"blob" ])
        SORT(key, YES, nil, unsortable);
    for (NSString *selector in @[ @"caseInsensitiveCompare:", @"localizedCompare:",
            @"localizedCaseInsensitiveCompare:", @"localizedStandardCompare:" ])
        SORT(@"num", YES, selector, unsortable);
    // a later key is needed only where the keys before it tie
    NSString *byIdent = @"n1 n2 n3 n4 n5 n6 n7 n8";
    EXPECT((@[ by(@"ident", YES, nil), by(@"uri", YES, nil) ]), 0, 0, byIdent);
    EXPECT((@[ by(@"ident", YES, nil), by(@"bogus", YES, nil) ]), 0, 0, sql ? refused : byIdent);
    EXPECT((@[ by(@"group", YES, nil), by(@"uri", YES, nil) ]), 0, 0, unsortable);

    // macOS gives no stable order for saved objects, and unsaved ones come first
    NSString *up = fetch(c, @[ by(@"objectID", YES, nil) ], 0, 0);
    NSArray *ascending = [up componentsSeparatedByString:@" "];
    CHECK(ascending.count == 8 && [NSSet setWithArray:ascending].count == 8);
    EXPECT((@[ by(@"objectID", NO, nil) ]), 0, 0,
        [ascending.reverseObjectEnumerator.allObjects componentsJoinedByString:@" "]);
    if (state == Mixed && ascending.count == 8)
        CHECK(([[NSSet setWithArray:[ascending subarrayWithRange:NSMakeRange(0, 3)]]
            isEqual:[NSSet setWithObjects:@"n6", @"n7", @"n8", nil]]));

    // neither a count nor the IDs of an order macOS ignores may fail
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Note"];
    for (NSString *key in sql ? @[ @"self", @"uri", @"objectID" ] : @[ @"self", @"uri", @"objectID", @"bogus", @"tags.label" ]) {
        request.sortDescriptors = @[ by(key, YES, nil) ];
        request.resultType = NSManagedObjectResultType;
        CHECK([c countForFetchRequest:request error:NULL] == 8);
        request.resultType = NSCountResultType;
        CHECK([[[c executeFetchRequest:request error:NULL] firstObject] isEqual:@8]);
    }
    request.resultType = NSManagedObjectIDResultType;
    request.sortDescriptors = @[ by(@"objectID", YES, nil) ];
    CHECK([[c executeFetchRequest:request error:NULL] count] == 8);
    // one object is returned whatever the key holds: there is nothing to compare
    request.predicate = [NSPredicate predicateWithFormat:@"ident == 'n1'"];
    request.sortDescriptors = @[ by(@"self", YES, nil) ];
    CHECK([[c executeFetchRequest:request error:NULL] count] == 1);
    if (sql) {
        SORT(@"temp", YES, nil, refused);
        SORT(@"folder.objectID", YES, nil, refused);
    }
}

/* Saved IDs are in the order of their numbers, not of their digits: p2 before p10. */
static void exerciseNumbers(NSString *type, NSString *dir) {
    NSManagedObjectContext *c = makeContext(type, dir, Saved);
    for (int i = 0; i < 4; i++)
        make(c, @"Note", @{});
    CHECK([c save:NULL]);
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"Note"];
    request.sortDescriptors = @[ by(@"objectID", YES, nil) ];
    NSInteger last = 0;
    NSArray *notes = [c executeFetchRequest:request error:NULL];
    CHECK(notes.count == 12);
    for (NSManagedObject *note in notes) {
        NSInteger number = [[note.objectID.URIRepresentation.lastPathComponent substringFromIndex:1] integerValue];
        CHECK(number > last);
        last = number;
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *base = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : NSTemporaryDirectory();
        NSString *dir = [base stringByAppendingPathComponent:[NSString stringWithFormat:@"fetch-sort-%d", getpid()]];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
        for (NSString *type in @[ NSSQLiteStoreType, NSInMemoryStoreType ]) {
            for (int state = Saved; state <= Unsaved; state++)
                exercise(type, dir, state);
            exerciseNumbers(type, dir);
        }
        [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    }
    if (failures) { printf("FAILURES: %d\n", failures); return 1; }
    printf("PASS_FETCH_SORT\n");
    return 0;
}
