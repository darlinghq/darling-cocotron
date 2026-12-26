// Copyright (C) 2026 Darling Developers
//
// The accessory views of an NSSplitViewItem (macOS 26): the lists and their methods, and where Darling puts the views. The
// placement is Darling's own (accessories take their height from the item's view); it has not been run on macOS, where the
// view is taken to extend under its accessories, so the frame checks are not expected to hold there. That a controller
// listed twice is taken once, and the names of the exceptions, are guesses too.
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

// A view with a height of its own, as a label has one.
@interface IntrinsicView : NSView {
@public
    CGFloat height;
}
@end
@implementation IntrinsicView
- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, height);
}
@end

// Fills the superview with the view.
static void fill(NSView *view, NSView *superview) {
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [superview addSubview: view];
    [NSLayoutConstraint activateConstraints: @[
        [[view leadingAnchor] constraintEqualToAnchor: [superview leadingAnchor]],
        [[view trailingAnchor] constraintEqualToAnchor: [superview trailingAnchor]],
        [[view topAnchor] constraintEqualToAnchor: [superview topAnchor]],
        [[view bottomAnchor] constraintEqualToAnchor: [superview bottomAnchor]]]];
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
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
                                                        backing: NSBackingStoreBuffered defer: YES];
        [window setContentView: [svc view]];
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
        CHECK([[top view] window] == window && [[top view] isDescendantOf: wrapper]);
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
        CHECK(NSHeight([[bottom view] frame]) == 30);
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 380));

        [item setTopAlignedAccessoryViewControllers: @[]];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 400));

        // Two at the bottom: the list runs from top to bottom.
        item.bottomAlignedAccessoryViewControllers = @[bottom, second];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed([second view], wrapper, 0, 10) && placed([bottom view], wrapper, 10, 30));
        CHECK(placed(content, wrapper, 40, 360));

        // A list with a controller twice takes it once; a list that raises leaves the old one.
        item.bottomAlignedAccessoryViewControllers = @[second, second];
        CHECK(([[item bottomAlignedAccessoryViewControllers] isEqual: @[second]]));
        CHECK(raises(NSInvalidArgumentException, ^{ item.bottomAlignedAccessoryViewControllers = (id) @[bottom, @"no"]; }));
        CHECK(([[item bottomAlignedAccessoryViewControllers] isEqual: @[second]]));

        // To another item.
        NSViewController *otherPane = [[NSViewController alloc] init];
        [otherPane setView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)]];
        NSSplitViewItem *other = [NSSplitViewItem splitViewItemWithViewController: otherPane];
        [other addTopAlignedAccessoryViewController: second];
        CHECK([[item bottomAlignedAccessoryViewControllers] count] == 0 && [[second view] isDescendantOf: wrapper] == NO);
        CHECK(([[other topAlignedAccessoryViewControllers] isEqual: @[second]]));
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 400));

        // Constrained content and no frame, added before there is content; then its height changes; then hidden.
        NSSplitViewItemAccessoryViewController *late = accessory(0);
        [item addTopAlignedAccessoryViewController: late];
        IntrinsicView *label = [[IntrinsicView alloc] initWithFrame: NSZeroRect];
        label->height = 40;
        fill(label, [late view]);
        [label invalidateIntrinsicContentSize];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed([late view], wrapper, 360, 40) && placed(content, wrapper, 0, 360));
        label->height = 25;
        [label invalidateIntrinsicContentSize];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 375));
        [late setHidden: YES];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed(content, wrapper, 0, 400) && NSHeight([[late view] frame]) == 25);
        [late setHidden: NO];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed([late view], wrapper, 375, 25) && placed(content, wrapper, 0, 375));

        // The same content there from the start, in a view without a frame.
        NSSplitViewItemAccessoryViewController *constrained = accessory(0);
        IntrinsicView *inner = [[IntrinsicView alloc] initWithFrame: NSZeroRect];
        inner->height = 15;
        fill(inner, [constrained view]);
        item.topAlignedAccessoryViewControllers = @[constrained];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(placed([constrained view], wrapper, 385, 15));

        // The accessories follow the item to the view of another view controller.
        NSViewController *newPane = [[NSViewController alloc] init];
        NSView *newContent = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [newPane setView: newContent];
        [svc removeSplitViewItem: item];
        [item setViewController: newPane];
        [svc addSplitViewItem: item];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK([[constrained view] isDescendantOf: [newContent superview]]);
        CHECK(placed(newContent, [newContent superview], 0, NSHeight([[newContent superview] bounds]) - 15));

        // Collapsed and expanded, next to another item.
        NSView *barWrapper = [newContent superview];
        [svc addSplitViewItem: other];
        [[svc view] layoutSubtreeIfNeeded];
        [item setCollapsed: YES];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK([barWrapper isHidden]);
        [item setCollapsed: NO];
        [[svc view] layoutSubtreeIfNeeded];
        CHECK(![barWrapper isHidden] && NSHeight([barWrapper bounds]) > 15);
        CHECK(placed([constrained view], barWrapper, NSHeight([barWrapper bounds]) - 15, 15));
        CHECK(placed(newContent, barWrapper, 0, NSHeight([barWrapper bounds]) - 15));
    }
    if (failures)
        return 1;
    printf("PASS: splitview item accessories\n");
    return 0;
}
