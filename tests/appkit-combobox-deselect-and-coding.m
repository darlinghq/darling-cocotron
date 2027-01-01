/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSComboBox -deselectItemAtIndex: drops the list selection of that item and leaves the text, and a
// combo box cell keeps its list and settings through a keyed archive. Keys in a list with no row
// highlighted start at an end. No window is shown.
// https://developer.apple.com/documentation/appkit/nscombobox/deselectitem(at:)
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void test_deselect(void) {
    NSComboBox *box = [[[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 120, 24)] autorelease];

    [box addItemsWithObjectValues: [NSArray arrayWithObjects: @"one", @"two", @"three", nil]];
    [box deselectItemAtIndex: -1];
    [box selectItemAtIndex: 1];
    [box deselectItemAtIndex: 0];
    [box deselectItemAtIndex: 7];
    expect([box indexOfSelectedItem] == 1, "deselecting another item keeps the selection");

    [box deselectItemAtIndex: 1];
    expect([box indexOfSelectedItem] == -1, "the deselected item is not selected");
    expect([box objectValueOfSelectedItem] == nil, "there is no selected object");
    expect([[box stringValue] isEqual: @"two"], "the text stays");
    NSComboBoxCell *copy = [[[box cell] copy] autorelease];
    expect([copy indexOfSelectedItem] == -1, "a copy has no selection either");
    [copy addItemWithObjectValue: @"four"];
    expect([copy numberOfItems] == 4 && [box numberOfItems] == 3, "a copy has its own list");
    [box setStringValue: @"two"];
    expect([box indexOfSelectedItem] == -1, "the same value again does not select");

    [box selectItemAtIndex: 1];
    expect([box indexOfSelectedItem] == 1, "the item can be selected again");
    [box deselectItemAtIndex: 1];
    [box setStringValue: @"three"];
    expect([box indexOfSelectedItem] == 2, "new content is matched against the list");
}

// The private list window and its view, which need no click to answer.
@interface NSObject (ComboBoxList)
- (instancetype) initWithFrame: (NSRect) frame;
- (void) setObjectArray: (NSArray *) objects;
- (void) setSelectedIndex: (NSInteger) index;
@end

static void test_keys_in_a_list_without_a_selection(void) {
    NSArray *items = [NSArray arrayWithObjects: @"one", @"two", @"three", nil];
    SEL moves[] = { @selector(moveDown:), @selector(moveUp:) };
    NSInteger expected[] = { 0, 2 };

    for (int i = 0; i < 2; i++) {
        NSWindow *list = [[NSClassFromString(@"NSComboBoxWindow") alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)];
        NSView *view = [list valueForKey: @"view"];

        [list setReleasedWhenClosed: NO];
        [list setObjectArray: items];
        [list setSelectedIndex: NSNotFound];
        expect([[view valueForKey: @"selectedIndex"] integerValue] == NSNotFound, "no row stays no row");
        [view lockFocus];
        [view performSelector: moves[i] withObject: nil];
        [view unlockFocus];
        expect([[view valueForKey: @"selectedIndex"] integerValue] == expected[i], "a key starts at an end");
        [list release];
    }
}

static void test_keyed_archive(void) {
    NSComboBoxCell *cell = [[[NSComboBoxCell alloc] initTextCell: @"two"] autorelease];

    [cell addItemsWithObjectValues: [NSArray arrayWithObjects: @"one", @"two", nil]];
    [cell setNumberOfVisibleItems: 7];
    [cell setHasVerticalScroller: YES];
    [cell setCompletes: YES];
    [cell setButtonBordered: NO];
    [cell setItemHeight: 21];
    [cell setIntercellSpacing: NSMakeSize(4, 3)];

    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: cell];
    NSComboBoxCell *read = [NSKeyedUnarchiver unarchiveObjectWithData: data];

    expect([read isKindOfClass: [NSComboBoxCell class]], "the cell is read back");
    expect([[read objectValues] isEqual: [cell objectValues]], "the items are kept");
    expect([[read stringValue] isEqual: @"two"], "the text is kept");
    expect([read numberOfVisibleItems] == 7, "the number of visible items is kept");
    expect([read hasVerticalScroller] && [read completes], "the flags that were set are kept");
    expect(![read usesDataSource] && ![read isButtonBordered], "the flags that were clear are kept");
    expect([read itemHeight] == 21, "the item height is kept");
    expect(NSEqualSizes([read intercellSpacing], NSMakeSize(4, 3)), "the spacing is kept");
}

@interface Source : NSObject <NSCoding, NSComboBoxCellDataSource>
@end
@implementation Source
- (instancetype) initWithCoder: (NSCoder *) coder {
    return [self init];
}
- (void) encodeWithCoder: (NSCoder *) coder {
}
- (NSInteger) numberOfItemsInComboBoxCell: (NSComboBoxCell *) cell {
    return 2;
}
@end

static void test_data_source_archive(void) {
    NSComboBoxCell *cell = [[[NSComboBoxCell alloc] initTextCell: @""] autorelease];
    Source *source = [[Source new] autorelease];

    [cell setUsesDataSource: YES];
    [cell setDataSource: source];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: [NSArray arrayWithObjects: cell, source, nil]];
    NSArray *read = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    NSComboBoxCell *readCell = [read objectAtIndex: 0];

    expect([readCell usesDataSource], "the data source flag is kept");
    expect([readCell dataSource] == [read objectAtIndex: 1], "the data source is kept");
    expect([readCell numberOfItems] == 2, "the data source is asked");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_deselect();
        test_keys_in_a_list_without_a_selection();
        test_data_source_archive();
        test_keyed_archive();
    }
    printf("combo box deselect and coding: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
