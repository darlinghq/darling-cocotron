/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A split view that no constraint names lays out panes that hold no constraint of their own by frame:
// it creates no constraints, a pane that opted out of the autoresizing mask is switched back to it, and
// every layout pass fits the panes to the split view in proportion to their lengths. A split view that is
// pinned by constraints arranges its panes by constraints, plain panes included. Observed on macOS 26.7.3
// and 10.14.4 (the layout results are identical on both). No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) do { if (!(cond)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static void checkFrame(NSView *view, NSRect expected, const char *label) {
    NSRect f = [view frame];
    CHECK(NSEqualRects(f, expected), "%s: frame %g,%g,%g,%g expected %g,%g,%g,%g", label, f.origin.x, f.origin.y,
          f.size.width, f.size.height, expected.origin.x, expected.origin.y, expected.size.width, expected.size.height);
}

static NSWindow *makeWindow(NSSize size) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

// A pane without constraints of its own that opted out of the autoresizing mask.
static void runOptedOutPanes(BOOL vertical) {
    NSWindow *window = makeWindow(NSMakeSize(1300, 1200));
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [[window contentView] addSubview: host];
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [split setVertical: vertical];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *first = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)] autorelease];
    NSView *second = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 500)] autorelease];
    [first setTranslatesAutoresizingMaskIntoConstraints: NO];
    [second setTranslatesAutoresizingMaskIntoConstraints: NO];
    [split addSubview: first];
    [split addSubview: second];
    [host addSubview: split];
    [window layoutIfNeeded];

    const char *label = vertical ? "vertical, opted-out panes" : "horizontal, opted-out panes";
    CHECK([[split constraints] count] == 0, "%s: split constraints %lu expected 0", label,
          (unsigned long) [[split constraints] count]);
    CHECK([first translatesAutoresizingMaskIntoConstraints] && [second translatesAutoresizingMaskIntoConstraints],
          "%s: the panes translate their autoresizing mask again", label);
    CHECK([[first constraints] count] == 0 && [[second constraints] count] == 0, "%s: no constraints on the panes", label);
    checkFrame(split, NSMakeRect(0, 0, 1188, 1124), label);
    if (vertical) {
        checkFrame(first, NSMakeRect(0, 0, 594, 1124), label);
        checkFrame(second, NSMakeRect(595, 0, 593, 1124), label);
    } else {
        checkFrame(first, NSMakeRect(0, 0, 1188, 562), label);
        checkFrame(second, NSMakeRect(0, 563, 1188, 561), label);
    }
    [window close];
    [window release];
}

// Panes that were added with other sizes are fitted at the first pass; frames the application sets are fitted at the next one.
static void runFitToSplitView(void) {
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];
    [split setVertical: YES];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    NSView *a = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 400)] autorelease];
    NSView *b = [[[NSView alloc] initWithFrame: NSMakeRect(101, 0, 100, 400)] autorelease];
    [split addSubview: a];
    [split addSubview: b];
    [split layoutSubtreeIfNeeded];
    checkFrame(a, NSMakeRect(0, 0, 300, 400), "first pass, first pane");
    checkFrame(b, NSMakeRect(301, 0, 299, 400), "first pass, second pane");

    [a setFrame: NSMakeRect(0, 0, 100, 400)];
    [b setFrame: NSMakeRect(101, 0, 200, 400)];
    [split setNeedsLayout: YES];
    [split layoutSubtreeIfNeeded];
    checkFrame(a, NSMakeRect(0, 0, 200, 400), "refit, first pane");
    checkFrame(b, NSMakeRect(201, 0, 399, 400), "refit, second pane");

    NSSplitView *single = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];
    [single setVertical: YES];
    NSView *only = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 400)] autorelease];
    [single addSubview: only];
    [single layoutSubtreeIfNeeded];
    checkFrame(only, NSMakeRect(0, 0, 600, 400), "single pane fills the split view");
}

// A split view that constraints pin to its host arranges its panes by constraints, plain ones too.
static void runPinnedSplitView(void) {
    NSWindow *window = makeWindow(NSMakeSize(600, 500));
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 500)] autorelease];
    [[window contentView] addSubview: host];
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *pane = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [split addSubview: pane];
    [host addSubview: split];
    [NSLayoutConstraint activateConstraints: @[
        [[split leadingAnchor] constraintEqualToAnchor: [host leadingAnchor]],
        [[split trailingAnchor] constraintEqualToAnchor: [host trailingAnchor]],
        [[split topAnchor] constraintEqualToAnchor: [host topAnchor]],
        [[split bottomAnchor] constraintEqualToAnchor: [host bottomAnchor]]]];
    [window layoutIfNeeded];
    CHECK(![pane translatesAutoresizingMaskIntoConstraints], "pinned split view: the pane is arranged by constraints");
    checkFrame(split, NSMakeRect(0, 0, 600, 500), "pinned split view");
    checkFrame(pane, NSMakeRect(0, 0, 600, 500), "pinned split view pane");
    [window close];
    [window release];
}

// A pane with constraints of its own stays arranged by constraints in a split view that no constraint names.
static void runPaneWithConstraints(void) {
    NSWindow *window = makeWindow(NSMakeSize(1300, 1200));
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [[window contentView] addSubview: host];
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [split setVertical: YES];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *pane = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [pane setTranslatesAutoresizingMaskIntoConstraints: NO];
    [NSLayoutConstraint activateConstraints: @[
        [[pane widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
        [[pane heightAnchor] constraintGreaterThanOrEqualToConstant: 200]]];
    [split addSubview: pane];
    [host addSubview: split];
    [window layoutIfNeeded];
    CHECK(![pane translatesAutoresizingMaskIntoConstraints], "pane with constraints: still arranged by constraints");
    CHECK([[split constraints] count] > 0, "pane with constraints: the split view creates constraints");
    [window close];
    [window release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        runOptedOutPanes(NO);
        runOptedOutPanes(YES);
        runFitToSplitView();
        runPinnedSplitView();
        runPaneWithConstraints();
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
