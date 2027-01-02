// NSGridView, NSGridRow, NSGridColumn and NSGridCell: creating a grid view, reaching its rows,
// columns and cells, adding, inserting, removing and moving rows and columns, merging cells,
// the settings of rows, columns and cells, and archiving.
#import <AppKit/AppKit.h>
#include <float.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...)                                                       \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("FAIL %s:%d: ", __FILE__, __LINE__);                        \
            printf(__VA_ARGS__);                                               \
            printf("\n");                                                      \
            failures++;                                                        \
        }                                                                      \
    } while (0)

static NSView *box(CGFloat width, CGFloat height) {
    return [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, height)] autorelease];
}

static BOOL raises(NSString *name, void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: name];
    }
    return NO;
}

static void testCreation(void) {
    NSGridView *empty = [NSGridView gridViewWithNumberOfColumns: 3 rows: 2];

    CHECK([empty numberOfColumns] == 3 && [empty numberOfRows] == 2, "3 x 2 grid has %ld columns, %ld rows",
          (long) [empty numberOfColumns], (long) [empty numberOfRows]);
    for (NSInteger row = 0; row < 2; row++)
        for (NSInteger column = 0; column < 3; column++) {
            NSGridCell *cell = [empty cellAtColumnIndex: column rowIndex: row];

            CHECK(cell != nil && [cell contentView] == nil, "new cell %ld,%ld is empty", (long) column, (long) row);
            CHECK([cell row] == [empty rowAtIndex: row] && [cell column] == [empty columnAtIndex: column],
                  "cell %ld,%ld knows its row and column", (long) column, (long) row);
            CHECK([[empty rowAtIndex: row] cellAtIndex: column] == cell && [[empty columnAtIndex: column] cellAtIndex: row] == cell,
                  "row and column reach the same cell %ld,%ld", (long) column, (long) row);
        }
    CHECK(NSEqualRects([empty frame], NSZeroRect), "a grid of empty cells starts with a zero frame");
    CHECK([[empty rowAtIndex: 1] numberOfCells] == 3 && [[empty columnAtIndex: 2] numberOfCells] == 2, "cells per row and column");
    CHECK([[empty rowAtIndex: 0] gridView] == empty && [[empty columnAtIndex: 0] gridView] == empty, "rows and columns know the grid view");
    CHECK([empty indexOfRow: [empty rowAtIndex: 1]] == 1 && [empty indexOfColumn: [empty columnAtIndex: 2]] == 2, "indexes of rows and columns");
    NSGridView *other = [NSGridView gridViewWithNumberOfColumns: 1 rows: 1];
    CHECK([empty indexOfRow: [other rowAtIndex: 0]] == NSNotFound && [empty indexOfColumn: [other columnAtIndex: 0]] == NSNotFound,
          "a row or column of another grid has no index");

    NSView *a = box(10, 10), *b = box(10, 10), *c = box(10, 10), *d = box(10, 10);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, b ], @[ c ], @[ d, [NSGridCell emptyContentView], box(5, 5) ] ]];

    CHECK([grid numberOfColumns] == 3 && [grid numberOfRows] == 3, "from views: %ld x %ld", (long) [grid numberOfColumns], (long) [grid numberOfRows]);
    CHECK([[grid cellAtColumnIndex: 0 rowIndex: 0] contentView] == a && [[grid cellAtColumnIndex: 1 rowIndex: 0] contentView] == b,
          "first row holds its views");
    CHECK([[grid cellAtColumnIndex: 1 rowIndex: 1] contentView] == nil, "a short row leaves cells empty");
    CHECK([[grid cellAtColumnIndex: 1 rowIndex: 2] contentView] == nil, "the empty content view leaves a cell empty");
    CHECK(NSEqualRects([grid frame], NSZeroRect), "a grid from views starts with a zero frame");
    CHECK([a superview] == grid && [d superview] == grid, "content views become subviews of the grid view");
    CHECK([grid cellForView: c] == [grid cellAtColumnIndex: 0 rowIndex: 1], "cell of a view");
    CHECK([grid cellForView: box(1, 1)] == nil, "a view outside the grid has no cell");

    NSView *wrapper = box(40, 40), *inner = box(5, 5);
    [wrapper addSubview: inner];
    [[grid cellAtColumnIndex: 2 rowIndex: 0] setContentView: wrapper];
    CHECK([grid cellForView: inner] == [grid cellAtColumnIndex: 2 rowIndex: 0], "cell of a view below a content view");
}

static void testDefaults(void) {
    NSGridView *grid = [NSGridView gridViewWithNumberOfColumns: 1 rows: 1];
    NSGridRow *row = [grid rowAtIndex: 0];
    NSGridColumn *column = [grid columnAtIndex: 0];
    NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];

    CHECK([row height] == NSGridViewSizeForContent && [column width] == NSGridViewSizeForContent, "rows and columns are sized for content");
    // quirk: the observed value of the constant (smallest positive normalized float), not 0 or -1
    CHECK((float) NSGridViewSizeForContent == FLT_MIN, "quirk size for content value: %g", (double) NSGridViewSizeForContent);
    CHECK([row topPadding] == 0 && [row bottomPadding] == 0 && [column leadingPadding] == 0 && [column trailingPadding] == 0, "no padding");
    CHECK(![row isHidden] && ![column isHidden], "not hidden");
    CHECK([row yPlacement] == NSGridCellPlacementInherited && [column xPlacement] == NSGridCellPlacementInherited &&
              [cell xPlacement] == NSGridCellPlacementInherited && [cell yPlacement] == NSGridCellPlacementInherited,
          "rows, columns and cells inherit placements");
    CHECK([row rowAlignment] == NSGridRowAlignmentInherited && [cell rowAlignment] == NSGridRowAlignmentInherited, "rows and cells inherit alignment");
    // quirk defaults (observed on a Mac): spacing 6, placements leading and top, no row alignment
    CHECK([grid rowSpacing] == 6 && [grid columnSpacing] == 6, "quirk defaults: spacing");
    CHECK([grid xPlacement] == NSGridCellPlacementLeading && [grid yPlacement] == NSGridCellPlacementTop && [grid rowAlignment] == NSGridRowAlignmentNone,
          "quirk defaults: grid placements %ld %ld and alignment %ld", (long) [grid xPlacement], (long) [grid yPlacement], (long) [grid rowAlignment]);
    CHECK(NSGridCellPlacementInherited == 0 && NSGridCellPlacementNone == 1 && NSGridCellPlacementLeading == 2 && NSGridCellPlacementTrailing == 3 &&
              NSGridCellPlacementCenter == 4 && NSGridCellPlacementFill == 5 && NSGridRowAlignmentInherited == 0 && NSGridRowAlignmentNone == 1 &&
              NSGridRowAlignmentFirstBaseline == 2 && NSGridRowAlignmentLastBaseline == 3,
          "enumeration values");
    CHECK([[cell customPlacementConstraints] count] == 0, "no custom constraints");
    CHECK([NSGridCell emptyContentView] != nil && [NSGridCell emptyContentView] == [NSGridCell emptyContentView], "one shared empty content view");

    [row setHeight: 30];
    [column setWidth: 80];
    [row setTopPadding: 1];
    [row setBottomPadding: 2];
    [column setLeadingPadding: 3];
    [column setTrailingPadding: 4];
    [row setHidden: YES];
    [column setHidden: YES];
    [row setYPlacement: NSGridCellPlacementBottom];
    [column setXPlacement: NSGridCellPlacementTrailing];
    [row setRowAlignment: NSGridRowAlignmentLastBaseline];
    [cell setXPlacement: NSGridCellPlacementFill];
    [cell setYPlacement: NSGridCellPlacementCenter];
    [cell setRowAlignment: NSGridRowAlignmentFirstBaseline];
    [grid setXPlacement: NSGridCellPlacementCenter];
    [grid setYPlacement: NSGridCellPlacementTop];
    [grid setRowAlignment: NSGridRowAlignmentFirstBaseline];
    [grid setRowSpacing: 2];
    [grid setColumnSpacing: 3];
    CHECK([row height] == 30 && [column width] == 80 && [row topPadding] == 1 && [row bottomPadding] == 2 &&
              [column leadingPadding] == 3 && [column trailingPadding] == 4 && [row isHidden] && [column isHidden],
          "row and column settings are kept");
    CHECK([row yPlacement] == NSGridCellPlacementBottom && [column xPlacement] == NSGridCellPlacementTrailing &&
              [row rowAlignment] == NSGridRowAlignmentLastBaseline && [cell xPlacement] == NSGridCellPlacementFill &&
              [cell yPlacement] == NSGridCellPlacementCenter && [cell rowAlignment] == NSGridRowAlignmentFirstBaseline,
          "placements and alignments are kept");
    CHECK([grid xPlacement] == NSGridCellPlacementCenter && [grid yPlacement] == NSGridCellPlacementTop &&
              [grid rowAlignment] == NSGridRowAlignmentFirstBaseline && [grid rowSpacing] == 2 && [grid columnSpacing] == 3,
          "grid settings are kept");

    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem: box(1, 1) attribute: NSLayoutAttributeWidth relatedBy: NSLayoutRelationEqual
                                                                     toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: 5];
    [cell setCustomPlacementConstraints: @[ constraint ]];
    CHECK([[cell customPlacementConstraints] isEqualToArray: @[ constraint ]], "custom placement constraints are kept");
    CHECK(NSGridCellPlacementTop == NSGridCellPlacementLeading && NSGridCellPlacementBottom == NSGridCellPlacementTrailing, "top and bottom alias leading and trailing");
}

static void testRowsAndColumns(void) {
    NSView *a = box(10, 10), *b = box(10, 10), *c = box(10, 10), *d = box(10, 10);
    NSGridView *grid = [NSGridView gridViewWithNumberOfColumns: 0 rows: 0];

    NSGridRow *first = [grid addRowWithViews: @[ a, b ]];
    CHECK([grid numberOfRows] == 1 && [grid numberOfColumns] == 2, "a row of two views in an empty grid adds two columns");
    NSGridRow *second = [grid addRowWithViews: @[ c ]];
    NSGridRow *inserted = [grid insertRowAtIndex: 1 withViews: @[ d ]];
    CHECK([grid rowAtIndex: 0] == first && [grid rowAtIndex: 1] == inserted && [grid rowAtIndex: 2] == second, "insert puts the row at the index");
    CHECK([[grid cellAtColumnIndex: 0 rowIndex: 1] contentView] == d, "inserted row holds its view");

    [grid moveRowAtIndex: 2 toIndex: 0];
    CHECK([grid rowAtIndex: 0] == second && [grid rowAtIndex: 1] == first && [grid rowAtIndex: 2] == inserted, "row moved to the front");
    CHECK([[grid cellAtColumnIndex: 0 rowIndex: 0] contentView] == c, "a moved row keeps its cells");
    [grid removeRowAtIndex: 0];
    CHECK([grid numberOfRows] == 2 && [second gridView] == nil, "a removed row has no grid view");
    CHECK([c superview] == grid && [grid cellForView: c] == nil, "a removed row leaves its views in the grid view, outside any cell");

    NSGridColumn *extra = [grid addColumnWithViews: @[ box(3, 3), box(4, 4) ]];
    CHECK([grid numberOfColumns] == 3 && [grid columnAtIndex: 2] == extra, "column added at the end");
    CHECK([[extra cellAtIndex: 1] contentView] != nil, "column holds its views");
    NSGridColumn *front = [grid insertColumnAtIndex: 0 withViews: @[]];
    CHECK([grid columnAtIndex: 0] == front && [[grid cellAtColumnIndex: 1 rowIndex: 0] contentView] == a, "inserted column shifts the others");
    [grid moveColumnAtIndex: 0 toIndex: 2];
    CHECK([[grid cellAtColumnIndex: 0 rowIndex: 0] contentView] == a && [grid columnAtIndex: 2] == front, "column moved to the end with its cells");
    [grid removeColumnAtIndex: 0];
    CHECK([grid numberOfColumns] == 3 && [b superview] == grid, "removing a column keeps the other views");
    CHECK([a superview] == grid && [grid cellForView: a] == nil, "a removed column leaves its views in the grid view, outside any cell");

    NSGridColumn *grown = [grid addColumnWithViews: @[ box(1, 1), box(1, 1), box(1, 1) ]];
    CHECK([grid numberOfRows] == 3 && [grid columnAtIndex: 3] == grown, "a column of more views than rows adds rows");

    CHECK(raises(NSRangeException, ^{ [grid rowAtIndex: 3]; }), "row index out of range raises");
    CHECK(raises(NSRangeException, ^{ [grid columnAtIndex: -1]; }), "column index out of range raises");
    CHECK(raises(NSRangeException, ^{ [grid cellAtColumnIndex: 0 rowIndex: 9]; }), "cell index out of range raises");
    CHECK(raises(NSRangeException, ^{ [grid insertRowAtIndex: 4 withViews: @[]]; }), "insert beyond the end raises");
    CHECK(raises(NSRangeException, ^{ [grid removeColumnAtIndex: 4]; }), "remove beyond the end raises");

    NSView *replacement = box(7, 7);
    NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];
    NSView *old = [cell contentView];
    CHECK(old == b, "the cell to change holds the remaining view");
    [cell setContentView: replacement];
    CHECK([cell contentView] == replacement && [replacement superview] == grid, "a replacement content view is a subview");
    CHECK([old superview] == grid && [grid cellForView: old] == nil, "the replaced view stays in the grid view, outside any cell");
    [cell setContentView: nil];
    CHECK([cell contentView] == nil && [replacement superview] == grid, "clearing a content view leaves the cell empty and the view in the grid view");
    [cell setContentView: [NSGridCell emptyContentView]];
    CHECK([[NSGridCell emptyContentView] superview] == nil, "the empty content view is never a subview");
}

static NSView *named(NSString *name) {
    NSView *view = box(10, 10);

    [view setIdentifier: name];
    return view;
}

// A view that a cell of the same grid view holds, or a view inside it, cannot be taken; the exception leaves the
// cell empty and the rows and columns the call added. A view of another grid view is taken from its cell.
static void testOwnership(void) {
    NSView *a = named(@"A"), *b = named(@"B");
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, b ] ]];

    CHECK(raises(NSInvalidArgumentException, ^{ [[grid cellAtColumnIndex: 1 rowIndex: 0] setContentView: a]; }), "a view of another cell cannot be taken");
    CHECK([[grid cellAtColumnIndex: 1 rowIndex: 0] contentView] == nil && [[grid cellAtColumnIndex: 0 rowIndex: 0] contentView] == a,
          "the target cell is left empty and the holder keeps its view");
    CHECK([b superview] == grid && [grid cellForView: b] == nil, "the view it held stays in the grid view");

    CHECK(raises(NSInvalidArgumentException, ^{ [grid addRowWithViews: @[ a ]]; }), "a row cannot take a view another cell holds");
    CHECK([grid numberOfRows] == 2 && [[grid cellAtColumnIndex: 0 rowIndex: 1] contentView] == nil, "the row stays, empty");
    CHECK(raises(NSInvalidArgumentException, ^{ [grid insertColumnAtIndex: 2 withViews: @[ a ]]; }), "a column cannot take a view another cell holds");
    CHECK([grid numberOfColumns] == 3 && [[grid cellAtColumnIndex: 2 rowIndex: 0] contentView] == nil, "the column stays, empty");

    NSView *c = named(@"C"), *wrapper = box(30, 30), *inner = named(@"I");
    [wrapper addSubview: inner];
    NSGridView *nested = [NSGridView gridViewWithViews: @[ @[ wrapper, c ] ]];
    CHECK(raises(NSInvalidArgumentException, ^{ [[nested cellAtColumnIndex: 1 rowIndex: 0] setContentView: inner]; }),
          "a view inside another cell's content view cannot be taken");
    CHECK([inner superview] == wrapper && [nested cellForView: inner] == [nested cellAtColumnIndex: 0 rowIndex: 0], "it stays where it was");

    NSView *twice = named(@"T");
    NSGridView *same = [NSGridView gridViewWithNumberOfColumns: 2 rows: 1];
    CHECK(raises(NSInvalidArgumentException, ^{ [same addRowWithViews: @[ twice, twice ]]; }), "the same view twice in a row raises");
    CHECK([same numberOfRows] == 2 && [[same cellAtColumnIndex: 0 rowIndex: 1] contentView] == twice && [[same cellAtColumnIndex: 1 rowIndex: 1] contentView] == nil,
          "the first cell keeps the view, the second is empty");

    NSView *taken = named(@"X"), *plain = box(4, 4);
    NSGridView *first = [NSGridView gridViewWithViews: @[ @[ taken ] ]];
    NSGridView *second = [NSGridView gridViewWithNumberOfColumns: 1 rows: 1];
    [[second cellAtColumnIndex: 0 rowIndex: 0] setContentView: taken];
    CHECK([[second cellAtColumnIndex: 0 rowIndex: 0] contentView] == taken && [taken superview] == second, "a view of another grid view is taken");
    CHECK([[first cellAtColumnIndex: 0 rowIndex: 0] contentView] == nil && [first cellForView: taken] == nil, "the other grid view's cell is left empty");
    CHECK([[NSGridView gridViewWithViews: @[ @[ taken ] ]] cellForView: taken] != nil && [[second cellAtColumnIndex: 0 rowIndex: 0] contentView] == nil,
          "also by a creation method");

    [second addSubview: plain];
    [[second cellAtColumnIndex: 0 rowIndex: 0] setContentView: plain];
    CHECK([[second cellAtColumnIndex: 0 rowIndex: 0] contentView] == plain && [plain superview] == second && [[second subviews] count] == 1,
          "a plain subview of the grid view can be the content");
}

static void testMerge(void) {
    NSView *views[3][3];
    NSMutableArray *rows = [NSMutableArray array];

    for (int row = 0; row < 3; row++) {
        NSMutableArray *line = [NSMutableArray array];
        for (int column = 0; column < 3; column++) {
            views[row][column] = box(10, 10);
            [line addObject: views[row][column]];
        }
        [rows addObject: line];
    }

    NSGridView *grid = [NSGridView gridViewWithViews: rows];

    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 2)];

    NSGridCell *merged = [grid cellAtColumnIndex: 0 rowIndex: 0];
    CHECK([grid cellAtColumnIndex: 1 rowIndex: 0] == merged && [grid cellAtColumnIndex: 0 rowIndex: 1] == merged &&
              [grid cellAtColumnIndex: 1 rowIndex: 1] == merged, "every position of the merged area is the merged cell");
    CHECK([grid cellAtColumnIndex: 2 rowIndex: 0] != merged && [grid cellAtColumnIndex: 0 rowIndex: 2] != merged, "cells outside stay");
    CHECK([merged contentView] == views[0][0] && [views[0][0] superview] == grid, "the top-leading view is kept");
    CHECK([views[0][1] superview] == grid && [views[1][0] superview] == grid && [views[1][1] superview] == grid &&
              [grid cellForView: views[0][1]] == nil && [grid cellForView: views[1][1]] == nil,
          "the other views of the area stay in the grid view, outside any cell");
    CHECK([merged row] == [grid rowAtIndex: 0] && [merged column] == [grid columnAtIndex: 0], "a merged cell reports its top-leading row and column");
    CHECK([grid numberOfRows] == 3 && [grid numberOfColumns] == 3, "merging does not change the grid");

    CHECK(raises(NSRangeException, ^{ [grid mergeCellsInHorizontalRange: NSMakeRange(2, 2) verticalRange: NSMakeRange(0, 1)]; }), "a range beyond the grid raises");
    CHECK(raises(NSInternalInconsistencyException, ^{ [grid moveColumnAtIndex: 0 toIndex: 2]; }), "a column of a merged cell cannot be moved");
    CHECK(raises(NSInternalInconsistencyException, ^{ [grid moveRowAtIndex: 0 toIndex: 2]; }), "a row of a merged cell cannot be moved");
    CHECK(raises(NSInternalInconsistencyException, ^{ [grid insertRowAtIndex: 1 withViews: @[]]; }), "a row cannot be inserted inside a merged cell");
    CHECK([grid numberOfRows] == 3 && [grid cellAtColumnIndex: 0 rowIndex: 2] != merged, "and the grid is unchanged");

    CHECK(raises(NSInternalInconsistencyException, ^{ [grid insertColumnAtIndex: 1 withViews: @[]]; }), "a column cannot be inserted inside a merged cell");
    CHECK([grid numberOfColumns] == 3 && [grid cellAtColumnIndex: 2 rowIndex: 0] != merged, "and the grid is unchanged");
    CHECK(raises(NSInternalInconsistencyException, ^{ [grid removeRowAtIndex: 0]; }), "a row of a merged cell cannot be removed");
    CHECK([grid numberOfRows] == 3 && [merged row] == [grid rowAtIndex: 0] && [merged contentView] == views[0][0] && [views[0][0] superview] == grid,
          "and the grid is unchanged");
    CHECK(raises(NSInternalInconsistencyException, ^{ [grid removeColumnAtIndex: 0]; }), "a column of a merged cell cannot be removed");
    CHECK([grid numberOfColumns] == 3 && [merged column] == [grid columnAtIndex: 0] && [merged contentView] == views[0][0], "and the grid is unchanged");

    NSGridView *horizontal = [NSGridView gridViewWithViews: @[ @[ box(1, 1), box(1, 1), box(1, 1) ] ]];
    [[horizontal rowAtIndex: 0] mergeCellsInRange: NSMakeRange(1, 2)];
    CHECK([horizontal cellAtColumnIndex: 2 rowIndex: 0] == [horizontal cellAtColumnIndex: 1 rowIndex: 0], "a row merges cells in a range of its columns");
    CHECK([horizontal cellAtColumnIndex: 0 rowIndex: 0] != [horizontal cellAtColumnIndex: 1 rowIndex: 0], "cells outside the range stay");

    NSGridView *vertical = [NSGridView gridViewWithNumberOfColumns: 2 rows: 3];
    [[vertical columnAtIndex: 1] mergeCellsInRange: NSMakeRange(0, 3)];
    CHECK([vertical cellAtColumnIndex: 1 rowIndex: 2] == [vertical cellAtColumnIndex: 1 rowIndex: 0], "a column merges cells in a range of its rows");
    CHECK(raises(NSInternalInconsistencyException, ^{ [vertical removeColumnAtIndex: 1]; }), "a merged column cannot be removed");
    CHECK([vertical numberOfColumns] == 2 && [vertical cellAtColumnIndex: 1 rowIndex: 2] == [vertical cellAtColumnIndex: 1 rowIndex: 0], "and the grid is unchanged");
}

static void testArchiving(void) {
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ box(10, 10), box(10, 10) ] ]];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: grid];
    NSGridView *copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];

    CHECK([copy isKindOfClass: [NSGridView class]], "a grid view decodes as a grid view");
    CHECK([[copy subviews] count] == 2, "decoded subviews are kept: %ld", (long) [[copy subviews] count]);
    CHECK([copy rowSpacing] == 6 && [copy columnSpacing] == 6, "a decoded grid view has the default spacing");
    NSInteger rowsBefore = [copy numberOfRows];
    [copy addRowWithViews: @[ box(5, 5) ]];
    CHECK([copy numberOfRows] == rowsBefore + 1, "a decoded grid view takes rows");

    NSData *cellData = [NSKeyedArchiver archivedDataWithRootObject: [grid cellAtColumnIndex: 0 rowIndex: 0]];
    NSGridCell *cell = [NSKeyedUnarchiver unarchiveObjectWithData: cellData];
    CHECK([cell isKindOfClass: [NSGridCell class]] && [cell row] == nil && [cell column] == nil, "a cell decodes without a row or column");
    CHECK([cell contentView] != nil && [[cell contentView] isKindOfClass: [NSView class]], "a cell that held a view decodes with a view");
    NSGridRow *row = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: [grid rowAtIndex: 0]]];
    NSGridColumn *column = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: [grid columnAtIndex: 0]]];
    CHECK([row numberOfCells] == 0 && [row height] == NSGridViewSizeForContent && [column width] == NSGridViewSizeForContent && [column numberOfCells] == 0,
          "a decoded row and column have no cells and default sizes");
}

// An exception escaping a test counts as one failure, so the later tests still run.
static void run(const char *name, void (*test)(void)) {
    @try {
        test();
    } @catch (NSException *e) {
        printf("FAIL %s: raised %s: %s\n", name, [[e name] UTF8String], [[e reason] UTF8String]);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        run("testCreation", testCreation);
        run("testDefaults", testDefaults);
        run("testRowsAndColumns", testRowsAndColumns);
        run("testOwnership", testOwnership);
        run("testMerge", testMerge);
        run("testArchiving", testArchiving);
    }
    if (failures) {
        printf("%d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
