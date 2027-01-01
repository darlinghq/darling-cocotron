// CFLAGS: -framework Foundation -framework AppKit
//
// NSTableView autosaveTableColumns: the order, widths and hidden state of the columns are
// saved to user defaults under autosaveName and restored by a table that takes the same
// name (a second table stands for a second start of the application). Needs no window.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdlib.h>

static NSString *const name = @"DarlingTableAutosaveTest";
static NSString *const key = @"NSTableView Columns DarlingTableAutosaveTest";

static NSString *const sortKey = @"NSTableView Sort Descriptors DarlingTableAutosaveTest";

static void expect(BOOL condition, NSString *message) {
    if (!condition) {
        NSLog(@"FAIL: %@", message);
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: key];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: sortKey];
        exit(1);
    }
}

// Items down to one level below the top
@interface Tree : NSObject <NSOutlineViewDataSource>
@end

@implementation Tree
- (NSInteger) outlineView: (NSOutlineView *) o numberOfChildrenOfItem: (id) item { return [item isEqual: @"leaf"] ? 0 : 1; }
- (id) outlineView: (NSOutlineView *) o child: (NSInteger) i ofItem: (id) item { return item == nil ? @"top" : @"leaf"; }
- (BOOL) outlineView: (NSOutlineView *) o isItemExpandable: (id) item { return [item isEqual: @"top"]; }
- (id) outlineView: (NSOutlineView *) o objectValueForTableColumn: (NSTableColumn *) c byItem: (id) item { return item; }
@end

// Counts what it hears of the sort order
@interface Sorter : NSObject {
@public
    int calls;
}
@end

@implementation Sorter
- (NSInteger) numberOfRowsInTableView: (NSTableView *) t { return 0; }
- (void) tableView: (NSTableView *) t sortDescriptorsDidChange: (NSArray *) old { calls++; }
@end

// The same for an outline view, which has its own message
@interface OutlineSorter : Tree {
@public
    int calls;
}
@end

@implementation OutlineSorter
- (void) outlineView: (NSOutlineView *) o sortDescriptorsDidChange: (NSArray *) old { calls++; }
@end

@interface NSTableView (DarlingPrivate)
- (void) _establishBindingsWithDestinationIfUnbound: (id) destination;
@end

static NSSortDescriptor *byKey(NSString *k) {
    return [NSSortDescriptor sortDescriptorWithKey: k ascending: NO selector: @selector(caseInsensitiveCompare:)];
}

static NSSortDescriptor *byBlock(void) {
    return [NSSortDescriptor sortDescriptorWithKey: @"y" ascending: YES comparator: ^(id l, id r) {
        return [l compare: r];
    }];
}

// A click on the header of the first column, whose prototype is the given order
static void clickHeader(NSTableView *table, NSSortDescriptor *prototype) {
    [[[table tableColumns] objectAtIndex: 0] setSortDescriptorPrototype: prototype];
    [table setAllowsColumnReordering: NO];
    [table setAllowsColumnResizing: NO];
    NSPoint point = NSMakePoint(20, NSMidY([[table headerView] bounds]));
    [[table headerView] mouseDown: [NSEvent mouseEventWithType: NSLeftMouseDown location: point modifierFlags: 0
            timestamp: 0 windowNumber: 0 context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
}

static NSTableColumn *addColumn(NSTableView *table, NSString *identifier) {
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: identifier] autorelease];
    [table addTableColumn: column];
    return column;
}

static NSTableView *makeTable(void) {
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
    addColumn(table, @"a");
    addColumn(table, @"b");
    addColumn(table, @"c");
    return table;
}

static void autosave(NSTableView *table) {
    [table setAutosaveName: name];
    [table setAutosaveTableColumns: YES];
}

// A saved entry as the implementation under test writes it
static NSDictionary *entry(id identifier, id width) {
    return [NSDictionary dictionaryWithObjectsAndKeys: identifier, @"identifier", width, @"width", nil];
}

static NSString *order(NSTableView *table) {
    return [[[table tableColumns] valueForKey: @"identifier"] componentsJoinedByString: @""];
}

static CGFloat width(NSTableView *table, NSString *identifier) {
    return [[table tableColumnWithIdentifier: identifier] width];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults removeObjectForKey: key];

        NSTableView *table = makeTable();
        [table setAutosaveName: name];
        [[table tableColumnWithIdentifier: @"a"] setWidth: 120];
        expect([defaults objectForKey: key] == nil, @"nothing saved with the flag off");
        [table setAutosaveName: nil]; // nothing is saved to remove yet
        [table setAutosaveTableColumns: YES];
        [[table tableColumnWithIdentifier: @"a"] setWidth: 130];
        expect([defaults objectForKey: key] == nil, @"nothing saved without a name");

        [table setAutosaveName: name];
        [[table tableColumnWithIdentifier: @"a"] setWidth: 150];
        [[table tableColumnWithIdentifier: @"b"] setHidden: YES];
        [table moveColumn: 2 toColumn: 0];
        expect([[defaults arrayForKey: key] count] == 3, @"three columns saved");

        NSTableView *second = makeTable();
        [second setAutosaveName: name];
        expect([order(second) isEqualToString: @"abc"], @"the name alone restores nothing");
        [second setAutosaveTableColumns: YES];
        expect([order(second) isEqualToString: @"cab"], @"order restored");
        expect(width(second, @"a") == 150 && width(second, @"c") == 100, @"widths restored");
        expect([[second tableColumnWithIdentifier: @"b"] isHidden], @"hidden state restored");

        // Columns added after the name and the flag, as an application building its table does
        NSTableView *late = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        autosave(late);
        addColumn(late, @"a");
        addColumn(late, @"b");
        addColumn(late, @"c");
        expect([order(late) isEqualToString: @"cab"], @"order restored for columns added later");
        expect(width(late, @"a") == 150, @"width restored for columns added later");

        // The table resizing itself keeps the saved widths
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 100)] autorelease];
        NSTableView *resized = makeTable();
        [scroll setDocumentView: resized];
        autosave(resized);
        NSArray *saved = [defaults arrayForKey: key];
        [resized sizeToFit];
        [resized sizeLastColumnToFit];
        [resized setColumnAutoresizingStyle: NSTableViewSequentialColumnAutoresizingStyle];
        CGFloat wide = width(resized, @"a");
        [scroll setFrameSize: NSMakeSize(200, 100)];
        expect(width(resized, @"a") < wide, @"the table shrank its columns");
        expect([[defaults arrayForKey: key] isEqual: saved], @"resizing the table saves nothing");

        // Adding a column restores that column, not the others
        NSTableView *adding = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        autosave(adding);
        addColumn(adding, @"a");
        NSMutableArray *changed = [NSMutableArray array];
        for (NSDictionary *old in saved)
            [changed addObject: entry([old objectForKey: @"identifier"], [NSNumber numberWithInt: 170])];
        [defaults setObject: changed forKey: key];
        addColumn(adding, @"c");
        expect(width(adding, @"a") == 150 && width(adding, @"c") == 170, @"only the added column is restored");

        // Restoring writes nothing: what it does not understand stays in the defaults
        NSArray *odd = [NSArray arrayWithObject:
                [NSDictionary dictionaryWithObjectsAndKeys: @"c", @"identifier", [NSNumber numberWithInt: 140], @"width",
                                                            @"kept", @"other", nil]];
        [defaults setObject: odd forKey: key];
        NSTableView *reader = makeTable();
        autosave(reader);
        expect([order(reader) isEqualToString: @"abc"], @"one saved column keeps its place");
        expect(width(reader, @"c") == 140 && [[defaults arrayForKey: key] isEqual: odd], @"restoring writes nothing");
        [defaults setObject: saved forKey: key];

        // Only nil from a table that has the name removes the saved state
        [makeTable() setAutosaveName: nil];
        expect([defaults objectForKey: key] != nil, @"a table that never had the name removes nothing");
        NSTableView *named = makeTable();
        autosave(named);
        [named setAutosaveName: nil];
        expect([defaults objectForKey: key] == nil, @"nil removes the saved state");
        [defaults setObject: saved forKey: key];

        // A table that goes away detaches its own columns, and no others
        NSTableColumn *own = [[NSTableColumn alloc] initWithIdentifier: @"own"];
        NSTableColumn *moved = [[NSTableColumn alloc] initWithIdentifier: @"moved"];
        NSTableView *keeper = makeTable();
        @autoreleasepool {
            NSTableView *gone = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)];
            [gone addTableColumn: own];
            [gone addTableColumn: moved];
            [keeper addTableColumn: moved];
            [gone release];
        }
        expect([own tableView] == nil, @"a freed table's column is detached");
        expect([moved tableView] == keeper, @"a column now in another table stays there");
        [keeper removeTableColumn: moved];
        [own release];
        [moved release];

        // A column that is not there keeps its entry; an unknown or repeated one keeps its place
        NSTableView *other = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        addColumn(other, @"a");
        addColumn(other, @"new");
        addColumn(other, @"a");
        autosave(other);
        expect([order(other) isEqualToString: @"anewa"], @"unknown and repeated columns stay");
        [[[other tableColumns] objectAtIndex: 0] setWidth: 160];
        NSTableView *third = makeTable();
        autosave(third);
        expect([order(third) isEqualToString: @"cab"] && width(third, @"a") == 160,
               @"absent columns keep their entries");

        NSArray *damaged = [NSArray arrayWithObjects: @"junk", entry([NSNumber numberWithInt: 1], @"wide"),
                [NSDictionary dictionaryWithObjectsAndKeys: @"a", @"identifier", @"wide", @"width", @"yes", @"hidden", nil],
                entry(@"b", [NSNumber numberWithDouble: 1e30]), entry(@"c", [NSNumber numberWithDouble: NAN]), nil];
        [defaults setObject: damaged forKey: key];
        NSTableView *fourth = makeTable();
        autosave(fourth);
        expect(width(fourth, @"a") == 100 && width(fourth, @"b") == 100 && width(fourth, @"c") == 100,
               @"damaged values are ignored");
        expect(![[fourth tableColumnWithIdentifier: @"a"] isHidden], @"a damaged hidden value is ignored");

        [defaults setObject: @"junk" forKey: key];
        autosave(makeTable());

        [defaults setObject: [NSArray arrayWithObject: entry(@"a", [NSNumber numberWithInt: 500])] forKey: key];
        NSTableView *limited = makeTable();
        [[limited tableColumnWithIdentifier: @"a"] setMaxWidth: 200];
        autosave(limited);
        expect(width(limited, @"a") == 200, @"the column's maximum width applies");

        // The indentation of expanded levels is not saved, and is added to a restored width
        [defaults removeObjectForKey: key];
        Tree *tree = [[[Tree alloc] init] autorelease];
        NSOutlineView *expanded = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        [expanded setOutlineTableColumn: addColumn(expanded, @"a")];
        addColumn(expanded, @"b");
        [expanded setDataSource: tree];
        [expanded reloadData];
        autosave(expanded);
        [expanded expandItem: @"top"];
        CGFloat indented = width(expanded, @"a");
        expect(indented > 100, @"expanding widens the outline column");
        expect([defaults objectForKey: key] == nil, @"expanding saves nothing");
        [[expanded tableColumnWithIdentifier: @"b"] setWidth: 120];
        NSDictionary *first = [[defaults arrayForKey: key] objectAtIndex: 0];
        expect([[first objectForKey: @"width"] doubleValue] == 100, @"the width is saved without indentation");
        [expanded setAutosaveTableColumns: NO];
        [expanded setAutosaveTableColumns: YES];
        expect(width(expanded, @"a") == indented, @"restoring keeps the indentation");

        [defaults removeObjectForKey: key];
        [defaults removeObjectForKey: sortKey];
        NSTableView *sorted = makeTable();
        autosave(sorted);
        [sorted setSortDescriptors: [NSArray arrayWithObject: byKey(@"app")]];
        expect([defaults objectForKey: sortKey] == nil, @"an order the program sets is not saved");
        [sorted setSortDescriptors: [NSArray arrayWithObjects: byBlock(), byKey(@"z"), nil]];
        clickHeader(sorted, byKey(@"x"));
        expect([[[[sorted sortDescriptors] firstObject] key] isEqualToString: @"x"], @"the click sorts");
        expect([[defaults arrayForKey: sortKey] count] == 1, @"saving stops at the first order that cannot be saved");
        NSArray *good = [defaults arrayForKey: sortKey];
        [sorted setSortDescriptors: [NSArray array]];
        clickHeader(sorted, [NSSortDescriptor sortDescriptorWithKey: @"d" ascending: YES selector: @selector(description)]);
        expect([defaults objectForKey: sortKey] == nil, @"nothing is saved when the first order cannot be");
        [defaults setObject: good forKey: sortKey];
        [sorted setSortDescriptors: [NSArray array]];
        expect([[defaults arrayForKey: sortKey] isEqual: good], @"clearing by the program keeps the user's order");

        Sorter *early = [[[Sorter alloc] init] autorelease];
        NSTableView *restored = makeTable();
        [restored setDataSource: early];
        autosave(restored);
        NSSortDescriptor *descriptor = [[restored sortDescriptors] firstObject];
        expect([[restored sortDescriptors] count] == 1 && [[descriptor key] isEqualToString: @"x"] &&
                       ![descriptor ascending] && [descriptor selector] == @selector(caseInsensitiveCompare:),
               @"sort order restored");
        expect(early->calls == 1, @"the data source hears of the restored order");

        Sorter *lateSorter = [[[Sorter alloc] init] autorelease];
        NSTableView *unsourced = makeTable();
        autosave(unsourced);
        [unsourced setDataSource: lateSorter];
        [unsourced setDataSource: lateSorter];
        expect(lateSorter->calls == 1, @"a data source set later hears of it once");

        OutlineSorter *outlineSorter = [[[OutlineSorter alloc] init] autorelease];
        NSOutlineView *sortedOutline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        autosave(sortedOutline);
        [sortedOutline setDataSource: outlineSorter];
        expect(outlineSorter->calls == 1, @"an outline data source set later hears of it");

        NSArrayController *controller = [[[NSArrayController alloc] init] autorelease];
        NSTableView *bound = makeTable();
        autosave(bound);
        [bound _establishBindingsWithDestinationIfUnbound: controller];
        expect([[controller sortDescriptors] count] == 1 && [[bound sortDescriptors] count] == 1,
               @"a controller without an order gets the saved one");

        NSTreeController *tree2 = [[[NSTreeController alloc] init] autorelease];
        NSOutlineView *boundOutline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 300, 100)] autorelease];
        [boundOutline setOutlineTableColumn: addColumn(boundOutline, @"a")];
        autosave(boundOutline);
        [boundOutline _establishBindingsWithDestinationIfUnbound: tree2];
        expect([[tree2 sortDescriptors] count] == 1 && [[boundOutline sortDescriptors] count] == 1,
               @"a tree controller without an order gets the saved one");

        NSNumber *yes = [NSNumber numberWithBool: YES];
        NSArray *bad = [NSArray arrayWithObjects: @"junk",
                [NSDictionary dictionaryWithObjectsAndKeys: yes, @"key", yes, @"ascending", @"compare:", @"selector", nil],
                [NSDictionary dictionaryWithObjectsAndKeys: @"x", @"key", @"yes", @"ascending", @"compare:", @"selector", nil],
                [NSDictionary dictionaryWithObjectsAndKeys: @"x", @"key", yes, @"ascending", @"release", @"selector", nil],
                nil];
        for (id entry in bad) {
            [defaults setObject: [NSArray arrayWithObject: entry] forKey: sortKey];
            NSTableView *careful = makeTable();
            autosave(careful);
            expect([[careful sortDescriptors] count] == 0, @"damaged sort entries are ignored");
        }
        NSTableView *last = makeTable();
        autosave(last);
        [last setAutosaveName: nil];
        expect([defaults objectForKey: sortKey] == nil, @"nil removes the saved sort order");

        [defaults removeObjectForKey: key];
        NSLog(@"PASS: NSTableView autosaveTableColumns");
    }
    return 0;
}
