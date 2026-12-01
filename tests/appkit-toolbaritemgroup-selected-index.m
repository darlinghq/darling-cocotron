// Copyright (C) 2026 fr4nck
//
// NSToolbarItemGroup selectedIndex (macOS 10.15): "the most recently selected item of the group, or -1 if nothing is
// selected" (NSToolbarItemGroup.h). The default, the effect of the setter, the exception for an index past the
// subitems, and the plain group that ignores the setter are QUIRKs of the original, observed black-box on macOS 26.7.3
// (tier 2; probes in vd-upstream/mac-probes/cr1201c/probe2.m and probe3.m): the setter of a group made by a factory
// stores an index inside the subitems, ignores a negative one and raises NSRangeException for one past them; the
// setter of a group made with -initWithItemIdentifier: does nothing, whatever the subitems are; a copy starts at -1.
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

static NSToolbarItemGroup *madeGroup(NSUInteger count) {
    NSMutableArray *images = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++)
        [images addObject:[[NSImage alloc] initWithSize:NSMakeSize(8, 8)]];
    return [NSToolbarItemGroup groupWithItemIdentifier:@"F" images:images
                                         selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                                                labels:nil target:nil action:NULL];
}

static BOOL raisesRange(NSToolbarItemGroup *group, NSInteger index) {
    @try {
        [group setSelectedIndex:index];
    } @catch (NSException *e) {
        return [[e name] isEqualToString:NSRangeException];
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        CHECK([NSToolbarItemGroup instancesRespondToSelector:@selector(selectedIndex)]);
        CHECK([NSToolbarItemGroup instancesRespondToSelector:@selector(setSelectedIndex:)]);

        // a group made by a factory
        NSToolbarItemGroup *made = madeGroup(3);
        CHECK([made selectedIndex] == -1);
        NSInteger cases[] = { 2, 1, 0, 2 };
        for (int i = 0; i < 4; i++) {
            [made setSelectedIndex:cases[i]];
            CHECK([made selectedIndex] == cases[i]);
        }
        [made setSelectedIndex:-1];
        CHECK([made selectedIndex] == 2);   // a negative index leaves the value as it was
        [made setSelectedIndex:-7];
        CHECK([made selectedIndex] == 2);
        CHECK(raisesRange(made, 3));
        CHECK(raisesRange(made, 99));
        CHECK([made selectedIndex] == 2);   // a refused index changes nothing

        // the value and the group's other state do not overwrite one another
        [made setSelectionMode:NSToolbarItemGroupSelectionModeMomentary];
        [made setControlRepresentation:NSToolbarItemGroupControlRepresentationCollapsed];
        [made setLabel:@"Navigate"];
        CHECK([made selectedIndex] == 2);
        [made setSelectedIndex:1];
        CHECK([made selectionMode] == NSToolbarItemGroupSelectionModeMomentary);
        CHECK([made controlRepresentation] == NSToolbarItemGroupControlRepresentationCollapsed);
        CHECK([[made label] isEqualToString:@"Navigate"]);
        [made setSelectionMode:NSToolbarItemGroupSelectionModeSelectAny];
        CHECK([made selectedIndex] == 1);

        // a copy starts at -1
        NSToolbarItemGroup *copy = [made copy];
        CHECK([copy selectedIndex] == -1);
        CHECK([made selectedIndex] == 1);

        // an empty group accepts no index
        CHECK(raisesRange(madeGroup(0), 0));

        // a group made with -initWithItemIdentifier: keeps nothing and raises nothing
        NSToolbarItemGroup *plain = [[NSToolbarItemGroup alloc] initWithItemIdentifier:@"P"];
        CHECK([plain selectedIndex] == -1);
        [plain setSelectedIndex:0];
        [plain setSelectedIndex:5];
        CHECK([plain selectedIndex] == -1);
        [plain setSubitems:@[ [[NSToolbarItem alloc] initWithItemIdentifier:@"x"],
                              [[NSToolbarItem alloc] initWithItemIdentifier:@"y"] ]];
        [plain setSelectedIndex:1];
        [plain setSelectedIndex:5];
        CHECK([plain selectedIndex] == -1);

        // a subclass whose setter calls the superclass one
        MyGroup *mine = [[MyGroup alloc] initWithItemIdentifier:@"S"];
        [mine setSelectedIndex:2];
        CHECK([mine selectedIndex] == -1);

        // groups do not share the value
        NSToolbarItemGroup *first = madeGroup(4);
        NSToolbarItemGroup *second = madeGroup(2);
        [first setSelectedIndex:3];
        [second setSelectedIndex:1];
        CHECK([first selectedIndex] == 3);
        CHECK([second selectedIndex] == 1);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
