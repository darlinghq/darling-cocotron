// CFLAGS: -framework Foundation -framework AppKit
//
// NSTableView rowsInRect: and rowAtPoint: boundary behavior. Sources: the maintainer's observations on macOS 26.7.3
// (expectRange cases) and mac probes p13, p15 on macOS 26.1 (25B78) (expectRows cases):
// - rowsInRect: returns {0, 0} for rects above the table, zero-height rects, rects below the last row and
//   empty tables. A row is included once the rect reaches 1 pt into it (0.5 pt excludes it), and a rect
//   that starts in a row but reaches under 1 pt into it keeps the location with length 0 ({1, 0}).
// - rowAtPoint: returns -1 for y < 0, y >= total row height, and empty tables, and maps valid y values
//   to the containing row.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expectRange(NSRange got, NSRange want, const char *what)
{
    BOOL ok = NSEqualRanges(got, want);
    printf("%s %s (got {%lu, %lu}, want {%lu, %lu})\n",
           ok ? "PASS" : "FAIL", what,
           (unsigned long) got.location, (unsigned long) got.length,
           (unsigned long) want.location, (unsigned long) want.length);
    if (!ok)
        failures++;
}

static void expectRow(NSInteger got, NSInteger want, const char *what)
{
    BOOL ok = (got == want);
    printf("%s %s (got %ld, want %ld)\n",
           ok ? "PASS" : "FAIL", what, (long) got, (long) want);
    if (!ok)
        failures++;
}

@interface RowsInRectDataSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSInteger _rowCount;
}
@end

@implementation RowsInRectDataSource
- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row
{
    static const CGFloat heights[3] = {10.0, 30.0, 20.0};
    return heights[row];
}
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView
{
    return _rowCount;
}
@end

static void expectRows(NSTableView *table, CGFloat y, CGFloat h, NSUInteger loc, NSUInteger len,
                       const char *tag)
{
    char what[96];
    snprintf(what, sizeof(what), "%s rowsInRect y=%.2f h=%.2f", tag, y, h);
    expectRange([table rowsInRect: NSMakeRect(0, y, 100, h)], NSMakeRange(loc, len), what);
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    RowsInRectDataSource *ds = [[RowsInRectDataSource alloc] init];
    ds->_rowCount = 3;

    NSTableView *table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 200)];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier: @"c0"];
    [col setWidth: 100.0];
    [table addTableColumn: col];
    [col release];

    [table setIntercellSpacing: NSMakeSize(0.0, 0.0)];
    [table setRowHeight: 20.0];
    [table setDataSource: ds];
    [table reloadData];

    // 3 rows: [0, 20), [20, 40), [40, 60)
    // Probe-backed (macOS 26.1.0, p12-out.txt, and macOS 26.7.3, probe r3b/p1712b.m for the cases on exact row
    // edges): rects entirely above row 0 give {0, 0}; the edges are half-open like rectOfRow:.
    expectRange([table rowsInRect: NSMakeRect(0, -10, 100, 5)], NSMakeRange(0, 0),
                "rowsInRect above table {0,-10,100,5}");
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 0)], NSMakeRange(0, 0),
                "rowsInRect zero-height at 0 {0,0,100,0}");
    expectRange([table rowsInRect: NSMakeRect(0, -5, 100, 0)], NSMakeRange(0, 0),
                "rowsInRect zero-height above table {0,-5,100,0}");
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 15)], NSMakeRange(0, 1),
                "rowsInRect inside first row {0,0,100,15}");
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 20)], NSMakeRange(0, 1),
                "rowsInRect exact first row {0,0,100,20}");
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 21)], NSMakeRange(0, 2),
                "rowsInRect crossing into second row {0,0,100,21}");
    expectRange([table rowsInRect: NSMakeRect(0, 20, 100, 20)], NSMakeRange(1, 1),
                "rowsInRect exact second row {0,20,100,20}");
    expectRange([table rowsInRect: NSMakeRect(0, 60, 100, 10)], NSMakeRange(0, 0),
                "rowsInRect below last row {0,60,100,10}");

    // Probe-backed (macOS 26.1, p13, p15): partial rows, with spacing and with delegate heights.
    // 3 rows of 20: [0, 20), [20, 40), [40, 60)
    expectRows(table, 0, 20, 0, 1, "C1");
    expectRows(table, 20, 20, 1, 1, "C1");
    expectRows(table, 19.5, 1, 0, 1, "C1");
    expectRows(table, 10, 0, 0, 0, "C1");
    expectRows(table, 20, 0, 0, 0, "C1");
    expectRows(table, 60, 10, 0, 0, "C1");
    expectRows(table, -5, 5, 0, 0, "C1");
    expectRows(table, 19.5, 0.6, 0, 1, "C1");
    expectRows(table, 19.9, 0.2, 0, 1, "C1");
    expectRows(table, 19, 1.5, 0, 1, "C1");
    expectRows(table, 19.5, 1.5, 0, 2, "C1");
    expectRows(table, 15, 10, 0, 2, "C1");
    expectRows(table, 15, 5, 0, 1, "C1");
    expectRows(table, 15, 5.5, 0, 1, "C1");
    expectRows(table, 19.5, 20, 0, 2, "C1");
    expectRows(table, 10, 0.5, 0, 1, "C1");
    expectRows(table, 0, 0.5, 0, 1, "C1");
    expectRows(table, 0, 20.5, 0, 1, "C1");
    expectRows(table, 0, 21, 0, 2, "C1");
    expectRows(table, 0, 40.5, 0, 2, "C1");
    expectRows(table, -5, 10, 0, 1, "C1");
    expectRows(table, -5, 5.5, 0, 1, "C1");
    expectRows(table, 5, 50, 0, 3, "C1");
    expectRows(table, 5, 56, 0, 3, "C1");
    expectRows(table, 55, 10, 2, 1, "C1");
    expectRows(table, 39.5, 1, 1, 1, "C1");
    expectRows(table, 10, 30, 0, 2, "C1");
    expectRows(table, 10, 31, 0, 3, "C1");

    // Rows of 18 with intercell spacing 2: the same [0, 20), [20, 40), [40, 60) pitch
    [table setRowHeight: 18.0];
    [table setIntercellSpacing: NSMakeSize(0.0, 2.0)];
    [table reloadData];
    expectRows(table, 19.5, 1, 0, 1, "C3");
    expectRows(table, 19.5, 1.5, 0, 2, "C3");
    expectRows(table, 15, 10, 0, 2, "C3");
    expectRows(table, 10, 0.5, 0, 1, "C3");
    expectRows(table, 0, 20.5, 0, 1, "C3");
    expectRows(table, 0, 21, 0, 2, "C3");
    expectRows(table, 5, 56, 0, 3, "C3");
    expectRows(table, 55, 10, 2, 1, "C3");
    expectRows(table, 39.5, 1, 1, 1, "C3");
    expectRows(table, 10, 31, 0, 3, "C3");
    expectRow([table rowAtPoint: NSMakePoint(10, 39.9)], 1, "C3 rowAtPoint y=39.9");
    expectRow([table rowAtPoint: NSMakePoint(10, 40)], 2, "C3 rowAtPoint y=40");

    // Delegate heights 10, 30, 20, no spacing: [0, 10), [10, 40), [40, 60)
    [table setIntercellSpacing: NSMakeSize(0.0, 0.0)];
    [table setDelegate: ds];
    [table reloadData];
    expectRows(table, 19.5, 1, 1, 1, "C2");
    expectRows(table, 19, 1.5, 1, 1, "C2");
    expectRows(table, 15, 10, 1, 1, "C2");
    expectRows(table, 10, 0.5, 1, 0, "C2");
    expectRows(table, 10, 1, 1, 1, "C2");
    expectRows(table, 0, 0.5, 0, 1, "C2");
    expectRows(table, 0, 20.5, 0, 2, "C2");
    expectRows(table, 5, 56, 0, 3, "C2");
    expectRows(table, 55, 10, 2, 1, "C2");
    expectRows(table, 9.5, 1, 0, 1, "C2");
    expectRows(table, 39.5, 1, 1, 1, "C2");
    expectRows(table, 10, 30, 1, 1, "C2");
    expectRows(table, 10, 31, 1, 2, "C2");
    expectRow([table rowAtPoint: NSMakePoint(10, 10)], 1, "C2 rowAtPoint y=10");
    expectRow([table rowAtPoint: NSMakePoint(10, 40)], 2, "C2 rowAtPoint y=40");
    [table setDelegate: nil];
    [table setRowHeight: 20.0];
    [table reloadData];

    expectRow([table rowAtPoint: NSMakePoint(10, -5)], -1, "rowAtPoint y=-5");
    expectRow([table rowAtPoint: NSMakePoint(10, 0)], 0, "rowAtPoint y=0");
    expectRow([table rowAtPoint: NSMakePoint(10, 19)], 0, "rowAtPoint y=19");
    expectRow([table rowAtPoint: NSMakePoint(10, 20)], 1, "rowAtPoint y=20");
    expectRow([table rowAtPoint: NSMakePoint(10, 59)], 2, "rowAtPoint y=59");
    expectRow([table rowAtPoint: NSMakePoint(10, 60)], -1, "rowAtPoint y=60");

    // Observed on macOS 26.7.3 (probe r3b/p1712b.m): an empty rect overlaps no row, wherever it is, and the rows
    // span the width of the shown columns only.
    expectRange([table rowsInRect: NSMakeRect(0, 21, 100, 0)], NSMakeRange(0, 0),
                "rowsInRect zero-height inside the second row {0,21,100,0}");
    expectRange([table rowsInRect: NSMakeRect(0, 20, 100, 0)], NSMakeRange(0, 0),
                "rowsInRect zero-height on a row edge {0,20,100,0}");
    expectRange([table rowsInRect: NSMakeRect(0, 25, 0, 2)], NSMakeRange(0, 0),
                "rowsInRect zero-width {0,25,0,2}");
    expectRange([table rowsInRect: NSMakeRect(0, 42, 100, 1)], NSMakeRange(2, 1),
                "rowsInRect one point in the third row {0,42,100,1}");
    expectRange([table rowsInRect: NSMakeRect(0, -100, 100, 1000)], NSMakeRange(0, 3),
                "rowsInRect around the whole table {0,-100,100,1000}");
    expectRange([table rowsInRect: NSMakeRect(-50, 0, 10, 20)], NSMakeRange(0, 0),
                "rowsInRect left of the rows {-50,0,10,20}");
    expectRange([table rowsInRect: NSMakeRect(500, 0, 10, 20)], NSMakeRange(0, 0),
                "rowsInRect right of the rows {500,0,10,20}");
    expectRange([table rowsInRect: NSMakeRect(100, 0, 10, 20)], NSMakeRange(0, 0),
                "rowsInRect from the row width on {100,0,10,20}");
    expectRow([table rowAtPoint: NSMakePoint(-5, 10)], -1, "rowAtPoint x=-5");
    expectRow([table rowAtPoint: NSMakePoint(500, 10)], -1, "rowAtPoint x=500");
    expectRow([table rowAtPoint: NSMakePoint(100, 10)], -1, "rowAtPoint x=100 (the width)");
    expectRow([table rowAtPoint: NSMakePoint(99.9, 10)], 0, "rowAtPoint x=99.9");

    // Intercell spacing 3x2: a row's rect is 22 high and 103 wide and takes the gap below it (macOS 26.7.3, same probe).
    [table setIntercellSpacing: NSMakeSize(3.0, 2.0)];
    [table reloadData];
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 22)], NSMakeRange(0, 1),
                "spacing: rowsInRect exact first row with its gap {0,0,100,22}");
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 23)], NSMakeRange(0, 2),
                "spacing: rowsInRect one point into the second row {0,0,100,23}");
    expectRange([table rowsInRect: NSMakeRect(0, 20, 100, 20)], NSMakeRange(0, 2),
                "spacing: rowsInRect over the gap of the first row {0,20,100,20}");
    expectRange([table rowsInRect: NSMakeRect(0, 60, 100, 10)], NSMakeRange(2, 1),
                "spacing: rowsInRect in the third row's gap {0,60,100,10}");
    expectRange([table rowsInRect: NSMakeRect(0, 66, 100, 10)], NSMakeRange(0, 0),
                "spacing: rowsInRect below the last row {0,66,100,10}");
    expectRow([table rowAtPoint: NSMakePoint(10, 19)], 0, "spacing: rowAtPoint y=19");
    expectRow([table rowAtPoint: NSMakePoint(10, 21)], 0, "spacing: rowAtPoint y=21 (the gap)");
    expectRow([table rowAtPoint: NSMakePoint(10, 22)], 1, "spacing: rowAtPoint y=22");
    expectRow([table rowAtPoint: NSMakePoint(10, 65)], 2, "spacing: rowAtPoint y=65");
    expectRow([table rowAtPoint: NSMakePoint(10, 66)], -1, "spacing: rowAtPoint y=66");
    expectRow([table rowAtPoint: NSMakePoint(100, 10)], 0, "spacing: rowAtPoint x=100 (inside the 103 wide row)");
    expectRow([table rowAtPoint: NSMakePoint(103, 10)], -1, "spacing: rowAtPoint x=103");

    // 0-row table
    [table setIntercellSpacing: NSMakeSize(0.0, 0.0)];
    ds->_rowCount = 0;
    [table reloadData];
    expectRange([table rowsInRect: NSMakeRect(0, 0, 100, 20)], NSMakeRange(0, 0),
                "rowsInRect 0-row table {0,0,100,20}");
    expectRow([table rowAtPoint: NSMakePoint(10, 0)], -1, "rowAtPoint 0-row table y=0");

    [table release];
    [ds release];
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    [pool release];
    return failures != 0;
}
