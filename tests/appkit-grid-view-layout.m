// NSGridView under Auto Layout: the constraints a grid view lists, the frames they give, and its sizes. Shapes,
// counts, identifiers and priorities are from black-box Mac probes X57 (O:7-71, B:17-21), X58 (Q:6-9) and
// X59 (R:9-11), macOS 26.1; frames derived for integer intrinsic sizes. Build: clang -framework AppKit (no ARC).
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

    // Derived, not printed by a probe: p spans both rows of column 0, so column 0 has one sizing and column 1 two.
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
    expectFrame(s, 36, 274, 10, 10, "s in the last row, which takes the extra height");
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
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    return failures ? 1 : 0;
}
