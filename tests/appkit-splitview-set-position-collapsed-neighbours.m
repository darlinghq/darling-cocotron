// Copyright (C) 2026 fr4nck
//
// -[NSSplitView setPosition:ofDividerAtIndex:] on a divider whose two neighbours are both collapsed (hidden). Clients hide
// neighbouring panes independently of each other, for example while they restore a saved layout, and then position the divider
// between them. The public documentation of the method does not document an exception, so the call must not raise. On master
// the call raised NSInternalInconsistencyException "both are collapsed??".
// QUIRK test: the two subviews come back, with no length (two collapsed subviews have no room between them), whatever the
// position. Observed on Mac OS X 10.14.4 (macOS 26.7.3 also shows both, keeping their old frames; the older behaviour is
// followed). The third subview is not checked: 10.14.4 leaves it where it was, Darling lays it out again.
// Build: clang -fobjc-arc -framework AppKit appkit-splitview-set-position-collapsed-neighbours.m
// Not covered: a delegate that constrains the position or lets the subviews collapse.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void setPositionNoRaise(NSSplitView *split, CGFloat position, int divider, const char *what) {
    @try {
        [split setPosition:position ofDividerAtIndex:divider];
    } @catch (NSException *e) {
        fprintf(stderr, "FAIL %s: setPosition raised %s: %s\n", what, [[e name] UTF8String], [[e reason] UTF8String]);
        failures++;
    }
}

static CGFloat length(NSSplitView *split, NSView *view) {
    return [split isVertical] ? NSWidth([view frame]) : NSHeight([view frame]);
}

static void run(BOOL vertical) {
    NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 902, 902)];
    [split setVertical:vertical];
    [split setDividerStyle:NSSplitViewDividerStyleThin];
    NSView *a = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 902, 902)];
    NSView *b = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 902, 902)];
    NSView *c = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 902, 902)];
    [split addSubview:a];
    [split addSubview:b];
    [split addSubview:c];
    [split adjustSubviews];

    // a and b collapsed: divider 0 has no expanded neighbour
    [a setHidden:YES];
    [b setHidden:YES];
    CHECK([split isSubviewCollapsed:a] && [split isSubviewCollapsed:b] && ![split isSubviewCollapsed:c]);

    setPositionNoRaise(split, 300, 0, "both neighbours collapsed");
    CHECK(![split isSubviewCollapsed:a] && ![split isSubviewCollapsed:b] && ![split isSubviewCollapsed:c]);
    CHECK(length(split, a) == 0 && length(split, b) == 0);

    setPositionNoRaise(split, 5000, 0, "both neighbours back with no length, position beyond the split view");
    setPositionNoRaise(split, -50, 0, "both neighbours back with no length, negative position");
    CHECK(length(split, a) == 0 && length(split, b) == 0);
    CHECK(![split isSubviewCollapsed:a] && ![split isSubviewCollapsed:b] && ![split isSubviewCollapsed:c]);

    // every subview collapsed
    [a setHidden:YES];
    [b setHidden:YES];
    [c setHidden:YES];
    setPositionNoRaise(split, 300, 0, "all subviews collapsed, divider 0");
    setPositionNoRaise(split, 300, 1, "all subviews collapsed, divider 1");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        run(YES);
        run(NO);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
