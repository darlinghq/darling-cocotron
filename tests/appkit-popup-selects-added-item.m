// Copyright (C) 2026 Lubos Dolezel
//
// Which item a pop-up button cell has selected after items are added to its menu directly, and after an empty cell is
// decoded (the results are those of macOS 26.7.3, black-box observation). Prints PASS, or the failures with a non-zero
// status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

static void add(NSPopUpButtonCell *cell, NSString *title) {
    [[cell menu] addItemWithTitle: title action: NULL keyEquivalent: @""];
}

static BOOL selected(NSPopUpButtonCell *cell, NSInteger index, NSString *title) {
    return [cell indexOfSelectedItem] == index && [[[cell selectedItem] title] isEqualToString: title] &&
           [[cell title] isEqualToString: title];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSPopUpButtonCell *cell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];

        add(cell, @"A");
        CHECK(selected(cell, 0, @"A"), "the first item added to the menu");
        add(cell, @"B");
        CHECK(selected(cell, 0, @"A"), "a second item");
        [cell selectItem: nil];
        add(cell, @"C");
        CHECK(selected(cell, 0, @"A"), "an item added without a selection");
        [[cell menu] insertItemWithTitle: @"Z" action: NULL keyEquivalent: @"" atIndex: 0];
        CHECK(selected(cell, 1, @"A"), "the selection follows its item");

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:
                [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease]];
        cell = [NSKeyedUnarchiver unarchiveObjectWithData: data];
        CHECK([cell indexOfSelectedItem] == -1, "a decoded cell without items");
        add(cell, @"D");
        CHECK(selected(cell, 0, @"D"), "an item added to a decoded cell");

        cell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES] autorelease];
        add(cell, @"P");
        CHECK([cell indexOfSelectedItem] == -1, "a pull-down selects nothing");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
