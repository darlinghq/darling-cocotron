// Copyright (C) 2026 Lubos Dolezel
//
// The view of an NSSplitViewController is a container view (it translates its autoresizing mask, mask 0) with the split view
// inside it; the controller pins the split view to the container with four constraints owned by the container, identifiers
// NSSplitViewController.SplitView.Leading, Trailing, Top and Bottom, priority 749, constant 0. A host that frames the controller's
// view (Xcode's editor area adds it to its own container) therefore sizes the split view too, also when a pane of the split
// view has a >= 200 minimum, and a split view that no constraint names is not left to its Preferred width and the pane minimum.
// Observed on macOS 26.1 (tier 2, probe X26: svc.view is a plain NSView and S's superview, tamic YES, mask 0; the four
// constraints with these identifiers and priority 749, owner the container).
// Build: clang -fobjc-arc -framework AppKit appkit-splitviewcontroller-container.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// The four pins of X26: split view first for leading and top, container first for trailing and bottom (S.leading == c.leading,
// c.trailing == S.trailing, S.top == c.top, c.bottom == S.bottom), all equal, multiplier 1, constant 0, priority 749, owned by the container.
static void checkPins(NSView *container, NSView *split, NSUInteger expectedCount) {
    NSDictionary *spec = @{@"NSSplitViewController.SplitView.Leading": @[@(NSLayoutAttributeLeading), @YES],
                           @"NSSplitViewController.SplitView.Trailing": @[@(NSLayoutAttributeTrailing), @NO],
                           @"NSSplitViewController.SplitView.Top": @[@(NSLayoutAttributeTop), @YES],
                           @"NSSplitViewController.SplitView.Bottom": @[@(NSLayoutAttributeBottom), @NO]};
    NSMutableSet *seen = [NSMutableSet set];
    NSUInteger count = 0;
    for (NSLayoutConstraint *pin in [container constraints]) {
        NSString *identifier = [pin identifier];
        if (![identifier hasPrefix: @"NSSplitViewController.SplitView."])
            continue;
        count++;
        NSArray *want = spec[identifier];
        CHECK(want != nil);
        if (want == nil)
            continue;
        [seen addObject: identifier];
        BOOL splitFirst = [want[1] boolValue];
        CHECK([pin firstAttribute] == (NSLayoutAttribute)[want[0] integerValue] && [pin secondAttribute] == [pin firstAttribute]);
        CHECK([pin firstItem] == (splitFirst ? split : container) && [pin secondItem] == (splitFirst ? container : split));
        CHECK([pin relation] == NSLayoutRelationEqual && [pin multiplier] == 1 && [pin constant] == 0 && [pin priority] == 749);
    }
    CHECK(count == expectedCount && [seen count] == expectedCount);
}

int main(void) {
    @autoreleasepool {
        NSSplitViewController *svc = [[NSSplitViewController alloc] init];
        NSView *container = [svc view];
        NSSplitView *split = [svc splitView];
        CHECK(container != split);
        CHECK([split superview] == container);
        CHECK([container translatesAutoresizingMaskIntoConstraints]);
        CHECK(![split translatesAutoresizingMaskIntoConstraints]);
        CHECK([split autoresizingMask] == (NSViewWidthSizable | NSViewHeightSizable));   // 18, as macOS 26.1 reports (X26)

        checkPins(container, split, 4);

        // A pane with a >= 200 minimum, as in Xcode's editor area.
        NSViewController *pane = [[NSViewController alloc] init];
        NSView *paneView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        [content setTranslatesAutoresizingMaskIntoConstraints: NO];
        [paneView addSubview: content];
        [NSLayoutConstraint activateConstraints: @[
            [[content leadingAnchor] constraintEqualToAnchor: [paneView leadingAnchor]],
            [[content trailingAnchor] constraintEqualToAnchor: [paneView trailingAnchor]],
            [[content topAnchor] constraintEqualToAnchor: [paneView topAnchor]],
            [[content bottomAnchor] constraintEqualToAnchor: [paneView bottomAnchor]],
            [[content widthAnchor] constraintGreaterThanOrEqualToConstant: 200],
            [[content heightAnchor] constraintGreaterThanOrEqualToConstant: 200]]];
        [pane setView: paneView];
        [svc addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: pane]];

        // A split view set after the view loaded replaces the old one: the old one leaves the container with its pins, the new
        // one is inside it with exactly four pins and the item wrappers moved into it.
        NSView *wrapper = paneView;
        while (wrapper != nil && [wrapper superview] != split)
            wrapper = [wrapper superview];
        CHECK(wrapper != nil);
        NSSplitView *second = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        [svc setSplitView: second];
        CHECK([svc splitView] == second && [svc view] == container);
        CHECK([split superview] == nil && [second superview] == container);
        CHECK([wrapper superview] == second);
        checkPins(container, second, 4);
        for (NSLayoutConstraint *pin in [container constraints])
            CHECK([pin firstItem] != split && [pin secondItem] != split);
        // the view set to the split view itself is never put inside itself
        NSSplitViewController *own = [[NSSplitViewController alloc] init];
        NSSplitView *self_ = [own splitView];
        [own setView: self_];
        [own setSplitView: [[NSSplitView alloc] initWithFrame: NSZeroRect]];
        CHECK([self_ superview] == nil && [[self_ subviews] count] == 0);
        [own setSplitView: self_];
        CHECK([self_ superview] == nil && [[self_ subviews] count] == 0);
        [svc setSplitView: split];
        CHECK([split superview] == container && [second superview] == nil);
        checkPins(container, split, 4);

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1500, 1000) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        [window setReleasedWhenClosed: NO];
        NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1398, 900)];
        [[window contentView] addSubview: host];
        [container setFrame: NSMakeRect(0, 0, 1398, 900)];
        [host addSubview: container];
        [window layoutIfNeeded];
        CHECK(NSEqualSizes([container frame].size, NSMakeSize(1398, 900)));
        CHECK(NSEqualSizes([split frame].size, NSMakeSize(1398, 900)));

        // The container follows its host by its own frame; the split view follows the container.
        [container setFrame: NSMakeRect(0, 0, 1000, 700)];
        [window layoutIfNeeded];
        CHECK(NSEqualSizes([split frame].size, NSMakeSize(1000, 700)));
        [window close];
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
