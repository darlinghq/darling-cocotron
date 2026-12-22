/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The object value of a pop-up button cell is the index of its selected item. Setting it selects that
 * index for a number, or for a string by the integer value of the string (a title is not looked up), and
 * selects nothing for nil and for an index beyond the items or below 0. The numeric accessors say whether
 * an item is selected (1 or 0, stringValue "1" or "0"), and -setIntValue: and -setStringValue: leave the
 * selection alone when nothing is selected (P39 did not call them with a selection). floatValue is
 * not in the probes. The state of the cell is 1 with a selected item and 0 without, and cannot be set (macOS 26.7.3 and
 * 10.14.4). A cell-based table gives its pop-up data cell the data source's value this way, so a
 * nil value selects nothing instead of item 0.
 *
 * Observed on macOS 26.1 through the public API (tier 2): Mac probe P35, section A rows "1 item,
 * setObjectValue:@0 / @1 / @5 / @-1 / nil / @\"item0\"", "1 item, selectItemAtIndex:1" and "0 items,
 * setObjectValue:@0", and "1 item, setObjectValue:@2 then 3 items added"; Mac probe P39, sections A (cell), A' (button) and A'' (the
 * button's cell): one test row per probe line, in the probe's order, on one object each.
 *
 * No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSPopUpButtonCell *cellWithItems(NSInteger n) {
    NSPopUpButtonCell *c = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];

    for (NSInteger i = 0; i < n; i++)
        [c addItemWithTitle: [NSString stringWithFormat: @"item%ld", (long) i]];
    return c;
}

static void checkPopup(const char *what, NSPopUpButtonCell *c, NSInteger index) {
    char line[160];

    snprintf(line, sizeof line, "%s: index %ld, objectValue %ld", what, (long) [c indexOfSelectedItem],
             (long) [[c objectValue] integerValue]);
    expect([c indexOfSelectedItem] == index && [[c objectValue] integerValue] == index, line);
}

@interface Source : NSObject <NSTableViewDataSource, NSOutlineViewDataSource> {
@public
    id value;
}
@end

@implementation Source
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 1;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return value;
}
- (NSInteger) outlineView: (NSOutlineView *) outline numberOfChildrenOfItem: (id) item {
    return item == nil ? 1 : 0;
}
- (id) outlineView: (NSOutlineView *) outline child: (NSInteger) index ofItem: (id) item {
    return @"root";
}
- (BOOL) outlineView: (NSOutlineView *) outline isItemExpandable: (id) item {
    return NO;
}
- (id) outlineView: (NSOutlineView *) outline objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item {
    return value;
}
@end

static NSInteger tableIndexForValue(id value, BOOL outline) {
    Source *source = [[[Source alloc] init] autorelease];
    NSPopUpButtonCell *c = cellWithItems(3);
    NSTableView *table = [[[outline ? [NSOutlineView class] : [NSTableView class] alloc]
            initWithFrame: NSMakeRect(0, 0, 200, 40)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];

    source->value = value;
    [column setDataCell: c];
    [table addTableColumn: column];
    if (outline) {
        [(NSOutlineView *) table setOutlineTableColumn: column];
        [(NSOutlineView *) table setDataSource: source];
    } else {
        [table setDataSource: source];
    }
    [table reloadData];
    return [(NSPopUpButtonCell *) [table preparedCellAtColumn: 0 row: 0] indexOfSelectedItem];
}

// One P39 probe line: the control or cell is read back as the probe does.
static void p39Row(const char *kind, const char *what, id c, NSInteger index, NSString *title) {
    char line[200];
    int selected = index >= 0;
    BOOL ok = [c indexOfSelectedItem] == index && [[c title] isEqualToString: title] &&
              [[c objectValue] integerValue] == index && [c intValue] == selected && [c integerValue] == selected &&
              [c doubleValue] == selected && [c floatValue] == selected && [[c stringValue] isEqualToString: selected ? @"1" : @"0"];

    snprintf(line, sizeof line, "P39 %s %s: index %ld, title \"%s\", intValue %d", kind, what,
             (long) [c indexOfSelectedItem], [[c title] UTF8String], [c intValue]);
    expect(ok, line);
}

static void p39Rows(const char *kind, id c) {
    p39Row(kind, "no selection (fresh)", c, 0, @"item0");
    [c selectItemAtIndex: 1];
    p39Row(kind, "selectItemAtIndex:1", c, 1, @"item1");
    [c selectItemAtIndex: -1];
    p39Row(kind, "selectItemAtIndex:-1", c, -1, @"");
    [c setObjectValue: @2];
    p39Row(kind, "setObjectValue:@2", c, 2, @"item2");
    [c setObjectValue: @9];
    p39Row(kind, "setObjectValue:@9 (beyond items)", c, -1, @"");
    [c setObjectValue: @"item1"];
    p39Row(kind, "setObjectValue:@\"item1\"", c, 0, @"item0");
    [c setObjectValue: @"nothing"];
    p39Row(kind, "setObjectValue:@\"nothing\" (no such title)", c, 0, @"item0");
    [c selectItemAtIndex: 2];
    [c setObjectValue: nil];
    p39Row(kind, "setObjectValue:nil after selecting 2", c, -1, @"");
    [c setIntValue: 1];
    p39Row(kind, "setIntValue:1", c, -1, @"");
    [c setStringValue: @"item2"];
    p39Row(kind, "setStringValue:@\"item2\"", c, -1, @"");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSPopUpButtonCell *c;

        c = cellWithItems(1);
        [c setObjectValue: @0];
        checkPopup("1 item, setObjectValue:@0", c, 0);
        c = cellWithItems(1);
        [c setObjectValue: @1];
        checkPopup("1 item, setObjectValue:@1", c, -1);
        c = cellWithItems(1);
        [c setObjectValue: @5];
        checkPopup("1 item, setObjectValue:@5", c, -1);
        c = cellWithItems(1);
        [c setObjectValue: @-1];
        checkPopup("1 item, setObjectValue:@-1", c, -1);
        c = cellWithItems(1);
        [c setObjectValue: nil];
        checkPopup("1 item, setObjectValue:nil", c, -1);
        c = cellWithItems(1);
        [c setObjectValue: @"item0"];
        checkPopup("1 item, setObjectValue:@\"item0\"", c, 0);
        c = cellWithItems(1);
        [c setObjectValue: @"nothing"];
        checkPopup("1 item, setObjectValue:@\"nothing\" (a string's integer value, 0; observed with 3 items in P39)", c, 0);
        c = cellWithItems(1);
        [c selectItemAtIndex: 1];
        checkPopup("1 item, selectItemAtIndex:1", c, -1);
        c = cellWithItems(0);
        [c setObjectValue: @0];
        checkPopup("0 items, setObjectValue:@0", c, -1);
        c = cellWithItems(1);
        [c setObjectValue: @2];
        [c addItemWithTitle: @"item1"];
        [c addItemWithTitle: @"item2"];
        checkPopup("1 item, setObjectValue:@2 then 3 items added", c, 0);

        c = cellWithItems(3);
        [c setObjectValue: @2];
        expect([[c titleOfSelectedItem] isEqualToString: @"item2"] && [[c title] isEqualToString: @"item2"],
               "setObjectValue:@2 shows the title of item 2");
        [c setObjectValue: nil];
        expect([c titleOfSelectedItem] == nil, "setObjectValue:nil leaves no selected item title");

        // the state of the cell is 1 with a selected item and 0 without, and cannot be set (macOS 26.7.3 and 10.14.4)
        c = cellWithItems(3);
        expect([c state] == NSControlStateValueOn && [c indexOfSelectedItem] == 0,
               "a cell with a selected item has state on");
        [c selectItemAtIndex: 2];
        [c setState: NSControlStateValueOff];
        expect([c indexOfSelectedItem] == 2 && [c state] == NSControlStateValueOn,
               "setState: leaves the selection and the state alone");
        [c setNextState];
        expect([c indexOfSelectedItem] == 2 && [c state] == NSControlStateValueOn, "setNextState leaves the selection alone");
        [c selectItemAtIndex: -1];
        expect([c state] == NSControlStateValueOff, "a cell with no selected item has state off");
        c = [[[NSPopUpButtonCell alloc] initTextCell: @"Foo" pullsDown: NO] autorelease];
        expect([[c title] isEqualToString: @"Foo"] && [c indexOfSelectedItem] == 0 && [c numberOfItems] == 1,
               "a cell made with initTextCell:pullsDown: keeps its title and selects its item");
        NSPopUpButton *button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24) pullsDown: NO] autorelease];
        [button addItemsWithTitles: [NSArray arrayWithObjects: @"a", @"b", @"c", nil]];
        [button selectItemAtIndex: 2];
        [[button cell] setState: ![[button cell] state]];
        expect([button indexOfSelectedItem] == 2 && [[button titleOfSelectedItem] isEqualToString: @"c"],
               "a pop-up button keeps its selection after its cell's state is toggled");

        c = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES] autorelease];
        [c addItemWithTitle: @"item0"];
        [c addItemWithTitle: @"item1"];
        [c setTitle: @"Pull"];
        expect([[c title] isEqualToString: @"Pull"], "a pull-down cell keeps the title set by setTitle:");

        NSPopUpButtonCell *p39Cell = [[[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO] autorelease];
        [p39Cell addItemsWithTitles: [NSArray arrayWithObjects: @"item0", @"item1", @"item2", nil]];
        p39Rows("cell", p39Cell);
        NSPopUpButton *p39Button = [[[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 24) pullsDown: NO] autorelease];
        [p39Button addItemsWithTitles: [NSArray arrayWithObjects: @"item0", @"item1", @"item2", nil]];
        p39Rows("button", p39Button);
        p39Row("button's cell", "now", [p39Button cell], -1, @"");

        for (int outline = 0; outline < 2; outline++) {
            const char *kind = outline ? "outline view" : "table";
            char line[96];

            snprintf(line, sizeof line, "%s, value 2 selects item 2", kind);
            expect(tableIndexForValue(@2, outline) == 2, line);
            snprintf(line, sizeof line, "%s, value 9 selects nothing", kind);
            expect(tableIndexForValue(@9, outline) == -1, line);
            snprintf(line, sizeof line, "%s, nil value selects nothing", kind);
            expect(tableIndexForValue(nil, outline) == -1, line);
            snprintf(line, sizeof line, "%s, string value is not looked up as a title: item1 selects item 0", kind);
            expect(tableIndexForValue(@"item1", outline) == 0, line);
        }
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
