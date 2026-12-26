// Copyright (C) 2026 Darling Developers
//
// The accessory views of an NSSplitViewItem (macOS 26): the lists and their methods, and where Darling puts the views. The
// placement is Darling's own (accessories take their height from the item's view); it has not been run on macOS, where the
// view extends under its accessories, so the frame checks are not expected to hold there.
// Build: clang -fobjc-arc -framework AppKit appkit-splitviewitem-accessories.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSSplitViewItemAccessoryViewController *accessory(CGFloat height) {
    NSSplitViewItemAccessoryViewController *controller = [[NSSplitViewItemAccessoryViewController alloc] init];
    [controller setView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, height)]];
    return controller;
}

// The frame of a view in the coordinates of the wrapper of the item's view.
static BOOL placed(NSView *view, NSView *wrapper, CGFloat y, CGFloat height) {
    NSRect frame = [view convertRect: [view bounds] toView: wrapper];
    return NSMinY(frame) == y && NSHeight(frame) == height && NSWidth(frame) == NSWidth([wrapper bounds]) && NSMinX(frame) == 0;
}

static BOOL raises(NSString *name, void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: name];
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSplitViewController *svc = [[NSSplitViewController alloc] init];
        NSViewController *pane = [[NSViewController alloc] init];
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [pane setView: content];
        NSSplitViewItem *item = [NSSplitViewItem splitViewItemWithViewController: pane];
        CHECK([[item topAlignedAccessoryViewControllers] count] == 0 && [[item bottomAlignedAccessoryViewControllers] count] == 0);

        // Added before the item has a wrapper.
        NSSplitViewItemAccessoryViewController *bottom = accessory(30), *top = accessory(20), *second = accessory(10);
        [item addBottomAlignedAccessoryViewController: bottom];
        [svc addSplitViewItem: item];
        [[svc view] setFrameSize: NSMakeSize(400, 300)];
        [[svc view] layoutSubtreeIfNeeded];
        NSView *wrapper = [content superview];
        CHECK(NSHeight([wrapper bounds]) == 300);
        CHECK(placed([bottom view], wrapper, 0, 30));
        CHECK(placed(content, wrapper, 30, 270));

        [item addTopAlignedAccessoryViewController: top];
        [item insertTopAlignedAccessoryViewController: second atIndex: 0];
        CHECK(([[item topAlignedAccessoryViewControllers] isEqual: @[second, top]]));
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed([second view], wrapper, 290, 10));
        CHECK(placed([top view], wrapper, 270, 20));
        CHECK(placed(content, wrapper, 30, 240));

        [[svc view] setFrameSize: NSMakeSize(500, 400)];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(NSWidth([wrapper bounds]) == 500);
        CHECK(placed([second view], wrapper, 390, 10));
        CHECK(placed([bottom view], wrapper, 0, 30));
        CHECK(placed(content, wrapper, 30, 340));

        [top setHidden: YES];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK([[top view] window] == [content window] && [[top view] isDescendantOf: wrapper]);
        CHECK(placed(content, wrapper, 30, 360));
        [top setHidden: NO];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 30, 340));

        CHECK(raises(NSRangeException, ^{ [item removeTopAlignedAccessoryViewControllerAtIndex: 2]; }));
        CHECK(raises(NSRangeException, ^{ [item insertBottomAlignedAccessoryViewController: accessory(5) atIndex: 2]; }));
        [item removeTopAlignedAccessoryViewControllerAtIndex: 0];
        CHECK(([[item topAlignedAccessoryViewControllers] isEqual: @[top]]) && [[second view] superview] == nil);
        [bottom removeFromParentViewController];
        CHECK([[item bottomAlignedAccessoryViewControllers] count] == 0 && [[bottom view] superview] == nil);
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 380));

        [item setTopAlignedAccessoryViewControllers: @[]];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 400));
    }
    if (failures)
        return 1;
    printf("PASS: splitview item accessories\n");
    return 0;
}
