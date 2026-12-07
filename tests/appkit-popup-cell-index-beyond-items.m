/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A pop-up button cell answers nil for -itemAtIndex: when no item exists at the index (documented), and
 * -selectItemAtIndex: with such an index raises nothing and selects nothing. A cell-based table gives its pop-up
 * data cell the index the data source answers before the delegate's willDisplayCell:forTableColumn:row: fills the
 * menu, so preparing and drawing a row must not raise for an index beyond the items.
 *
 * Observed on macOS 26.1 through the public API (tier 2, Mac probe P35): [1 item] selectItemAtIndex: 1 and -1 and
 * [0 items] selectItemAtIndex: 0 leave index -1 with no exception; in a table and an outline view with a pop-up data
 * cell, a value of 9 for a menu of 3 items prepares and draws with index -1, a value of 2 for a menu of 3 items
 * selects item 2, and a value of 2 while the menu has 1 item and is filled to 3 in willDisplay raises nothing.
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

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

// The name of the exception the block raised, or nil.
static NSString *raised(void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *e) {
        return [e name];
    }
    return nil;
}

@interface Probe : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate> {
@public
    NSPopUpButtonCell *cell;
    NSInteger value;
    NSInteger itemsBeforeDisplay;
    NSInteger itemsAtDisplay;
    NSInteger selectedAtDisplay; // what the cell has selected when willDisplay runs, before the delegate fills it
}
@end

@implementation Probe
static void fill(NSPopUpButtonCell *c, NSInteger n) {
    [c removeAllItems];
    for (NSInteger i = 0; i < n; i++)
        [c addItemWithTitle: [NSString stringWithFormat: @"item%ld", (long) i]];
}
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 1;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return [NSNumber numberWithInteger: value];
}
- (NSCell *) tableView: (NSTableView *) table dataCellForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    if (column == nil) // a full-width row cell is asked for first: none
        return nil;
    fill(cell, itemsBeforeDisplay);
    return cell;
}
- (void) tableView: (NSTableView *) table willDisplayCell: (id) displayed forTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    selectedAtDisplay = [cell indexOfSelectedItem];
    if (itemsAtDisplay != itemsBeforeDisplay) // filling resets the selection: only when the test needs a later fill
        fill(cell, itemsAtDisplay);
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
    return [self tableView: nil objectValueForTableColumn: column row: 0];
}
- (NSCell *) outlineView: (NSOutlineView *) outline dataCellForTableColumn: (NSTableColumn *) column item: (id) item {
    return [self tableView: nil dataCellForTableColumn: column row: 0];
}
- (void) outlineView: (NSOutlineView *) outline willDisplayCell: (id) displayed forTableColumn: (NSTableColumn *) column item: (id) item {
    [self tableView: nil willDisplayCell: displayed forTableColumn: column row: 0];
}
@end

// Prepares the cell of row 0 and draws the table; returns the raised exception name, or nil.
static NSString *run(BOOL outline, NSInteger value, NSInteger itemsBefore, NSInteger itemsAtDisplay, NSInteger *selected) {
    Probe *probe = [[Probe new] autorelease];
    probe->cell = cellWithItems(0);
    probe->value = value;
    probe->itemsBeforeDisplay = itemsBefore;
    probe->itemsAtDisplay = itemsAtDisplay;

    NSTableView *table = [[[outline ? [NSOutlineView class] : [NSTableView class] alloc]
            initWithFrame: NSMakeRect(0, 0, 200, 40)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];

    [column setDataCell: probe->cell];
    [table addTableColumn: column];
    if (outline) {
        [(NSOutlineView *) table setOutlineTableColumn: column];
        [(NSOutlineView *) table setDataSource: probe];
        [(NSOutlineView *) table setDelegate: probe];
        [(NSOutlineView *) table reloadData];
    } else {
        [table setDataSource: probe];
        [table setDelegate: probe];
    }
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 40)
                                                    styleMask: NSBorderlessWindowMask
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    [[window contentView] addSubview: table];

    @try {
        [table preparedCellAtColumn: 0 row: 0];
        *selected = probe->selectedAtDisplay;
        NSBitmapImageRep *rep = [table bitmapImageRepForCachingDisplayInRect: [table bounds]];
        [table cacheDisplayInRect: [table bounds] toBitmapImageRep: rep];
    } @catch (NSException *e) {
        return [e name];
    }
    return nil;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [NSApplication sharedApplication];

    NSPopUpButtonCell *cell = cellWithItems(1);
    NSString *name;

    expect([cell itemAtIndex: 0] != nil, "itemAtIndex: 0 of a one item menu is the item");
    __block NSMenuItem *beyond = (NSMenuItem *) cell, *below = (NSMenuItem *) cell;
    name = raised(^{ beyond = [cell itemAtIndex: 1]; });
    expect(name == nil && beyond == nil, "itemAtIndex: 1 of a one item menu is nil");
    name = raised(^{ below = [cell itemAtIndex: -1]; });
    expect(name == nil && below == nil, "itemAtIndex: -1 is nil");
    name = raised(^{ [cell selectItemAtIndex: 1]; });
    expect(name == nil && [cell indexOfSelectedItem] == -1 && [cell selectedItem] == nil,
           "[1 item] selectItemAtIndex: 1 raises nothing and selects nothing");
    [cell selectItemAtIndex: 0];
    expect([cell indexOfSelectedItem] == 0, "[1 item] selectItemAtIndex: 0 selects the item");
    name = raised(^{ [cell selectItemAtIndex: -1]; });
    expect(name == nil && [cell indexOfSelectedItem] == -1, "[1 item] selectItemAtIndex: -1 selects nothing");
    NSPopUpButtonCell *empty = cellWithItems(0);
    name = raised(^{ [empty selectItemAtIndex: 0]; });
    expect(name == nil && [empty indexOfSelectedItem] == -1, "[0 items] selectItemAtIndex: 0 raises nothing and selects nothing");

    for (int outline = 0; outline < 2; outline++) {
        const char *kind = outline ? "outline view" : "table view";
        char what[160];
        NSInteger selected = -2;

        name = run(outline, 9, 3, 3, &selected);
        snprintf(what, sizeof what, "%s: a value of 9 for 3 items prepares and draws, nothing selected (raised %s, index %ld)",
                 kind, name ? [name UTF8String] : "none", (long) selected);
        expect(name == nil && selected == -1, what);

        // An index equal to the item count is the first one beyond (the Xcode case: index 1 of a menu with 1 item).
        name = run(outline, 3, 3, 3, &selected);
        snprintf(what, sizeof what, "%s: a value equal to the item count prepares and draws, nothing selected (raised %s, index %ld)",
                 kind, name ? [name UTF8String] : "none", (long) selected);
        expect(name == nil && selected == -1, what);

        name = run(outline, 2, 3, 3, &selected);
        snprintf(what, sizeof what, "%s: a value that names an item selects it (raised %s, index %ld)", kind,
                 name ? [name UTF8String] : "none", (long) selected);
        expect(name == nil && selected == 2, what);

        // The menu has 1 item when the value is set and 3 once willDisplay filled it.
        name = run(outline, 2, 1, 3, &selected);
        snprintf(what, sizeof what, "%s: a value beyond a menu that willDisplay fills later raises nothing (raised %s)", kind,
                 name ? [name UTF8String] : "none");
        expect(name == nil, what);
    }
    [pool release];
    return failures ? 1 : 0;
}
