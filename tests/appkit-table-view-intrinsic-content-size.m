// Regression test for -[NSTableView intrinsicContentSize] (and NSOutlineView inheritance).
// Verifies width is NSViewNoIntrinsicMetric (-1), height is total row height, and
// row/spacing/count mutations invalidate intrinsicContentSize.
//
// Build: clang -framework AppKit appkit-table-view-intrinsic-content-size.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int gFailures;

#define CHECK(cond, fmt, ...)                                                   \
    do {                                                                        \
        if (!(cond)) {                                                          \
            printf("FAIL line %d: " fmt "\n", __LINE__, ##__VA_ARGS__);        \
            gFailures++;                                                        \
        }                                                                       \
    } while (0)

static BOOL nearVal(CGFloat a, CGFloat b) {
    return fabs(a - b) < 1e-4;
}

@interface ICSDataSource : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
    NSInteger _rows;
    BOOL _useCustomHeights;
}
@property (nonatomic, assign) NSInteger rows;
@property (nonatomic, assign) BOOL useCustomHeights;
@end

@implementation ICSDataSource
@synthesize rows = _rows;
@synthesize useCustomHeights = _useCustomHeights;
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    (void) tableView;
    return _rows;
}

- (id) tableView: (NSTableView *) tableView objectValueForTableColumn: (NSTableColumn *) col row: (NSInteger) row {
    (void) tableView;
    (void) col;
    return [NSString stringWithFormat: @"Row %ld", (long) row];
}

- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row {
    (void) tableView;
    return _useCustomHeights ? (14.0 + row * 6.0) : 18.0;
}
@end

@interface ICSOutlineDataSource : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate> {
    NSArray *_items;
}
@property (nonatomic, retain) NSArray *items;
@end

@implementation ICSOutlineDataSource
@synthesize items = _items;
- (NSInteger) outlineView: (NSOutlineView *) outlineView numberOfChildrenOfItem: (id) item {
    (void) outlineView;
    return item == nil ? (NSInteger) [_items count] : 0;
}

- (id) outlineView: (NSOutlineView *) outlineView child: (NSInteger) index ofItem: (id) item {
    (void) outlineView;
    (void) item;
    return [_items objectAtIndex: (NSUInteger) index];
}

- (BOOL) outlineView: (NSOutlineView *) outlineView isItemExpandable: (id) item {
    (void) outlineView;
    (void) item;
    return NO;
}

- (id) outlineView: (NSOutlineView *) outlineView objectValueForTableColumn: (NSTableColumn *) col byItem: (id) item {
    (void) outlineView;
    (void) col;
    return item;
}

- (void) dealloc {
    [_items release];
    [super dealloc];
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* 1. Empty NSTableView reports {-1, 0}, fittingSize {0, 0}. */
        NSTableView *tv = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
        [tv addTableColumn: col];
        NSSize emptyIcs = [tv intrinsicContentSize];
        NSSize emptyFit = [tv fittingSize];
        CHECK(nearVal(emptyIcs.width, NSViewNoIntrinsicMetric) && nearVal(emptyIcs.height, 0.0),
              "empty NSTableView ics expected (-1,0) got (%.1f,%.1f)", emptyIcs.width, emptyIcs.height);
        CHECK(nearVal(emptyFit.width, 0.0) && nearVal(emptyFit.height, 0.0),
              "empty NSTableView fit expected (0,0) got (%.1f,%.1f)", emptyFit.width, emptyFit.height);

        /* 2. Populated NSTableView (3 rows, rowHeight=18, spacing=(3,2)) -> ics=(-1, 60), fit=(0, 60). */
        ICSDataSource *ds = [[[ICSDataSource alloc] init] autorelease];
        ds.rows = 3;
        [tv setDataSource: ds];
        [tv setRowHeight: 18.0];
        [tv setIntercellSpacing: NSMakeSize(3.0, 2.0)];
        [tv reloadData];
        NSSize popIcs = [tv intrinsicContentSize];
        NSSize popFit = [tv fittingSize];
        CHECK(nearVal(popIcs.width, NSViewNoIntrinsicMetric) && nearVal(popIcs.height, 60.0),
              "populated NSTableView ics expected (-1,60) got (%.1f,%.1f)", popIcs.width, popIcs.height);
        CHECK(nearVal(popFit.width, 0.0) && nearVal(popFit.height, 60.0),
              "populated NSTableView fit expected (0,60) got (%.1f,%.1f)", popFit.width, popFit.height);

        /* 3. Variable delegate row heights: (14+2) + (20+2) + (26+2) = 66. */
        ds.useCustomHeights = YES;
        [tv setDelegate: ds];
        [tv reloadData];
        NSSize varIcs = [tv intrinsicContentSize];
        CHECK(nearVal(varIcs.width, NSViewNoIntrinsicMetric) && nearVal(varIcs.height, 66.0),
              "variable height NSTableView ics expected (-1,66) got (%.1f,%.1f)", varIcs.width, varIcs.height);

        /* 4. Mutations invalidate intrinsicContentSize when translatesAutoresizingMaskIntoConstraints = NO. */
        NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
        [tv setDelegate: nil];
        [tv setTranslatesAutoresizingMaskIntoConstraints: NO];
        [[win contentView] addSubview: tv];
        [win layoutIfNeeded];
        CHECK(![tv needsUpdateConstraints], "expected clean constraints after layoutIfNeeded");

        [tv setRowHeight: 24.0];
        CHECK(nearVal([tv intrinsicContentSize].height, 78.0),
              "setRowHeight expected height 78.0 got %.1f", [tv intrinsicContentSize].height);
        CHECK([tv needsUpdateConstraints], "setRowHeight did not invalidate intrinsicContentSize");

        [win layoutIfNeeded];
        [tv setIntercellSpacing: NSMakeSize(3.0, 4.0)];
        CHECK(nearVal([tv intrinsicContentSize].height, 84.0),
              "setIntercellSpacing expected height 84.0 got %.1f", [tv intrinsicContentSize].height);
        CHECK([tv needsUpdateConstraints], "setIntercellSpacing did not invalidate intrinsicContentSize");

        [win layoutIfNeeded];
        ds.rows = 1;
        [tv reloadData];
        CHECK(nearVal([tv intrinsicContentSize].height, 28.0),
              "reloadData (1 row) expected height 28.0 got %.1f", [tv intrinsicContentSize].height);
        CHECK([tv needsUpdateConstraints], "reloadData did not invalidate intrinsicContentSize");

        [win layoutIfNeeded];
        ds.rows = 0;
        [tv reloadData];
        CHECK(nearVal([tv intrinsicContentSize].height, 0.0),
              "reloadData (0 rows) expected height 0.0 got %.1f", [tv intrinsicContentSize].height);
        CHECK([tv needsUpdateConstraints], "reloadData(0) did not invalidate intrinsicContentSize");
        [win release];

        /* 5. NSOutlineView inherits the same intrinsicContentSize and fittingSize. */
        NSOutlineView *ov = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        NSTableColumn *ocol = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
        [ov addTableColumn: ocol];
        [ov setOutlineTableColumn: ocol];
        ICSOutlineDataSource *ods = [[[ICSOutlineDataSource alloc] init] autorelease];
        ods.items = @[ @"A", @"B", @"C" ];
        [ov setRowHeight: 18.0];
        [ov setIntercellSpacing: NSMakeSize(3.0, 2.0)];
        [ov setDataSource: ods];
        [ov setDelegate: ods];
        [ov reloadData];
        NSSize ovIcs = [ov intrinsicContentSize];
        NSSize ovFit = [ov fittingSize];
        CHECK(nearVal(ovIcs.width, NSViewNoIntrinsicMetric) && nearVal(ovIcs.height, 60.0),
              "NSOutlineView ics expected (-1,60) got (%.1f,%.1f)", ovIcs.width, ovIcs.height);
        CHECK(nearVal(ovFit.width, 0.0) && nearVal(ovFit.height, 60.0),
              "NSOutlineView fit expected (0,60) got (%.1f,%.1f)", ovFit.width, ovFit.height);
    }

    if (gFailures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
