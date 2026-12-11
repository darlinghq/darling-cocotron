// CFLAGS: -framework Foundation -framework AppKit
//
// NSTableView rowsInRect: and rowAtPoint: boundary behavior, from mac probes p13, p15, macOS 26.1 (25B78):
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
