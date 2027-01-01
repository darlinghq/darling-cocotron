// Copyright (C) 2026 Lubos Dolezel
//
// A pop-up button keeps its menu and selection through a keyed archive (the results are those of macOS 26.7.3,
// black-box observation). Prints PASS, or the failures with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

static id copyThroughArchive(id object) {
    return [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: object]];
}

static void checkPopUp(NSPopUpButtonCell *cell) {
    CHECK([cell numberOfItems] == 3, "the items");
    CHECK([cell indexOfSelectedItem] == 1 && [[[cell selectedItem] title] isEqualToString: @"B"] &&
          [[cell title] isEqualToString: @"B"], "the selection");
    CHECK([[cell selectedItem] tag] == 7, "the tag");
    CHECK([[cell itemAtIndex: 1] state] == NSControlStateValueOn &&
          [[cell itemAtIndex: 0] state] == NSControlStateValueOff, "the states");
    CHECK([[cell itemAtIndex: 0] target] == cell, "the items are the decoded cell's");
    CHECK(![cell pullsDown] && [cell usesItemFromMenu] && [cell altersStateOfSelectedItem], "the flags");
    CHECK([cell preferredEdge] == NSMaxXEdge && [cell arrowPosition] == NSPopUpArrowAtBottom, "edge and arrow");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSPopUpButton *button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 26) pullsDown: NO] autorelease];
        [button addItemsWithTitles: [NSArray arrayWithObjects: @"A", @"B", @"C", nil]];
        [[button itemAtIndex: 1] setTag: 7];
        [button selectItemAtIndex: 1];
        [button setPreferredEdge: NSMaxXEdge];
        [[button cell] setArrowPosition: NSPopUpArrowAtBottom];

        checkPopUp(copyThroughArchive([button cell]));
        NSPopUpButton *decoded = copyThroughArchive(button);
        CHECK([decoded isKindOfClass: [NSPopUpButton class]], "the button");
        checkPopUp([decoded cell]);

        NSMenu *menu = [[[NSMenu alloc] initWithTitle: @"m"] autorelease];
        NSMenuItem *item = [menu addItemWithTitle: @"i" action: NULL keyEquivalent: @""];
        [item setState: NSControlStateValueMixed];
        [item setIndentationLevel: 2];
        [item setHidden: YES];
        [menu addItem: [NSMenuItem separatorItem]];
        menu = copyThroughArchive(menu);
        item = [menu itemAtIndex: 0];
        CHECK([item state] == NSControlStateValueMixed && [item indentationLevel] == 2 && [item isHidden],
              "an item's state, indentation and hidden flag");
        CHECK([[menu itemAtIndex: 1] isSeparatorItem], "a separator");

        NSPopUpButtonCell *cell = copyThroughArchive(
                [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES] autorelease]);
        CHECK([cell pullsDown] && [cell numberOfItems] == 0 && [cell indexOfSelectedItem] == -1, "an empty pull-down");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
