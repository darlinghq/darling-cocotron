// Copyright (C) 2026 Lubos Dolezel
//
// A pop-up button without a selection has the selected tag -1. A selectedTag or selectedIndex binding whose value is nil
// selects the item with the tag 0, or the first item (macOS 26.7.3, black-box observation). Prints PASS, or the failures
// with a non-zero status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

@interface Owner : NSObject {
    id _model;
}
@property (retain) id model;
@end
@implementation Owner
@synthesize model = _model;
@end

static NSPopUpButton *unselected(void) {
    NSPopUpButton *button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 50, 20) pullsDown: NO] autorelease];

    [button addItemsWithTitles: [NSArray arrayWithObjects: @"one", @"zero", nil]];
    [[button itemAtIndex: 0] setTag: 1];
    [[button itemAtIndex: 1] setTag: 0];
    [button selectItem: nil];
    return button;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Owner *owner = [[[Owner alloc] init] autorelease];
        NSPopUpButton *button = unselected();

        CHECK([button selectedTag] == -1, "no selection");
        [button bind: @"selectedTag" toObject: owner withKeyPath: @"model.tag" options: nil];
        CHECK([button indexOfSelectedItem] == 1 && [button selectedTag] == 0, "a nil tag");
        [button unbind: @"selectedTag"];

        button = unselected();
        [button bind: @"selectedIndex" toObject: owner withKeyPath: @"model.index" options: nil];
        CHECK([button indexOfSelectedItem] == 0, "a nil index");
        [button unbind: @"selectedIndex"];
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
