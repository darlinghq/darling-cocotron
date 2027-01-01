// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Verifies Auto Layout correctness across large constraint grids, optional priority conflicts,
// incremental constraint removal/addition, -fittingSize, and recovery after unsatisfiable required
// constraints (including inequality conflicts exercising artificial variables) with Kiwi's sparse
// column index and direct row table.
// Build: clang -framework AppKit appkit-layout-kiwi-column-index.m (no ARC)
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <time.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { GridRows = 10, GridCols = 12, RowHeight = 32, CellWidth = 36, Gap = 2, HostHeight = 500 };

@interface GridTree : NSObject {
@public
    NSView *host;
    NSMutableArray *views;
    NSMutableArray *toggleConstraints;
    NSMutableArray *firstColCells;
}
@end

@implementation GridTree
- (void)dealloc {
    [host release];
    [views release];
    [toggleConstraints release];
    [firstColCells release];
    [super dealloc];
}
@end

static NSView *makeGridView(NSView *parent, GridTree *tree) {
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 8, 8)] autorelease];
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:view];
    [tree->views addObject:view];
    return view;
}

static NSLayoutConstraint *withPrio(NSLayoutConstraint *c, NSLayoutPriority p) {
    [c setPriority:p];
    return c;
}

static GridTree *makeGridTree(CGFloat hostWidth, CGFloat firstColWidth) {
    GridTree *tree = [[[GridTree alloc] init] autorelease];
    tree->host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, hostWidth, HostHeight)];
    tree->views = [[NSMutableArray alloc] init];
    tree->toggleConstraints = [[NSMutableArray alloc] init];
    tree->firstColCells = [[NSMutableArray alloc] init];
    NSMutableArray *all = [NSMutableArray array];
    NSView *prevRow = nil;
    for (int r = 0; r < GridRows; ++r) {
        NSView *row = makeGridView(tree->host, tree);
        [all addObject:[[row leadingAnchor] constraintEqualToAnchor:[tree->host leadingAnchor]]];
        [all addObject:[[row trailingAnchor] constraintEqualToAnchor:[tree->host trailingAnchor]]];
        [all addObject:prevRow == nil ? [[row topAnchor] constraintEqualToAnchor:[tree->host topAnchor]]
                                      : [[row topAnchor] constraintEqualToAnchor:[prevRow bottomAnchor] constant:Gap]];
        [all addObject:[[row heightAnchor] constraintEqualToConstant:RowHeight]];
        [all addObject:withPrio([[row heightAnchor] constraintEqualToConstant:RowHeight + 20], 900)];
        [all addObject:withPrio([[row widthAnchor] constraintEqualToConstant:1500], 500)];
        NSView *prevCell = nil;
        for (int c = 0; c < GridCols; ++c) {
            NSView *cell = makeGridView(row, tree);
            [all addObject:[[cell topAnchor] constraintEqualToAnchor:[row topAnchor]]];
            [all addObject:[[cell bottomAnchor] constraintEqualToAnchor:[row bottomAnchor]]];
            [all addObject:prevCell == nil ? [[cell leadingAnchor] constraintEqualToAnchor:[row leadingAnchor]]
                                           : [[cell leadingAnchor] constraintEqualToAnchor:[prevCell trailingAnchor] constant:Gap]];
            [all addObject:withPrio([[cell heightAnchor] constraintEqualToConstant:RowHeight + 10], 600)];
            if (c == GridCols - 1) {
                [all addObject:[[cell trailingAnchor] constraintEqualToAnchor:[row trailingAnchor]]];
                [all addObject:[[cell widthAnchor] constraintGreaterThanOrEqualToConstant:0]];
            } else if (c == 0) {
                NSLayoutConstraint *w = withPrio([[cell widthAnchor] constraintEqualToConstant:firstColWidth], 750);
                [all addObject:w];
                [tree->toggleConstraints addObject:w];
                [tree->firstColCells addObject:cell];
                [all addObject:withPrio([[cell widthAnchor] constraintEqualToConstant:CellWidth + 7], 250)];
            } else {
                [all addObject:withPrio([[cell widthAnchor] constraintEqualToConstant:CellWidth], 750)];
                [all addObject:withPrio([[cell widthAnchor] constraintEqualToConstant:CellWidth + 5], 250)];
            }
            prevCell = cell;
        }
        prevRow = row;
    }
    if (prevRow != nil) {
        [all addObject:[[prevRow bottomAnchor] constraintLessThanOrEqualToAnchor:[tree->host bottomAnchor]]];
    }
    [NSLayoutConstraint activateConstraints:all];
    return tree;
}

static void settleTree(GridTree *tree) {
    [tree->host setNeedsLayout:YES];
    [tree->host layoutSubtreeIfNeeded];
}

static void compareFrames(GridTree *a, GridTree *b) {
    NSUInteger n = [a->views count];
    CHECK(n == [b->views count]);
    for (NSUInteger i = 0; i < n; ++i) {
        NSRect fa = [[a->views objectAtIndex:i] frame];
        NSRect fb = [[b->views objectAtIndex:i] frame];
        CHECK(fabs(fa.origin.x - fb.origin.x) < 1e-4);
        CHECK(fabs(fa.origin.y - fb.origin.y) < 1e-4);
        CHECK(fabs(fa.size.width - fb.size.width) < 1e-4);
        CHECK(fabs(fa.size.height - fb.size.height) < 1e-4);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    Dl_info appkitInfo;
    if (dladdr((const void *)dlsym(RTLD_DEFAULT, "DarlingLayoutSubtree"), &appkitInfo) != 0 && appkitInfo.dli_fname) {
        printf("AppKit dylib: %s\n", appkitInfo.dli_fname);
    }

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);

    // 1. Initial solve + incremental remove/replace constraint pass vs fresh reference tree.
    GridTree *tree = makeGridTree(700, 48);
    settleTree(tree);
    CHECK(fabs([[tree->firstColCells objectAtIndex:0] frame].size.width - 48.0) < 1e-4);

    [NSLayoutConstraint deactivateConstraints:tree->toggleConstraints];
    NSMutableArray *replacements = [NSMutableArray array];
    for (NSUInteger r = 0; r < [tree->firstColCells count]; ++r) {
        NSView *cell = [tree->firstColCells objectAtIndex:r];
        [replacements addObject:withPrio([[cell widthAnchor] constraintEqualToConstant:64], 750)];
    }
    [NSLayoutConstraint activateConstraints:replacements];
    settleTree(tree);

    GridTree *ref = makeGridTree(700, 64);
    settleTree(ref);
    CHECK(fabs([[tree->firstColCells objectAtIndex:0] frame].size.width - 64.0) < 1e-4);
    compareFrames(tree, ref);

    // 2. Host width change + fittingSize equivalence with ground-truth size checks.
    [tree->host setFrameSize:NSMakeSize(820, HostHeight)];
    settleTree(tree);
    [ref->host setFrameSize:NSMakeSize(820, HostHeight)];
    settleTree(ref);
    CHECK(fabs([[tree->firstColCells objectAtIndex:0] frame].size.width - 64.0) < 1e-4);
    CHECK(fabs([[tree->views objectAtIndex:0] frame].size.width - 820.0) < 1e-4);
    CHECK(fabs([[tree->views objectAtIndex:0] frame].size.height - (double)RowHeight) < 1e-4);
    compareFrames(tree, ref);

    NSSize fitTree = [tree->host fittingSize];
    NSSize fitRef = [ref->host fittingSize];
    CHECK(fabs(fitTree.width - fitRef.width) < 1e-4);
    CHECK(fabs(fitTree.height - fitRef.height) < 1e-4);
    CHECK(fitTree.height > (double)(GridRows * RowHeight));

    // 3. Required inequality conflict (exercises addWithArtificialVariable failure & art cleanup)
    // followed by deactivation and recovery.
    NSView *firstCell = [tree->firstColCells objectAtIndex:0];
    NSLayoutConstraint *reqGe = [[firstCell widthAnchor] constraintGreaterThanOrEqualToConstant:200];
    NSLayoutConstraint *reqLe = [[firstCell widthAnchor] constraintLessThanOrEqualToConstant:40];
    [NSLayoutConstraint activateConstraints:@[reqGe, reqLe]];
    settleTree(tree);
    [NSLayoutConstraint deactivateConstraints:@[reqGe, reqLe]];
    settleTree(tree);
    compareFrames(tree, ref);

    clock_gettime(CLOCK_MONOTONIC, &t1);
    double ms = (t1.tv_sec - t0.tv_sec) * 1000.0 + (t1.tv_nsec - t0.tv_nsec) / 1e6;
    printf("kiwi-grid-ms=%.3f failures=%d\n", ms, failures);
    [pool drain];
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures ? 1 : 0;
}
