// Copyright (C) 2026 fr4nck
//
// -[NSSplitView setPosition:ofDividerAtIndex:] (public): moves the divider after the subview at the index to a position along the
// split axis; the subview before it grows or shrinks and the one after takes the other side, so together they keep their extent.
// On master only the first divider did that: for a later divider the widths were clamped to the divider's coordinate bounds (a
// width tested against positions), so the subview before it was resized wrongly and the one after it was left as it was and
// overlapped. DEVONthink restores the saved divider positions of its three panes with this call. The test checks the first and a
// later divider of a split view of three subviews: the subviews stay side by side, without overlap or gap (the divider is one point
// thick), and end where they did. It does not check collapsing or a delegate.
// Build: clang -fobjc-arc -framework AppKit appkit-splitview-set-position-later-divider.m
// Not covered: horizontal split views. On master the later divider check fails.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 902, 100)];
        [split setVertical:YES];
        [split setDividerStyle:NSSplitViewDividerStyleThin];
        NSView *a = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        NSView *b = [[NSView alloc] initWithFrame:NSMakeRect(301, 0, 300, 100)];
        NSView *c = [[NSView alloc] initWithFrame:NSMakeRect(602, 0, 300, 100)];
        [split addSubview:a];
        [split addSubview:b];
        [split addSubview:c];
        [split adjustSubviews];

        // the later divider
        [split setPosition:400 ofDividerAtIndex:1];
        CHECK(NSMinX([a frame]) == 0);
        CHECK(NSMaxX([b frame]) == 400);
        CHECK(NSMinX([c frame]) == NSMaxX([b frame]) + 1);
        CHECK(NSMaxX([c frame]) == 902);
        CHECK(NSMaxX([a frame]) + 1 == NSMinX([b frame]));

        // the first divider
        [split setPosition:150 ofDividerAtIndex:0];
        CHECK(NSMaxX([a frame]) == 150);
        CHECK(NSMinX([b frame]) == 151);
        CHECK(NSMaxX([b frame]) == 400);                 // the next divider did not move
        CHECK(NSMaxX([c frame]) == 902);

        // a position beyond the end stops at the end of the next subview
        [split setPosition:5000 ofDividerAtIndex:1];
        CHECK(NSMaxX([c frame]) == 902);
        CHECK(NSMinX([c frame]) <= 902);
        CHECK(NSMaxX([b frame]) <= 902);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
