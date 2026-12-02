// Copyright (C) 2026 fr4nck
//
// NSSplitViewItem minimumThickness and maximumThickness (macOS 10.11): the thinnest and thickest an item may be when the user
// drags a divider. A saved layout is restored with -setPosition:ofDividerAtIndex:; the controller stored the limits and applied none, so panes came
// out as equal parts. Observed on macOS 26.7.3 and Mac OS X 10.14.4 (identical): the controller is the delegate of its split view
// and the limits clamp the position of the divider next to the item, also through -setPosition:ofDividerAtIndex:. The test checks that on a controller with two items:
// the first from 100 to 200 thick, the second at least 50, and on a controller with three items whose last is at most 100 thick, also
// after the layout pass of a resize. It does not check a split view the application set or collapsed items.
// Build: clang -fobjc-arc -framework AppKit appkit-splitviewcontroller-thickness-limits.m
// Not covered: window resizing, holding priorities. On master the divider goes wherever it is asked to.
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
        (void)[controller view];

        NSSplitViewItem *first = [NSSplitViewItem splitViewItemWithViewController:controllerWithView()];
        NSSplitViewItem *second = [NSSplitViewItem splitViewItemWithViewController:controllerWithView()];
        [first setMinimumThickness:100];
        [first setMaximumThickness:200];
        [second setMinimumThickness:50];
        [controller addSplitViewItem:first];
        [controller addSplitViewItem:second];
        [split setDividerStyle:NSSplitViewDividerStyleThin];
        [split setFrame:NSMakeRect(0, 0, 401, 100)];
        [split adjustSubviews];

        CHECK([split delegate] == (id)controller);

        NSView *firstView = [[first viewController] view];
        NSView *secondView = [[second viewController] view];

        [split setPosition:350 ofDividerAtIndex:0];
        CHECK(NSWidth([firstView frame]) == 200);          // the first is at most 200 thick
        [split setPosition:30 ofDividerAtIndex:0];
        CHECK(NSWidth([firstView frame]) == 100);          // and at least 100
        [split setPosition:150 ofDividerAtIndex:0];
        CHECK(NSWidth([firstView frame]) == 150);          // in between it goes where asked
        CHECK(NSWidth([secondView frame]) >= 50);

        // a layout pass honors the limits too: three items, the last at most 100 thick, in a split view of 901 points
        NSSplitViewController *three = [[NSSplitViewController alloc] init];
        NSSplitView *threeSplit = [three splitView];
        (void)[three view];
        NSSplitViewItem *a = [NSSplitViewItem splitViewItemWithViewController:controllerWithView()];
        NSSplitViewItem *b = [NSSplitViewItem splitViewItemWithViewController:controllerWithView()];
        NSSplitViewItem *c = [NSSplitViewItem splitViewItemWithViewController:controllerWithView()];
        [c setMaximumThickness:100];
        [three addSplitViewItem:a];
        [three addSplitViewItem:b];
        [three addSplitViewItem:c];
        [threeSplit setDividerStyle:NSSplitViewDividerStyleThin];
        [threeSplit setFrame:NSMakeRect(0, 0, 902, 100)];
        [threeSplit adjustSubviews];
        CHECK(NSWidth([[[c viewController] view] frame]) <= 100);
        CHECK(NSWidth([[[a viewController] view] frame]) + NSWidth([[[b viewController] view] frame]) +
              NSWidth([[[c viewController] view] frame]) + 2 == 902);   // the rest went to the other items
        [threeSplit setFrame:NSMakeRect(0, 0, 1202, 100)];
        [threeSplit adjustSubviews];
        CHECK(NSWidth([[[c viewController] view] frame]) <= 100);

        // the controller as the split view's delegate has no additional grabbable rectangle for a divider (and is not a stub)
        CHECK(NSIsEmptyRect([(id)controller splitView:split additionalEffectiveRectOfDividerAtIndex:0]));

        // -setSplitView: makes the controller the delegate of the split view, replacing the application's delegate (as on macOS)
        NSSplitViewController *other = [[NSSplitViewController alloc] init];
        NSSplitView *mine = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        id delegate = [NSObject new];
        [mine setDelegate:delegate];
        [other setSplitView:mine];
        CHECK([mine delegate] == (id)other);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
