// Copyright (C) 2026 Lubos Dolezel
//
// A layout pass over constraints that did not change does not solve them again, and a pass that changed a few
// solves only what depends on them. The view tree has 401 views whose required constraints give every view one
// frame, and optional constraints that cannot all be met at several priorities: a row height (900) and a width
// (500) that contradict required constraints, a cell height (600), a cell width that the priority above it already
// fixes (250). Layout meets a priority only after the ones above it, so a priority that is unmet is not an
// obstacle to keeping the solver from one pass to the next.
//   - 50 layouts asked for when nothing changed: the frames stay as they were and no pass reaches the solver;
//   - 10 passes that move the constant of an optional constraint of the lowest priority between two values, and a
//     few that move one of the priority 750: each frame equals what a view tree built with those values and laid out
//     once gets, and the solver is rebuilt at most once;
//   - the root's size changing (a required input) gives the frames of a view tree of that size laid out once.
// The counters are a hook of this AppKit (DarlingLayoutSolveStatistics); a build without it fails the test.
// Build: clang -framework AppKit appkit-layout-solver-reuse.m (no ARC)
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static int failures;
static double started;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec * 1e-9; }
// Progress on stderr, so that a run that is cut short shows where it was.
#define STEP(name) fprintf(stderr, "%6.2f s  %s\n", now() - started, name)
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { Rows = 20, Cells = 19, RowHeight = 40, CellWidth = 40, Gap = 2, HostHeight = 900 };
enum { LowRow = 5, MidRow = 7 };

typedef struct { uint64_t passes, rebuilds, tierSolves, unchanged; } SolveCounts;
typedef SolveCounts (*StatisticsFunction)(NSView *root, int kind);
static StatisticsFunction statistics;

static SolveCounts counts(NSView *host) { return statistics(host, 0); }

@interface Tree : NSObject {
@public
    NSView *host;
    NSLayoutConstraint *low;    // the width of a cell, at 250 (nothing else asks anything of that width)
    NSLayoutConstraint *mid;    // the width of another cell, at 750
    NSMutableArray *views;      // every view below the host, in creation order
}
@end
@implementation Tree
- (void) dealloc { [host release]; [views release]; [super dealloc]; }
@end

static NSView *makeView(NSView *parent, Tree *tree) {
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [parent addSubview: view];
    [tree->views addObject: view];
    return view;
}

static NSLayoutConstraint *prioritized(NSLayoutConstraint *constraint, NSLayoutPriority priority) {
    [constraint setPriority: priority];
    return constraint;
}

// The tree for a host `width` points wide. The first cell of LowRow asks for `lowWidth` at priority 250 and the first
// cell of MidRow for `midWidth` at 750; the other cells ask for CellWidth at 750 and for CellWidth + 5 at 250.
static Tree *makeTree(CGFloat width, CGFloat lowWidth, CGFloat midWidth) {
    Tree *tree = [[[Tree alloc] init] autorelease];
    tree->host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, HostHeight)];
    tree->views = [[NSMutableArray alloc] init];
    NSMutableArray *all = [NSMutableArray array];
    NSView *previousRow = nil;
    for (int r = 0; r < Rows; ++r) {
        NSView *row = makeView(tree->host, tree);
        [all addObject: [[row leadingAnchor] constraintEqualToAnchor: [tree->host leadingAnchor]]];
        [all addObject: [[row trailingAnchor] constraintEqualToAnchor: [tree->host trailingAnchor]]];
        [all addObject: previousRow == nil ? [[row topAnchor] constraintEqualToAnchor: [tree->host topAnchor]]
                                           : [[row topAnchor] constraintEqualToAnchor: [previousRow bottomAnchor]]];
        [all addObject: [[row heightAnchor] constraintEqualToConstant: RowHeight]];
        [all addObject: prioritized([[row heightAnchor] constraintEqualToConstant: 100], 900)];
        [all addObject: prioritized([[row widthAnchor] constraintEqualToConstant: 2000], 500)];
        NSView *previousCell = nil;
        for (int c = 0; c < Cells; ++c) {
            NSView *cell = makeView(row, tree);
            BOOL last = c == Cells - 1;
            [all addObject: [[cell topAnchor] constraintEqualToAnchor: [row topAnchor]]];
            [all addObject: [[cell bottomAnchor] constraintEqualToAnchor: [row bottomAnchor]]];
            [all addObject: previousCell == nil ? [[cell leadingAnchor] constraintEqualToAnchor: [row leadingAnchor]]
                                                : [[cell leadingAnchor] constraintEqualToAnchor: [previousCell trailingAnchor] constant: Gap]];
            [all addObject: prioritized([[cell heightAnchor] constraintEqualToConstant: 100], 600)];
            if (last) {
                [all addObject: [[cell trailingAnchor] constraintEqualToAnchor: [row trailingAnchor]]];
                [all addObject: [[cell widthAnchor] constraintGreaterThanOrEqualToConstant: 0]];
            } else {
                if (r == LowRow && c == 0) {
                    tree->low = prioritized([[cell widthAnchor] constraintEqualToConstant: lowWidth], 250);
                    [all addObject: tree->low];
                } else {
                    BOOL isMid = r == MidRow && c == 0;
                    NSLayoutConstraint *fixed = prioritized(
                        [[cell widthAnchor] constraintEqualToConstant: isMid ? midWidth : CellWidth], 750);
                    if (isMid) tree->mid = fixed;
                    [all addObject: fixed];
                    [all addObject: prioritized([[cell widthAnchor] constraintEqualToConstant: CellWidth + 5], 250)];
                }
            }
            previousCell = cell;
        }
        previousRow = row;
    }
    [NSLayoutConstraint activateConstraints: all];
    return tree;
}

static void settle(Tree *tree) {
    [tree->host setNeedsLayout: YES];
    [tree->host layoutSubtreeIfNeeded];
}

// The frames of every view below the host.
static NSArray *snapshot(Tree *tree) {
    NSMutableArray *frames = [NSMutableArray array];
    for (NSView *view in tree->views) [frames addObject: [NSValue valueWithRect: [view frame]]];
    return frames;
}

static NSArray *laidOut(CGFloat width, CGFloat lowWidth, CGFloat midWidth) {
    Tree *tree = makeTree(width, lowWidth, midWidth);
    settle(tree);
    return snapshot(tree);
}

// Whether every view of `tree` has the frame in `expected`; a mismatch is reported when `step` names the step.
static BOOL hasFrames(Tree *tree, NSArray *expected, const char *step) {
    if ([tree->views count] != [expected count]) return NO;
    for (NSUInteger i = 0; i < [expected count]; ++i) {
        NSRect a = [[tree->views objectAtIndex: i] frame], b = [[expected objectAtIndex: i] rectValue];
        if (fabs(a.origin.x - b.origin.x) > 1e-6 || fabs(a.origin.y - b.origin.y) > 1e-6 ||
            fabs(a.size.width - b.size.width) > 1e-6 || fabs(a.size.height - b.size.height) > 1e-6) {
            if (step != NULL)
                fprintf(stderr, "FAIL step %s: view %lu is %g,%g,%g,%g, expected %g,%g,%g,%g\n", step, (unsigned long)i,
                        a.origin.x, a.origin.y, a.size.width, a.size.height, b.origin.x, b.origin.y, b.size.width, b.size.height);
            return NO;
        }
    }
    return YES;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    started = now();
    [NSApplication sharedApplication];
    STEP("application");
    statistics = (StatisticsFunction)dlsym(RTLD_DEFAULT, "DarlingLayoutSolveStatistics");
    if (statistics == NULL) {
        fprintf(stderr, "FAIL: this AppKit has no DarlingLayoutSolveStatistics\n");
        return 1;
    }

    Tree *tree = makeTree(1200, CellWidth, CellWidth);
    STEP("tree built");
    CHECK([tree->views count] == Rows * (1 + Cells));
    settle(tree);
    STEP("first pass");
    NSArray *start = snapshot(tree);

    // The layout is the one the constraints describe: unmet optional constraints leave the required ones alone.
    NSUInteger firstRow = 0, firstCell = 1, lastCell = Cells;
    CHECK(NSEqualRects([[start objectAtIndex: firstRow] rectValue], NSMakeRect(0, HostHeight - RowHeight, 1200, RowHeight)));
    CHECK(NSEqualRects([[start objectAtIndex: firstCell] rectValue], NSMakeRect(0, 0, CellWidth, RowHeight)));
    CHECK(NSEqualRects([[start objectAtIndex: lastCell] rectValue],
                       NSMakeRect((Cells - 1) * (CellWidth + Gap), 0, 1200 - (Cells - 1) * (CellWidth + Gap), RowHeight)));
    CHECK(counts(tree->host).rebuilds == 1);

    // Layouts that are asked for when nothing changed do not reach the solver.
    SolveCounts before = counts(tree->host);
    for (int pass = 0; pass < 50; ++pass) {
        settle(tree);
        if (!hasFrames(tree, start, "unchanged passes")) break;
    }
    SolveCounts after = counts(tree->host);
    STEP("50 unchanged passes");
    CHECK(after.passes - before.passes == 0);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(after.tierSolves - before.tierSolves == 0);
    CHECK(after.unchanged - before.unchanged == 0);

    // Passes that move the constant of the lowest priority: one priority is solved again each time. A solver that
    // is rebuilt on each of them is too slow to run many of them here.
    NSArray *lowUp = laidOut(1200, CellWidth + 1, CellWidth);
    CHECK(![start isEqualToArray: lowUp]);
    int lowPasses = after.rebuilds - before.rebuilds == 0 ? 10 : 4;
    before = counts(tree->host);
    for (int pass = 0; pass < lowPasses; ++pass) {
        BOOL up = pass % 2 == 0;
        [tree->low setConstant: up ? CellWidth + 1 : CellWidth];
        settle(tree);
        if (!hasFrames(tree, up ? lowUp : start, up ? "low constant up" : "low constant down")) break;
    }
    after = counts(tree->host);
    STEP("low passes");
    CHECK(after.passes - before.passes == (uint64_t)lowPasses);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(after.tierSolves - before.tierSolves == (uint64_t)lowPasses);

    // Passes that move the constant of priority 750: that priority and the three below it are solved again.
    NSArray *midUp = laidOut(1200, CellWidth, CellWidth + 1);
    CHECK(![start isEqualToArray: midUp]);
    before = counts(tree->host);
    for (int pass = 0; pass < 2; ++pass) {
        BOOL up = pass % 2 == 0;
        [tree->mid setConstant: up ? CellWidth + 1 : CellWidth];
        settle(tree);
        if (!hasFrames(tree, up ? midUp : start, up ? "mid constant up" : "mid constant down")) break;
    }
    after = counts(tree->host);
    STEP("mid passes");
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(after.tierSolves - before.tierSolves == 2 * 4);

    // Root size changes also reuse the solver incrementally via rootSize replacement.
    NSArray *narrow = laidOut(1190, CellWidth, CellWidth);
    before = counts(tree->host);
    [tree->host setFrameSize: NSMakeSize(1190, HostHeight)];
    settle(tree);
    CHECK(hasFrames(tree, narrow, "narrower"));
    [tree->host setFrameSize: NSMakeSize(1200, HostHeight)];
    settle(tree);
    CHECK(hasFrames(tree, start, "back to the first size"));
    after = counts(tree->host);
    STEP("size changes");
    CHECK(after.passes - before.passes == 2);
    CHECK(after.rebuilds - before.rebuilds == 0);
    CHECK(after.tierSolves - before.tierSolves == 2 * 5);

    [pool drain];
    if (failures) {
        fprintf(stderr, "%d failures\n", failures);
        return 1;
    }
    printf("ok\n");
    return 0;
}
