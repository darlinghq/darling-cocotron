// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Darling Developers
//
// +[NSToolbarItemGroup groupWithItemIdentifier:titles:selectionMode:labels:target:action:]
// (macOS 10.15 public AppKit API).
// Build: clang -fobjc-arc -framework AppKit appkit-toolbaritemgroup-titles.m
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface TitlesActionTarget : NSObject
- (void)hit:(id)sender;
@end
@implementation TitlesActionTarget
- (void)hit:(id)sender {}
@end

@interface MyTitlesGroup : NSToolbarItemGroup
@end
@implementation MyTitlesGroup
@end

int main(void) {
    @autoreleasepool {
        CHECK([NSToolbarItemGroup respondsToSelector:
            @selector(groupWithItemIdentifier:titles:selectionMode:labels:target:action:)]);

        TitlesActionTarget *target = [TitlesActionTarget new];
        NSArray *titles = @[ @"Alpha", @"Beta", @"Gamma" ];
        NSArray *labels = @[ @"One", @"Two", @"Three" ];

        NSToolbarItemGroup *group = [NSToolbarItemGroup
            groupWithItemIdentifier:@"TitlesGroup" titles:titles
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:labels target:target action:@selector(hit:)];
        CHECK(group != nil);
        CHECK([group isMemberOfClass:[NSToolbarItemGroup class]]);
        CHECK([[group itemIdentifier] isEqualToString:@"TitlesGroup"]);
        CHECK([group selectionMode] == NSToolbarItemGroupSelectionModeSelectOne);
        CHECK([group target] == target);
        CHECK([group action] == @selector(hit:));
        CHECK([group view] == nil);
        CHECK([group tag] == -1);
        CHECK([group isEnabled]);
        CHECK([group selectedIndex] == -1);
        CHECK([[group label] length] == 0);
        CHECK([group toolbar] == nil);

        NSArray *subitems = [group subitems];
        CHECK([subitems count] == 3);
        NSMutableSet *identifiers = [NSMutableSet setWithObject:[group itemIdentifier]];
        for (NSUInteger i = 0; i < [subitems count]; i++) {
            NSToolbarItem *subitem = subitems[i];
            CHECK([subitem isKindOfClass:[NSToolbarItem class]]);
            CHECK([[subitem title] isEqualToString:titles[i]]);
            CHECK([subitem image] == nil);
            CHECK([[subitem label] isEqualToString:labels[i]]);
            CHECK([[subitem paletteLabel] isEqualToString:labels[i]]);
            CHECK([subitem toolbar] == nil);
            CHECK([subitem target] == nil);
            CHECK([subitem action] == NULL);
            [identifiers addObject:[subitem itemIdentifier]];
        }
        CHECK([identifiers count] == 4);
        CHECK(![[subitems[0] itemIdentifier] hasPrefix:@"TitlesGroup"]);
        CHECK([[subitems[0] itemIdentifier] length] > 0);

        // Selection modes
        NSToolbarItemGroupSelectionMode modes[] = {
            NSToolbarItemGroupSelectionModeSelectOne,
            NSToolbarItemGroupSelectionModeSelectAny,
            NSToolbarItemGroupSelectionModeMomentary };
        for (int i = 0; i < 3; i++) {
            NSToolbarItemGroup *g = [NSToolbarItemGroup
                groupWithItemIdentifier:@"M" titles:@[ @"Tab" ] selectionMode:modes[i]
                                 labels:nil target:nil action:NULL];
            CHECK([g selectionMode] == modes[i]);
            CHECK([[g subitems] count] == 1);
            CHECK([[[g subitems][0] title] isEqualToString:@"Tab"]);
            CHECK([[[g subitems][0] label] length] == 0);
        }

        // Fewer labels than titles and more labels than titles
        NSToolbarItemGroup *few = [NSToolbarItemGroup
            groupWithItemIdentifier:@"F" titles:titles
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:@[ @"A" ] target:nil action:NULL];
        CHECK([[few subitems] count] == 3);
        CHECK([[[few subitems][0] title] isEqualToString:@"Alpha"]);
        CHECK([[[few subitems][0] label] isEqualToString:@"A"]);
        CHECK([[[few subitems][2] title] isEqualToString:@"Gamma"]);
        CHECK([[[few subitems][2] label] length] == 0);

        NSToolbarItemGroup *many = [NSToolbarItemGroup
            groupWithItemIdentifier:@"G" titles:@[ @"Only" ]
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:labels target:nil action:NULL];
        CHECK([[many subitems] count] == 1);
        CHECK([[[many subitems][0] title] isEqualToString:@"Only"]);
        CHECK([[[many subitems][0] label] isEqualToString:@"One"]);

        // Empty, nil, and empty-string titles edge cases
        NSToolbarItemGroup *empty = [NSToolbarItemGroup
            groupWithItemIdentifier:@"E" titles:@[]
                      selectionMode:NSToolbarItemGroupSelectionModeMomentary
                             labels:@[] target:nil action:NULL];
        CHECK(empty != nil);
        CHECK([[empty subitems] count] == 0);

        NSArray *noTitles = nil;
        NSToolbarItemGroup *nilTitles = [NSToolbarItemGroup
            groupWithItemIdentifier:@"N" titles:noTitles
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:labels target:nil action:NULL];
        CHECK(nilTitles != nil);
        CHECK([[nilTitles subitems] count] == 0);

        NSToolbarItemGroup *blankTitle = [NSToolbarItemGroup
            groupWithItemIdentifier:@"B" titles:@[ @"" ]
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:@[ @"Blank" ] target:nil action:NULL];
        CHECK([[blankTitle subitems] count] == 1);
        CHECK([[[blankTitle subitems][0] title] length] == 0);
        CHECK([[[blankTitle subitems][0] label] isEqualToString:@"Blank"]);

        // Two groups made from the same arrays do not share subitems
        NSToolbarItemGroup *again = [NSToolbarItemGroup
            groupWithItemIdentifier:@"TitlesGroup" titles:titles
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:labels target:target action:@selector(hit:)];
        CHECK([again subitems][0] != [group subitems][0]);

        // Subclass receiver still produces an NSToolbarItemGroup
        NSToolbarItemGroup *mine = [MyTitlesGroup
            groupWithItemIdentifier:@"Mine" titles:titles
                      selectionMode:NSToolbarItemGroupSelectionModeSelectOne
                             labels:labels target:target action:@selector(hit:)];
        CHECK([mine isMemberOfClass:[NSToolbarItemGroup class]]);
        CHECK([[mine subitems] count] == 3);

        // selectedIndex works on titles-factory groups and raises past bounds
        [group setSelectedIndex:2];
        CHECK([group selectedIndex] == 2);
        [group setSelectedIndex:-1];
        CHECK([group selectedIndex] == 2);
        BOOL threw = NO;
        @try {
            [group setSelectedIndex:3];
        } @catch (NSException *ex) {
            threw = [[ex name] isEqualToString:NSRangeException];
        }
        CHECK(threw);

        // Copy owns its subitem copies and resets selection
        NSToolbarItemGroup *copy;
        NSArray *originalSubitems;
        @autoreleasepool {
            NSToolbarItemGroup *orig = [NSToolbarItemGroup
                groupWithItemIdentifier:@"Orig" titles:titles
                          selectionMode:NSToolbarItemGroupSelectionModeSelectAny
                                 labels:labels target:target action:@selector(hit:)];
            [orig setSelectedIndex:1];
            originalSubitems = [[orig subitems] copy];
            copy = [orig copy];
            CHECK([copy subitems] != [orig subitems]);
            CHECK([copy selectionMode] == NSToolbarItemGroupSelectionModeSelectOne);
            CHECK([copy selectedIndex] == -1);
        }
        CHECK([[copy subitems] count] == 3);
        CHECK([copy subitems][0] != originalSubitems[0]);
        CHECK([[[copy subitems][1] title] isEqualToString:@"Beta"]);
        CHECK([[[copy subitems][2] label] isEqualToString:@"Three"]);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
