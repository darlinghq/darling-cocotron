// Copyright (C) 2026 fr4nck
//
// -[NSSplitView setPosition:ofDividerAtIndex:] on a divider whose two neighbours are both collapsed (hidden). Clients hide
// neighbouring panes independently of each other, for example while they restore a saved layout, and then position the divider
// between them. The public documentation of the method does not document an exception, so the call must not raise:
// with both neighbours collapsed the divider has no space to move in and nothing is resized. On master the call raised NSInternalInconsistencyException "both are collapsed??".
// Build: clang -fobjc-arc -framework AppKit appkit-splitview-set-position-collapsed-neighbours.m
// Not covered: the behaviour on macOS has not been observed (no Mac probe was run); the expectation is the documented contract
// alone. A divider with one collapsed neighbour and a delegate that constrains the position are not exercised.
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

static BOOL sameFrame(NSView *view, NSRect frame) {
    return NSEqualRects([view frame], frame);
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
    NSRect fa = [a frame], fb = [b frame], fc = [c frame];

    setPositionNoRaise(split, 300, 0, "both neighbours collapsed");
    CHECK(sameFrame(a, fa) && sameFrame(b, fb) && sameFrame(c, fc));
    CHECK([split isSubviewCollapsed:a] && [split isSubviewCollapsed:b]);

    setPositionNoRaise(split, 5000, 0, "both neighbours collapsed, position beyond the split view");
    setPositionNoRaise(split, -50, 0, "both neighbours collapsed, negative position");
    CHECK(sameFrame(a, fa) && sameFrame(b, fb) && sameFrame(c, fc));

    // every subview collapsed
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
