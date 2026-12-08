// Copyright (C) 2026 Lubos Dolezel
//
// Mirrors the structure of an IDE editor area:
//   plain host view (sized by the window) -> NSSplitView subclass with translatesAutoresizingMaskIntoConstraints = NO
//   -> ONE arranged subview whose content view is pinned to its edges and has width/height >= 200 minimums.
// The host sizes the split view in one of five ways: whenever it is resized (set-once), in -layout after [super layout],
// in -setFrameSize:, or by constraints that pin the split view to the host's edges (made at once or in the host's
// -updateConstraints). The pane there holds the content's constraints, so it takes part in Auto Layout and is pinned. Observed on
// macOS 26.7.3 (x86_64) with this program, which prints no failure there: a split view that no constraint names ends at the
// 200 x 200 minimum when the host sizes it by frame (set-once, -setFrameSize:), and a host that frames it in its own -layout keeps
// the split view at that frame while the pane stays at 200 x 200; a split view named by constraints ends at the host's size,
// with the pane and the content, also after the host grows and shrinks; in every way the layout settles (no further host
// layout passes). runPlain below is the plain pane case, which keeps both frames, tier 2 (probe P28 on macOS 26.1 by the
// contributor, and this program on macOS 26.7.3): with a plain pane the split view creates no constraints and both frames are
// kept; a pane that is TAMIC NO with minimums is pinned and the unnamed split view ends at width 200.
// Build: clang -framework AppKit appkit-split-view-no-translate-keeps-size.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static const char *gModeName;
static int gMode;

#define CHECK_FRAME(step, actual, expected) do { NSRect a_ = (actual), e_ = (expected); if (!NSEqualRects(a_, e_)) { \
    fprintf(stderr, "FAIL line %d: mode %s step %s: %g,%g,%g,%g expected %g,%g,%g,%g\n", __LINE__, gModeName, step, \
            a_.origin.x, a_.origin.y, a_.size.width, a_.size.height, \
            e_.origin.x, e_.origin.y, e_.size.width, e_.size.height); failures++; } } while (0)

// Where the split view is sized by the solver (the host gives it a frame by hand, and the pane's constraints decide), no
// constraint places it, so its position is ambiguous and only its size is compared (as in
// appkit-layout-superview-layout-after-solve); macOS keeps the origin the application gave it. A host that frames the split
// view in its own -layout has the pane at the minimum on macOS; the pane here follows the split view's frame after the next
// pass, so the pane and the content are not compared in that mode.
#define CHECK_SIZE_OR_FRAME(step, actual, expected, sizeOnly) do { NSRect a2_ = (actual), e2_ = (expected); \
    if (sizeOnly) { if (!NSEqualSizes(a2_.size, e2_.size)) { fprintf(stderr, "FAIL line %d: mode %s step %s: size %g,%g expected %g,%g\n", \
        __LINE__, gModeName, step, a2_.size.width, a2_.size.height, e2_.size.width, e2_.size.height); failures++; } } \
    else CHECK_FRAME(step, a2_, e2_); } while (0)

enum { ModeOnce, ModeLayout, ModeSetFrameSize, ModeConstrained, ModeConstrainedInUpdate };

@interface EditorSplitView : NSSplitView
@end
@implementation EditorSplitView
@end

@interface EditorHost : NSView {
@public
    NSSplitView *split;
    int layoutCalls;
    BOOL pinned;
}
@end
@implementation EditorHost
- (void) updateConstraints {
    // A container creates its constraints in its own -updateConstraints, after its subviews' ran.
    if (gMode == ModeConstrainedInUpdate && !pinned && split != nil) {
        pinned = YES;
        [NSLayoutConstraint activateConstraints: @[
            [[split leadingAnchor] constraintEqualToAnchor: [self leadingAnchor]],
            [[split trailingAnchor] constraintEqualToAnchor: [self trailingAnchor]],
            [[split topAnchor] constraintEqualToAnchor: [self topAnchor]],
            [[split bottomAnchor] constraintEqualToAnchor: [self bottomAnchor]]]];
    }
    [super updateConstraints];
}
- (void) layout {
    [super layout];
    layoutCalls++;
    if (gMode == ModeLayout && split != nil)
        [split setFrame: [self bounds]];
}
- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    if (gMode == ModeSetFrameSize && split != nil)
        [split setFrame: NSMakeRect(0, 0, size.width, size.height)];
}
@end

static void runCase(int mode, const char *name) {
    gMode = mode;
    gModeName = name;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1300, 1200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    EditorHost *host = [[[EditorHost alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [host setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [[window contentView] addSubview: host];

    NSSplitView *split = [[[EditorSplitView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [split setTranslatesAutoresizingMaskIntoConstraints: NO];
    [split setVertical: YES];
    [split setDividerStyle: NSSplitViewDividerStyleThin];

    NSView *pane = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
    [content setTranslatesAutoresizingMaskIntoConstraints: NO];
    [pane addSubview: content];
    [NSLayoutConstraint activateConstraints: @[
        [[content leadingAnchor] constraintEqualToAnchor: [pane leadingAnchor]],
        [[content trailingAnchor] constraintEqualToAnchor: [pane trailingAnchor]],
        [[content topAnchor] constraintEqualToAnchor: [pane topAnchor]],
        [[content bottomAnchor] constraintEqualToAnchor: [pane bottomAnchor]],
        [[content widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
        [[content heightAnchor] constraintGreaterThanOrEqualToConstant: 200]]];
    [split addArrangedSubview: pane];
    host->split = split;
    [host addSubview: split];
    if (mode == ModeConstrainedInUpdate)
        [host setNeedsUpdateConstraints: YES];
    if (mode == ModeConstrained)
        [NSLayoutConstraint activateConstraints: @[
            [[split leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]],
            [[split trailingAnchor] constraintEqualToAnchor: [host trailingAnchor]],
            [[split topAnchor] constraintEqualToAnchor: [host topAnchor]],
            [[split bottomAnchor] constraintEqualToAnchor: [host bottomAnchor]]]];

    NSRect size1 = NSMakeRect(0, 0, 1188, 1124);
    // The application gives the split view its size when it creates it (the host's -setFrameSize: only runs when the host resizes).
    if (mode == ModeOnce || mode == ModeSetFrameSize)
        [split setFrame: size1];
    // A host that frames the split view in its own -layout does so after the solver ran: the content, which the solver sizes
    // from the pane, still has the pane's earlier size and follows only when something else starts a layout pass. Not asserted
    // for that mode.
    BOOL checkContent = mode != ModeLayout;

    [window layoutIfNeeded];
    // The arrangement the split view chose: constraint-based when constraints name it, frame-based otherwise.
    if ([pane translatesAutoresizingMaskIntoConstraints])
        fprintf(stderr, "FAIL mode %s: the pane carries constraints of its own and is frame-based\n", name), failures++;
    NSRect floor = NSMakeRect(0, 0, 200, 200);
    BOOL named = mode == ModeConstrained || mode == ModeConstrainedInUpdate;
    // What macOS 26.7.3 gives: the host's size when constraints name the split view; the minimum when the host sizes it by
    // frame, except that a split view the host frames in -layout keeps that frame (its pane stays at the minimum).
    NSRect splitExpected = named || mode == ModeLayout ? size1 : floor;
    NSRect paneExpected = named ? size1 : floor;
    BOOL solverSized = mode == ModeOnce || mode == ModeSetFrameSize;
    BOOL checkPane = mode != ModeLayout;
    CHECK_SIZE_OR_FRAME("split", [split frame], splitExpected, solverSized);
    if (checkPane)
        CHECK_SIZE_OR_FRAME("pane", [pane frame], paneExpected, solverSized);
    if (checkContent && checkPane)
        CHECK_SIZE_OR_FRAME("content", [content frame], paneExpected, solverSized);

    int settled = host->layoutCalls;
    for (int i = 0; i < 5; i++)
        [window layoutIfNeeded];
    if (host->layoutCalls != settled)
        fprintf(stderr, "FAIL mode %s: layout does not settle (%d host passes after settling)\n", name, host->layoutCalls - settled), failures++;
    CHECK_SIZE_OR_FRAME("settled split", [split frame], splitExpected, solverSized);

    // The host grows, then shrinks (the new size stays above the content's 200 point minimum).
    NSRect size2 = NSMakeRect(0, 0, 1288, 1224);
    [host setFrame: size2];
    if (mode == ModeOnce)
        [split setFrame: size2];
    [window layoutIfNeeded];
    splitExpected = named || mode == ModeLayout ? size2 : floor;
    paneExpected = named ? size2 : floor;
    CHECK_SIZE_OR_FRAME("grown split", [split frame], splitExpected, solverSized);
    if (checkPane)
        CHECK_SIZE_OR_FRAME("grown pane", [pane frame], paneExpected, solverSized);
    if (checkContent && checkPane)
        CHECK_SIZE_OR_FRAME("grown content", [content frame], paneExpected, solverSized);

    NSRect size3 = NSMakeRect(0, 0, 640, 480);
    [host setFrame: size3];
    if (mode == ModeOnce)
        [split setFrame: size3];
    [window layoutIfNeeded];
    splitExpected = named || mode == ModeLayout ? size3 : floor;
    paneExpected = named ? size3 : floor;
    CHECK_SIZE_OR_FRAME("shrunk split", [split frame], splitExpected, solverSized);
    if (checkPane)
        CHECK_SIZE_OR_FRAME("shrunk pane", [pane frame], paneExpected, solverSized);
    if (checkContent && checkPane)
        CHECK_SIZE_OR_FRAME("shrunk content", [content frame], paneExpected, solverSized);

    [window close];
}

#define CHECK_COUNT(step, view, expected) do { if ([[view constraints] count] != (expected)) { \
    fprintf(stderr, "FAIL line %d: plain %s/%s step %s: %lu constraints on " #view " expected " #expected "\n", __LINE__, \
            splitTamic ? "split-tamic-yes" : "split-tamic-no", pinned ? "pinned-pane" : "plain-pane", step, \
            (unsigned long)[[view constraints] count]); failures++; } } while (0)

// Probe P28: a plain host (autoresizing mask sizable) in a window; a thin horizontal split view with its frame set to the host's
// size and one subview added by -addSubview:; steps first, set (the application sets the frame again), grow (the window grows).
// P28 lines: splitTamic=1 pinned=0 (1-4) and splitTamic=0 pinned=0 (27-30): 0 constraints on the split view and the pane, frames
// (0,0,1188,1124) kept at every step. The pane TAMIC NO with width and height >= 200 is pinned (6 constraints on the split view,
// 2 on the pane): with the split view's mask translated both frames stay (0,0,1188,1124) (5-26), without it the split view is
// 200 wide (31-52). Asserted for the pinned pane: constraints exist, the frames above for the translated split view, only the
// width 200 for the other: macOS also adds NSSplitView.PreferredSize.0/FallbackSize.0 (height, priority 250) that this split
// view does not, so the height differs there.
static void runPlain(BOOL splitTamic, BOOL pinned) {
    gModeName = pinned ? (splitTamic ? "plain-pinned-pane-split-tamic-yes" : "plain-pinned-pane-split-tamic-no")
                       : (splitTamic ? "plain-pane-split-tamic-yes" : "plain-pane-split-tamic-no");
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1300, 1200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [host setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [[window contentView] addSubview: host];
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [split setVertical: NO];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: splitTamic];
    NSView *pane = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    if (pinned) {
        [pane setTranslatesAutoresizingMaskIntoConstraints: NO];
        [NSLayoutConstraint activateConstraints: @[
            [[pane widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
            [[pane heightAnchor] constraintGreaterThanOrEqualToConstant: 200]]];
    }
    [split addSubview: pane];
    [host addSubview: split];

    NSRect full = NSMakeRect(0, 0, 1188, 1124);
    for (int step = 0; step < 3; step++) {
        const char *name = step == 0 ? "first" : step == 1 ? "set" : "grow";
        if (step == 1)
            [split setFrame: full];
        if (step == 2)
            [window setContentSize: NSMakeSize(1400, 1300)];
        [window layoutIfNeeded];
        if (!pinned) {
            CHECK_COUNT(name, split, 0);
            CHECK_COUNT(name, pane, 0);
            CHECK_FRAME(name, [split frame], full);
            CHECK_FRAME(name, [pane frame], full);
        } else {
            if ([[split constraints] count] == 0)
                fprintf(stderr, "FAIL line %d: pinned pane, split-tamic-%s, step %s: no constraints on the split view\n", __LINE__,
                        splitTamic ? "yes" : "no", name), failures++;
            if (splitTamic) {
                CHECK_FRAME(name, [split frame], full);
                CHECK_FRAME(name, [pane frame], full);
            }
            if (!splitTamic && [split frame].size.width != 200)
                fprintf(stderr, "FAIL line %d: pinned pane, split view width %g expected 200 (step %s)\n", __LINE__,
                        [split frame].size.width, name), failures++;
        }
    }
    [window close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        runCase(ModeOnce, "set-once");
        runCase(ModeLayout, "host-layout");
        runCase(ModeSetFrameSize, "host-setFrameSize");
        runCase(ModeConstrained, "host-constraints");
        runCase(ModeConstrainedInUpdate, "host-constraints-in-updateConstraints");
        for (int tamic = 1; tamic >= 0; tamic--)
            for (int pinned = 0; pinned < 2; pinned++)
                runPlain(tamic, pinned);
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
