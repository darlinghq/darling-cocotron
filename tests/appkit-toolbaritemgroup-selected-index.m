// Copyright (C) 2026 fr4nck
//
// NSToolbarItemGroup selectedIndex. The documentation (macOS 10.15) declares it as a read-write NSInteger
// property, the index of the most recently selected subitem of a grouped toolbar item. It gives no default and
// says nothing about an index outside the subitems, so this test does not check the default, an out-of-range
// value or a copy.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbaritemgroup-selected-index.m
// Not covered: any effect on how the group is displayed (the value is only stored). On master the selectors do
// not exist: with ARC the test does not compile against master's header, without ARC the first call raises an
// unrecognized selector.
#import <AppKit/AppKit.h>
#include <stdio.h>

// the property is macOS 10.15 API; the guest has it whatever the build's deployment target is
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// An application subclass whose setter wraps the superclass one (the failing receiver in a real application was a
// subclass).
@interface MyGroup : NSToolbarItemGroup
- (void)setSelectedIndex:(NSInteger)index;
@end
@implementation MyGroup
- (void)setSelectedIndex:(NSInteger)index {
    (void)[self selectedIndex];
    [super setSelectedIndex:index];
}
@end

static void checkRoundTrip(NSToolbarItemGroup *group) {
    NSInteger cases[] = { 1, 2, 0, 3, 1 };
    for (int i = 0; i < 5; i++) {
        [group setSelectedIndex:cases[i]];
        CHECK([group selectedIndex] == cases[i]);
    }

    // the value and the group's other state do not overwrite one another
    [group setSelectedIndex:2];
    [group setSelectionMode:NSToolbarItemGroupSelectionModeMomentary];
    [group setControlRepresentation:NSToolbarItemGroupControlRepresentationCollapsed];
    [group setLabel:@"Navigate"];
    [group setSubitems:@[]];
    CHECK([group selectedIndex] == 2);
    [group setSelectedIndex:1];
    CHECK([group selectionMode] == NSToolbarItemGroupSelectionModeMomentary);
    CHECK([group controlRepresentation] == NSToolbarItemGroupControlRepresentationCollapsed);
    CHECK([[group label] isEqualToString:@"Navigate"]);
    [group setSelectionMode:NSToolbarItemGroupSelectionModeSelectAny];
    [group setControlRepresentation:NSToolbarItemGroupControlRepresentationExpanded];
    CHECK([group selectedIndex] == 1);
}

int main(void) {
    @autoreleasepool {
        CHECK([NSToolbarItemGroup instancesRespondToSelector:@selector(selectedIndex)]);
        CHECK([NSToolbarItemGroup instancesRespondToSelector:@selector(setSelectedIndex:)]);

        NSToolbarItemGroup *plain = [[NSToolbarItemGroup alloc] initWithItemIdentifier:@"P"];
        checkRoundTrip(plain);

        NSToolbarItemGroup *made = [NSToolbarItemGroup
            groupWithItemIdentifier:@"F" images:@[ [[NSImage alloc] initWithSize:NSMakeSize(8, 8)] ]
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:nil target:nil action:NULL];
        checkRoundTrip(made);

        MyGroup *mine = [[MyGroup alloc] initWithItemIdentifier:@"S"];
        checkRoundTrip(mine);

        // groups do not share the value
        NSToolbarItemGroup *first = [[NSToolbarItemGroup alloc] initWithItemIdentifier:@"A"];
        NSToolbarItemGroup *second = [[NSToolbarItemGroup alloc] initWithItemIdentifier:@"B"];
        [first setSelectedIndex:3];
        [second setSelectedIndex:1];
        CHECK([first selectedIndex] == 3);
        CHECK([second selectedIndex] == 1);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
