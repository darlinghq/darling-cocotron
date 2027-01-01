// Copyright (C) 2026 Lubos Dolezel
//
// What -setTitle: does to the items and the selection of a pop-up button that is not a pull-down (the results are those of
// macOS 26.7.3 and 10.14.4, black-box observation). Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

static NSPopUpButton *popUp(NSArray *titles) {
    NSPopUpButton *button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24) pullsDown: NO] autorelease];
    [button addItemsWithTitles: titles];
    return button;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        for (NSString *title in [NSArray arrayWithObjects: @"", @"x", nil]) {
            NSPopUpButton *empty = popUp([NSArray array]);
            [empty setTitle: title];
            CHECK([empty numberOfItems] == 0 && [empty indexOfSelectedItem] == -1, "no item added to an empty pop-up");
            [[empty cell] setTitle: title];
            CHECK([empty numberOfItems] == 0, "nor by the cell");
        }

        // as a toolkit does: an empty menu, an empty title, then the items
        NSPopUpButton *button = popUp([NSArray array]);
        [button setMenu: [[[NSMenu alloc] initWithTitle: @""] autorelease]];
        [button setTitle: @""];
        [[button menu] insertItemWithTitle: @"A" action: NULL keyEquivalent: @"" atIndex: 0];
        CHECK([button numberOfItems] == 1 && [button indexOfSelectedItem] == 0, "only the inserted item is there");

        NSArray *two = [NSArray arrayWithObjects: @"A", @"B", nil];
        button = popUp(two);
        [button setTitle: @""];
        CHECK([button numberOfItems] == 2 && [button indexOfSelectedItem] == -1, "an empty title deselects");
        [button setTitle: @"B"];
        CHECK([button numberOfItems] == 2 && [button indexOfSelectedItem] == 1, "a known title selects its item");
        [button setTitle: @"x"];
        CHECK([button numberOfItems] == 3 && [button indexOfSelectedItem] == 2, "an unknown title adds an item");

        printf("%s\n", failures ? "FAILED" : "PASS: appkit-popup-set-title");
    }
    return failures != 0;
}
