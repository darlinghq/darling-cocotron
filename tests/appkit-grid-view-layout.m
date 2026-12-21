// NSGridView under Auto Layout: the constraints a grid view lists, the frames they give, and its sizes. Shapes,
// counts, identifiers and priorities are from black-box Mac probes X57 (O:7-71, B:17-21), X58 (Q:6-9, Q:57-413), X59
// (R:9-11), X60 (S:5-28, S:116) and X61 (T:32, T:43-61), macOS 26.1; frames derived for integer intrinsic sizes. Build: clang -framework AppKit (no ARC).
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *format, ...) {
    va_list args;
    va_start(args, format);
    printf("%s: ", ok ? "check" : "FAIL");
    vprintf(format, args);
    printf("\n");
    va_end(args);
    failures += !ok;
}

static void expectFrame(NSView *view, CGFloat x, CGFloat y, CGFloat width, CGFloat height, const char *what) {
    NSRect r = [view frame];

    expect(fabs(NSMinX(r) - x) < .01 && fabs(NSMinY(r) - y) < .01 && fabs(NSWidth(r) - width) < .01 && fabs(NSHeight(r) - height) < .01,
           "%s: %s, want {{%g, %g}, {%g, %g}}", what, [NSStringFromRect(r) UTF8String], x, y, width, height);
}

static void expectCount(NSGridView *grid, NSUInteger count, const char *what) {
    expect([[grid constraints] count] == count, "%s: %lu constraints", what, (unsigned long) [[grid constraints] count]);
}

@interface SizedView : NSView {
@public
    NSSize _size;
}
@end
@implementation SizedView
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

// X43's BV: an intrinsic size and the two baseline offsets.
@interface BaselineView : SizedView {
@public
    CGFloat _first, _last;
}
@end
@implementation BaselineView
- (CGFloat) firstBaselineOffsetFromTop {
    return _first;
}
- (CGFloat) lastBaselineOffsetFromBottom {
    return _last;
}
@end

static BaselineView *baselined(CGFloat width, CGFloat height, CGFloat first, CGFloat last) {
    BaselineView *view = [[[BaselineView alloc] initWithFrame: NSZeroRect] autorelease];
    view->_size = NSMakeSize(width, height), view->_first = first, view->_last = last;
    return view;
}

static SizedView *sized(CGFloat width, CGFloat height, NSString *name) {
    SizedView *view = [[[SizedView alloc] initWithFrame: NSZeroRect] autorelease];
    view->_size = NSMakeSize(width, height);
    [view setIdentifier: name];
    return view;
}

// Columns 30/50 and 10/20, rows 20/10 and 15/25: fitting 50 + 6 + 20 by 20 + 6 + 25.
static NSGridView *grid2x2(SizedView **a, SizedView **b, SizedView **c, SizedView **d) {
    *a = sized(30, 20, @"a"), *b = sized(10, 10, @"b"), *c = sized(50, 15, @"c"), *d = sized(20, 25, @"d");
    return [NSGridView gridViewWithViews: @[ @[ *a, *b ], @[ *c, *d ] ]];
}

// The content view of an unshown window, the grid pinned to its top and leading edges, or to all four.
static NSView *host(NSGridView *grid, CGFloat width, CGFloat height, BOOL allEdges) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, width, height) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];
    NSView *content = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, width, height)] autorelease];

    [window setContentView: content];
    [grid setTranslatesAutoresizingMaskIntoConstraints: NO];
    [content addSubview: grid];
    [[[grid topAnchor] constraintEqualToAnchor: [content topAnchor]] setActive: YES];
    [[[grid leadingAnchor] constraintEqualToAnchor: [content leadingAnchor]] setActive: YES];
    if (allEdges)
        [NSLayoutConstraint activateConstraints: @[ [[grid bottomAnchor] constraintEqualToAnchor: [content bottomAnchor]],
                                                    [[grid trailingAnchor] constraintEqualToAnchor: [content trailingAnchor]] ]];
    return content;
}

// The one listed constraint with this identifier naming the view, against its X57 row.
static void expectRow(NSGridView *grid, NSView *view, NSString *identifier, id first, NSLayoutAttribute firstAttribute,
                      NSLayoutRelation relation, NSLayoutAttribute viewAttribute, NSLayoutPriority priority) {
    NSLayoutConstraint *found = nil;
    int matches = 0;
    const char *what = [[NSString stringWithFormat: @"%@ of %@", identifier, [view identifier]] UTF8String];

    for (NSLayoutConstraint *c in [grid constraints])
        if ([[c identifier] isEqualToString: identifier] && [c secondItem] == view)
            found = c, matches++;
    expect(matches == 1, "%s: listed once (%d)", what, matches);
    if (found == nil)
        return;
    expect([found firstItem] == first && [found firstAttribute] == firstAttribute, "%s: first item %s.%ld", what,
           [found firstItem] == nil ? "nil" : [found firstItem] == grid ? "grid" : "other", (long) [found firstAttribute]);
    expect([found relation] == relation && [found secondAttribute] == viewAttribute && [found priority] == priority,
           "%s: relation %ld, attribute %ld, priority %g", what, (long) [found relation], (long) [found secondAttribute], [found priority]);
    expect([found class] == [NSLayoutConstraint class] && [found multiplier] == 1 && [found constant] == 0 && [found isActive] &&
               ![[view constraints] containsObject: found], "%s: plain, multiplier 1, constant 0, active, not on the content view", what);
}

static void expectTopLeadingRows(NSGridView *grid, NSView *view, BOOL firstRow, BOOL firstColumn) {
    expectRow(grid, view, @"GridView_top_placement", grid, firstRow ? NSLayoutAttributeTop : 0, NSLayoutRelationEqual, NSLayoutAttributeTop, 1000);
    expectRow(grid, view, @"GridView.bottom_containment", nil, 0, NSLayoutRelationGreaterThanOrEqual, NSLayoutAttributeBottom, 1000);
    expectRow(grid, view, @"GridView.row_sizing", nil, 0, NSLayoutRelationLessThanOrEqual, NSLayoutAttributeBottom, 249);
    expectRow(grid, view, @"GridView_leading_placement", grid, firstColumn ? NSLayoutAttributeLeading : 0, NSLayoutRelationEqual, NSLayoutAttributeLeading, 1000);
    expectRow(grid, view, @"GridView.trailing_containment", nil, 0, NSLayoutRelationGreaterThanOrEqual, NSLayoutAttributeTrailing, 1000);
    expectRow(grid, view, @"GridView.column_sizing", nil, 0, NSLayoutRelationLessThanOrEqual, NSLayoutAttributeTrailing, 249);
}

static void testConstraintSet(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);

    expectCount(grid, 0, "after gridViewWithViews:");
    expect(NSEqualSizes([grid fittingSize], NSMakeSize(76, 51)), "fitting size %s, want {76, 51}", [NSStringFromSize([grid fittingSize]) UTF8String]);
    expectCount(grid, 24, "fittingSize builds them");
    NSView *root = host(grid, 400, 300, NO);
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "after the first layout");
    expectTopLeadingRows(grid, a, YES, YES);
    expectTopLeadingRows(grid, b, YES, NO);
    expectTopLeadingRows(grid, c, NO, YES);
    expectTopLeadingRows(grid, d, NO, NO);
    expect([[grid layoutGuides] count] == 0, "no layout guide is listed");
    expect([[root constraints] count] == 2, "the host keeps only its 2 pins (%lu)", (unsigned long) [[root constraints] count]);
    expect(![a translatesAutoresizingMaskIntoConstraints] && ![d translatesAutoresizingMaskIntoConstraints], "content views do not translate their masks");
    expect(NSEqualSizes([grid intrinsicContentSize], NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric)), "no intrinsic size");
    expect(NSEqualSizes([grid frame].size, NSMakeSize(76, 51)), "pinned top-leading, it is its fitting size %s", [NSStringFromSize([grid frame].size) UTF8String]);
    expectFrame(a, 0, 31, 30, 20, "a at the top-leading corner");
    expectFrame(b, 56, 41, 10, 10, "b keeps its width under the wider d");
    expectFrame(c, 0, 10, 50, 15, "c at the top of row 1");
    expectFrame(d, 56, 0, 20, 25, "d");
}

// x57b order: a grid larger than its content, updated, packs its lines top-leading and the last line takes the rest.
static void testLargerGrid(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);
    NSView *root = host(grid, 400, 300, YES);

    expectCount(grid, 0, "before the first layout");
    [root layoutSubtreeIfNeeded];
    [grid setNeedsUpdateConstraints: YES];
    [root layoutSubtreeIfNeeded];
    expectFrame(a, 0, 280, 30, 20, "a keeps its width in the wider column 0");
    expectFrame(b, 56, 290, 10, 10, "b one spacing after column 0");
    expectFrame(c, 0, 259, 50, 15, "c one spacing below row 0");
    expectFrame(d, 56, 249, 20, 25, "d");
    // Without the 249.5 repeats this grid would tie (2 sizings per column); testTrailing has one that does not.

    // Derived, not printed by a probe: the last line ends at the far edge, so its Trailing cell does too.
    SizedView *p = sized(30, 10, @"p"), *q = sized(20, 10, @"q"), *r = sized(10, 10, @"r");
    NSGridView *row = [NSGridView gridViewWithViews: @[ @[ p, q, r ] ]];
    NSView *wide = host(row, 700, 300, YES);

    [[row cellAtColumnIndex: 2 rowIndex: 0] setXPlacement: NSGridCellPlacementTrailing];
    [wide layoutSubtreeIfNeeded];
    [row setNeedsUpdateConstraints: YES];
    [wide layoutSubtreeIfNeeded];
    expectFrame(q, 36, 290, 20, 10, "q one spacing after column 0");
    expectFrame(r, 690, 290, 10, 10, "the Trailing cell of the last column ends at the far edge");
}

// X57 (e): a Trailing cell's x constraints swap (O:353-362).
static void testTrailing(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);
    NSView *root = host(grid, 400, 300, NO);

    [[grid cellAtColumnIndex: 0 rowIndex: 1] setXPlacement: NSGridCellPlacementTrailing];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "with a Trailing cell");
    expectRow(grid, c, @"GridView_trailing_placement", nil, 0, NSLayoutRelationEqual, NSLayoutAttributeTrailing, 1000);
    expectRow(grid, c, @"GridView.leading_containment", grid, NSLayoutAttributeLeading, NSLayoutRelationLessThanOrEqual, NSLayoutAttributeLeading, 1000);
    expectRow(grid, c, @"GridView.column_sizing", grid, NSLayoutAttributeLeading, NSLayoutRelationGreaterThanOrEqual, NSLayoutAttributeLeading, 249);

    // Derived, not probed: p spans both rows of column 0, so column 0 has one sizing and column 1 two.
    // Only the 249.5 repeat keeps column 0 tight: without it the two pulls of column 1 win, which puts q at 380
    // with p Leading, and p at 344 with p Trailing. Settled first, as on macOS (x57b order).
    SizedView *p = sized(30, 10, @"p"), *q = sized(20, 10, @"q"), *s = sized(10, 10, @"s");
    NSGridView *merged = [NSGridView gridViewWithViews: @[ @[ p, q ], @[ sized(10, 10, @"x"), s ] ]];
    NSView *wide = host(merged, 400, 300, YES);

    [merged mergeCellsInHorizontalRange: NSMakeRange(0, 1) verticalRange: NSMakeRange(0, 2)];
    [wide layoutSubtreeIfNeeded];
    [merged setNeedsUpdateConstraints: YES];
    [wide layoutSubtreeIfNeeded];
    expectFrame(p, 0, 290, 30, 10, "p Leading in its own column");
    expectFrame(q, 36, 290, 20, 10, "q one spacing after the tight column 0");
    expectFrame(s, 36, 274, 10, 10, "s in the last row, which takes the extra height once settled (X68 item 4)");
    [[merged cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementTrailing];
    [wide layoutSubtreeIfNeeded];
    expectFrame(p, 0, 290, 30, 10, "p Trailing in a column of only Trailing cells, not the last: the column stays tight");
    expectFrame(q, 36, 290, 20, 10, "q stays one spacing after column 0");
}

// X58 Q:445-476 (column 0 leadingPadding 5: start nil.0, a 5 in), X57 (b) O:141-153 (row 0 hidden: 12, row 1
// starts at the grid's top) and (a) O:77 (a merged over row 0: 18). The merged a is wider than column 0 alone, so
// the grid is as wide as a only if a ends with column 1 (derived: 100; ending with column 0, 100 + 6 + 20).
static void testPaddingHiddenSpan(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);
    NSView *root = host(grid, 400, 300, NO);

    [[grid columnAtIndex: 0] setLeadingPadding: 5];
    [root layoutSubtreeIfNeeded];
    expectRow(grid, a, @"GridView_leading_placement", nil, 0, NSLayoutRelationEqual, NSLayoutAttributeLeading, 1000);
    expect(NSEqualSizes([grid fittingSize], NSMakeSize(81, 51)), "padding widens the grid: %s", [NSStringFromSize([grid fittingSize]) UTF8String]);
    expectFrame(a, 5, 31, 30, 20, "a after the leading padding");

    grid = grid2x2(&a, &b, &c, &d);
    root = host(grid, 400, 300, NO);
    [[grid rowAtIndex: 0] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 12, "row 0 hidden");
    expectRow(grid, c, @"GridView_top_placement", grid, NSLayoutAttributeTop, NSLayoutRelationEqual, NSLayoutAttributeTop, 1000);

    SizedView *wide = sized(100, 20, @"a");
    grid = [NSGridView gridViewWithViews: @[ @[ wide, sized(10, 10, @"b") ], @[ sized(50, 15, @"c"), sized(20, 25, @"d") ] ]];
    root = host(grid, 400, 300, NO);
    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 18, "a merged over row 0");
    expect(NSEqualSizes([grid fittingSize], NSMakeSize(100, 51)), "a spans both columns: %s", [NSStringFromSize([grid fittingSize]) UTF8String]);
}

static NSLayoutConstraint *only(NSGridView *grid, NSString *identifier) {
    NSLayoutConstraint *found = nil;
    int matches = 0;

    for (NSLayoutConstraint *c in [grid constraints])
        if ([[c identifier] isEqualToString: identifier])
            found = c, matches++;
    expect(matches == 1, "%s: listed once (%d)", [identifier UTF8String], matches);
    return found;
}

// X58 Q:57-279 shapes for a's (b's) placements, one per fresh grid, frames derived (column 0 is 50 wide, row 0 20 high).
static void testPlacements(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);

    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementCenter];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectCount(grid, 26, "x Center");
    expectRow(grid, a, @"GridView_X_centering", nil, 0, NSLayoutRelationEqual, NSLayoutAttributeCenterX, 1000);
    expectRow(grid, a, @"GridView.leading_containment", grid, NSLayoutAttributeLeading, NSLayoutRelationLessThanOrEqual, NSLayoutAttributeLeading, 1000);
    expectRow(grid, a, @"GridView.trailing_containment", nil, 0, NSLayoutRelationGreaterThanOrEqual, NSLayoutAttributeTrailing, 1000);
    expectFrame(a, 10, 31, 30, 20, "a centred in column 0");

    grid = grid2x2(&a, &b, &c, &d);
    [[grid cellAtColumnIndex: 1 rowIndex: 0] setYPlacement: NSGridCellPlacementCenter];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectRow(grid, b, @"GridView_Y_centering", nil, 0, NSLayoutRelationEqual, NSLayoutAttributeCenterY, 1000);
    expectFrame(b, 56, 36, 10, 10, "b centred in row 0");

    grid = grid2x2(&a, &b, &c, &d);
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementFill];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectCount(grid, 23, "x Fill");
    expectRow(grid, a, @"GridView_trailing_placement", nil, 0, NSLayoutRelationEqual, NSLayoutAttributeTrailing, 1000);
    expectFrame(a, 0, 31, 50, 20, "a fills column 0");

    grid = grid2x2(&a, &b, &c, &d);
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementNone];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectCount(grid, 25, "x None: both containments and sizings, no placement");
}

// X60 S:116 (2x2, grid Center after the first layout) and X61 T:32 (3 columns, grid Center, updated): settled, the last
// column takes the extra width and its cells are centred in it.
static void testGridCenter(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);
    NSView *root = host(grid, 400, 300, YES);

    [root layoutSubtreeIfNeeded];
    [grid setXPlacement: NSGridCellPlacementCenter];
    [root layoutSubtreeIfNeeded];
    expectFrame(a, 10, 280, 30, 20, "a centred in column 0 (0..50)");
    expectFrame(b, 223, 290, 10, 10, "b centred in column 1 (56..400)");
    expectFrame(d, 218, 249, 20, 25, "d centred in column 1");

    SizedView *p = sized(30, 10, @"p"), *q = sized(30, 10, @"q"), *r = sized(30, 10, @"r");
    NSGridView *row = [NSGridView gridViewWithViews: @[ @[ p, q, r ] ]];
    NSView *wide = host(row, 700, 300, YES);

    [row setXPlacement: NSGridCellPlacementCenter];
    [wide layoutSubtreeIfNeeded];
    [row setNeedsUpdateConstraints: YES];
    [wide layoutSubtreeIfNeeded];
    expectFrame(q, 36, 290, 30, 10, "q in a tight column 1");
    expectFrame(r, 371, 290, 30, 10, "r centred in the last column (72..700)");
}

// X57 O:263 / X58 Q:384-413 explicit sizes, X43 p03 (a narrower column compresses), X60 S:21 and X61 T:53 empty lines.
static void testSizes(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);

    [[grid columnAtIndex: 1] setWidth: 120];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectCount(grid, 23, "column 1 width 120: its 2 sizings replaced by one explicit size");
    NSLayoutConstraint *size = only(grid, @"NSGridColumn.explicit_size");
    expect(size && [size firstItem] == nil && [size secondItem] == nil && [size constant] == 120 && [size priority] == 1000,
           "nil.0 == nil.0, 120, 1000");
    expect(NSEqualSizes([grid fittingSize], NSMakeSize(176, 51)), "fitting %s, want {176, 51}", [NSStringFromSize([grid fittingSize]) UTF8String]);

    grid = grid2x2(&a, &b, &c, &d);
    [[grid rowAtIndex: 0] setHeight: 50];
    [[grid columnAtIndex: 0] setWidth: 10];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expect(only(grid, @"NSGridRow.explicit_size") != nil, "row 0 height 50");
    expectFrame(c, 0, 10, 10, 15, "c compressed to column 0's 10");
    expect(NSEqualSizes([grid fittingSize], NSMakeSize(36, 81)), "fitting %s, want {36, 81}", [NSStringFromSize([grid fittingSize]) UTF8String]);

    // Stale, as macOS (S:27): without the empty size the zero-pull empty column 0 would take the extra width.
    SizedView *e = sized(10, 10, @"e");
    grid = [NSGridView gridViewWithViews: @[ @[ [NSNull null], e, sized(20, 10, @"f") ] ]];
    [host(grid, 400, 300, YES) layoutSubtreeIfNeeded];
    expectCount(grid, 13, "an empty column");
    size = only(grid, @"NSGridColumn.empty_size");
    expect(size && [size firstItem] == grid && [size firstAttribute] == NSLayoutAttributeLeading && [size secondItem] == nil &&
               [size relation] == NSLayoutRelationEqual && [size priority] == 1000, "empty column: grid.5 == nil.0, 1000");
    expectFrame(e, 6, 290, 10, 10, "e one spacing after the empty column 0");

    // Derived (plan R6.9 C5): the empty last row is 0 high at the bottom, so row 0 takes the height and a sits at its bottom.
    grid = [NSGridView gridViewWithViews: @[ @[ a = sized(30, 20, @"a"), sized(10, 10, @"b") ], @[ [NSNull null], [NSNull null] ] ]];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setYPlacement: NSGridCellPlacementBottom];
    [host(grid, 400, 300, YES) layoutSubtreeIfNeeded];
    expectCount(grid, 13, "an empty last row");
    size = only(grid, @"NSGridRow.empty_size");
    expect(size && [size firstItem] == grid && [size firstAttribute] == 0 && [size secondItem] == grid &&
               [size secondAttribute] == NSLayoutAttributeBottom && [size priority] == 1000, "empty last row: grid.0 == grid.4, 1000");
    expectFrame(a, 0, 6, 30, 20, "a at the bottom of row 0, one spacing above the empty row");
}

static void expectFitting(NSGridView *grid, CGFloat width, CGFloat height, const char *what) {
    NSSize size = [grid fittingSize];
    expect(NSEqualSizes(size, NSMakeSize(width, height)), "%s: fitting %s, want {%g, %g}", what, [NSStringFromSize(size) UTF8String], width, height);
}

// X43 p04-out:4-44, p10-out:5-7 and X67 items 1-3 with SizedView sizes: a line hides and shows its content views at once, without
// memory of what the app set; a hidden line has no constraints, size or spacing; a view the app hides keeps its lines.
static void testHiddenLines(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);
    NSView *root = host(grid, 400, 300, NO);

    [root layoutSubtreeIfNeeded];
    [b setHidden: YES];
    [[grid rowAtIndex: 0] setHidden: YES];
    expect([a isHidden] && [b isHidden] && ![c isHidden], "row 0 hidden: a and b hidden at once, c not");
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 12, "row 0 hidden");
    expectFitting(grid, 76, 25, "row 0 hidden");
    [[grid rowAtIndex: 0] setHidden: NO];
    expect(![a isHidden] && ![b isHidden], "row 0 shown: a and b shown, b too though the app had hidden it (X67 item 1)");
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "row 0 shown");

    [[grid columnAtIndex: 1] setHidden: YES];
    [[grid rowAtIndex: 1] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expect(![a isHidden] && [b isHidden] && [c isHidden] && [d isHidden], "column 1 and row 1 hidden: only a shown");
    expectCount(grid, 6, "column 1 and row 1 hidden");
    expectFitting(grid, 30, 20, "column 1 and row 1 hidden");
    [[grid rowAtIndex: 1] setHidden: NO];
    expect(![c isHidden] && ![d isHidden], "row 1 shown: c and d shown, d though column 1 stays hidden (X67 item 2)");
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 12, "row 1 shown, column 1 hidden: d is not laid out (X67 item 2)");
    [[grid rowAtIndex: 1] setHidden: YES];
    [[grid rowAtIndex: 0] setHidden: YES];
    [[grid columnAtIndex: 0] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 0, "everything hidden");
    expectFitting(grid, 0, 0, "everything hidden");

    grid = grid2x2(&a, &b, &c, &d);
    root = host(grid, 400, 300, NO);
    [d setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "d hidden by the app");
    expectFitting(grid, 76, 51, "d hidden by the app keeps its lines");
    SizedView *e = sized(10, 10, @"e");
    [[grid rowAtIndex: 0] setHidden: YES];
    [[grid cellAtColumnIndex: 1 rowIndex: 0] setContentView: e];
    expect([e isHidden], "a view put into the hidden row 0 is hidden");
    [[grid rowAtIndex: 0] setHidden: NO];
    expect(![e isHidden], "and shown with the row");
}

// Derived: a hidden line's spacing and padding go with it; the first visible line's padding moves its start to nil.0.
static void testHiddenLineSpacing(void) {
    SizedView *p = sized(10, 10, @"p"), *q = sized(10, 20, @"q"), *r = sized(10, 30, @"r");
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ p ], @[ q ], @[ r ] ]];
    NSView *root = host(grid, 400, 300, NO);

    [[grid rowAtIndex: 1] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expectFitting(grid, 10, 46, "middle row hidden: one spacing between rows 0 and 2");
    [[grid rowAtIndex: 1] setHidden: NO];
    [[grid rowAtIndex: 2] setBottomPadding: 4];
    [[grid rowAtIndex: 2] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expectFitting(grid, 10, 36, "last row hidden: its bottom padding goes too");
    [[grid rowAtIndex: 2] setHidden: NO];
    [[grid rowAtIndex: 0] setHidden: YES];
    [[grid rowAtIndex: 1] setTopPadding: 5];
    [root layoutSubtreeIfNeeded];
    expectRow(grid, q, @"GridView_top_placement", nil, 0, NSLayoutRelationEqual, NSLayoutAttributeTop, 1000);
    expectFitting(grid, 10, 65, "first row hidden: the padded row 1 starts the grid");
}

// The identifiers and relations of the grid's constraints naming the view, sorted, as "identifier:relation".
static NSString *shapeOf(NSGridView *grid, NSView *view) {
    NSMutableArray *found = [NSMutableArray array];

    for (NSLayoutConstraint *c in [grid constraints])
        if ([c secondItem] == view)
            [found addObject: [NSString stringWithFormat: @"%@:%ld", [c identifier], (long) [c relation]]];
    return [[found sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @" "];
}

// X66: a 40x20 and b 200x20 in one row, spacing 0, column 0 120 wide; `rowHeight` 0 leaves the row content-sized.
static NSGridView *x66Grid(SizedView **a, SizedView **b, NSGridCellPlacement x, NSGridCellPlacement y, CGFloat rowHeight) {
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ *a = sized(40, 20, @"a"), *b = sized(200, 20, @"b") ] ]];

    [grid setRowSpacing: 0];
    [grid setColumnSpacing: 0];
    [[grid columnAtIndex: 0] setWidth: 120];
    if (rowHeight > 0)
        [[grid rowAtIndex: 0] setHeight: rowHeight];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: x];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setYPlacement: y];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    return grid;
}

// X66 items 1-3: None lists only the containments (no sizing on a fixed line) and solves to the line's far end.
static void testNoneGoesToTheFarEnd(void) {
    SizedView *a, *b;
    NSGridView *grid = x66Grid(&a, &b, NSGridCellPlacementNone, NSGridCellPlacementInherited, 0);

    expectCount(grid, 12, "item 1");
    expect([shapeOf(grid, a) isEqualToString: @"GridView.bottom_containment:1 GridView.leading_containment:-1 GridView.row_sizing:-1 "
                                              @"GridView.trailing_containment:1 GridView_top_placement:0"], "item 1 shape: %s", [shapeOf(grid, a) UTF8String]);
    expectFrame(a, 80, 0, 40, 20, "item 1: x None, a at the trailing end of the 120 column");
    expectFrame(b, 120, 0, 200, 20, "item 1: b");

    grid = x66Grid(&a, &b, NSGridCellPlacementInherited, NSGridCellPlacementNone, 60);
    expectCount(grid, 11, "item 2");
    expect([shapeOf(grid, a) isEqualToString: @"GridView.bottom_containment:1 GridView.top_containment:-1 GridView.trailing_containment:1 "
                                              @"GridView_leading_placement:0"], "item 2 shape: %s", [shapeOf(grid, a) UTF8String]);
    expectFrame(a, 0, 0, 40, 20, "item 2: y None, a at the bottom of the 60 row");
    expectFrame(b, 120, 40, 200, 20, "item 2: b at the top");

    grid = x66Grid(&a, &b, NSGridCellPlacementInherited, NSGridCellPlacementInherited, 60);
    expectFrame(a, 0, 40, 40, 20, "item 2b control: a at the top");

    grid = x66Grid(&a, &b, NSGridCellPlacementNone, NSGridCellPlacementNone, 60);
    expectCount(grid, 11, "item 3");
    expect([shapeOf(grid, a) isEqualToString: @"GridView.bottom_containment:1 GridView.leading_containment:-1 GridView.top_containment:-1 "
                                              @"GridView.trailing_containment:1"], "item 3 shape: %s", [shapeOf(grid, a) UTF8String]);
    expectFrame(a, 80, 0, 40, 20, "item 3: both None, a at the far corner");

    // Item 1 again with the probe's views, sized by required constraints and no intrinsic size: without a preference
    // the solver leaves such a view at the near end of its column.
    NSView *fixed[2];
    for (int i = 0; i < 2; i++) {
        fixed[i] = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [fixed[i] setTranslatesAutoresizingMaskIntoConstraints: NO];
        [NSLayoutConstraint activateConstraints: @[ [[fixed[i] widthAnchor] constraintEqualToConstant: i ? 200 : 40],
                                                    [[fixed[i] heightAnchor] constraintEqualToConstant: 20] ]];
    }
    grid = [NSGridView gridViewWithViews: @[ @[ fixed[0], fixed[1] ] ]];
    [grid setRowSpacing: 0], [grid setColumnSpacing: 0];
    [[grid columnAtIndex: 0] setWidth: 120];
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementNone];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectFrame(fixed[0], 80, 0, 40, 20, "item 1, constraint-sized views: a at the trailing end of the 120 column");
}

// X67 item 4 (x67-out:29): a grid made right-to-left before its first layout mirrors its left-to-right content views,
// column 0 on the right. Views sized by required constraints as in the probe, spacing 5; frames in the grid's coordinates.
static void testRightToLeft(void) {
    NSView *v[4];
    for (int i = 0; i < 4; i++) {
        v[i] = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
        [v[i] setTranslatesAutoresizingMaskIntoConstraints: NO];
        [NSLayoutConstraint activateConstraints: @[ [[v[i] widthAnchor] constraintEqualToConstant: 30 + 10 * i],
                                                    [[v[i] heightAnchor] constraintEqualToConstant: 20] ]];
    }
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ v[0], v[1] ], @[ v[2], v[3] ] ]];
    [grid setRowSpacing: 5], [grid setColumnSpacing: 5];
    [grid setUserInterfaceLayoutDirection: NSUserInterfaceLayoutDirectionRightToLeft];
    NSView *content = host(grid, 400, 300, NO);
    // The left-to-right content view holds grid.leading == content.leading: x 10 (x67-out:29), not mirrored by the grid.
    for (NSLayoutConstraint *c in [content constraints])
        if ([c firstAttribute] == NSLayoutAttributeLeading)
            [c setConstant: 10];
    [content layoutSubtreeIfNeeded];
    expect([grid frame].origin.x == 10, "the grid at x 10: %s", [NSStringFromRect([grid frame]) UTF8String]);
    expectFrame(v[0], 85, 25, 30, 20, "a in column 0, on the right");
    expectFrame(v[1], 20, 25, 40, 20, "b in column 1, at its trailing (left) side");
    expectFrame(v[2], 65, 0, 50, 20, "c");
    expectFrame(v[3], 0, 0, 60, 20, "d");
    expect(NSEqualSizes([grid frame].size, NSMakeSize(115, 45)), "the grid 115x45: %s", [NSStringFromSize([grid frame].size) UTF8String]);
}

// A constraint is resolved by the direction of the view holding it, not of its items: a right-to-left view's
// a.leading == view.leading + 10 puts its left-to-right subview a 10 from its right edge (x67-out:29 pins the other way).
static void testHolderDirection(void) {
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSView *a = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    [view setUserInterfaceLayoutDirection: NSUserInterfaceLayoutDirectionRightToLeft];
    [a setTranslatesAutoresizingMaskIntoConstraints: NO];
    [view addSubview: a];
    [NSLayoutConstraint activateConstraints: @[ [[a leadingAnchor] constraintEqualToAnchor: [view leadingAnchor] constant: 10],
                                                [[a widthAnchor] constraintEqualToConstant: 30], [[a heightAnchor] constraintEqualToConstant: 20],
                                                [[a topAnchor] constraintEqualToAnchor: [view topAnchor]] ]];
    expect([[view constraints] count] == 2, "the view holds the two edge constraints: %lu", (unsigned long) [[view constraints] count]);
    [view layoutSubtreeIfNeeded];
    expectFrame(a, 160, 80, 30, 20, "a 10 from the right-to-left view's right edge");
}

// X73 items 1-2 (x73/out.txt): an app's grid.width == 60, added after a first layout, leaves the grid at its content
// width up to priority 999.9; at 1000 the grid is 60 wide (and column 0's cells shrink to 24). Views sized by required
// constraints (40x20, 30x20 / 50x20, 20x20), spacing 6; column 0 auto, or 100 wide (item 2).
static void testAppWidthOnGrid(void) {
    static const NSLayoutPriority priorities[] = { 999, 999.9, 1000 };
    for (int item = 0; item < 5; item++) {
        BOOL explicitColumn = item >= 3;
        NSLayoutPriority priority = priorities[explicitColumn ? item - 3 : item];
        NSView *v[4];
        for (int i = 0; i < 4; i++) {
            static const CGFloat widths[] = { 40, 30, 50, 20 };
            v[i] = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
            [v[i] setTranslatesAutoresizingMaskIntoConstraints: NO];
            [NSLayoutConstraint activateConstraints: @[ [[v[i] widthAnchor] constraintEqualToConstant: widths[i]],
                                                        [[v[i] heightAnchor] constraintEqualToConstant: 20] ]];
        }
        NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ v[0], v[1] ], @[ v[2], v[3] ] ]];
        [grid setRowSpacing: 6], [grid setColumnSpacing: 6];
        if (explicitColumn)
            [[grid columnAtIndex: 0] setWidth: 100];
        NSView *root = host(grid, 400, 300, NO);
        [root layoutSubtreeIfNeeded];
        NSLayoutConstraint *app = [[grid widthAnchor] constraintEqualToConstant: 60];
        [app setPriority: priority];
        [app setActive: YES];
        [root layoutSubtreeIfNeeded], [root layoutSubtreeIfNeeded];
        CGFloat x1 = explicitColumn ? 106 : 56;
        if (priority < 1000) {
            expect(NSEqualSizes([grid frame].size, NSMakeSize(explicitColumn ? 136 : 86, 46)), "X73 item %d at %g: content width, %s",
                   explicitColumn ? 2 : 1, (double) priority, [NSStringFromSize([grid frame].size) UTF8String]);
            expectFrame(v[0], 0, 26, 40, 20, "X73 below 1000: v0"), expectFrame(v[1], x1, 26, 30, 20, "v1");
            expectFrame(v[2], 0, 0, 50, 20, "v2"), expectFrame(v[3], x1, 0, 20, 20, "v3");
        } else {
            // Divergence: macOS also shrinks column 0's cells to 24 (v1, v3 at 30), breaking their own required widths
            // without a log; Darling keeps the cells at their widths, overflowing the 60 wide grid.
            expect(NSEqualSizes([grid frame].size, NSMakeSize(60, 46)), "X73 item 1 at 1000: 60 wide, %s",
                   [NSStringFromSize([grid frame].size) UTF8String]);
        }
    }
}

// The rows of views, merged over the column and row ranges, hosted (all edges if width > 0) and laid out.
static NSGridView *merged(NSArray *rows, NSRange columns, NSRange rowRange, CGFloat width, CGFloat height) {
    NSGridView *grid = [NSGridView gridViewWithViews: rows];

    [grid mergeCellsInHorizontalRange: columns verticalRange: rowRange];
    [host(grid, width > 0 ? width : 400, height > 0 ? height : 300, width > 0) layoutSubtreeIfNeeded];
    return grid;
}

// X57 (a) O:77-137 and X43 p05-out:4-32 with SizedView sizes: a merged view is placed once over its area, the area's
// extra size goes to its first line, and Center, Trailing and Fill act on the whole area.
static void testMergedCells(void) {
    SizedView *a, *b, *c, *d;
    NSGridView *grid = grid2x2(&a, &b, &c, &d);
    NSView *root = host(grid, 400, 300, NO);

    [root layoutSubtreeIfNeeded];
    NSRect before = [b frame];
    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 18, "a merged over row 0");
    BOOL named = NO;
    for (NSLayoutConstraint *k in [grid constraints])
        named |= [k firstItem] == b || [k secondItem] == b;
    expect(!named && NSEqualRects([b frame], before), "the covered b is in no constraint and keeps its frame %s", [NSStringFromRect([b frame]) UTF8String]);

    SizedView *v[6];
    for (int i = 0; i < 6; i++)
        v[i] = sized(i == 2 ? 100 : 30, 20, [NSString stringWithFormat: @"v%d", i]);
    grid = merged(@[ @[ v[0], v[1], v[2] ], @[ v[3], v[4], v[5] ] ], NSMakeRange(0, 2), NSMakeRange(0, 1), 0, 0);
    expectCount(grid, 30, "p05 3 columns");
    expectFrame(v[2], 72, 26, 100, 20, "v2 in column 2"), expectFrame(v[4], 36, 0, 30, 20, "v4 in column 1");

    a = sized(100, 20, @"wide");
    grid = merged(@[ @[ a, sized(30, 20, @"x") ], @[ c = sized(30, 20, @"c"), d = sized(30, 20, @"d") ] ], NSMakeRange(0, 2), NSMakeRange(0, 1), 0, 0);
    expect(NSEqualSizes([grid fittingSize], NSMakeSize(100, 46)), "100 wide over two 30 columns: %s", [NSStringFromSize([grid fittingSize]) UTF8String]);
    expectFrame(d, 70, 0, 30, 20, "column 0 takes the extra 34, column 1 stays 30");

    a = sized(30, 60, @"tall");
    grid = merged(@[ @[ a, b = sized(30, 20, @"b") ], @[ sized(30, 20, @"x"), d = sized(30, 20, @"d") ] ], NSMakeRange(0, 1), NSMakeRange(0, 2), 0, 0);
    expectFrame(b, 36, 40, 30, 20, "row 0 takes the extra 14"), expectFrame(d, 36, 0, 30, 20, "row 1 stays 20");

    NSGridCellPlacement placements[] = { NSGridCellPlacementTrailing, NSGridCellPlacementCenter, NSGridCellPlacementFill, NSGridCellPlacementNone };
    CGFloat xs[] = { 270, 135, 0, 0 }, widths[] = { 30, 30, 300, 30 };
    for (int i = 0; i < 4; i++) {
        grid = [NSGridView gridViewWithViews: @[ @[ a = sized(30, 20, @"a"), sized(30, 20, @"x") ] ]];
        [grid mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
        [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: placements[i]];
        [host(grid, 300, 100, YES) layoutSubtreeIfNeeded];
        expectFrame(a, xs[i], 80, widths[i], 20, "on the 300 wide merged area (Trailing, Center, Fill, None at the near end)");
    }

    grid = [NSGridView gridViewWithViews: @[ @[ a = sized(30, 20, @"a"), sized(30, 20, @"x") ], @[ c = sized(30, 20, @"c"), d = sized(30, 20, @"d") ] ]];
    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 2) verticalRange: NSMakeRange(0, 1)];
    [[grid columnAtIndex: 1] setHidden: YES];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectCount(grid, 12, "column 1 inside the span hidden");
    expect(![a isHidden] && [d isHidden] && NSEqualSizes([grid fittingSize], NSMakeSize(30, 46)), "the merged a stays shown, d hidden, fitting {30, 46}");
}

static SizedView *m, *o[4];

// X68: o0 and M (merged over columns 1-2) / o1 o2 o3, spacing 5, laid out top-leading.
static NSGridView *x68Grid(CGFloat mw, CGFloat ow, NSGridCellPlacement x, NSView **root) {
    m = sized(mw, 20, @"M");
    for (int i = 0; i < 4; i++)
        o[i] = sized(ow, 20, [NSString stringWithFormat: @"o%d", i]);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ o[0], m, [NSGridCell emptyContentView] ], @[ o[1], o[2], o[3] ] ]];

    [grid setRowSpacing: 5];
    [grid setColumnSpacing: 5];
    [grid mergeCellsInHorizontalRange: NSMakeRange(1, 2) verticalRange: NSMakeRange(0, 1)];
    if (x != NSGridCellPlacementInherited)
        [[grid cellAtColumnIndex: 1 rowIndex: 0] setXPlacement: x];
    *root = host(grid, 600, 300, NO);
    [*root layoutSubtreeIfNeeded];
    return grid;
}

static NSArray *namingM(NSGridView *grid) {
    NSMutableArray *found = [NSMutableArray array];

    for (NSLayoutConstraint *k in [grid constraints])
        if ([k firstItem] == m || [k secondItem] == m)
            [found addObject: k];
    return found;
}

// X68 items 1-5: the span's first column absorbs at the first layout and the last once settled; the merged view goes
// with its first column; None sits at the area's near end and Center at its centre.
static void testMergedCellsX68(void) {
    NSView *root;
    NSGridView *grid = x68Grid(300, 40, NSGridCellPlacementInherited, &root);

    expectFrame(m, 45, 25, 300, 20, "item 1: M"), expectFrame(o[3], 305, 0, 40, 20, "item 1: column 1 takes the extra");
    NSArray *before = namingM(grid);
    [[grid rowAtIndex: 0] setTopPadding: 5];
    [root layoutSubtreeIfNeeded];
    NSUInteger kept = 0;
    for (id k in namingM(grid))
        kept += [before indexOfObjectIdenticalTo: k] != NSNotFound;
    expect([namingM(grid) count] == 6 && kept == 1, "item 4: 1 of 6 naming M kept (%lu)", (unsigned long) kept);
    expectFrame(o[3], 90, 0, 40, 20, "item 4: settled, the last column takes the extra");

    grid = x68Grid(300, 40, NSGridCellPlacementInherited, &root);
    [[grid columnAtIndex: 1] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    expect([m isHidden] && [[grid constraints] count] == 18, "item 2: column 1 hidden: M hidden and dropped (%lu)", (unsigned long) [[grid constraints] count]);
    [[grid columnAtIndex: 2] setHidden: YES];
    [[grid columnAtIndex: 1] setHidden: NO];
    [root layoutSubtreeIfNeeded];
    expect(![m isHidden] && [[grid constraints] count] == 24, "item 2: column 1 shown, 2 hidden: M back (%lu)", (unsigned long) [[grid constraints] count]);
    [[grid columnAtIndex: 1] setHidden: YES];
    [[grid columnAtIndex: 2] setHidden: NO];
    [root layoutSubtreeIfNeeded];
    expect([m isHidden] && [[grid constraints] count] == 18, "item 2: only column 2 shown: M stays hidden (%lu)", (unsigned long) [[grid constraints] count]);

    grid = x68Grid(40, 100, NSGridCellPlacementNone, &root);
    expect([[grid constraints] count] == 31 && [namingM(grid) count] == 7, "item 3: 31, 7 naming M");
    expectFrame(m, 105, 25, 40, 20, "item 3: None at the near end of 105..310");
    grid = x68Grid(40, 100, NSGridCellPlacementCenter, &root);
    expect([[grid constraints] count] == 32 && [namingM(grid) count] == 8, "item 5: 32, 8 naming M");
    expectFrame(m, 187.5, 25, 40, 20, "item 5: Center in 105..310");
}

// A merged Center constraint the app took over keeps a live area guide after the grid rebuilt and the pool drained.
static void testKeptAreaConstraint(void) {
    NSView *root;
    NSGridView *grid = x68Grid(40, 100, NSGridCellPlacementCenter, &root);
    NSLayoutConstraint *centering = nil;

    for (NSLayoutConstraint *k in [grid constraints])
        if ([[k identifier] isEqualToString: @"GridView_X_centering"])
            centering = [k retain];
    @autoreleasepool {
        [centering setActive: NO];
        [root layoutSubtreeIfNeeded];
        [grid setNeedsUpdateConstraints: YES];
        [root layoutSubtreeIfNeeded];
    }
    [centering setActive: YES];
    [root layoutSubtreeIfNeeded];
    expect([centering isActive], "the kept centering constraint reactivates");
    [centering release];
}

static NSLayoutConstraint *chainOf(NSGridView *grid, NSView *view) {
    for (NSLayoutConstraint *k in [grid constraints])
        if ([k firstItem] == view && [[k secondItem] isKindOfClass: [BaselineView class]])
            return k;
    return nil;
}

// X43 p06-out:4-24, 35-38 frames with its BV sizes; X58 Q:280-310 shapes; X60 S:66-74 identity; X69 items 1-2.
static void testBaselines(void) {
    BaselineView *v[4] = { baselined(30, 20, 15, 5), baselined(30, 30, 10, 20), baselined(30, 20, 15, 5), baselined(30, 30, 10, 20) };
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ v[0], v[1] ], @[ v[2], v[3] ] ]];
    NSView *root = host(grid, 400, 300, NO);

    [root layoutSubtreeIfNeeded];
    expectFitting(grid, 66, 66, "no baseline");
    expectFrame(v[0], 0, 46, 30, 20, "no baseline: v0 at the top");
    for (int last = 0; last < 2; last++) {
        [[grid rowAtIndex: 0] setRowAlignment: last ? NSGridRowAlignmentLastBaseline : NSGridRowAlignmentFirstBaseline];
        [root layoutSubtreeIfNeeded];
        expectCount(grid, 28, last ? "row 0 last baseline" : "row 0 first baseline");
        expectFitting(grid, 66, 71, "row 0 baseline");
        expectFrame(v[0], 0, 51, 30, 20, "v0 pinned at the top at 650");
        expectFrame(v[1], 36, 36, 30, 30, "v1 lowered by 5 to v0's baseline");
        NSLayoutConstraint *chain = chainOf(grid, v[0]);
        expect(chain && [chain secondItem] == v[1] && [chain identifier] == nil && [chain priority] == 1000 &&
                   [chain firstAttribute] == (last ? NSLayoutAttributeLastBaseline : NSLayoutAttributeFirstBaseline),
               "v0 baseline == v1 baseline, 1000, no identifier");
        expectRow(grid, v[0], @"GridView_top_placement", grid, NSLayoutAttributeTop, NSLayoutRelationEqual, NSLayoutAttributeTop, 650);
        expectRow(grid, v[1], @"GridView.top_containment", grid, NSLayoutAttributeTop, NSLayoutRelationLessThanOrEqual, NSLayoutAttributeTop, 1000);
    }
    NSGridCell *c01 = [grid cellAtColumnIndex: 1 rowIndex: 0];
    [[grid rowAtIndex: 0] setRowAlignment: NSGridRowAlignmentFirstBaseline];
    [c01 setRowAlignment: NSGridRowAlignmentLastBaseline];
    [root layoutSubtreeIfNeeded];
    NSLayoutConstraint *mixed = chainOf(grid, v[0]);
    expect(mixed && [mixed secondItem] == v[1] && [mixed firstAttribute] == NSLayoutAttributeFirstBaseline &&
               [mixed secondAttribute] == NSLayoutAttributeLastBaseline, "one chain, each side its own cell's baseline (X69 item 1)");
    [c01 setRowAlignment: NSGridRowAlignmentInherited];
    [c01 setYPlacement: NSGridCellPlacementBottom];
    [root layoutSubtreeIfNeeded];
    expect(chainOf(grid, v[0]) != nil, "a cell's own yPlacement Bottom is ignored (X69 item 2)");
    expectFrame(v[1], 36, 36, 30, 30, "v1 still on v0's baseline");
    [c01 setYPlacement: NSGridCellPlacementInherited];
    NSArray *before = [[[grid constraints] copy] autorelease];
    [grid setRowSpacing: 6];
    [root layoutSubtreeIfNeeded];
    expect([[grid constraints] indexOfObjectIdenticalTo: chainOf(grid, v[0])] != NSNotFound &&
               [before indexOfObjectIdenticalTo: chainOf(grid, v[0])] != NSNotFound, "the chain is kept across an update (S:68-74)");

    // X70 item 4: the row's yPlacement places only the first cell; the chain stays.
    NSGridCellPlacement rowPlacements[] = { NSGridCellPlacementBottom, NSGridCellPlacementCenter, NSGridCellPlacementFill };
    for (int i = 0; i < 3; i++) {
        [[grid rowAtIndex: 0] setYPlacement: rowPlacements[i]];
        [root layoutSubtreeIfNeeded];
        expectCount(grid, i == 2 ? 29 : 28, "row 0 baseline with a row yPlacement");
        expect(chainOf(grid, v[0]) != nil, "the chain stays with row yPlacement %ld", (long) rowPlacements[i]);
        if (i == 1)
            expectRow(grid, v[0], @"GridView_Y_centering", nil, NSLayoutAttributeNotAnAttribute, NSLayoutRelationEqual, NSLayoutAttributeCenterY, 1000);
        else
            expectRow(grid, v[0], @"GridView_bottom_placement", nil, NSLayoutAttributeNotAnAttribute, NSLayoutRelationEqual, NSLayoutAttributeBottom, 650);
        if (i == 2)
            expectRow(grid, v[0], @"GridView_top_placement", grid, NSLayoutAttributeTop, NSLayoutRelationEqual, NSLayoutAttributeTop, 650);
    }
    [[grid rowAtIndex: 0] setYPlacement: NSGridCellPlacementInherited];

    [[grid rowAtIndex: 0] setRowAlignment: NSGridRowAlignmentInherited];
    [grid setRowAlignment: NSGridRowAlignmentFirstBaseline];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 32, "grid first baseline");
    expectFitting(grid, 66, 76, "grid first baseline");
    expectFrame(v[2], 0, 15, 30, 20, "row 1 aligned too"), expectFrame(v[3], 36, 0, 30, 30, "v3");
    // p06-out:26-30: the grid view's yPlacement None to Fill; Bottom and Fill stretch v0 (forced by the chain and
    // v1's containments), Center grows both rows to 50.
    static const CGFloat p06[6][3] = { { 0 }, { 56, 20, 76 }, { 56, 20, 76 }, { 41, 35, 76 }, { 71, 20, 106 }, { 41, 35, 76 } };
    for (NSInteger placement = NSGridCellPlacementNone; placement <= NSGridCellPlacementFill; placement++) {
        [grid setYPlacement: placement];
        [root layoutSubtreeIfNeeded];
        expectFrame(v[0], 0, p06[placement][0], 30, p06[placement][1], "p06 v0 by the grid view's yPlacement");
        expectFrame(v[1], 36, placement == NSGridCellPlacementCenter ? 56 : 41, 30, 30, "p06 v1");
        expectFitting(grid, 66, p06[placement][2], "p06 grid by its yPlacement");
    }
    [grid setYPlacement: NSGridCellPlacementTop];

    BaselineView *m[3] = { baselined(30, 20, 15, 5), baselined(30, 30, 10, 20), baselined(30, 20, 15, 5) };
    grid = [NSGridView gridViewWithViews: @[ @[ m[0], m[1] ], @[ m[2], [NSGridCell emptyContentView] ] ]];
    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 1) verticalRange: NSMakeRange(0, 2)];
    [grid setRowAlignment: NSGridRowAlignmentFirstBaseline];
    [host(grid, 400, 300, NO) layoutSubtreeIfNeeded];
    expectCount(grid, 17, "a merged view in a baseline row");
    expectFitting(grid, 66, 41, "merged");
    expectFrame(m[0], 0, 21, 30, 20, "the merged m0 takes part with row 0"), expectFrame(m[1], 36, 6, 30, 30, "m1 on m0's baseline");
}

// X69 item 3: column 0 merged over both rows of a 2x3 grid, row 1 FirstBaseline; T11/T12's sizes and baselines.
static void testMergedBaselineRow(void) {
    SizedView *t00 = sized(23, 13, @"t00"), *t01 = sized(36, 24, @"t01"), *t02 = sized(67, 43, @"t02"), *t10 = sized(28, 17, @"t10");
    BaselineView *t11 = baselined(40, 28, 23, 5), *t12 = baselined(23, 14, 11, 3);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ t00, t01, t02 ], @[ t10, t11, t12 ] ]];
    NSView *root = host(grid, 400, 300, NO);

    [grid setRowSpacing: 6], [grid setColumnSpacing: 6];
    [grid mergeCellsInHorizontalRange: NSMakeRange(0, 1) verticalRange: NSMakeRange(0, 2)];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 30, "merged");
    [[grid rowAtIndex: 1] setRowAlignment: NSGridRowAlignmentFirstBaseline];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 34, "merged, row 1 first baseline");
    for (int i = 0; i < 2; i++) {
        NSView *view = i ? (NSView *) t12 : (NSView *) t11;
        int found = 0;

        for (NSLayoutConstraint *c in [grid constraints])
            found += [[c identifier] isEqualToString: @"GridView.row_sizing"] && [c firstItem] == grid && [c secondItem] == view &&
                     [c secondAttribute] == NSLayoutAttributeTop && [c relation] == NSLayoutRelationGreaterThanOrEqual && [c priority] == 249;
        expect(found == 1, "grid >= t1%d.top at 249, row_sizing (%d)", i + 1, found);
    }
    expect(fabs(NSMinY([t11 frame])) < .01 && fabs(NSMinY([t12 frame]) - 2) < .01, "t11 at y 0, t12 at y 2: %g %g", NSMinY([t11 frame]),
           NSMinY([t12 frame]));
}

static NSLayoutConstraint *leadingOf(NSGridView *grid, NSView *view) {
    for (NSLayoutConstraint *k in [grid constraints])
        if ([[k identifier] isEqualToString: @"GridView_leading_placement"] && [k secondItem] == view)
            return k;
    return nil;
}

// X70's 2x2 grid with its labels' alignment sizes, spacing 6: t00 22.5x15, t01 46x33, t10 27x19, t11 16x13.
static NSGridView *x70Grid(SizedView **t) {
    t[0] = sized(22.5, 15, @"t00"), t[1] = sized(46, 33, @"t01"), t[2] = sized(27, 19, @"t10"), t[3] = sized(16, 13, @"t11");
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ t[0], t[1] ], @[ t[2], t[3] ] ]];

    [grid setRowSpacing: 6], [grid setColumnSpacing: 6];
    return grid;
}

// X70 items 1-2 and chk-out:1-5; X43 p07-out:4-15 (c with no intrinsic size and o in a 300x100 grid).
static void testCustomPlacementConstraints(void) {
    for (int item = 0; item < 3; item++) {
        SizedView *t[4];
        NSGridView *grid = x70Grid(t);
        NSView *root = host(grid, 400, 300, NO);
        NSLayoutConstraint *custom = item == 0 ? [[t[0] leadingAnchor] constraintEqualToAnchor: [grid leadingAnchor] constant: 20]
                                   : item == 1 ? [[t[0] topAnchor] constraintEqualToAnchor: [grid topAnchor] constant: 20]
                                               : [[t[1] widthAnchor] constraintEqualToConstant: 80];
        NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];

        [root layoutSubtreeIfNeeded];
        expectCount(grid, 24, "X70 before");
        [cell setCustomPlacementConstraints: @[ custom ]];
        expect(![custom isActive] && ![[grid constraints] containsObject: custom], "X70 item %d: inactive before the layout", item);
        [root layoutSubtreeIfNeeded];
        expect([custom isActive], "X70 item %d: active after the layout", item);
        expectCount(grid, item == 2 ? 24 : 25, "X70 after");
        expect([[grid constraints] containsObject: custom] == (item < 2) && [[t[1] constraints] containsObject: custom] == (item == 2),
               "X70 item %d: listed by the grid view, or by t01 when it names only t01", item);
        if (item == 0) {
            expectRow(grid, t[0], @"GridView_leading_placement", grid, NSLayoutAttributeLeading, NSLayoutRelationEqual, NSLayoutAttributeLeading, 1000);
            expectFrame(t[0], 20, 43, 22.5, 15, "the custom wins: t00 at 20"), expectFrame(t[2], 0, 0, 27, 19, "t10 stays");
            expectFrame(t[1], 48.5, 25, 46, 33, "t01 after the grown column");
            [grid setRowSpacing: 7];
            [root layoutSubtreeIfNeeded];
            expect([[grid constraints] containsObject: custom] && [custom isActive], "the rebuild keeps the app's custom");
            [cell setCustomPlacementConstraints: nil];
            expect(![custom isActive] && ![[grid constraints] containsObject: custom], "cleared: deactivated (chk-out:5)");
            [root layoutSubtreeIfNeeded];
            expectFrame(t[0], 0, 44, 22.5, 15, "cleared: t00 back at 0");
        } else if (item == 1) {
            expectFrame(t[0], 0, 25, 22.5, 15, "t00's top 20 below the grid view's (X70 item 1b)");
            expectFrame(t[1], 48 - 15, 27, 46, 33, "t01 lowered with row 0");
            expectFitting(grid, 79, 60, "X70 item 1b");
        } else {
            expectFrame(t[1], 33, 25, 80, 33, "t01 80 wide (X70 item 2)");
            expectFitting(grid, 113, 58, "X70 item 2");
        }
    }

    // X71: a in cell (0,0) of a 2x2 grid with columns 100 wide, spacing 6 (grid 206).
    for (int item = 0; item < 6; item++) {
        SizedView *a = sized(9, 16, @"a");
        NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ a, sized(9, 16, @"b") ], @[ sized(9, 16, @"c"), sized(9, 16, @"d") ] ]];
        NSView *root = host(grid, 400, 300, NO);
        NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];
        static const NSLayoutPriority priorities[] = { 1000, 999, 500 };
        NSLayoutConstraint *custom = item < 2 ? [[a centerXAnchor] constraintEqualToAnchor: [grid centerXAnchor]]
                                              : [[a leadingAnchor] constraintEqualToAnchor: [grid leadingAnchor] constant: 20];

        [grid setRowSpacing: 6], [grid setColumnSpacing: 6];
        [[grid columnAtIndex: 0] setWidth: 100], [[grid columnAtIndex: 1] setWidth: 100];
        if (item == 0)
            [cell setXPlacement: NSGridCellPlacementLeading];
        if (item >= 2 && item < 5)
            [custom setPriority: priorities[item - 2]];
        [root layoutSubtreeIfNeeded];
        NSLayoutConstraint *placement = leadingOf(grid, a);
        expect(fabs(NSMinX([a frame])) < .01, "X71 item %d: x 0 before the custom", item);
        [cell setCustomPlacementConstraints: @[ custom ]];
        [root layoutSubtreeIfNeeded];
        expect([custom isActive] && [[grid constraints] containsObject: custom] && fabs(NSWidth([grid frame]) - 206) < .01,
               "X71 item %d: the custom active and listed, the grid 206 wide", item);
        expectCount(grid, 23, "X71 with a custom");
        expect(placement != nil && leadingOf(grid, a) == placement && [placement isActive] && [placement priority] == 1000,
               "X71 item %d: the same leading placement object, active, 1000 (item 3)", item);
        if (item < 2)
            expectFrame(a, 0, NSMinY([a frame]), 206, 16, "X71 item 1: a stretched to keep both");
        else if (item < 5)
            expect(fabs(NSMinX([a frame]) - (item == 2 ? 20 : 0)) < .01, "X71 item 2: leading + 20 at %g: x %g", priorities[item - 2],
                   NSMinX([a frame]));
        else {
            expect(fabs(NSMinX([a frame]) - 20) < .01, "X71 item 3: x 20 with the custom");
            [cell setCustomPlacementConstraints: nil];
            [root layoutSubtreeIfNeeded];
            expect(leadingOf(grid, a) == placement && fabs(NSMinX([a frame])) < .01, "X71 item 3: cleared, the same placement object");
            expectCount(grid, 22, "X71 cleared");
        }
    }

    for (int none = 0; none < 2; none++) {
        NSView *c = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 20)] autorelease];
        NSView *o = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 30, 10)] autorelease];
        NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ c, o ] ]];
        NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];
        NSView *root = host(grid, 300, 100, YES);

        [cell setXPlacement: none ? NSGridCellPlacementNone : NSGridCellPlacementLeading];
        [cell setCustomPlacementConstraints: @[ [[c widthAnchor] constraintEqualToConstant: 70],
                                                [[c centerXAnchor] constraintEqualToAnchor: [grid centerXAnchor]] ]];
        [root layoutSubtreeIfNeeded];
        expect(fabs(NSWidth([c frame]) - 70) < .01, "p07: the custom width applies: %s", [NSStringFromRect([c frame]) UTF8String]);
        if (none) {
            expect(fabs(NSMinX([c frame]) - 115) < .01, "p07 None: the centring applies: %s", [NSStringFromRect([c frame]) UTF8String]);
            expect(fabs(NSMinX([o frame]) - 191) < .01, "o after c's column: %s", [NSStringFromRect([o frame]) UTF8String]);
        }
    }

    SizedView *c = sized(40, 20, @"c"), *other = sized(10, 10, @"other");
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ c ] ]];
    NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];
    NSLayoutConstraint *kept = [[c widthAnchor] constraintEqualToConstant: 12];

    [grid addSubview: other];
    [cell setCustomPlacementConstraints: @[ [[other widthAnchor] constraintEqualToConstant: 50] ]];
    expect([[cell customPlacementConstraints] count] == 1, "one naming another view: stored (p07-out:12)");
    [cell setCustomPlacementConstraints: @[ kept ]];
    [cell setContentView: nil];
    expect([[cell customPlacementConstraints] count] == 1 && ![kept isActive], "kept when the cell loses its view (p07-out:14)");
    [cell setCustomPlacementConstraints: nil];
    expect([[cell customPlacementConstraints] count] == 0, "nil clears them (p07-out:15)");
}

static void run(const char *name, void (*test)(void)) {
    printf("test: %s\n", name);
    @try {
        test();
    } @catch (NSException *e) {
        printf("FAIL %s: raised %s: %s\n", name, [[e name] UTF8String], [[e reason] UTF8String]);
        failures++;
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        run("testConstraintSet", testConstraintSet);
        run("testLargerGrid", testLargerGrid);
        run("testTrailing", testTrailing);
        run("testPaddingHiddenSpan", testPaddingHiddenSpan);
        run("testPlacements", testPlacements);
        run("testGridCenter", testGridCenter);
        run("testSizes", testSizes);
        run("testHiddenLines", testHiddenLines);
        run("testHiddenLineSpacing", testHiddenLineSpacing);
        run("testNoneGoesToTheFarEnd", testNoneGoesToTheFarEnd);
        run("testRightToLeft", testRightToLeft);
        run("testHolderDirection", testHolderDirection);
        run("testAppWidthOnGrid", testAppWidthOnGrid);
        run("testMergedCells", testMergedCells);
        run("testMergedCellsX68", testMergedCellsX68);
        run("testKeptAreaConstraint", testKeptAreaConstraint);
        run("testBaselines", testBaselines);
        run("testMergedBaselineRow", testMergedBaselineRow);
        run("testCustomPlacementConstraints", testCustomPlacementConstraints);
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    return failures ? 1 : 0;
}
