// Copyright (C) 2026 fr4nck
//
// -[NSSplitView positionOfDividerAtIndex:], a selector that is not in the public NSSplitView documentation or headers
// but exists on macOS. Applications call it on their split view subclasses (and on a plain NSSplitView) on their layout and
// window close paths; with the selector missing the exception aborts them. QUIRK: the value is the leading edge of the
// divider after the subview at the index (x for a vertical split view, y otherwise) and -1 for an index with no divider after
// it (negative, the last subview or beyond). Observed black-box on Mac OS X 10.14.4 and macOS 26.7.3 (tier 2; probe
// vd-upstream/mac-probes/cr1201c/probe1.m). The test checks that, and that the divider is where
// setPosition:ofDividerAtIndex: put it.
// Build: clang -fobjc-arc -framework AppKit appkit-splitview-position-of-divider.m
// Not covered: anything the application does with the value. On master the selector does not exist: the first call
// raises an unrecognized selector.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CGFloat positionOfDivider(NSSplitView *view, NSInteger index) {
    return ((CGFloat (*)(id, SEL, NSInteger))objc_msgSend)(view, NSSelectorFromString(@"positionOfDividerAtIndex:"), index);
}

@interface MySplitView : NSSplitView
@end
@implementation MySplitView
@end

static void checkSplit(NSSplitView *split) {
    [split setVertical:YES];
    [split setDividerStyle:NSSplitViewDividerStyleThin];
    [split setFrame:NSMakeRect(0, 0, 301, 100)];
    NSView *first = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    NSView *second = [[NSView alloc] initWithFrame:NSMakeRect(101, 0, 100, 100)];
    NSView *third = [[NSView alloc] initWithFrame:NSMakeRect(202, 0, 99, 100)];
    [split addSubview:first];
    [split addSubview:second];
    [split addSubview:third];
    [split adjustSubviews];

    CHECK([split respondsToSelector:NSSelectorFromString(@"positionOfDividerAtIndex:")]);
    CHECK(positionOfDivider(split, 0) == NSMaxX([first frame]));
    CHECK(positionOfDivider(split, 1) == NSMaxX([second frame]));
    CHECK(positionOfDivider(split, 0) < positionOfDivider(split, 1));
    CHECK(positionOfDivider(split, -1) == -1);
    CHECK(positionOfDivider(split, 2) == -1);   // no divider after the last subview
    CHECK(positionOfDivider(split, 9) == -1);

    // the divider is where setPosition:ofDividerAtIndex: put it (the first subview ends at the position)
    [split setPosition:150 ofDividerAtIndex:0];
    CHECK(NSMaxX([first frame]) == 150);
    CHECK(positionOfDivider(split, 0) == 150);
    CHECK(positionOfDivider(split, 0) == NSMaxX([first frame]));
}

// A horizontal split view (dividers between rows): the subviews stack along y, which is flipped in NSSplitView
static void checkHorizontal(void) {
    NSSplitView *split = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 100, 201)];
    [split setVertical:NO];
    [split setDividerStyle:NSSplitViewDividerStyleThin];
    NSView *first = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    NSView *second = [[NSView alloc] initWithFrame:NSMakeRect(0, 101, 100, 100)];
    [split addSubview:first];
    [split addSubview:second];
    [split adjustSubviews];
    CHECK(positionOfDivider(split, 0) == NSMaxY([first frame]));
    CHECK(positionOfDivider(split, 1) == -1);
}

int main(void) {
    @autoreleasepool {
        checkSplit([[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 301, 100)]);
        checkSplit([[MySplitView alloc] initWithFrame:NSMakeRect(0, 0, 301, 100)]);
        checkHorizontal();
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
