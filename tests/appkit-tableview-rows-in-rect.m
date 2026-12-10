// CFLAGS: -framework Foundation -framework AppKit
//
// NSTableView rowsInRect: and rowAtPoint: boundary behavior:
// - rowsInRect: returns {0, 0} for rects above the table, zero-height rects,
//   rects below the last row, and empty tables, and spans exact intersecting
//   rows without over-counting at row boundaries.
// - rowAtPoint: returns -1 for y < 0, y >= total row height, and empty tables,
//   and maps valid y values to the containing row.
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

@interface RowsInRectDataSource : NSObject <NSTableViewDataSource> {
@public
    NSInteger _rowCount;
}
@end

@implementation RowsInRectDataSource
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView
{
    return _rowCount;
}
@end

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
    // Probe-backed (macOS 26.1.0, p12-out.txt): rects entirely above row 0 give {0, 0}. The cases on
    // exact row edges, including the zero-height rect at row 0's top, are inferred from half-open
    // row geometry consistent with rectOfRow:, not from a probe.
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

    expectRow([table rowAtPoint: NSMakePoint(10, -5)], -1, "rowAtPoint y=-5");
    expectRow([table rowAtPoint: NSMakePoint(10, 0)], 0, "rowAtPoint y=0");
    expectRow([table rowAtPoint: NSMakePoint(10, 19)], 0, "rowAtPoint y=19");
    expectRow([table rowAtPoint: NSMakePoint(10, 20)], 1, "rowAtPoint y=20");
    expectRow([table rowAtPoint: NSMakePoint(10, 59)], 2, "rowAtPoint y=59");
    expectRow([table rowAtPoint: NSMakePoint(10, 60)], -1, "rowAtPoint y=60");

    // 0-row table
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
