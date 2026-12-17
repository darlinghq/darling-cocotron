// Copyright (C) 2026 Darling Developers
//
// Regression test verifying that NSTableView / NSOutlineView with
// NSTableViewStyleSourceList uses macOS 26.7.3 source-list row heights (24 /
// 28 / 32 pt for Small / Medium / Large rowSizeStyle), refreshes styled row
// heights regardless of whether setStyle: or setRowSizeStyle: is called first,
// updates _totalHeightOfTableView and cached _rowHeights without calling
// reloadData, keeps -rowHeight untouched, and preserves delegate row heights.
//
// Source: public NSTableView documentation (style, rowSizeStyle,
// effectiveRowSizeStyle, rowHeight, rectOfRow:) and macOS 26.7.3
// NSTableViewStyleData metrics recorded in AppKit/NSTableViewStyleData.m.
//
// Needs no display.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSTableView (TotalHeightProbe)
- (CGFloat) _totalHeightOfTableView;
@end

static int gFailures = 0;

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        gFailures++;
}

@interface PlainRows : NSObject <NSTableViewDataSource>
@end

@implementation PlainRows
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return 4;
}

- (id) tableView: (NSTableView *) tableView objectValueForTableColumn: (NSTableColumn *) col row: (NSInteger) row {
    return @"Item";
}
@end

@interface OutlineRows : NSObject <NSOutlineViewDataSource> {
    NSArray *_items;
}
@end

@implementation OutlineRows
- (instancetype) init {
    if ((self = [super init]) != nil)
        _items = [[NSArray alloc] initWithObjects: @"General", @"Accounts", @"Behaviors", @"Navigation", nil];
    return self;
}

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

- (id) outlineView: (NSOutlineView *) outlineView objectValueForTableColumn: (NSTableColumn *) col byItem: (id) item {
    return item;
}
@end

@interface DelegateHeightRows : PlainRows <NSTableViewDelegate> {
@public
    NSInteger reloadOrCountCalls;
}
@end

@implementation DelegateHeightRows
- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    reloadOrCountCalls++;
    return [super numberOfRowsInTableView: tableView];
}

- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row {
    return 55.0;
}
@end

static CGFloat rowContentHeight(NSTableView *table) {
    if ([table numberOfRows] <= 0)
        return -1.0;
    return [table rectOfRow: 0].size.height - [table intercellSpacing].height;
}

static CGFloat lineHeight(NSControlSize size) {
    return [[NSFont systemFontOfSize: [NSFont systemFontSizeForControlSize: size]] defaultLineHeightForFont];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        PlainRows *rows = [[[PlainRows alloc] init] autorelease];
        OutlineRows *outlineRows = [[[OutlineRows alloc] init] autorelease];

        /* Case 1: Source-list NSOutlineView rowSizeStyle Small / Medium / Default / Large. */
        NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)] autorelease];
        NSTableColumn *col = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
        [outline addTableColumn: col];
        [outline setOutlineTableColumn: col];
        [outline setDataSource: outlineRows];
        [outline reloadData];
        [outline setStyle: NSTableViewStyleSourceList];

        [outline setRowSizeStyle: NSTableViewRowSizeStyleSmall];
        expect([outline numberOfRows] == 4 &&
               fabs(rowContentHeight(outline) - 24.0) < 0.01 &&
               [outline rectOfRow: 1].size.height > 20.0 &&
               fabs([outline rectOfRow: 1].origin.y - [outline rectOfRow: 0].size.height) < 0.01,
               "case 1: SourceList NSOutlineView Small uses 24pt height across 4 real rows");

        [outline setRowSizeStyle: NSTableViewRowSizeStyleMedium];
        expect(fabs(rowContentHeight(outline) - 28.0) < 0.01 &&
               fabs([outline _totalHeightOfTableView] - 4.0 * (28.0 + [outline intercellSpacing].height)) < 0.01,
               "case 1: SourceList NSOutlineView Medium uses 28pt height and matches _totalHeightOfTableView");

        [outline setRowSizeStyle: NSTableViewRowSizeStyleDefault];
        expect([outline effectiveRowSizeStyle] == NSTableViewRowSizeStyleMedium &&
               fabs(rowContentHeight(outline) - 28.0) < 0.01,
               "case 1: SourceList NSOutlineView Default resolves to Medium 28pt height");

        [outline setRowSizeStyle: NSTableViewRowSizeStyleLarge];
        expect(fabs(rowContentHeight(outline) - 32.0) < 0.01,
               "case 1: SourceList NSOutlineView Large uses 32pt height");

        /* Case 2: Order independence (setRowSizeStyle before setStyle:SourceList, then Automatic -> Plain). */
        NSTableView *t2 = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)] autorelease];
        [t2 addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
        [t2 setDataSource: rows];
        [t2 setRowSizeStyle: NSTableViewRowSizeStyleMedium];
        expect(fabs(rowContentHeight(t2) - lineHeight(NSRegularControlSize)) < 0.01,
               "case 2: Plain Medium keeps system font line height");
        [t2 setStyle: NSTableViewStyleSourceList];
        expect(fabs(rowContentHeight(t2) - 28.0) < 0.01,
               "case 2: setting SourceList after Medium updates height to 28pt");
        [t2 setStyle: NSTableViewStyleAutomatic];
        expect(fabs(rowContentHeight(t2) - lineHeight(NSRegularControlSize)) < 0.01,
               "case 2: switching back to Automatic reverts to system font line height");

        /* Case 3: Cached _rowHeights refreshes on setStyle: / setRowSizeStyle: without delegate. */
        NSTableView *t3 = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)] autorelease];
        [t3 addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
        [t3 setDataSource: rows];
        [t3 setRowHeight: 40.0];
        [t3 setRowSizeStyle: NSTableViewRowSizeStyleMedium];
        [t3 noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 4)]];
        [t3 setStyle: NSTableViewStyleSourceList];
        expect(fabs(rowContentHeight(t3) - 28.0) < 0.01 &&
               fabs([t3 _totalHeightOfTableView] - 4.0 * (28.0 + [t3 intercellSpacing].height)) < 0.01,
               "case 3: cached _rowHeights and _totalHeightOfTableView update to 28pt on setStyle:SourceList");
        [t3 setRowSizeStyle: NSTableViewRowSizeStyleLarge];
        expect(fabs(rowContentHeight(t3) - 32.0) < 0.01,
               "case 3: cached _rowHeights updates to 32pt when rowSizeStyle becomes Large");
        [t3 setRowSizeStyle: NSTableViewRowSizeStyleCustom];
        expect(fabs(rowContentHeight(t3) - 40.0) < 0.01,
               "case 3: switching cached table to Custom restores explicit rowHeight");

        /* Case 4: -rowHeight property stays untouched across style and rowSizeStyle changes. */
        expect(fabs([t3 rowHeight] - 40.0) < 0.01,
               "case 4: explicit rowHeight=40 remains untouched after style/rowSizeStyle changes");

        /* Case 5: Delegate heightOfRow: preserved (including setRowSizeStyle before setStyle) and setStyle does not query numberOfRows. */
        DelegateHeightRows *delRows = [[[DelegateHeightRows alloc] init] autorelease];
        NSTableView *t5 = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)] autorelease];
        [t5 addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
        [t5 setDataSource: delRows];
        [t5 setDelegate: delRows];
        [t5 setRowSizeStyle: NSTableViewRowSizeStyleMedium];
        [t5 noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 4)]];
        delRows->reloadOrCountCalls = 0;
        [t5 setStyle: NSTableViewStyleSourceList];
        expect(delRows->reloadOrCountCalls == 0,
               "case 5: setStyle:SourceList does not re-query dataSource numberOfRows");
        expect(fabs(rowContentHeight(t5) - 55.0) < 0.01,
               "case 5: delegate heightOfRow: 55pt preserved across setRowSizeStyle:Medium -> setStyle:SourceList");
        [t5 setRowSizeStyle: NSTableViewRowSizeStyleLarge];
        expect(fabs(rowContentHeight(t5) - 55.0) < 0.01,
               "case 5: delegate heightOfRow: 55pt preserved across subsequent setRowSizeStyle:Large");

        /* Case 6: Plain table keeps system font line height for Small and Medium. */
        NSTableView *t6 = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)] autorelease];
        [t6 addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
        [t6 setDataSource: rows];
        [t6 setRowSizeStyle: NSTableViewRowSizeStyleSmall];
        expect(fabs(rowContentHeight(t6) - lineHeight(NSSmallControlSize)) < 0.01,
               "case 6: Plain Small keeps small system font line height");
        [t6 setRowSizeStyle: NSTableViewRowSizeStyleMedium];
        expect(fabs(rowContentHeight(t6) - lineHeight(NSRegularControlSize)) < 0.01,
               "case 6: Plain Medium keeps regular system font line height");
    }
    return gFailures != 0 ? 1 : 0;
}
