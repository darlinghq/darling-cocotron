// Copyright (C) 2026 Lubos Dolezel
//
// Mirrors the structure of an IDE editor area:
//   plain host view (sized by the window) -> NSSplitView subclass with translatesAutoresizingMaskIntoConstraints = NO
//   -> ONE arranged subview whose content view is pinned to its edges and has width/height >= 200 minimums.
// The host sizes the split view in one of four ways: whenever it is resized (set-once), in -layout after [super layout],
// in -setFrameSize:, or by constraints that pin the split view to the host's edges. In every way the split view ends at
// the host's size, the pane is framed to the split view's bounds and the content to the pane's bounds, also after the host
// grows and shrinks, and the layout settles (no further host layout passes).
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
    BOOL named = mode == ModeConstrained || mode == ModeConstrainedInUpdate;
    if ([pane translatesAutoresizingMaskIntoConstraints] == named)
        fprintf(stderr, "FAIL mode %s: the pane is %s although the split view is %s\n", name,
                named ? "frame-based" : "constraint-based", named ? "named by constraints" : "not named by any constraint"), failures++;
    CHECK_FRAME("split", [split frame], size1);
    CHECK_FRAME("pane", [pane frame], size1);
    if (checkContent)
        CHECK_FRAME("content", [content frame], size1);

    int settled = host->layoutCalls;
    for (int i = 0; i < 5; i++)
        [window layoutIfNeeded];
    if (host->layoutCalls != settled)
        fprintf(stderr, "FAIL mode %s: layout does not settle (%d host passes after settling)\n", name, host->layoutCalls - settled), failures++;
    CHECK_FRAME("settled split", [split frame], size1);

    // The host grows, then shrinks (the new size stays above the content's 200 point minimum).
    NSRect size2 = NSMakeRect(0, 0, 1288, 1224);
    [host setFrame: size2];
    if (mode == ModeOnce)
        [split setFrame: size2];
    [window layoutIfNeeded];
    CHECK_FRAME("grown split", [split frame], size2);
    CHECK_FRAME("grown pane", [pane frame], size2);
    if (checkContent)
        CHECK_FRAME("grown content", [content frame], size2);

    NSRect size3 = NSMakeRect(0, 0, 640, 480);
    [host setFrame: size3];
    if (mode == ModeOnce)
        [split setFrame: size3];
    [window layoutIfNeeded];
    CHECK_FRAME("shrunk split", [split frame], size3);
    CHECK_FRAME("shrunk pane", [pane frame], size3);
    if (checkContent)
        CHECK_FRAME("shrunk content", [content frame], size3);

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
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
