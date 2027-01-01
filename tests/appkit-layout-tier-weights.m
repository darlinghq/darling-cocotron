// Copyright (C) 2026 Lubos Dolezel
//
// Constraints of one priority that cannot all be met are solved by summed error, each weighted by its
// -_tierWeight (Darling-internal, 1 by default). A weight of 1e-3 picks between equally good layouts (NSGridView
// uses it to choose the line that absorbs extra space, black-box Mac probes X57-X59, macOS 26.1) and never moves
// a layout that constraints of weight 1 prefer. Each case runs with its constraints in both orders, as the
// solver's pivots follow that order. The weight is internal API, so this test has no Mac run.
#import <AppKit/AppKit.h>
#import "../CoreAutoLayout/NSLayoutConstraintInternal.h"
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef struct { double width; NSLayoutPriority priority; double weight; } Pull;

static NSView *host, *box;

// Lays out a box whose width is decided by the pulls alone, activated in order or reversed; answers its width.
static double solve(const Pull *pulls, int count, BOOL reversed, NSArray **made) {
    host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    box = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [box setTranslatesAutoresizingMaskIntoConstraints: NO];
    [host addSubview: box];
    [NSLayoutConstraint activateConstraints: @[
        [[box leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]],
        [[box topAnchor] constraintEqualToAnchor: [host topAnchor]],
        [[box heightAnchor] constraintEqualToConstant: 20] ]];
    NSMutableArray *constraints = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        const Pull *pull = &pulls[reversed ? count - 1 - i : i];
        NSLayoutConstraint *c = [[box widthAnchor] constraintEqualToConstant: pull->width];
        [c setPriority: pull->priority];
        if (pull->weight != 1.0)
            [c _setTierWeight: pull->weight];
        [c setActive: YES];
        [constraints addObject: c];
    }
    if (made)
        *made = constraints;
    [host layoutSubtreeIfNeeded];
    return [box frame].size.width;
}

static void expectWidth(const Pull *pulls, int count, double width, int line) {
    for (int reversed = 0; reversed < 2; reversed++) {
        double got = solve(pulls, count, reversed, NULL);
        if (fabs(got - width) > .01) {
            fprintf(stderr, "FAIL line %d (%s order): width %g, expected %g\n", line, reversed ? "reversed" : "given",
                    got, width);
            failures++;
        }
    }
}
#define EXPECT_WIDTH(pulls, width) expectWidth(pulls, sizeof pulls / sizeof *pulls, width, __LINE__)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    // A tie between two pulls of weight 1 goes the way the weighted pull prefers. Ignoring the weight passes these too
    // (the third pull is then a majority): they pin which way the tie goes; `outweighed` and the reweight check pin the weight.
    Pull tieToWide[] = { { 100, 249, 1 }, { 200, 249, 1 }, { 200, 249, 1e-3 } };
    EXPECT_WIDTH(tieToWide, 200);
    Pull tieToNarrow[] = { { 100, 249, 1 }, { 200, 249, 1 }, { 100, 249, 1e-3 } };
    EXPECT_WIDTH(tieToNarrow, 100);

    // Weighted pulls never move what a pull of weight 1 decides, even two of them against one.
    Pull outweighed[] = { { 100, 249, 1 }, { 200, 249, 1e-3 }, { 200, 249, 1e-3 } };
    EXPECT_WIDTH(outweighed, 100);

    // The tie broken in 249 is frozen: pulls of a lower priority cannot reopen it. This pins the per-tier freeze that
    // already exists and the weight relies on, not the weight itself.
    Pull frozen[] = { { 100, 249, 1 }, { 200, 249, 1 }, { 200, 249, 1e-3 }, { 100, 248, 1 }, { 100, 248, 1 } };
    EXPECT_WIDTH(frozen, 200);

    // Without weights nothing changes: the majority of one priority wins, a higher priority wins outright.
    Pull majority[] = { { 100, 249, 1 }, { 100, 249, 1 }, { 200, 249, 1 } };
    EXPECT_WIDTH(majority, 100);
    Pull higher[] = { { 100, 250, 1 }, { 200, 249, 1 }, { 200, 249, 1 }, { 200, 249, 1 } };
    EXPECT_WIDTH(higher, 100);
    CHECK([[[box widthAnchor] constraintEqualToConstant: 1] _tierWeight] == 1.0);

    // A weight change on an installed constraint lays out again: weight 1 turns the outweighed pulls into a majority.
    NSArray *made = nil;
    CHECK(solve(outweighed, 3, NO, &made) == 100);
    [[made objectAtIndex: 1] _setTierWeight: 1.0];
    [[made objectAtIndex: 2] _setTierWeight: 1.0];
    [host layoutSubtreeIfNeeded];
    CHECK([box frame].size.width == 200);

    // Weights that are not positive are refused.
    double bad[] = { 0, -1, NAN };
    for (int i = 0; i < 3; i++) {
        BOOL raised = NO;
        @try {
            [[[box widthAnchor] constraintEqualToConstant: 1] _setTierWeight: bad[i]];
        } @catch (NSException *e) {
            raised = YES;
        }
        CHECK(raised);
    }

    [pool release];
    if (failures)
        fprintf(stderr, "%d failure(s)\n", failures);
    else
        printf("PASS\n");
    return failures ? 1 : 0;
}
