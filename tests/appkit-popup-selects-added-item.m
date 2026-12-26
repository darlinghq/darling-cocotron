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

#define UID(n) @"<dict><key>CF$UID</key><integer>" #n @"</integer></dict>"
#define CLASS(name) @"<dict><key>$classname</key><string>" name @"</string><key>$classes</key><array><string>" name \
        @"</string><string>NSObject</string></array></dict>"

// A keyed archive of a pop-up button cell with an empty menu, as a nib holds it (NSPopUpButtonCell cannot be encoded here)
static NSString *const emptyCellArchive =
    @"<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>"
    @"<key>$archiver</key><string>NSKeyedArchiver</string><key>$version</key><integer>100000</integer>"
    @"<key>$top</key><dict><key>root</key>" UID(1) @"</dict><key>$objects</key><array><string>$null</string>"
    @"<dict><key>$class</key>" UID(2) @"<key>NSMenu</key>" UID(3) @"<key>NSUsesItemFromMenu</key><true/><key>NSAltersState</key><true/></dict>"
    CLASS(@"NSPopUpButtonCell")
    @"<dict><key>$class</key>" UID(4) @"<key>NSMenuItems</key>" UID(5) @"</dict>"
    CLASS(@"NSMenu")
    @"<dict><key>$class</key>" UID(6) @"<key>NS.objects</key><array/></dict>"
    CLASS(@"NSMutableArray")
    @"</array></dict></plist>";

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

        cell = [NSKeyedUnarchiver unarchiveObjectWithData: [emptyCellArchive dataUsingEncoding: NSUTF8StringEncoding]];
        CHECK([cell menu] != nil && [cell indexOfSelectedItem] == -1, "a decoded cell without items");
        add(cell, @"D");
        CHECK(selected(cell, 0, @"D"), "an item added to a decoded cell");

        cell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES] autorelease];
        add(cell, @"P");
        CHECK([cell indexOfSelectedItem] == -1, "a pull-down selects nothing");
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
