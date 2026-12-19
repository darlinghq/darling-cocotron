// Copyright (C) 2026 fr4nck
//
// The split view an NSSplitViewController makes for itself lays its items out side by side (its dividers are vertical).
// An application that builds its window in code (DEVONthink 4 does) adds split view items to a controller it made with
// -init and takes the result as sidebar | content | inspector; with a horizontal split view the three panes were stacked and
// each was as wide as the window. The default is vertical (observed on Mac OS X 10.14.4 and macOS 26.7.3). The test checks that, and that two items added to a fresh
// controller end up side by side (the second starts to the right of the first, both at the top) and each with the height of
// the split view. It does not check a split view the application sets or one decoded from a nib.
// Build: clang -fobjc-arc -framework AppKit appkit-splitviewcontroller-default-orientation.m
// Not covered: sizes of the items (holding priorities). On master a fresh controller's split view is horizontal and the items are
// stacked.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSViewController *controllerWithView(void) {
    NSViewController *controller = [[NSViewController alloc] init];
    [controller setView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)]];
    return controller;
}

int main(void) {
    @autoreleasepool {
        NSSplitViewController *controller = [[NSSplitViewController alloc] init];
        NSSplitView *split = [controller splitView];
        CHECK([split isVertical]);
        NSView *container = [controller view];   // load the view first: it puts the split view in the controller's container view
        CHECK([split superview] == container);

        NSViewController *first = controllerWithView();
        NSViewController *second = controllerWithView();
        [controller addSplitViewItem:[NSSplitViewItem splitViewItemWithViewController:first]];
        [controller addSplitViewItem:[NSSplitViewItem splitViewItemWithViewController:second]];
        [split setFrame:NSMakeRect(0, 0, 301, 100)];
        [split adjustSubviews];

        // the arranged subviews are the wrappers of the item views
        NSRect a = [[[first view] superview] frame];
        NSRect b = [[[second view] superview] frame];
        CHECK(NSMinX(b) > NSMinX(a));
        CHECK(NSMinX(b) >= NSMaxX(a));
        CHECK(NSMinY(a) == NSMinY(b));
        CHECK(NSHeight(a) == NSHeight([split frame]));
        CHECK(NSHeight(b) == NSHeight([split frame]));
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
