// Copyright (C) 2026 Darling Developers
//
// NSOutlineView asks its delegate outlineView:heightOfRowByItem: for row heights,
// and noteHeightOfRowsWithIndexesChanged: updates row rects, materialized row views,
// and table height for both NSTableView and NSOutlineView.
// No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSTableView (TotalHeightProbe)
- (CGFloat) _totalHeightOfTableView;
@end

static int failures;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        failures++;
}

static BOOL approxEqual(CGFloat a, CGFloat b) {
    return fabs(a - b) < 0.01;
}

@interface OutlineHeightModel : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, retain) NSArray *roots;
@property (nonatomic, retain) NSString *parentItem;
@property (nonatomic, retain) NSString *childItem;
@property (nonatomic, retain) NSString *siblingItem;
@property (nonatomic, assign) CGFloat parentHeight;
@property (nonatomic, assign) CGFloat childHeight;
@property (nonatomic, assign) CGFloat siblingHeight;
@property (nonatomic, assign) NSInteger heightCallCount;
@end

@implementation OutlineHeightModel

- (void) dealloc {
    [_roots release];
    [_parentItem release];
    [_childItem release];
    [_siblingItem release];
    [super dealloc];
}

- (NSInteger) outlineView: (NSOutlineView *) outlineView numberOfChildrenOfItem: (id) item {
    if (item == nil)
        return (NSInteger) [_roots count];
    if (item == _parentItem)
        return 1;
    return 0;
}

- (id) outlineView: (NSOutlineView *) outlineView child: (NSInteger) index ofItem: (id) item {
    if (item == nil)
        return [_roots objectAtIndex: (NSUInteger) index];
    if (item == _parentItem && index == 0)
        return _childItem;
    return nil;
}

- (BOOL) outlineView: (NSOutlineView *) outlineView isItemExpandable: (id) item {
    return item == _parentItem;
}

- (id) outlineView: (NSOutlineView *) outlineView objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item {
    return item;
}

- (NSView *) outlineView: (NSOutlineView *) outlineView viewForTableColumn: (NSTableColumn *) column item: (id) item {
    NSTableCellView *cell = [[[NSTableCellView alloc] initWithFrame: NSMakeRect(0, 0, 100, 17)] autorelease];
    NSTextField *tf = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 17)] autorelease];
    [tf setStringValue: [item description]];
    [cell addSubview: tf];
    [cell setTextField: tf];
    return cell;
}

- (CGFloat) outlineView: (NSOutlineView *) outlineView heightOfRowByItem: (id) item {
    _heightCallCount++;
    if (item == _parentItem)
        return _parentHeight;
    if (item == _childItem)
        return _childHeight;
    if (item == _siblingItem)
        return _siblingHeight;
    return 17.0;
}

@end

@interface TableHeightModel : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, assign) CGFloat row0Height;
@property (nonatomic, assign) CGFloat row1Height;
@end

@implementation TableHeightModel

- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return 2;
}

- (id) tableView: (NSTableView *) tableView objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return row == 0 ? @"First" : @"Second";
}

- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row {
    return row == 0 ? _row0Height : _row1Height;
}

@end

@interface CellOutlineModel : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
@property (nonatomic, retain) NSArray *items;
@property (nonatomic, assign) BOOL calledTableHeight;
@end

@implementation CellOutlineModel
- (void) dealloc {
    [_items release];
    [super dealloc];
}
- (NSInteger) outlineView: (NSOutlineView *) outlineView numberOfChildrenOfItem: (id) item {
    return item == nil ? (NSInteger) [_items count] : 0;
}
- (id) outlineView: (NSOutlineView *) outlineView child: (NSInteger) index ofItem: (id) item {
    return item == nil ? [_items objectAtIndex: (NSUInteger) index] : nil;
}
- (BOOL) outlineView: (NSOutlineView *) outlineView isItemExpandable: (id) item {
    return NO;
}
- (id) outlineView: (NSOutlineView *) outlineView objectValueForTableColumn: (NSTableColumn *) column byItem: (id) item {
    return item;
}
- (CGFloat) outlineView: (NSOutlineView *) outlineView heightOfRowByItem: (id) item {
    return [item isEqual: @"One"] ? 24.0 : 36.0;
}
- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row {
    _calledTableHeight = YES;
    return 99.0;
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {

        OutlineHeightModel *model = [[[OutlineHeightModel alloc] init] autorelease];
        model.parentItem = @"Parent";
        model.childItem = @"Child";
        model.siblingItem = @"Sibling";
        model.roots = [NSArray arrayWithObjects: model.parentItem, model.siblingItem, nil];
        model.parentHeight = 30.0;
        model.childHeight = 26.0;
        model.siblingHeight = 44.0;

        NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 10)] autorelease];
        NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier: @"main"] autorelease];
        [col setWidth: 190.0];
        [outline addTableColumn: col];
        [outline setOutlineTableColumn: col];
        [outline setIntercellSpacing: NSMakeSize(3.0, 2.0)];
        [outline setDataSource: model];
        [outline setDelegate: model];
        [outline reloadData];

        NSRect r0 = [outline rectOfRow: 0];
        NSRect r1 = [outline rectOfRow: 1];
        expect(approxEqual(r0.size.height, 32.0) && approxEqual(r1.origin.y, 32.0) &&
               approxEqual(r1.size.height, 46.0),
               "NSOutlineView uses outlineView:heightOfRowByItem: after reloadData");
        expect(approxEqual([outline _totalHeightOfTableView], 78.0),
               "_totalHeightOfTableView sums outline row heights and intercellSpacing");
        expect(approxEqual([outline frame].size.height, 78.0),
               "outline frame height matches total height of rows");

        [outline expandItem: model.parentItem];
        NSRect e0 = [outline rectOfRow: 0];
        NSRect e1 = [outline rectOfRow: 1];
        NSRect e2 = [outline rectOfRow: 2];
        expect(approxEqual(e0.size.height, 32.0) &&
               approxEqual(e1.origin.y, 32.0) && approxEqual(e1.size.height, 28.0) &&
               approxEqual(e2.origin.y, 60.0) && approxEqual(e2.size.height, 46.0),
               "expanding item uses child height and shifts sibling row");
        expect(approxEqual([outline frame].size.height, 106.0),
               "expanded outline frame height updates to 106");

        NSTableRowView *rv0 = [outline rowViewAtRow: 0 makeIfNecessary: YES];
        NSTableRowView *rv1 = [outline rowViewAtRow: 1 makeIfNecessary: YES];
        NSView *cv0 = [outline viewAtColumn: 0 row: 0 makeIfNecessary: NO];
        expect(rv0 != nil && rv1 != nil && cv0 != nil &&
               approxEqual([rv1 frame].origin.y, 32.0) &&
               approxEqual([cv0 frame].size.height, 30.0),
               "materialized row and cell views start at expected frames");

        model.parentHeight = 50.0;
        [outline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0]];
        NSRect u0 = [outline rectOfRow: 0];
        NSRect u1 = [outline rectOfRow: 1];
        NSRect u2 = [outline rectOfRow: 2];
        expect(approxEqual(u0.size.height, 52.0) &&
               approxEqual(u1.origin.y, 52.0) &&
               approxEqual(u2.origin.y, 80.0),
               "noteHeightOfRowsWithIndexesChanged: updates row rects for changed item");
        expect(approxEqual([outline frame].size.height, 126.0),
               "noteHeightOfRowsWithIndexesChanged: updates outline frame height");
        expect(approxEqual([rv0 frame].size.height, 52.0) &&
               approxEqual([rv1 frame].origin.y, 52.0) &&
               approxEqual([cv0 frame].size.height, 50.0),
               "noteHeightOfRowsWithIndexesChanged: updates materialized row and cell views");

        model.parentHeight = 22.0;
        [outline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0]];
        expect(approxEqual([outline rectOfRow: 0].size.height, 24.0) &&
               approxEqual([rv0 frame].size.height, 24.0) &&
               approxEqual([cv0 frame].size.height, 22.0) &&
               approxEqual([outline frame].size.height, 98.0),
               "noteHeightOfRowsWithIndexesChanged: supports shrinking row heights");

        id nilSet = nil;
        [outline noteHeightOfRowsWithIndexesChanged: nilSet];
        [outline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSet]];
        [outline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 99]];
        expect(approxEqual([outline frame].size.height, 98.0),
               "nil, empty, and out-of-range indexSets are safe no-ops");

        CellOutlineModel *cellModel = [[[CellOutlineModel alloc] init] autorelease];
        cellModel.items = [NSArray arrayWithObjects: @"One", @"Two", nil];
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 140)] autorelease];
        NSOutlineView *cellOutline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 140)] autorelease];
        NSTableColumn *cCol = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
        [cCol setWidth: 190.0];
        [cellOutline addTableColumn: cCol];
        [cellOutline setOutlineTableColumn: cCol];
        [cellOutline setIntercellSpacing: NSMakeSize(3.0, 2.0)];
        [cellOutline setHeaderView: nil];
        [scroll setDocumentView: cellOutline];
        [cellOutline setDataSource: cellModel];
        [cellOutline setDelegate: cellModel];
        [cellOutline reloadData];
        expect(!cellModel.calledTableHeight &&
               approxEqual([cellOutline rectOfRow: 0].size.height, 26.0) &&
               approxEqual([cellOutline rectOfRow: 1].size.height, 38.0) &&
               approxEqual([cellOutline frame].size.height, 140.0),
               "cell-based NSOutlineView uses heightOfRowByItem:, ignores tableView:heightOfRow:, and clamps to clipView");

        cellModel.items = [NSArray array];
        [cellOutline reloadData];
        [cellOutline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0]];
        expect([cellOutline numberOfRows] == 0, "0-row outline handles noteHeightOfRowsWithIndexesChanged: safely");

        TableHeightModel *tModel = [[[TableHeightModel alloc] init] autorelease];
        tModel.row0Height = 20.0;
        tModel.row1Height = 30.0;

        NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 10)] autorelease];
        NSTableColumn *tCol = [[[NSTableColumn alloc] initWithIdentifier: @"t"] autorelease];
        [tCol setWidth: 190.0];
        [table addTableColumn: tCol];
        [table setIntercellSpacing: NSMakeSize(3.0, 2.0)];
        [table setDataSource: tModel];
        [table setDelegate: tModel];
        [table reloadData];
        expect(approxEqual([table frame].size.height, 54.0),
               "NSTableView initial frame height matches delegate row heights");

        tModel.row0Height = 40.0;
        [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0]];
        expect(approxEqual([table rectOfRow: 0].size.height, 42.0) &&
               approxEqual([table rectOfRow: 1].origin.y, 42.0) &&
               approxEqual([table frame].size.height, 74.0),
               "NSTableView noteHeightOfRowsWithIndexesChanged: updates frame height and following row rect");

        OutlineHeightModel *autoModel = [[[OutlineHeightModel alloc] init] autorelease];
        autoModel.parentItem = @"AutoA";
        autoModel.siblingItem = @"AutoB";
        autoModel.roots = [NSArray arrayWithObjects: autoModel.parentItem, autoModel.siblingItem, nil];
        autoModel.parentHeight = -1.0;
        autoModel.siblingHeight = -1.0;

        NSOutlineView *autoOutline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 10)] autorelease];
        NSTableColumn *aCol = [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease];
        [aCol setWidth: 190.0];
        [autoOutline addTableColumn: aCol];
        [autoOutline setOutlineTableColumn: aCol];
        [autoOutline setRowHeight: 28.0];
        [autoOutline setIntercellSpacing: NSMakeSize(3.0, 2.0)];
        [autoOutline setUsesAutomaticRowHeights: YES];
        [autoOutline setDataSource: autoModel];
        [autoOutline setDelegate: autoModel];
        [autoOutline reloadData];
        [autoOutline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 2)]];
        NSView *autoCell = [autoOutline viewAtColumn: 0 row: 0 makeIfNecessary: YES];
        expect(autoModel.heightCallCount == 0 &&
               approxEqual([autoOutline rectOfRow: 0].size.height, 30.0) &&
               approxEqual([autoOutline rectOfRow: 1].size.height, 30.0) &&
               [autoCell frame].size.height > 0.0,
               "usesAutomaticRowHeights=YES skips heightOfRowByItem: and keeps rowHeight");

        autoModel.parentHeight = 36.0;
        autoModel.siblingHeight = 42.0;
        [autoOutline setUsesAutomaticRowHeights: NO];
        expect(autoModel.heightCallCount > 0 &&
               approxEqual([autoOutline rectOfRow: 0].size.height, 38.0) &&
               approxEqual([autoOutline rectOfRow: 1].size.height, 44.0) &&
               approxEqual([autoOutline frame].size.height, 82.0) &&
               approxEqual([autoCell frame].size.height, 36.0),
               "toggling usesAutomaticRowHeights YES->NO applies delegate heights and updates views");

        NSInteger callsBeforeAuto = autoModel.heightCallCount;
        [autoOutline setUsesAutomaticRowHeights: YES];
        expect(autoModel.heightCallCount == callsBeforeAuto &&
               approxEqual([autoOutline rectOfRow: 0].size.height, 30.0) &&
               approxEqual([autoOutline rectOfRow: 1].size.height, 30.0) &&
               approxEqual([autoOutline frame].size.height, 60.0) &&
               approxEqual([autoCell frame].size.height, 28.0),
               "toggling usesAutomaticRowHeights NO->YES restores effectiveRowHeight without querying delegate");

        [autoOutline setUsesAutomaticRowHeights: NO];
        CGFloat badHeights[4] = { -1.0, 0.0, NAN, INFINITY };
        BOOL allBadFallback = YES;
        for (int b = 0; b < 4; b++) {
            autoModel.parentHeight = badHeights[b];
            [autoOutline noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndex: 0]];
            if (!approxEqual([autoOutline rectOfRow: 0].size.height, 30.0) ||
                [autoCell frame].size.height <= 0.0)
                allBadFallback = NO;
        }
        expect(allBadFallback,
               "non-positive, NAN, and INFINITY delegate heights fall back to effectiveRowHeight");
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
