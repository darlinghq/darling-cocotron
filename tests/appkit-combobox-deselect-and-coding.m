/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSComboBox -deselectItemAtIndex: drops the list selection of that item and leaves the text, and a
// combo box cell keeps its list and settings through a keyed archive. Keys in a list with no row
// highlighted start at an end. A list longer than its visible items scrolls. No window is shown.
// Drawing, the wheel, scroller clicks, dragging and a scroll asked for before a click need a picture.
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
- (void) layoutListWithVisibleItems: (NSInteger) visibleItems scroller: (BOOL) hasScroller;
- (void) scrollItemAtIndex: (NSInteger) index toTop: (BOOL) toTop;
- (BOOL) autoscrollTowardPoint: (NSPoint) point;
@end

static NSWindow *openList(NSUInteger count, NSInteger visible) {
    NSMutableArray *items = [NSMutableArray array];
    NSWindow *list = [[[NSClassFromString(@"NSComboBoxWindow") alloc] initWithFrame: NSMakeRect(0, 0, 120, 22)] autorelease];

    for (NSUInteger i = 0; i < count; i++)
        [items addObject: @"item"];
    [list setReleasedWhenClosed: NO];
    [list setObjectArray: items];
    if (![list respondsToSelector: @selector(layoutListWithVisibleItems:scroller:)])
        return nil;
    [list layoutListWithVisibleItems: visible scroller: YES];
    return list;
}

static void test_list_length(void) {
    NSWindow *list = openList(3, 5);

    if (list == nil) {
        expect(NO, "the list window limits its length");
        return;
    }
    NSView *view = [list valueForKey: @"view"];
    NSScrollView *scrollView = [list valueForKey: @"scrollView"];
    CGFloat row = [[view valueForKey: @"rowHeight"] doubleValue];

    expect(row == 20, "a row is 20 points high");
    expect(NSEqualSizes([list frame].size, NSMakeSize(120, 62)) && ![scrollView hasVerticalScroller],
           "a short list shows all");
    expect(NSEqualSizes([[scrollView contentView] bounds].size, NSMakeSize(118, 60)), "all its rows are whole");
    expect(NSEqualSizes([view frame].size, NSMakeSize(118, 60)), "a short list is as wide as the window");
    expect(![[view valueForKey: @"scrolls"] boolValue], "a short list does not scroll");

    list = openList(20, 5);
    view = [list valueForKey: @"view"];
    scrollView = [list valueForKey: @"scrollView"];
    NSClipView *clip = [scrollView contentView];

    expect(NSEqualSizes([list frame].size, NSMakeSize(120, 102)), "a long list shows the visible items");
    expect(NSEqualSizes([clip bounds].size, NSMakeSize(103, 100)), "its last visible row is whole");
    expect([scrollView hasVerticalScroller] && NSEqualSizes([view frame].size, NSMakeSize(103, 400)),
           "a long list has a scroller");
    expect([[view valueForKey: @"scrolls"] boolValue] && NSMinY([clip bounds]) == 0, "it starts at the top");
    [list scrollItemAtIndex: 10 toTop: YES];
    expect(NSMinY([clip bounds]) == 10 * row, "to the top");
    [list scrollItemAtIndex: 12 toTop: NO];
    [list scrollItemAtIndex: -1 toTop: YES];
    [list scrollItemAtIndex: 20 toTop: YES];
    expect(NSMinY([clip bounds]) == 10 * row, "a visible or missing item does not scroll");
    [list scrollItemAtIndex: 16 toTop: NO];
    expect(NSMinY([clip bounds]) == 12 * row, "to visible scrolls as little as it can");
    [list scrollItemAtIndex: 19 toTop: YES];
    expect(NSMinY([clip bounds]) == 15 * row, "the last item cannot reach the top");
    expect([view autoscrollTowardPoint: NSMakePoint(5, 15 * row - 3)] && NSMinY([clip bounds]) == 14 * row,
           "past the top scrolls a row up");
    expect([view autoscrollTowardPoint: NSMakePoint(5, 19 * row + 3)] && NSMinY([clip bounds]) == 15 * row,
           "past the bottom scrolls a row down");
    [list setSelectedIndex: 0];
    [view performSelector: @selector(moveDown:) withObject: nil];
    expect(NSMinY([clip bounds]) == row, "a key keeps its row visible");

    list = openList(2000, 2000);
    expect(NSHeight([list frame]) <= NSHeight([[NSScreen mainScreen] visibleFrame]), "the screen limits the list");
    expect([[[[NSComboBox alloc] init] autorelease] hasVerticalScroller], "a new combo box has a scroller");
}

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
        test_list_length();
        test_keyed_archive();
    }
    printf("combo box deselect and coding: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
