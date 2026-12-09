// Copyright (C) 2026 Lubos Dolezel
//
// Pinned-pane constraint generation on NSSplitView (macOS 26.1 probe P28):
// when a pane is TAMIC NO with width/height >= 200 minimums in a horizontal
// split view, NSSplitView adds NSSplitView.PreferredSize.0 and
// NSSplitView.FallbackSize.0 (height == current length, priority 250) alongside
// the four edge pins (6 constraints total), so an unnamed TAMIC NO split view
// solves to 200 x 1124 rather than 200 x 200.
// Build: clang -framework AppKit appkit-splitview-pinned-constraints.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fprintf(stderr, "\n"); \
        failures++; \
    } \
} while (0)

static NSLayoutConstraint *findConstraint(NSSplitView *split, NSString *identifier) {
    for (NSLayoutConstraint *c in [split constraints]) {
        if ([[c identifier] isEqualToString: identifier])
            return c;
    }
    return nil;
}

static void checkPreferredFallback(const char *label, NSSplitView *split, NSView *pane,
                                   NSLayoutAttribute attr, CGFloat expectedLength) {
    // macOS 26.7.3 adds safe area guide constraints to a vertical split view (12 in all); 10.14.4 and the horizontal
    // case have exactly the four edge pins and the two size constraints.
    if (attr == NSLayoutAttributeHeight)
        CHECK([[split constraints] count] == 6,
              "%s: split constraint count %lu expected 6",
              label, (unsigned long)[[split constraints] count]);

    NSLayoutConstraint *pref = findConstraint(split, @"NSSplitView.PreferredSize.0");
    NSLayoutConstraint *fall = findConstraint(split, @"NSSplitView.FallbackSize.0");
    CHECK(pref != nil, "%s: missing NSSplitView.PreferredSize.0", label);
    CHECK(fall != nil, "%s: missing NSSplitView.FallbackSize.0", label);
    if (pref != nil) {
        CHECK([pref firstItem] == pane, "%s: PreferredSize.0 firstItem mismatch", label);
        CHECK([pref firstAttribute] == attr, "%s: PreferredSize.0 attr %ld expected %ld",
              label, (long)[pref firstAttribute], (long)attr);
        CHECK(fabs([pref constant] - expectedLength) < 0.5,
              "%s: PreferredSize.0 constant %g expected %g", label, [pref constant], expectedLength);
        CHECK(fabs([pref priority] - NSLayoutPriorityDefaultLow) < 0.5,
              "%s: PreferredSize.0 priority %g expected 250", label, [pref priority]);
    }
    if (fall != nil) {
        CHECK([fall firstItem] == pane, "%s: FallbackSize.0 firstItem mismatch", label);
        CHECK([fall firstAttribute] == attr, "%s: FallbackSize.0 attr %ld expected %ld",
              label, (long)[fall firstAttribute], (long)attr);
        CHECK(fabs([fall constant] - expectedLength) < 0.5,
              "%s: FallbackSize.0 constant %g expected %g", label, [fall constant], expectedLength);
        CHECK(fabs([fall priority] - NSLayoutPriorityDefaultLow) < 0.5,
              "%s: FallbackSize.0 priority %g expected 250", label, [fall priority]);
    }
}

static void runP28Case(BOOL splitTamic, BOOL pinned, BOOL vertical) {
    const char *label = vertical
        ? "vertical-tamic-no-pinned"
        : (pinned ? (splitTamic ? "splitTamic=1 pinned=1" : "splitTamic=0 pinned=1")
                  : (splitTamic ? "splitTamic=1 pinned=0" : "splitTamic=0 pinned=0"));

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1300, 1200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];

    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [host setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [[window contentView] addSubview: host];

    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [split setVertical: vertical];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: splitTamic];

    NSView *pane = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    if (pinned) {
        [pane setTranslatesAutoresizingMaskIntoConstraints: NO];
        [NSLayoutConstraint activateConstraints: @[
            [[pane widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
            [[pane heightAnchor] constraintGreaterThanOrEqualToConstant: 200]
        ]];
    }
    [split addSubview: pane];
    [host addSubview: split];

    NSRect full = NSMakeRect(0, 0, 1188, 1124);
    for (int step = 0; step < 3; step++) {
        const char *stepName = step == 0 ? "first" : step == 1 ? "set" : "grow";
        if (step == 1)
            [split setFrame: full];
        if (step == 2)
            [window setContentSize: NSMakeSize(1400, 1300)];
        if (step > 0)
            [split setNeedsUpdateConstraints: YES];
        [window layoutIfNeeded];

        if (!pinned) {
            CHECK([[split constraints] count] == 0, "%s (%s): split constraints %lu expected 0",
                  label, stepName, (unsigned long)[[split constraints] count]);
            CHECK([[pane constraints] count] == 0, "%s (%s): pane constraints %lu expected 0",
                  label, stepName, (unsigned long)[[pane constraints] count]);
            CHECK(NSEqualSizes([split frame].size, full.size), "%s (%s): split size %gx%g expected 1188x1124",
                  label, stepName, [split frame].size.width, [split frame].size.height);
            CHECK(NSEqualSizes([pane frame].size, full.size), "%s (%s): pane size %gx%g expected 1188x1124",
                  label, stepName, [pane frame].size.width, [pane frame].size.height);
        } else {
            NSLayoutAttribute attr = vertical ? NSLayoutAttributeWidth : NSLayoutAttributeHeight;
            CGFloat expectedPreferred = vertical ? 1188 : 1124;
            checkPreferredFallback(label, split, pane, attr, expectedPreferred);

            NSSize expectedSize = splitTamic ? NSMakeSize(1188, 1124)
                                             : (vertical ? NSMakeSize(1188, 200) : NSMakeSize(200, 1124));
            CHECK(fabs([split frame].size.width - expectedSize.width) < 0.5 &&
                  fabs([split frame].size.height - expectedSize.height) < 0.5,
                  "%s (%s): split size %gx%g expected %gx%g",
                  label, stepName, [split frame].size.width, [split frame].size.height,
                  expectedSize.width, expectedSize.height);
            CHECK(fabs([pane frame].size.width - expectedSize.width) < 0.5 &&
                  fabs([pane frame].size.height - expectedSize.height) < 0.5,
                  "%s (%s): pane size %gx%g expected %gx%g",
                  label, stepName, [pane frame].size.width, [pane frame].size.height,
                  expectedSize.width, expectedSize.height);
        }
    }

    [window close];
    [window release];
}

// A constrained single pane keeps its holding priority on the PreferredSize/FallbackSize constraints (macOS 10.14.4 and
// 26.7.3, also above the 500 of the window size).
static void runHoldingPriority(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1300, 1200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    NSView *host = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [[window contentView] addSubview: host];
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 1124)] autorelease];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSView *pane = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1188, 500)] autorelease];
    [pane setTranslatesAutoresizingMaskIntoConstraints: NO];
    [NSLayoutConstraint activateConstraints: @[
        [[pane widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
        [[pane heightAnchor] constraintGreaterThanOrEqualToConstant: 200]
    ]];
    [split addSubview: pane];
    [split setHoldingPriority: 600 forSubviewAtIndex: 0];
    [host addSubview: split];
    [window layoutIfNeeded];

    NSLayoutConstraint *pref = findConstraint(split, @"NSSplitView.PreferredSize.0");
    NSLayoutConstraint *fall = findConstraint(split, @"NSSplitView.FallbackSize.0");
    CHECK(pref != nil && fabs([pref priority] - 600) < 0.5, "holding priority 600: PreferredSize.0 priority %g",
          pref ? [pref priority] : -1.0);
    CHECK(fall != nil && fabs([fall priority] - 600) < 0.5, "holding priority 600: FallbackSize.0 priority %g",
          fall ? [fall priority] : -1.0);
    CHECK(fabs([split frame].size.height - 500) < 0.5, "holding priority 600: split height %g expected 500",
          [split frame].size.height);
    [window close];
    [window release];
}

static void runWindowConstrainedOverride(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 674, 447)
                                              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setReleasedWhenClosed: NO];

    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 674, 447)] autorelease];
    [split setVertical: NO];
    [split setDividerStyle: NSSplitViewDividerStyleThin];

    NSView *top = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 674, 100)] autorelease];
    NSView *bar = [[[NSView alloc] initWithFrame: NSMakeRect(0, 101, 674, 71)] autorelease];
    [top setTranslatesAutoresizingMaskIntoConstraints: NO];
    [bar setTranslatesAutoresizingMaskIntoConstraints: NO];
    [NSLayoutConstraint activateConstraints: @[
        [[bar heightAnchor] constraintEqualToConstant: 71]
    ]];
    [split addSubview: top];
    [split addSubview: bar];
    [w setContentView: split];
    [w layoutIfNeeded];

    NSSize content = [w contentRectForFrameRect: [w frame]].size;
    CHECK(fabs(content.width - 674) < 0.5 && fabs(content.height - 447) < 0.5,
          "window override: content size %gx%g expected 674x447", content.width, content.height);
    CHECK(fabs([bar frame].size.height - 71) < 0.5,
          "window override: bar height %g expected 71", [bar frame].size.height);
    CHECK(fabs([top frame].size.height - 375) < 0.5,
          "window override: top height %g expected 375", [top frame].size.height);

    [w close];
    [w release];
}

static void runMultiPane490AndCollapsed(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 601)
                                              styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setReleasedWhenClosed: NO];

    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 500, 301)] autorelease];
    [split setVertical: NO];
    [split setDividerStyle: NSSplitViewDividerStyleThin];
    [split setTranslatesAutoresizingMaskIntoConstraints: NO];

    NSView *p0 = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 100)] autorelease];
    NSView *p1 = [[[NSView alloc] initWithFrame: NSMakeRect(0, 101, 500, 200)] autorelease];
    [p0 setTranslatesAutoresizingMaskIntoConstraints: NO];
    [p1 setTranslatesAutoresizingMaskIntoConstraints: NO];
    [split addSubview: p0];
    [split addSubview: p1];
    [split setHoldingPriority: 490 forSubviewAtIndex: 0];
    [split setHoldingPriority: 490 forSubviewAtIndex: 1];
    [w setContentView: split];
    [w layoutIfNeeded];

    // tie (400) must beat PreferredSize/FallbackSize (clamped < 400), and window (500) must hold 601
    CHECK(fabs([split frame].size.height - 601) < 0.5,
          "multi-pane 490: split height %g expected 601", [split frame].size.height);
    CHECK(fabs([p0 frame].size.height - 200) < 1.0,
          "multi-pane 490: p0 height %g expected 200", [p0 frame].size.height);
    CHECK(fabs([p1 frame].size.height - 400) < 1.0,
          "multi-pane 490: p1 height %g expected 400", [p1 frame].size.height);

    // A holding priority above 1000 is accepted and stored as given on macOS 10.14.4 and 26.7.3 (0 and negative values
    // raise there, so they are not exercised); the generated constraints clamp it.
    [split setHoldingPriority: 1500 forSubviewAtIndex: 0];
    [split setNeedsUpdateConstraints: YES];
    [w layoutIfNeeded];
    CHECK(fabs([split frame].size.height - 601) < 0.5,
          "priority 1500: layout completes safely");

    [w close];
    [w release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        runP28Case(YES, NO, NO);
        runP28Case(YES, YES, NO);
        runP28Case(NO, NO, NO);
        runP28Case(NO, YES, NO);
        runP28Case(NO, YES, YES);
        runHoldingPriority();
        runWindowConstrainedOverride();
        runMultiPane490AndCollapsed();
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
