// Clean-room regression test and microbenchmark for AppKit Auto Layout solving.
// Build (no ARC): clang -O2 -framework AppKit -framework Foundation appkit-layout-solver-perf.m -o t-layout-perf
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int failures;
#define CHECK(c) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); \
        failures++; \
    } \
} while (0)

static BOOL nearVal(CGFloat a, CGFloat b) {
    return fabs(a - b) < 1e-3;
}

@interface PerfSizedView : NSView
@end

@implementation PerfSizedView
- (NSSize)intrinsicContentSize {
    return NSMakeSize(80.0, 20.0);
}
@end

@interface PerfFlippedView : NSView
@end

@implementation PerfFlippedView
- (BOOL)isFlipped {
    return YES;
}
@end

static double monoMs(void) {
    struct timespec ts;
    CHECK(clock_gettime(CLOCK_MONOTONIC, &ts) == 0);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

static NSView *makeAutoView(NSView *parent) {
    NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    CHECK(v != nil);
    [v setTranslatesAutoresizingMaskIntoConstraints: NO];
    [parent addSubview: v];
    return v;
}

typedef struct {
    NSView *host;
    NSLayoutConstraint *col0Width;
    NSLayoutConstraint *optWidth;
    NSMutableArray *lastCells;
    int rows;
    int cols;
} GridLayout;

static GridLayout buildGrid(int rows, int cols, CGFloat hostWidth, CGFloat col0Const) {
    GridLayout g;
    memset(&g, 0, sizeof(g));
    CHECK(rows > 0 && cols >= 2);
    if (rows <= 0 || cols < 2)
        return g;
    g.rows = rows;
    g.cols = cols;

    const CGFloat rowH = 24.0;
    const CGFloat rowGap = 4.0;
    const CGFloat pad = 10.0;
    const CGFloat colGap = 8.0;
    CGFloat hostHeight = pad * 2.0 + rows * rowH + (rows > 0 ? (rows - 1) * rowGap : 0.0);

    g.host = [[PerfFlippedView alloc] initWithFrame: NSMakeRect(0, 0, hostWidth, hostHeight)];
    CHECK(g.host != nil);
    g.lastCells = [[NSMutableArray alloc] init];
    CHECK(g.lastCells != nil);

    NSMutableArray *constraints = [NSMutableArray array];
    CHECK(constraints != nil);

    NSView *prevRow = nil;
    for (int r = 0; r < rows; r++) {
        NSView *row = makeAutoView(g.host);
        [constraints addObject: [[row leadingAnchor] constraintEqualToAnchor: [g.host leadingAnchor] constant: pad]];
        [constraints addObject: [[row trailingAnchor] constraintEqualToAnchor: [g.host trailingAnchor] constant: -pad]];
        [constraints addObject: (prevRow == nil)
            ? [[row topAnchor] constraintEqualToAnchor: [g.host topAnchor] constant: pad]
            : [[row topAnchor] constraintEqualToAnchor: [prevRow bottomAnchor] constant: rowGap]];
        [constraints addObject: [[row heightAnchor] constraintEqualToConstant: rowH]];

        NSView *prevCell = nil;
        NSView *flexFirst = nil;
        for (int c = 0; c < cols; c++) {
            NSView *cell = makeAutoView(row);
            [constraints addObject: [[cell topAnchor] constraintEqualToAnchor: [row topAnchor]]];
            [constraints addObject: [[cell bottomAnchor] constraintEqualToAnchor: [row bottomAnchor]]];
            [constraints addObject: (prevCell == nil)
                ? [[cell leadingAnchor] constraintEqualToAnchor: [row leadingAnchor]]
                : [[cell leadingAnchor] constraintEqualToAnchor: [prevCell trailingAnchor] constant: colGap]];

            if (c == 0 && r == 0) {
                g.col0Width = [[[cell widthAnchor] constraintEqualToConstant: col0Const] retain];
                CHECK(g.col0Width != nil);
                [constraints addObject: g.col0Width];
                g.optWidth = [[[cell widthAnchor] constraintEqualToConstant: col0Const + 40.0] retain];
                CHECK(g.optWidth != nil);
                [g.optWidth setPriority: 250.0];
                [constraints addObject: g.optWidth];
            }
            prevCell = cell;
            if (c == cols - 1) {
                [constraints addObject: [[cell trailingAnchor] constraintEqualToAnchor: [row trailingAnchor]]];
                [g.lastCells addObject: cell];
            }
            if (c == 1) {
                flexFirst = cell;
                [constraints addObject: [[cell widthAnchor] constraintGreaterThanOrEqualToConstant: 20.0]];
            } else if (c > 1 && flexFirst != nil) {
                [constraints addObject: [[cell widthAnchor] constraintEqualToAnchor: [flexFirst widthAnchor]]];
            }
        }
        prevRow = row;
    }

    // Track row 0 col0 cleanly by attaching subsequent rows' col0 to firstCell.
    NSView *row0Col0 = (rows > 0) ? [[[[g.host subviews] objectAtIndex: 0] subviews] objectAtIndex: 0] : nil;
    for (int r = 1; r < rows; r++) {
        NSView *col0 = [[[[g.host subviews] objectAtIndex: (NSUInteger)r] subviews] objectAtIndex: 0];
        [constraints addObject: [[col0 widthAnchor] constraintEqualToAnchor: [row0Col0 widthAnchor]]];
    }

    [NSLayoutConstraint activateConstraints: constraints];
    return g;
}

static void freeGrid(GridLayout *g) {
    [g->col0Width release];
    [g->optWidth release];
    [g->lastCells release];
    [g->host release];
    g->col0Width = nil;
    g->optWidth = nil;
    g->lastCells = nil;
    g->host = nil;
}

static CGFloat expectedFlexWidth(int cols, CGFloat hostWidth, CGFloat col0Const) {
    CHECK(cols >= 2);
    if (cols < 2)
        return 0.0;
    const CGFloat pad = 10.0;
    const CGFloat colGap = 8.0;
    CGFloat rowWidth = hostWidth - 2.0 * pad;
    CGFloat flexTotal = rowWidth - col0Const - (cols - 1) * colGap;
    return flexTotal / (CGFloat)(cols - 1);
}

static void testBasicAndFlipped(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    PerfSizedView *child = [[[PerfSizedView alloc] initWithFrame: NSZeroRect] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: child];
    [NSLayoutConstraint activateConstraints: @[
        [[child leftAnchor] constraintEqualToAnchor: [root leftAnchor] constant: 12],
        [[child topAnchor] constraintEqualToAnchor: [root topAnchor] constant: 18]
    ]];
    [root layoutSubtreeIfNeeded];
    NSRect f = [child frame];
    CHECK(nearVal(f.origin.x, 12.0));
    CHECK(nearVal(f.origin.y, 300.0 - 18.0 - 20.0));
    CHECK(nearVal(f.size.width, 80.0));
    CHECK(nearVal(f.size.height, 20.0));

    PerfFlippedView *flipped = [[[PerfFlippedView alloc] initWithFrame: NSMakeRect(0, 0, 200, 120)] autorelease];
    PerfSizedView *fchild = [[[PerfSizedView alloc] initWithFrame: NSZeroRect] autorelease];
    [fchild setTranslatesAutoresizingMaskIntoConstraints: NO];
    [flipped addSubview: fchild];
    [NSLayoutConstraint activateConstraints: @[
        [[fchild leftAnchor] constraintEqualToAnchor: [flipped leftAnchor] constant: 9],
        [[fchild topAnchor] constraintEqualToAnchor: [flipped topAnchor] constant: 14]
    ]];
    [flipped layoutSubtreeIfNeeded];
    NSRect ff = [fchild frame];
    CHECK(nearVal(ff.origin.x, 9.0) && nearVal(ff.origin.y, 14.0));
    CHECK(nearVal(ff.size.width, 80.0) && nearVal(ff.size.height, 20.0));
    [pool drain];
}

static void checkAllRowsWidth(GridLayout *g, CGFloat expW) {
    for (int r = 0; r < g->rows; r++) {
        NSView *last = [g->lastCells objectAtIndex: (NSUInteger)r];
        CHECK(nearVal([last frame].size.width, expW));
    }
}

static void testGridHierarchyAndMutations(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    // 12 rows * 4 cells = 48 cell views (+ 12 row views).
    GridLayout g = buildGrid(12, 4, 500.0, 100.0);
    [g.host layoutSubtreeIfNeeded];
    checkAllRowsWidth(&g, expectedFlexWidth(4, 500.0, 100.0));

    // Mutate col0 constant: 100 -> 160.
    [g.col0Width setConstant: 160.0];
    [g.host setNeedsLayout: YES];
    [g.host layoutSubtreeIfNeeded];
    checkAllRowsWidth(&g, expectedFlexWidth(4, 500.0, 160.0));

    // Resize host: 500 -> 740.
    NSSize curSize = [g.host frame].size;
    [g.host setFrameSize: NSMakeSize(740.0, curSize.height)];
    [g.host layoutSubtreeIfNeeded];
    checkAllRowsWidth(&g, expectedFlexWidth(4, 740.0, 160.0));

    // Priority override: deactivate required col0Width, so optWidth (@250, constant 140) governs,
    // and add medium (@750, constant 220) to verify priority ordering.
    [g.col0Width setActive: NO];
    [g.host setNeedsLayout: YES];
    [g.host layoutSubtreeIfNeeded];
    checkAllRowsWidth(&g, expectedFlexWidth(4, 740.0, 140.0));

    NSView *row0Col0 = [[[[g.host subviews] objectAtIndex: 0] subviews] objectAtIndex: 0];
    NSLayoutConstraint *med = [[row0Col0 widthAnchor] constraintEqualToConstant: 220.0];
    [med setPriority: 750.0];
    [med setActive: YES];
    [g.host setNeedsLayout: YES];
    [g.host layoutSubtreeIfNeeded];
    checkAllRowsWidth(&g, expectedFlexWidth(4, 740.0, 220.0));

    [med setActive: NO];
    [g.col0Width setConstant: 100.0];
    [g.col0Width setActive: YES];
    [g.host setNeedsLayout: YES];
    [g.host layoutSubtreeIfNeeded];
    CGFloat wBack = expectedFlexWidth(4, 740.0, 100.0);
    checkAllRowsWidth(&g, wBack);

    // Conflicting required constraints resolve to one of the two widths and recover cleanly once removed.
    NSLayoutConstraint *conflict = [[row0Col0 widthAnchor] constraintEqualToConstant: 55.0];
    BOOL threw = NO;
    @try {
        [conflict setActive: YES];
        [g.host setNeedsLayout: YES];
        [g.host layoutSubtreeIfNeeded];
    } @catch (NSException *e) {
        (void)e;
        threw = YES;
    }
    CHECK(!threw);
    CGFloat wConflict = expectedFlexWidth(4, 740.0, 55.0);
    for (int r = 0; r < g.rows; r++) {
        CGFloat w = [[g.lastCells objectAtIndex: (NSUInteger)r] frame].size.width;
        CHECK(nearVal(w, wBack) || nearVal(w, wConflict));
    }

    [conflict setActive: NO];
    [g.host setNeedsLayout: YES];
    [g.host layoutSubtreeIfNeeded];
    checkAllRowsWidth(&g, wBack);

    freeGrid(&g);
    [pool drain];
}

static void runBenchmarks(void) {
    const int kRows = 24;
    const int kCols = 5; // 120 constrained leaf cells + 24 row containers

    // 1. Pure initial solve x 10 fresh 120-cell trees (build/teardown excluded from timer).
    double initialMs = 0.0;
    for (int i = 0; i < 10; i++) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        GridLayout g = buildGrid(kRows, kCols, 800.0, 120.0);
        double ts = monoMs();
        [g.host layoutSubtreeIfNeeded];
        initialMs += monoMs() - ts;
        CGFloat expW = expectedFlexWidth(kCols, 800.0, 120.0);
        NSView *last = [g.lastCells objectAtIndex: (NSUInteger)(kRows - 1)];
        CHECK(nearVal([last frame].size.width, expW));
        freeGrid(&g);
        [pool drain];
    }

    // 2. Resize churn x 40 on one 120-cell tree.
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    GridLayout g = buildGrid(kRows, kCols, 800.0, 120.0);
    [g.host layoutSubtreeIfNeeded];
    NSSize sz = [g.host frame].size;

    double t1 = monoMs();
    for (int i = 0; i < 40; i++) {
        CGFloat w = (i & 1) ? 1000.0 : 800.0;
        [g.host setFrameSize: NSMakeSize(w, sz.height)];
        [g.host layoutSubtreeIfNeeded];
        CGFloat expW = expectedFlexWidth(kCols, w, 120.0);
        NSView *last = [g.lastCells objectAtIndex: (NSUInteger)(kRows - 1)];
        CHECK(nearVal([last frame].size.width, expW));
    }
    double resizeMs = monoMs() - t1;

    // 3. Constant mutation churn x 40 on the 120-cell tree.
    [g.host setFrameSize: NSMakeSize(800.0, sz.height)];
    [g.host layoutSubtreeIfNeeded];
    double t2 = monoMs();
    for (int i = 0; i < 40; i++) {
        CGFloat c0 = (i & 1) ? 180.0 : 120.0;
        [g.col0Width setConstant: c0];
        [g.host setNeedsLayout: YES];
        [g.host layoutSubtreeIfNeeded];
        CGFloat expW = expectedFlexWidth(kCols, 800.0, c0);
        NSView *last = [g.lastCells objectAtIndex: (NSUInteger)(kRows - 1)];
        CHECK(nearVal([last frame].size.width, expW));
    }
    double mutateMs = monoMs() - t2;

    freeGrid(&g);
    [pool drain];

    fprintf(stderr, "BENCH layout_initial_solve=%.3f ms\n", initialMs);
    fprintf(stderr, "BENCH layout_resize_churn=%.3f ms\n", resizeMs);
    fprintf(stderr, "BENCH layout_const_mutate=%.3f ms\n", mutateMs);
}

int main(int argc, char **argv) {
    BOOL doBench = NO;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--bench") == 0)
            doBench = YES;
    }

    testBasicAndFlipped();
    testGridHierarchyAndMutations();
    if (doBench)
        runBenchmarks();

    fprintf(stderr, "RESULT failures=%d\n", failures);
    return failures ? 1 : 0;
}
