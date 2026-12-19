// NSGridView layout: the frames of the content views for sizes, placements, spacing, paddings,
// hidden rows and columns, merged cells, baselines, intrinsic sizes and resizing; the grid view's
// own intrinsic and fitting size. The expected numbers follow from the documented behavior: a
// column is as wide as its widest view, a row as high as its highest, laid out from the
// top-leading corner. The defaults the documentation does not give (spacing 6, leading and top
// placement) are those observed on a Mac, marked as quirks in the tests.
#import <AppKit/AppKit.h>
#include <math.h>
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

static void expectFrame(NSView *view, CGFloat x, CGFloat y, CGFloat width, CGFloat height, const char *what) {
    NSRect frame = [view frame];

    CHECK(fabs(NSMinX(frame) - x) < 0.01 && fabs(NSMinY(frame) - y) < 0.01 && fabs(NSWidth(frame) - width) < 0.01 && fabs(NSHeight(frame) - height) < 0.01,
          "%s: got %s, want {{%g, %g}, {%g, %g}}", what, [NSStringFromRect(frame) UTF8String], x, y, width, height);
}

static void expectSize(NSSize size, CGFloat width, CGFloat height, const char *what) {
    CHECK(fabs(size.width - width) < 0.01 && fabs(size.height - height) < 0.01, "%s: got %s, want {%g, %g}", what,
          [NSStringFromSize(size) UTF8String], width, height);
}

static NSView *box(CGFloat width, CGFloat height) {
    return [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, height)] autorelease];
}

@interface FlippedGridView : NSGridView
@end
@implementation FlippedGridView
- (BOOL) isFlipped {
    return YES;
}
@end

@interface SizedView : NSView {
    NSSize _size;
    CGFloat _ascent, _descent;
}
- (instancetype) initWithSize: (NSSize) size ascent: (CGFloat) ascent descent: (CGFloat) descent;
- (void) setSize: (NSSize) size;
@end
@implementation SizedView
- (instancetype) initWithSize: (NSSize) size ascent: (CGFloat) ascent descent: (CGFloat) descent {
    if ((self = [super initWithFrame: NSZeroRect]) != nil) {
        _size = size;
        _ascent = ascent;
        _descent = descent;
    }
    return self;
}
- (NSSize) intrinsicContentSize {
    return _size;
}
- (void) setSize: (NSSize) size {
    _size = size;
    [self invalidateIntrinsicContentSize];
}
- (CGFloat) firstBaselineOffsetFromTop {
    return _ascent;
}
- (CGFloat) lastBaselineOffsetFromBottom {
    return _descent;
}
@end

static void fit(NSGridView *grid) {
    [grid setFrameSize: [grid intrinsicContentSize]];
}

static NSGridView *flippedGrid(NSArray *rows) {
    FlippedGridView *grid = [[[FlippedGridView alloc] initWithFrame: NSZeroRect] autorelease];

    for (NSArray *views in rows)
        [grid addRowWithViews: views];
    [grid setFrameSize: [grid intrinsicContentSize]];
    return grid;
}

static void testSizesAndPlacements(void) {
    NSView *a = box(40, 20), *b = box(30, 10), *c = box(50, 30), *d = box(20, 20);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, b ], @[ c, d ] ]];

    expectSize([grid frame].size, 86, 56, "a grid view made from views is large enough");
    expectSize([grid intrinsicContentSize], 86, 56, "intrinsic size: columns 50 + 6 + 30, rows 20 + 6 + 30");
    expectSize([grid fittingSize], 86, 56, "fitting size");
    expectFrame(a, 0, 36, 40, 20, "a at the top-leading corner");
    expectFrame(b, 56, 46, 30, 10, "quirk defaults: b at the top of its row");
    expectFrame(c, 0, 0, 50, 30, "c");
    expectFrame(d, 56, 10, 20, 20, "quirk defaults: d at the top of its row");
    [grid setYPlacement: NSGridCellPlacementCenter];
    expectFrame(b, 56, 41, 30, 10, "b centered in its row");
    expectFrame(d, 56, 5, 20, 20, "d centered in its row");

    [[grid columnAtIndex: 0] setXPlacement: NSGridCellPlacementTrailing];
    [[grid rowAtIndex: 0] setYPlacement: NSGridCellPlacementTop];
    expectFrame(a, 10, 36, 40, 20, "column placement trailing");
    expectFrame(b, 56, 46, 30, 10, "row placement top");

    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementCenter];
    expectFrame(a, 5, 36, 40, 20, "a cell's placement beats its column's");

    NSGridCell *dCell = [grid cellForView: d];
    [dCell setXPlacement: NSGridCellPlacementFill];
    [dCell setYPlacement: NSGridCellPlacementFill];
    expectFrame(d, 56, 0, 30, 30, "fill takes the whole area");
    [dCell setXPlacement: NSGridCellPlacementNone];
    [d setFrame: NSMakeRect(3, 4, 20, 20)];
    [grid layoutSubtreeIfNeeded];
    [dCell setYPlacement: NSGridCellPlacementBottom];
    expectFrame(d, 3, 0, 20, 20, "none keeps the x of the frame, bottom sets the y");

    [grid setXPlacement: NSGridCellPlacementTrailing];
    [grid setYPlacement: NSGridCellPlacementBottom];
    [[grid columnAtIndex: 0] setXPlacement: NSGridCellPlacementInherited];
    [[grid rowAtIndex: 0] setYPlacement: NSGridCellPlacementInherited];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementInherited];
    expectFrame(a, 10, 36, 40, 20, "the grid's placement is the last to be inherited (x)");
    expectFrame(b, 56, 36, 30, 10, "the grid's placement is the last to be inherited (y)");
    CHECK([[grid cellAtColumnIndex: 0 rowIndex: 0] xPlacement] == NSGridCellPlacementInherited, "the cell itself still says inherited");
}

static void testSpacingAndPadding(void) {
    NSView *a = box(40, 20), *b = box(30, 10), *c = box(50, 30), *d = box(20, 20);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, b ], @[ c, d ] ]];

    [grid setYPlacement: NSGridCellPlacementCenter];
    [grid setColumnSpacing: 10];
    [grid setRowSpacing: 0];
    expectSize([grid intrinsicContentSize], 90, 50, "spacing changes the size");
    expectFrame(b, 60, 41, 30, 10, "a spacing change places the views at once, before the grid view is resized");
    fit(grid);
    expectFrame(a, 0, 30, 40, 20, "a");
    expectFrame(b, 60, 35, 30, 10, "second column starts after the first and the spacing");
    expectFrame(c, 0, 0, 50, 30, "second row starts right below the first");
    expectFrame(d, 60, 5, 20, 20, "d");

    [[grid columnAtIndex: 0] setWidth: 60];
    [[grid columnAtIndex: 0] setLeadingPadding: 4];
    [[grid columnAtIndex: 0] setTrailingPadding: 2];
    expectSize([grid intrinsicContentSize], 106, 50, "a set width and paddings: 4 + 60 + 2 + 10 + 30");
    fit(grid);
    expectFrame(a, 4, 30, 40, 20, "a after the leading padding");
    expectFrame(b, 76, 35, 30, 10, "b after the width, paddings and spacing");

    [[grid rowAtIndex: 0] setHeight: 40];
    [[grid rowAtIndex: 0] setTopPadding: 3];
    [[grid rowAtIndex: 0] setBottomPadding: 1];
    expectSize([grid intrinsicContentSize], 106, 74, "a set height and paddings: 3 + 40 + 1 + 30");
    fit(grid);
    expectFrame(c, 4, 0, 50, 30, "c in the bottom row");
    expectFrame(a, 4, 41, 40, 20, "a centered in the taller row, below the top padding");
}

static void testHidden(void) {
    NSView *a = box(40, 20), *b = box(30, 10), *c = box(50, 30), *d = box(20, 20);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, b ], @[ c, d ] ]];

    [b setHidden: YES];
    [[grid rowAtIndex: 0] setHidden: YES];
    expectSize([grid intrinsicContentSize], 76, 30, "a hidden row takes no room, and its views no width");
    fit(grid);
    CHECK([a isHidden] && [b isHidden] && ![c isHidden], "views of a hidden row are hidden");
    expectFrame(c, 0, 0, 50, 30, "the visible row moves to the top");

    [[grid rowAtIndex: 0] setHidden: NO];
    CHECK(![a isHidden], "a view hidden by the grid view is shown again");
    CHECK([b isHidden], "a view hidden by the client stays hidden");
    expectSize([grid intrinsicContentSize], 86, 56, "the row is back");

    [[grid columnAtIndex: 0] setHidden: YES];
    expectSize([grid intrinsicContentSize], 30, 36, "a hidden column takes no room, spacing or height: rows 10 + 6 + 20");
    fit(grid);
    expectFrame(d, 0, 0, 20, 20, "the visible column moves to the leading edge");
    CHECK([a isHidden] && [c isHidden], "views of a hidden column are hidden");
    [[grid rowAtIndex: 0] setHidden: YES];
    [[grid rowAtIndex: 1] setHidden: YES];
    expectSize([grid intrinsicContentSize], 0, 0, "everything hidden");
}

static void testFlipped(void) {
    NSView *a = box(40, 20), *b = box(30, 10), *c = box(50, 30), *d = box(20, 20);
    NSGridView *grid = flippedGrid(@[ @[ a, b ], @[ c, d ] ]);

    [grid setYPlacement: NSGridCellPlacementCenter];
    expectFrame(a, 0, 0, 40, 20, "flipped: a at the top");
    expectFrame(b, 56, 5, 30, 10, "flipped: b");
    expectFrame(c, 0, 26, 50, 30, "flipped: c");
    expectFrame(d, 56, 31, 20, 20, "flipped: d");
    [grid setBoundsOrigin: NSMakePoint(10, 20)];
    [grid setNeedsLayout: YES];
    [grid layoutSubtreeIfNeeded];
    expectFrame(a, 10, 20, 40, 20, "the bounds origin is the corner of the layout");
}

static void testMergedCells(void) {
    NSView *wide = box(100, 10), *c1 = box(30, 10), *c2 = box(40, 10);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ wide, box(1, 1) ], @[ c1, c2 ] ]];

    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
    expectSize([grid intrinsicContentSize], 100, 26, "a spanning view widens the last content-sized column it covers");
    fit(grid);
    expectFrame(c1, 0, 0, 30, 10, "first column keeps its width");
    expectFrame(c2, 36, 0, 40, 10, "c2 sits in the widened column");
    expectFrame(wide, 0, 16, 100, 10, "the merged view in the top row");

    NSView *narrow = box(60, 10), *d1 = box(30, 10), *d2 = box(40, 10);
    NSGridView *other = [NSGridView gridViewWithViews: @[ @[ narrow, box(1, 1) ], @[ d1, d2 ] ]];

    [other mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
    expectSize([other intrinsicContentSize], 76, 26, "a spanning view that fits widens nothing");
    expectFrame(narrow, 0, 16, 60, 10, "it is as wide as it is");
    [[other cellAtColumnIndex: 1 rowIndex: 0] setXPlacement: NSGridCellPlacementFill];
    expectFrame(narrow, 0, 16, 76, 10, "fill takes the area of both columns (the cell answers for the merged area)");
    [[other columnAtIndex: 1] setHidden: YES];
    expectSize([other intrinsicContentSize], 60, 26, "with a column hidden the view widens the visible one");
    CHECK([d2 isHidden] && ![narrow isHidden], "only the view of the hidden column is hidden");
    [[other columnAtIndex: 0] setHidden: YES];
    CHECK([narrow isHidden], "a merged view is hidden when all its columns are");
}

static void testBaselines(void) {
    SizedView *v1 = [[[SizedView alloc] initWithSize: NSMakeSize(30, 20) ascent: 15 descent: 5] autorelease];
    SizedView *v2 = [[[SizedView alloc] initWithSize: NSMakeSize(30, 30) ascent: 10 descent: 10] autorelease];
    NSGridView *grid = flippedGrid(@[ @[ v1, v2 ] ]);

    expectSize([grid intrinsicContentSize], 66, 30, "no alignment: the highest view");
    [grid setRowAlignment: NSGridRowAlignmentFirstBaseline];
    expectSize([grid intrinsicContentSize], 66, 35, "first baselines: ascent 15 plus descent 20");
    expectFrame(v1, 0, 0, 30, 20, "first baseline: the higher ascent is at the top");
    expectFrame(v2, 36, 5, 30, 30, "first baseline: the other drops by 5");
    [grid setRowAlignment: NSGridRowAlignmentLastBaseline];
    expectSize([grid intrinsicContentSize], 66, 30, "last baselines: ascent 20 plus descent 10");
    expectFrame(v1, 0, 5, 30, 20, "last baseline: v1 sits 5 above the row bottom");
    expectFrame(v2, 36, 0, 30, 30, "last baseline: v2");
    [[grid cellForView: v1] setRowAlignment: NSGridRowAlignmentNone];
    [[grid cellForView: v1] setYPlacement: NSGridCellPlacementTop];
    expectFrame(v1, 0, 0, 30, 20, "a cell with no alignment follows its placement");
}

static void testIntrinsicAndNaturalSizes(void) {
    SizedView *view = [[[SizedView alloc] initWithSize: NSMakeSize(60, 20) ascent: 0 descent: 0] autorelease];
    NSGridView *grid = flippedGrid(@[ @[ view ] ]);

    expectFrame(view, 0, 0, 60, 20, "intrinsic size");
    expectSize([grid frame].size, 60, 20, "grid size");
    [view setSize: NSMakeSize(90, 25)];
    expectFrame(view, 0, 0, 90, 25, "a changed intrinsic size is taken at once");
    expectSize([grid intrinsicContentSize], 90, 25, "and is the grid view's");

    NSView *flexible = box(40, 20), *wide = box(80, 10);
    NSGridView *two = [NSGridView gridViewWithViews: @[ @[ flexible ], @[ wide ] ]];
    [[two cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementFill];
    expectFrame(flexible, 0, 16, 80, 20, "fill stretches the view to the column");
    [[two rowAtIndex: 1] setHidden: YES];
    expectFrame(flexible, 0, 16, 40, 20, "a stretched view is as wide as it was before when the column shrinks");
    [flexible setFrame: NSMakeRect(0, 0, 25, 20)];
    [[two cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementLeading];
    expectSize([two intrinsicContentSize], 25, 20, "a frame the client sets is the view's size");
}

static void testResize(void) {
    NSView *a = box(40, 20), *c = box(50, 30);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a ], @[ c ] ]];

    expectFrame(a, 0, 36, 40, 20, "before");
    [grid setFrameSize: NSMakeSize(200, 100)];
    expectFrame(a, 0, 80, 40, 20, "a larger grid view keeps the cells at the top-leading corner");
    expectFrame(c, 0, 44, 50, 30, "second row");
    expectSize([grid intrinsicContentSize], 50, 56, "the intrinsic size does not follow the frame");

    NSView *later = box(5, 5);
    [later setAutoresizingMask: NSViewWidthSizable];
    [grid addSubview: later];
    [grid setFrameSize: NSMakeSize(300, 200)];
    CHECK(NSWidth([later frame]) > 5, "a subview that is in no cell keeps its autoresizing: %s", [NSStringFromRect([later frame]) UTF8String]);
}

static void testContentChanges(void) {
    NSView *a = box(40, 20), *b = box(80, 10);
    NSGridView *grid = flippedGrid(@[ @[ a ], @[ b ] ]);

    [[grid cellForView: a] setXPlacement: NSGridCellPlacementFill];
    expectFrame(a, 0, 0, 80, 20, "a stretched");
    NSView *replacement = box(80, 20);
    [[grid cellForView: a] setContentView: replacement];
    [[grid rowAtIndex: 1] setHidden: YES];
    expectFrame(replacement, 0, 0, 80, 20, "a replacement does not inherit what the grid remembered of the old view");

    NSView *c = box(10, 10), *d = box(10, 10);
    NSGridView *two = [NSGridView gridViewWithViews: @[ @[ c ], @[ d ] ]];
    [[two rowAtIndex: 0] setHidden: YES];
    CHECK([c isHidden], "the view of a hidden row is hidden");
    [two removeRowAtIndex: 0];
    CHECK(![c isHidden] && [c superview] == nil, "a view the grid view hid is shown again when it leaves");
    NSGridView *three = [NSGridView gridViewWithViews: @[ @[ c ] ]];
    CHECK(![c isHidden] && [c superview] == three, "and can be used in another grid view");

    CHECK([[two cellAtColumnIndex: 0 rowIndex: 0] contentView] == d, "the other row is still there");
    BOOL raised = NO;
    @try {
        [[three cellAtColumnIndex: 0 rowIndex: 0] setContentView: d];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised && [[three cellAtColumnIndex: 0 rowIndex: 0] contentView] == c, "a view that is the content of a cell of another grid view cannot be taken");
    raised = NO;
    @try {
        [three addRowWithViews: @[ c ]];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised, "a view cannot be the content of two cells of a grid view");
    CHECK([three numberOfRows] == 1 && [three numberOfColumns] == 1, "the row that failed to take its view is gone again");
    [three addRowWithViews: @[ box(5, 5) ]];
    CHECK([three numberOfRows] == 2, "a grid view stays usable after the exception");
    raised = NO;
    @try {
        [three addRowWithViews: @[ box(2, 2), c ]];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised && [three numberOfRows] == 2 && [three numberOfColumns] == 1, "a failed row insert also takes back the columns it added: %ld x %ld",
          (long) [three numberOfColumns], (long) [three numberOfRows]);
    raised = NO;
    @try {
        [three insertColumnAtIndex: 0 withViews: @[ box(1, 1), c ]];
    } @catch (NSException *exception) {
        raised = [[exception name] isEqualToString: NSInvalidArgumentException];
    }
    CHECK(raised && [three numberOfRows] == 2 && [three numberOfColumns] == 1, "a failed column insert leaves the grid as it was");
    CHECK([[three cellAtColumnIndex: 0 rowIndex: 0] contentView] == c && [[three cellAtColumnIndex: 0 rowIndex: 1] contentView] != nil,
          "and its cells hold their views");

    NSView *wrapper = box(30, 30), *inner = box(5, 5);
    [wrapper addSubview: inner];
    NSGridView *nested = [NSGridView gridViewWithViews: @[ @[ wrapper, box(1, 1) ] ]];
    [[nested cellAtColumnIndex: 1 rowIndex: 0] setContentView: inner];
    CHECK([inner superview] == nested && [[nested cellAtColumnIndex: 1 rowIndex: 0] contentView] == inner,
          "a view inside a content view can become the content of another cell");
}

int main(void) {
    @autoreleasepool {
        testSizesAndPlacements();
        testSpacingAndPadding();
        testHidden();
        testFlipped();
        testMergedCells();
        testBaselines();
        testIntrinsicAndNaturalSizes();
        testResize();
        testContentChanges();
    }
    if (failures) {
        printf("%d failures\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
