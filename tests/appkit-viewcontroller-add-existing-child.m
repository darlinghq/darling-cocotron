// Copyright (C) 2026 Lubos Dolezel
//
// Adding a view controller to a parent that has it already: the children keep their order. A child of another parent moves.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define EXPECT(condition, what)                                                                     \
    do {                                                                                            \
        BOOL ok = NO;                                                                               \
        @try {                                                                                      \
            ok = (condition);                                                                       \
        } @catch (NSException *e) {                                                                 \
            printf("  %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);                   \
        }                                                                                           \
        printf("%s: %s\n", ok ? "PASS" : "FAIL", what);                                             \
        failures += !ok;                                                                            \
    } while (0)

static NSViewController *named(NSString *name) {
    NSViewController *controller = [[NSViewController alloc] init];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease]];
    [controller setTitle: name];
    return controller;
}

static NSString *children(NSViewController *parent) {
    return [[[parent childViewControllers] valueForKey: @"title"] componentsJoinedByString: @","];
}

static BOOL childrenAre(NSViewController *parent, NSString *expected) {
    if ([children(parent) isEqualToString: expected])
        return YES;
    printf("  children: %s\n", [children(parent) UTF8String]);
    return NO;
}

static NSViewController *parentOf(NSArray *controllers) {
    NSViewController *parent = named(@"parent");
    for (NSViewController *child in controllers)
        [parent addChildViewController: child];
    return parent;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSViewController *a = named(@"a"), *b = named(@"b"), *c = named(@"c");
        NSViewController *parent = parentOf([NSArray arrayWithObjects: a, b, c, nil]);

        EXPECT(([parent addChildViewController: a], childrenAre(parent, @"a,b,c")), "adding the first child again");
        EXPECT(([parent addChildViewController: c], childrenAre(parent, @"a,b,c")), "adding the last child again");
        for (NSInteger index = 0; index <= 3; index++)
            EXPECT(([parent insertChildViewController: a atIndex: index], childrenAre(parent, @"a,b,c")),
                   "inserting the first child again keeps its place");
        EXPECT([a parentViewController] == parent, "it still has its parent");

        BOOL raised = NO;
        @try {
            [parent insertChildViewController: a atIndex: 9];
        } @catch (NSException *e) {
            raised = YES;
        }
        EXPECT(raised && childrenAre(parent, @"a,b,c"), "an index past the end raises for a child as well");

        EXPECT(([parent setChildViewControllers: [NSArray arrayWithObjects: c, c, a, nil]], childrenAre(parent, @"c,a")),
               "a controller that is twice in the new children is there once");
        EXPECT([b parentViewController] == nil, "one that is not among them has no parent");

        NSViewController *other = parentOf([NSArray arrayWithObject: b]);
        EXPECT(([other insertChildViewController: a atIndex: 0], childrenAre(other, @"a,b") && childrenAre(parent, @"c")),
               "a child of another parent moves");
        EXPECT([a parentViewController] == other, "and has the new parent");

        NSViewController *d = named(@"d"), *e = named(@"e");
        NSSplitViewController *split = [[NSSplitViewController alloc] init];
        [split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: d]];
        [split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: e]];
        NSArray *items = [split splitViewItems];
        EXPECT(([split addChildViewController: d], childrenAre(split, @"d,e") && [[split splitViewItems] isEqual: items]),
               "split view controller: adding a child again");
        EXPECT(([split addSplitViewItem: [items objectAtIndex: 0]],
                childrenAre(split, @"d,e") && [[split splitViewItems] isEqual: items]),
               "split view controller: adding an item again");
        EXPECT(([split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: d]],
                childrenAre(split, @"d,e") && [[split splitViewItems] isEqual: items]),
               "split view controller: adding another item for the same controller");

        NSViewController *f = named(@"f"), *g = named(@"g");
        NSTabViewController *tabs = [[NSTabViewController alloc] init];
        [tabs addTabViewItem: [NSTabViewItem tabViewItemWithViewController: f]];
        [tabs addTabViewItem: [NSTabViewItem tabViewItemWithViewController: g]];
        items = [tabs tabViewItems];
        EXPECT(([tabs addChildViewController: f], childrenAre(tabs, @"f,g") && [[tabs tabViewItems] isEqual: items]),
               "tab view controller: adding a child again");
        EXPECT(([tabs addTabViewItem: [items objectAtIndex: 0]],
                childrenAre(tabs, @"f,g") && [[tabs tabViewItems] isEqual: items]),
               "tab view controller: adding an item again");
        EXPECT(([tabs addTabViewItem: [NSTabViewItem tabViewItemWithViewController: f]],
                childrenAre(tabs, @"f,g") && [[tabs tabViewItems] isEqual: items]),
               "tab view controller: adding another item for the same controller");
        [tabs view];
        EXPECT([[tabs tabView] numberOfTabViewItems] == 2, "tab view controller: its tab view has two items");
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
