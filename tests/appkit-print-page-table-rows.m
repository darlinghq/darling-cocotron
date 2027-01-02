// The bottom of a page does not cut a row of an NSTableView or an NSOutlineView. Needs a display (a private Xvfb).
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what, BOOL outline) {
    if (!ok) {
        printf("FAIL: %s (%s view)\n", what, outline ? "outline" : "table");
        failures++;
    }
}

static NSMutableArray *pages;
// the outline view is given the same objects each time it asks
static NSMutableArray *children;

static CGFloat heightOfRow(NSInteger row) {
    return 17 + 16 * (row % 3);
}

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate>
@end
@implementation Source
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 60;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return [NSString stringWithFormat: @"row %ld", (long) row];
}
- (CGFloat) tableView: (NSTableView *) table heightOfRow: (NSInteger) row {
    return heightOfRow(row);
}
- (NSInteger) outlineView: (NSOutlineView *) outline numberOfChildrenOfItem: (id) item {
    return item == nil ? 2 : [item isEqual: @"first"] ? 58 : 0;
}
- (id) outlineView: (NSOutlineView *) outline child: (NSInteger) index ofItem: (id) item {
    if (item == nil)
        return index == 0 ? @"first" : @"last";
    return [children objectAtIndex: index];
}
- (BOOL) outlineView: (NSOutlineView *) outline isItemExpandable: (id) item {
    return [item isEqual: @"first"];
}
- (id) outlineView: (NSOutlineView *) outline objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item {
    return item;
}
- (CGFloat) outlineView: (NSOutlineView *) outline heightOfRowByItem: (id) item {
    return heightOfRow([item length]);
}
@end

@interface PagedTableView : NSTableView
@end
@implementation PagedTableView
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

@interface PagedOutlineView : NSOutlineView
@end
@implementation PagedOutlineView
- (void) beginPageInRect: (NSRect) rect atPlacement: (NSPoint) placement {
    [pages addObject: [NSValue valueWithRect: rect]];
    [super beginPageInRect: rect atPlacement: placement];
}
@end

static BOOL print(NSView *view) {
    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent: @"page-table.XXXXXX"];
    char dir[1024];
    snprintf(dir, sizeof dir, "%s", [pattern fileSystemRepresentation]);
    if (mkdtemp(dir) == NULL)
        return NO;
    NSString *path = [[NSString stringWithUTF8String: dir] stringByAppendingPathComponent: @"job.pdf"];
    NSPrintInfo *info = [[[NSPrintInfo alloc] init] autorelease];
    [info setPaperSize: NSMakeSize(300, 400)];
    [info setLeftMargin: 0];
    [info setRightMargin: 0];
    [info setTopMargin: 0];
    [info setBottomMargin: 0];
    NSPrintOperation *operation = [NSPrintOperation printOperationWithView: view printInfo: info];
    [[operation printInfo] setJobDisposition: NSPrintSaveJob];
    [[[operation printInfo] dictionary] setObject: path forKey: NSPrintSavePath];
    [operation setShowsPrintPanel: NO];
    [operation setShowsProgressPanel: NO];
    BOOL ran = [operation runOperation];
    unlink([path fileSystemRepresentation]);
    rmdir(dir);
    return ran;
}

static void test(BOOL outline) {
    Source *source = [[[Source alloc] init] autorelease];
    Class class = outline ? [PagedOutlineView class] : [PagedTableView class];
    NSTableView *table = [[[class alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"name"] autorelease];
    [column setWidth: 150];
    [table addTableColumn: column];
    [table setIntercellSpacing: NSMakeSize(3, 6)];
    [table setDelegate: (id) source];
    [table setDataSource: (id) source];
    if (outline) {
        [(NSOutlineView *) table setOutlineTableColumn: column];
        [(NSOutlineView *) table expandItem: @"first"];
    }
    [table reloadData];
    NSInteger rows = [table numberOfRows];
    expect(rows == 60, "number of rows", outline);
    [table setFrameSize: NSMakeSize(200, NSMaxY([table rectOfRow: rows - 1]))];

    pages = [NSMutableArray array];
    expect(print(table), "the operation ran", outline);
    expect([pages count] > 2, "several pages", outline);

    BOOL whole = YES, contiguous = YES;
    for (NSUInteger page = 0; page + 1 < [pages count]; page++) {
        CGFloat edge = NSMaxY([[pages objectAtIndex: page] rectValue]);
        contiguous = contiguous && fabs(edge - NSMinY([[pages objectAtIndex: page + 1] rectValue])) < 0.01;
        for (NSInteger row = 0; row < rows; row++) {
            NSRect rect = [table rectOfRow: row];
            if (NSMinY(rect) < edge - 0.01 && NSMaxY(rect) > edge + 0.01)
                whole = NO;
        }
    }
    expect(whole, "no row is cut", outline);
    // guard: holds before the fix too
    expect(contiguous, "each page starts where the one before ends", outline);

    // the view ends inside a row, past the middle of the 400 point page: the end is not moved to another page
    NSRect cut = [table rectOfRow: [table rowAtPoint: NSMakePoint(0, 300)]];
    [table setFrameSize: NSMakeSize(200, NSMidY(cut))];
    pages = [NSMutableArray array];
    expect(print(table), "the operation ran", outline);
    expect([pages count] == 1, "one page for a view shorter than its rows", outline); // guard
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        children = [NSMutableArray array];
        for (int i = 0; i < 58; i++)
            [children addObject: [NSString stringWithFormat: @"child %d", i]];
        test(NO);
        test(YES);
    }
    printf(failures ? "FAIL appkit-print-page-table-rows\n" : "PASS appkit-print-page-table-rows\n");
    return failures != 0;
}
