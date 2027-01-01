// Clean-room regression test & microbenchmark for incremental required-constraint solving
// in CoreAutoLayout/DarlingLayout.mm. No ARC.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef struct { uint64_t passes, rebuilds, tierSolves, unchanged; } SolveCounts;
typedef SolveCounts (*StatisticsFunction)(NSView *root, int kind);
static StatisticsFunction statistics;

static double mono_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec * 1e-6;
}

static void layoutTree(NSView *host) {
    [host setNeedsLayout: YES];
    [host layoutSubtreeIfNeeded];
}

static NSView *makeView(NSView *parent, NSRect frame) {
    NSView *v = [[[NSView alloc] initWithFrame: frame] autorelease];
    [v setTranslatesAutoresizingMaskIntoConstraints: NO];
    [parent addSubview: v];
    return v;
}

typedef struct {
    NSView *host;
    NSLayoutConstraint *reqWidth;
    NSLayoutConstraint *optWidth;
    NSMutableArray *views;
} BenchTree;

static BenchTree buildGrid(int rows, int cells, CGFloat hostWidth, CGFloat col0Width, CGFloat optCellWidth) {
    BenchTree t = {0};
    CGFloat hostHeight = rows * 44.0;
    t.host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, hostWidth, hostHeight)];
    t.views = [[NSMutableArray alloc] init];
    NSMutableArray *all = [NSMutableArray array];
    NSView *prevRow = nil;
    for (int r = 0; r < rows; ++r) {
        NSView *row = makeView(t.host, NSMakeRect(0, 0, 10, 10));
        [t.views addObject: row];
        [all addObject: [[row leadingAnchor] constraintEqualToAnchor: [t.host leadingAnchor]]];
        [all addObject: [[row trailingAnchor] constraintEqualToAnchor: [t.host trailingAnchor]]];
        [all addObject: prevRow == nil ? [[row topAnchor] constraintEqualToAnchor: [t.host topAnchor]]
                                       : [[row topAnchor] constraintEqualToAnchor: [prevRow bottomAnchor]]];
        [all addObject: [[row heightAnchor] constraintEqualToConstant: 40.0]];
        NSView *prevCell = nil;
        for (int c = 0; c < cells; ++c) {
            NSView *cell = makeView(row, NSMakeRect(0, 0, 10, 10));
            [t.views addObject: cell];
            [all addObject: [[cell topAnchor] constraintEqualToAnchor: [row topAnchor]]];
            [all addObject: [[cell bottomAnchor] constraintEqualToAnchor: [row bottomAnchor]]];
            [all addObject: prevCell == nil ? [[cell leadingAnchor] constraintEqualToAnchor: [row leadingAnchor]]
                                            : [[cell leadingAnchor] constraintEqualToAnchor: [prevCell trailingAnchor] constant: 2.0]];
            if (c == cells - 1) {
                [all addObject: [[cell trailingAnchor] constraintEqualToAnchor: [row trailingAnchor]]];
            } else {
                NSLayoutConstraint *cw = [[cell widthAnchor] constraintEqualToConstant: (r == 0 && c == 0) ? col0Width : 40.0];
                if (r == 0 && c == 0) t.reqWidth = cw;
                [all addObject: cw];
                NSLayoutConstraint *opt = [[cell widthAnchor] constraintEqualToConstant: optCellWidth];
                [opt setPriority: 250];
                if (r == 0 && c == 0) t.optWidth = opt;
                [all addObject: opt];
            }
            prevCell = cell;
        }
        prevRow = row;
    }
    [NSLayoutConstraint activateConstraints: all];
    layoutTree(t.host);
    return t;
}

static NSArray *snapshotFrames(NSArray *views) {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity: [views count]];
    for (NSUInteger i = 0; i < [views count]; ++i)
        [arr addObject: [NSValue valueWithRect: [[views objectAtIndex: i] frame]]];
    return arr;
}

static BOOL sameFrames(NSArray *a, NSArray *b) {
    if ([a count] != [b count]) return NO;
    for (NSUInteger i = 0; i < [a count]; ++i) {
        NSRect ra = [[a objectAtIndex: i] rectValue];
        NSRect rb = [[b objectAtIndex: i] rectValue];
        if (fabs(ra.origin.x - rb.origin.x) > 1e-6 || fabs(ra.origin.y - rb.origin.y) > 1e-6 ||
            fabs(ra.size.width - rb.size.width) > 1e-6 || fabs(ra.size.height - rb.size.height) > 1e-6)
            return NO;
    }
    return YES;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    statistics = (StatisticsFunction)dlsym(RTLD_DEFAULT, "DarlingLayoutSolveStatistics");
    if (!statistics) {
        fprintf(stderr, "FAIL: DarlingLayoutSolveStatistics missing\n");
        return 1;
    }

    // 1. Single required constraint constant edit, root resize, autoresizing move, and subview add/remove
    BenchTree t = buildGrid(4, 5, 500.0, 60.0, 55.0);
    SolveCounts before = statistics(t.host, 0);
    CHECK(before.rebuilds == 1);

    [t.reqWidth setConstant: 90.0];
    layoutTree(t.host);
    SolveCounts after = statistics(t.host, 0);
    BenchTree ref1 = buildGrid(4, 5, 500.0, 90.0, 55.0);
    CHECK(sameFrames(snapshotFrames(t.views), snapshotFrames(ref1.views)));
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    [ref1.host release];
    [ref1.views release];

    // Root frame resize should also solve incrementally (rebuilds == 0)
    before = statistics(t.host, 0);
    [t.host setFrameSize: NSMakeSize(620.0, [t.host frame].size.height)];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    BenchTree ref2 = buildGrid(4, 5, 620.0, 90.0, 55.0);
    CHECK(sameFrames(snapshotFrames(t.views), snapshotFrames(ref2.views)));
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    [ref2.host release];
    [ref2.views release];

    // Translates-autoresizing subview frame change should drive a constrained follower incrementally
    NSView *manual = [[[NSView alloc] initWithFrame: NSMakeRect(10, 20, 30, 40)] autorelease];
    [t.host addSubview: manual];
    NSView *follower = makeView(t.host, NSMakeRect(0, 0, 10, 10));
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects:
        [[follower leadingAnchor] constraintEqualToAnchor: [manual trailingAnchor]],
        [[follower topAnchor] constraintEqualToAnchor: [manual topAnchor]],
        [[follower widthAnchor] constraintEqualToConstant: 30.0],
        [[follower heightAnchor] constraintEqualToConstant: 20.0],
        nil]];
    layoutTree(t.host);
    CHECK(fabs([follower frame].origin.x - 40.0) < 0.01);
    before = statistics(t.host, 0);
    [manual setFrame: NSMakeRect(25, 35, 80, 15)];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(fabs([follower frame].origin.x - 105.0) < 0.01);

    // Single constrained subview add + remove (< 50% required diff) stays incremental and updates sibling
    NSView *extraSibling = makeView(t.host, NSMakeRect(0, 0, 10, 10));
    NSLayoutConstraint *sibOptX = [[extraSibling leadingAnchor] constraintEqualToAnchor: [t.host leadingAnchor]];
    [sibOptX setPriority: 250];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects:
        [[extraSibling topAnchor] constraintEqualToAnchor: [t.host topAnchor]],
        [[extraSibling widthAnchor] constraintEqualToConstant: 20.0],
        [[extraSibling heightAnchor] constraintEqualToConstant: 20.0],
        sibOptX,
        nil]];
    layoutTree(t.host);
    CHECK(fabs([extraSibling frame].origin.x - 0.0) < 0.01);

    before = statistics(t.host, 0);
    NSView *extra = makeView(t.host, NSMakeRect(0, 0, 10, 10));
    NSLayoutConstraint *exW = [[extra widthAnchor] constraintEqualToConstant: 77.0];
    NSLayoutConstraint *exH = [[extra heightAnchor] constraintEqualToConstant: 23.0];
    NSLayoutConstraint *exX = [[extra leadingAnchor] constraintEqualToAnchor: [t.host leadingAnchor] constant: 12.0];
    NSLayoutConstraint *exY = [[extra topAnchor] constraintEqualToAnchor: [t.host topAnchor] constant: 8.0];
    NSLayoutConstraint *sibPush = [[extraSibling leadingAnchor] constraintGreaterThanOrEqualToAnchor: [extra trailingAnchor] constant: 5.0];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects: exW, exH, exX, exY, sibPush, nil]];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(fabs([extra frame].size.width - 77.0) < 0.01 && fabs([extra frame].size.height - 23.0) < 0.01);
    CHECK(fabs([extraSibling frame].origin.x - 94.0) < 0.01);

    before = statistics(t.host, 0);
    [extra removeFromSuperview];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(fabs([extraSibling frame].origin.x - 0.0) < 0.01);
    [extraSibling removeFromSuperview];
    fflush(stderr);

    // 2. Unsatisfiable required constraint must fall back to solveFromScratch() and break it, then recover
    before = statistics(t.host, 0);
    NSLayoutConstraint *conflict = [[[(NSView *)[t.views objectAtIndex: 1] widthAnchor] constraintEqualToConstant: 123.0] retain];
    [conflict setActive: YES];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 1);
    CHECK(fabs([(NSView *)[t.views objectAtIndex: 1] frame].size.width - 90.0) < 0.01);

    // Removing conflict clears `broken` on next rebuild, restoring incremental mode afterward
    before = statistics(t.host, 0);
    [conflict setActive: NO];
    [conflict release];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 1);

    before = statistics(t.host, 0);
    [t.reqWidth setConstant: 65.0];
    layoutTree(t.host);
    after = statistics(t.host, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(fabs([(NSView *)[t.views objectAtIndex: 1] frame].size.width - 65.0) < 0.01);

    // Dead-variable churn compaction: 10 transient add+remove cycles must trigger compaction (1-2 rebuilds), not unbounded leak
    before = statistics(t.host, 0);
    for (int i = 0; i < 10; ++i) {
        NSView *transient = makeView(t.host, NSMakeRect(0, 0, 10, 10));
        [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects:
            [[transient widthAnchor] constraintEqualToConstant: 15.0],
            [[transient heightAnchor] constraintEqualToConstant: 15.0],
            [[transient leadingAnchor] constraintEqualToAnchor: [t.host leadingAnchor]],
            [[transient topAnchor] constraintEqualToAnchor: [t.host topAnchor]],
            nil]];
        layoutTree(t.host);
        [transient removeFromSuperview];
        layoutTree(t.host);
    }
    after = statistics(t.host, 0);
    CHECK(after.rebuilds - before.rebuilds >= 1 && after.rebuilds - before.rebuilds <= 2);
    fflush(stderr);
    [t.host release];
    [t.views release];

    // 3. Single required constraint + root resize stays incremental; bulk >50% change falls back cleanly
    NSView *oneHost = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 150, 80)];
    NSView *oneBox = makeView(oneHost, NSMakeRect(0, 0, 10, 10));
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObject:
        [[oneBox widthAnchor] constraintEqualToAnchor: [oneHost widthAnchor]]]];
    layoutTree(oneHost);
    CHECK(fabs([oneBox frame].size.width - 150.0) < 0.01);
    before = statistics(oneHost, 0);
    [oneHost setFrameSize: NSMakeSize(220.0, 80.0)];
    layoutTree(oneHost);
    after = statistics(oneHost, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(fabs([oneBox frame].size.width - 220.0) < 0.01);
    [oneHost release];

    NSView *smallHost = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
    NSView *box = makeView(smallHost, NSMakeRect(0, 0, 10, 10));
    NSLayoutConstraint *bx = [[box leadingAnchor] constraintEqualToAnchor: [smallHost leadingAnchor] constant: 10.0];
    NSLayoutConstraint *by = [[box topAnchor] constraintEqualToAnchor: [smallHost topAnchor] constant: 10.0];
    NSLayoutConstraint *bw = [[box widthAnchor] constraintEqualToConstant: 40.0];
    NSLayoutConstraint *bh = [[box heightAnchor] constraintEqualToConstant: 30.0];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects: bx, by, bw, bh, nil]];
    layoutTree(smallHost);
    before = statistics(smallHost, 0);
    [bx setConstant: 20.0];
    [by setConstant: 25.0];
    [bw setConstant: 80.0];
    [bh setConstant: 50.0];
    layoutTree(smallHost);
    after = statistics(smallHost, 0);
    CHECK(after.passes - before.passes == 1);
    CHECK(after.rebuilds - before.rebuilds == 1);
    CHECK(fabs([box frame].size.width - 80.0) < 0.01 && fabs([box frame].size.height - 50.0) < 0.01);
    fflush(stderr);
    [smallHost release];

    // 4. Microbenchmark: 6x10 grid (~66 views) + 20 single required-constant updates
    BenchTree bench = buildGrid(6, 10, 600.0, 50.0, 45.0);
    SolveCounts b0 = statistics(bench.host, 0);
    double t0 = mono_ms();
    for (int i = 0; i < 20; ++i) {
        CGFloat expected = (i % 2 == 0) ? 75.0 : 50.0;
        [bench.reqWidth setConstant: expected];
        layoutTree(bench.host);
        CHECK(fabs([[bench.views objectAtIndex: 1] frame].size.width - expected) < 0.01);
    }
    double ms = mono_ms() - t0;
    SolveCounts b1 = statistics(bench.host, 0);
    CHECK(b1.passes - b0.passes == 20);
    CHECK(b1.rebuilds - b0.rebuilds == 0);
    fprintf(stderr, "incremental-required-20x-ms=%.3f passes=%llu rebuilds=%llu\n",
            ms, (unsigned long long)(b1.passes - b0.passes), (unsigned long long)(b1.rebuilds - b0.rebuilds));
    fflush(stderr);
    [bench.host release];
    [bench.views release];

    [pool drain];
    if (failures) {
        fprintf(stderr, "FAIL count=%d\n", failures);
        return 1;
    }
    printf("PASS appkit-layout-incremental-required\n");
    return 0;
}
