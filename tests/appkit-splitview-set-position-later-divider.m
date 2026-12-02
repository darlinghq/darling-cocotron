// Copyright (C) 2026 fr4nck
//
// -[NSSplitView setPosition:ofDividerAtIndex:] (public): moves the divider after the subview at the index to a position along the
// split axis; the subview before it grows or shrinks and the one after takes the other side, so together they keep their extent.
// On master only the first divider did that: for a later divider the subview before it was resized wrongly and the one after it was
// left as it was and overlapped. The expected frames are the ones observed on macOS 26.7.3 and Mac OS X 10.14.4 (identical) for a
// vertical split view of 902 points with three subviews, for a thin (1 point) and a thick (9 point) divider: positions beyond what
// a divider can reach stop at the end of the next subview less the divider thickness, a position below it collapses the subview
// before the divider, and a divider next to a collapsed subview does not move.
// Build: clang -fobjc-arc -framework AppKit appkit-splitview-set-position-later-divider.m
// Not covered: horizontal split views, a delegate. On master the later divider checks fail.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// the edges a..b of the three subviews: min and max x of each
static void expectFrames(const char *what, NSArray *views, const double e[6]) {
    for (int i = 0; i < 3; i++) {
        NSRect f = [(NSView *)views[i] frame];
        if (NSMinX(f) != e[2 * i] || NSMaxX(f) != e[2 * i + 1]) {
            fprintf(stderr, "FAIL %s: subview %d is %g..%g, expected %g..%g\n", what, i, NSMinX(f), NSMaxX(f), e[2 * i], e[2 * i + 1]);
            failures++;
        }
    }
}

static void run(NSSplitViewDividerStyle style, const double initial[6], const double *steps[5], const int positions[5], const int dividers[5]) {
    NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 902, 100)];
    [split setVertical:YES];
    [split setDividerStyle:style];
    NSView *a = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    NSView *b = [[NSView alloc] initWithFrame:NSMakeRect(301, 0, 300, 100)];
    NSView *c = [[NSView alloc] initWithFrame:NSMakeRect(602, 0, 300, 100)];
    [split addSubview:a];
    [split addSubview:b];
    [split addSubview:c];
    [split adjustSubviews];
    NSArray *views = @[a, b, c];
    expectFrames("initial", views, initial);
    for (int i = 0; i < 5; i++) {
        [split setPosition:positions[i] ofDividerAtIndex:dividers[i]];
        char what[64];
        snprintf(what, sizeof what, "setPosition %d of divider %d", positions[i], dividers[i]);
        expectFrames(what, views, steps[i]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        const int positions[5] = {400, 150, 5000, -50, 5000};
        const int dividers[5] = {1, 0, 1, 1, 0};
        {   // thin
            const double initial[6] = {0, 300, 301, 601, 602, 902};
            const double s0[6] = {0, 300, 301, 400, 401, 902}, s1[6] = {0, 150, 151, 400, 401, 902},
                         s2[6] = {0, 150, 151, 901, 902, 902}, s3[6] = {0, 150, 151, 151, 152, 902},
                         s4[6] = {0, 150, 151, 151, 152, 902};
            const double *steps[5] = {s0, s1, s2, s3, s4};
            run(NSSplitViewDividerStyleThin, initial, steps, positions, dividers);
        }
        {   // thick
            const double initial[6] = {0, 295, 304, 598, 607, 902};
            const double s0[6] = {0, 295, 304, 400, 409, 902}, s1[6] = {0, 150, 159, 400, 409, 902},
                         s2[6] = {0, 150, 159, 893, 902, 902}, s3[6] = {0, 150, 159, 159, 168, 902},
                         s4[6] = {0, 150, 159, 159, 168, 902};
            const double *steps[5] = {s0, s1, s2, s3, s4};
            run(NSSplitViewDividerStyleThick, initial, steps, positions, dividers);
        }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
