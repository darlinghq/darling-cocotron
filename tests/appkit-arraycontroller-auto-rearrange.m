// Copyright (C) 2026 Darling developers
//
// NSArrayController with automaticallyRearrangesObjects rearranges when a key that affects the
// arrangement changes on a content object (sort descriptor keys, filter predicate keys, or
// -automaticRearrangementKeyPaths), and posts arrangedObjects KVO for it. With the flag NO it
// does not. Observation follows content, flag, sort descriptors and filter predicate.
// Provenance: Apple's public NSArrayController documentation (automaticallyRearrangesObjects,
// automaticRearrangementKeyPaths, didChangeArrangementCriteria), and black-box runs of this test on macOS 26.7.3.
// Notification counts and ordering are not pinned: the checks only require at least one
// arrangedObjects notification and the resulting order.
// Built without ARC:
//   clang -fno-objc-arc -framework AppKit appkit-arraycontroller-auto-rearrange.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, name) do { \
        BOOL ok = (c); \
        printf("%s %s\n", ok ? "PASS" : "FAIL", name); \
        failures += !ok; \
    } while (0)

@interface Item : NSObject {
    NSString *title;
    NSString *tag;
    NSNumber *rank;
    NSNumber *score;
}
@property (copy) NSString *title;
@property (retain) NSNumber *rank;
@property (retain) NSNumber *score;
@property (readonly) Item *info;
@property (copy) NSString *tag;
@end

@implementation Item
@synthesize title, tag, rank, score;
- (Item *) info { return self; }
- (void) dealloc {
    [title release];
    [tag release];
    [rank release];
    [score release];
    [super dealloc];
}
@end

static Item *item(NSString *title) {
    Item *i = [[[Item alloc] init] autorelease];
    i.title = title;
    i.tag = @"keep";
    return i;
}

@interface Counter : NSObject {
@public
    int count;
}
@end

@implementation Counter
- (void) observeValueForKeyPath: (NSString *) kp
                       ofObject: (id) obj
                         change: (NSDictionary *) change
                        context: (void *) ctx {
    count++;
}
@end

static NSArray *titles(NSArrayController *ac) {
    return [[ac arrangedObjects] valueForKey: @"title"];
}

static NSArray *strs(NSString *a, NSString *b, NSString *c) {
    return [NSArray arrayWithObjects: a, b, c, nil];
}

static NSArray *strs2(NSString *a, NSString *b) {
    return [NSArray arrayWithObjects: a, b, nil];
}

static NSArrayController *makeController(Item **items, BOOL automatic) {
    NSArrayController *ac = [[NSArrayController alloc]
            initWithContent: [NSMutableArray arrayWithObjects: items[0], items[1], items[2], nil]];
    [ac setSortDescriptors: [NSArray arrayWithObject: [NSSortDescriptor sortDescriptorWithKey: @"title"
                                                                                    ascending: YES]]];
    [ac setAutomaticallyRearrangesObjects: automatic];
    return ac;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *abc = strs(@"a", @"b", @"c");

    // YES: a changed sort key reorders and posts arrangedObjects.
    {
        Item *items[3] = {item(@"b"), item(@"c"), item(@"a")};
        NSArrayController *ac = makeController(items, YES);
        Counter *counter = [[Counter alloc] init];
        CHECK([titles(ac) isEqualToArray: abc], "initial order a b c");
        [ac addObserver: counter forKeyPath: @"arrangedObjects" options: 0 context: NULL];
        items[0].title = @"z"; // b -> z
        CHECK([titles(ac) isEqualToArray: strs(@"a", @"c", @"z")],
              "YES: sort key change reorders arrangedObjects");
        CHECK(counter->count >= 1, "YES: sort key change posts arrangedObjects KVO");

        int before = counter->count;
        items[0].tag = @"other";
        CHECK(counter->count == before, "YES: a key outside the criteria does not rearrange");

        // Content replaced: old objects are no longer observed, new ones are.
        Item *n1 = item(@"y"), *n2 = item(@"x");
        [ac setContent: [NSMutableArray arrayWithObjects: n1, n2, nil]];
        before = counter->count;
        items[1].title = @"q";
        CHECK(counter->count == before, "YES: replaced content objects are not observed");
        n2.title = @"zz";
        CHECK([titles(ac) isEqualToArray: strs2(@"y", @"zz")] &&
              counter->count > before,
              "YES: new content objects are observed");

        // Removed object stops being observed.
        [ac removeObject: n1];
        before = counter->count;
        n1.title = @"m";
        CHECK(counter->count == before, "YES: removed object is not observed");

        // Added object is observed.
        Item *n3 = item(@"c");
        [ac addObject: n3];
        before = counter->count;
        n3.title = @"zzz";
        CHECK([titles(ac) isEqualToArray: strs2(@"zz", @"zzz")] &&
              counter->count > before,
              "YES: added object is observed");

        // Flag off stops observing; back on resumes.
        [ac setAutomaticallyRearrangesObjects: NO];
        before = counter->count;
        n3.title = @"aaa";
        CHECK(counter->count == before, "flag turned NO stops observing");
        [ac setAutomaticallyRearrangesObjects: YES];
        n3.title = @"zzzz";
        CHECK(counter->count > before, "flag turned YES observes again");

        [ac removeObserver: counter forKeyPath: @"arrangedObjects"];
        [counter release];
        [ac release];
        n3.title = @"after dealloc";
    }

    // Releasing the controller ends its observation of the content objects.
    {
        Item *keep = item(@"k");
        NSArrayController *ac = makeController((Item *[3]) {keep, item(@"l"), item(@"m")}, YES);
        CHECK([keep observationInfo] != NULL, "a content object is observed while the controller lives");
        [ac release];
        CHECK([keep observationInfo] == NULL, "a released controller no longer observes its content");
    }

    // YES: a filter predicate key is a criteria key too.
    {
        Item *items[3] = {item(@"a"), item(@"b"), item(@"c")};
        NSArrayController *ac = makeController(items, YES);
        [ac setFilterPredicate: [NSPredicate predicateWithFormat: @"tag == %@", @"keep"]];
        CHECK([[ac automaticRearrangementKeyPaths] containsObject: @"tag"] &&
              [[ac automaticRearrangementKeyPaths] containsObject: @"title"],
              "automaticRearrangementKeyPaths lists sort and filter keys");
        CHECK([titles(ac) isEqualToArray: abc], "filter keeps all");
        items[1].tag = @"drop";
        CHECK([titles(ac) isEqualToArray: strs2(@"a", @"c")],
              "YES: filter key change refilters");
        [ac release];
    }

    // Compound, NOT and function-argument predicates, and a dotted sort key.
    {
        Item *items[3] = {item(@"a"), item(@"b"), item(@"c")};
        items[0].rank = [NSNumber numberWithInt: 3];
        items[1].rank = [NSNumber numberWithInt: 2];
        items[2].rank = [NSNumber numberWithInt: 1];
        // abs() takes an NSNumber; the OR reaches it once a rank drops to 0.
        for (int i = 0; i < 3; i++)
            items[i].score = [NSNumber numberWithInt: 0];
        NSArrayController *ac = makeController(items, YES);
        [ac setFilterPredicate: [NSPredicate predicateWithFormat:
                @"NOT (tag == 'drop') AND (rank > 0 OR abs(score) > 5)"]];
        NSArray *paths = [ac automaticRearrangementKeyPaths];
        // macOS 26.7.3 lists the key paths compared directly, through compound and NOT predicates, and not the
        // key path inside a function call.
        CHECK([paths containsObject: @"tag"] && [paths containsObject: @"rank"] &&
              ![paths containsObject: @"score"],
              "criteria keys come from compound and NOT predicates, not from function arguments");
        items[0].tag = @"drop";
        CHECK([titles(ac) isEqualToArray: strs2(@"b", @"c")], "NOT/AND filter key change refilters");
        items[2].rank = [NSNumber numberWithInt: 0];
        CHECK([titles(ac) isEqualToArray: [NSArray arrayWithObject: @"b"]],
              "OR operand key change refilters");
        items[2].score = [NSNumber numberWithInt: -9];
        CHECK([titles(ac) isEqualToArray: [NSArray arrayWithObject: @"b"]],
              "function argument key change does not rearrange by itself");
        [ac rearrangeObjects];
        CHECK([titles(ac) isEqualToArray: strs2(@"b", @"c")],
              "an explicit rearrangement applies the function argument change");

        [ac setFilterPredicate: nil];
        [ac setSortDescriptors: [NSArray arrayWithObject:
                [NSSortDescriptor sortDescriptorWithKey: @"info.rank" ascending: YES]]];
        items[0].rank = [NSNumber numberWithInt: -1];
        CHECK([[[ac arrangedObjects] objectAtIndex: 0] isEqual: items[0]],
              "dotted sort key change reorders");
        [ac release];
    }

    // NO: nothing happens until -rearrangeObjects.
    {
        Item *items[3] = {item(@"b"), item(@"c"), item(@"a")};
        NSArrayController *ac = makeController(items, NO);
        Counter *counter = [[Counter alloc] init];
        [ac addObserver: counter forKeyPath: @"arrangedObjects" options: 0 context: NULL];
        items[0].title = @"z";
        // Same objects in the same order; only the renamed object's title differs.
        CHECK([titles(ac) isEqualToArray: strs(@"a", @"z", @"c")] && counter->count == 0,
              "NO: sort key change leaves arrangedObjects alone");
        [ac rearrangeObjects];
        CHECK([titles(ac) isEqualToArray: strs(@"a", @"c", @"z")], "NO: explicit rearrange works");
        [ac removeObserver: counter forKeyPath: @"arrangedObjects"];
        [counter release];
        [ac release];
    }

    [pool release];
    printf("appkit-arraycontroller-auto-rearrange: %s (%d failures)\n",
           failures ? "FAIL" : "PASS", failures);
    return failures ? 1 : 0;
}
