// A grid made by gridViewWithViews: lays out first "stale" (the extra space goes to the line with the fewest sizings,
// ties to the earliest) until a change settles the axis (the last line takes the extra space). Shapes from black-box
// Mac probes X57 (x57b), X58, X59, X61 (T:5-28) and X65, macOS 26.1; frames here are derived for these sizes by the
// same rules. Public API only. Build: clang -framework AppKit appkit-grid-view-settling.m (no ARC)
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

static void expectAt(NSView *view, CGFloat x, CGFloat y, const char *what) {
    NSRect r = [view frame];
    expect(fabs(NSMinX(r) - x) < .01 && fabs(NSMinY(r) - y) < .01, "%s: %s, want origin {%g, %g}", what, [NSStringFromRect(r) UTF8String], x, y);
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

static SizedView *sized(CGFloat width, CGFloat height) {
    SizedView *view = [[[SizedView alloc] initWithFrame: NSZeroRect] autorelease];
    view->_size = NSMakeSize(width, height);
    return view;
}

static SizedView *a, *b, *c, *d, *e;

// a 30x20, b 10x10 / c 50x15, d 20x25; `empty` names the cell left empty (column * 2 + row), -1 for none.
static NSGridView *grid2x2(int empty) {
    a = sized(30, 20), b = sized(10, 10), c = sized(50, 15), d = sized(20, 25), e = sized(12, 10);
    NSMutableArray *views = [NSMutableArray arrayWithObjects: a, c, b, d, nil];
    if (empty >= 0)
        [views replaceObjectAtIndex: empty withObject: [NSNull null]];
    return [NSGridView gridViewWithViews: @[ @[ views[0], views[2] ], @[ views[1], views[3] ] ]];
}

// The grid pinned to all edges of a 400x300 unshown window's content view.
static NSView *host(NSGridView *grid) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];

    [window setContentView: root];
    [grid setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: grid];
    [NSLayoutConstraint activateConstraints: @[ [[grid topAnchor] constraintEqualToAnchor: [root topAnchor]],
                                                [[grid leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]],
                                                [[grid bottomAnchor] constraintEqualToAnchor: [root bottomAnchor]],
                                                [[grid trailingAnchor] constraintEqualToAnchor: [root trailingAnchor]] ]];
    return root;
}

static NSView *laidOut(NSGridView *grid) {
    NSView *root = host(grid);
    return [root layoutSubtreeIfNeeded], root;
}

// Full 2x2: stale, columns and rows tie, so column 0 and row 0 take the extra space; settled, column 1 and row 1 do.
static void expectFrames(CGFloat bx, CGFloat cy, const char *when) {
    expectAt(b, bx, 290, when), expectAt(c, 0, cy, when);
}
#define expectStale(when) expectFrames(380, 10, when)
#define expectSettled(when) expectFrames(56, 259, when)

// x stale (b in a tight column 1 at the far edge) and y settled (c one spacing below a tight row 0) after the change.
static void expectSettlesYOnly(void (^change)(NSGridView *grid), const char *what) {
    NSGridView *grid = grid2x2(-1);
    NSView *root = laidOut(grid);

    change(grid);
    [root layoutSubtreeIfNeeded];
    expectFrames(380, 259, what);
}

// x57b: stale through more layout passes, settled by the app's -setNeedsUpdateConstraints:YES.
static void testStaleUntilUpdate(void) {
    NSGridView *grid = grid2x2(-1);
    NSView *root = laidOut(grid);

    expectStale("first layout: stale, b at the far edge and c at the bottom");
    [root layoutSubtreeIfNeeded];
    [grid setNeedsLayout: YES];
    [root layoutSubtreeIfNeeded];
    expectStale("another pass and setNeedsLayout");
    [grid setNeedsUpdateConstraints: YES], [root layoutSubtreeIfNeeded];
    expectSettled("setNeedsUpdateConstraints: settled, lines tight but the last");
}

// R6.9 rule 1: a setter before the first layout settles, except the grid's own placements and spacings.
static void testBeforeFirstLayout(void) {
    NSGridView *grid = grid2x2(-1);
    [[grid columnAtIndex: 0] setXPlacement: NSGridCellPlacementCenter];
    laidOut(grid);
    expectSettled("column xPlacement set before the first layout");

    // X68 item 1: spacings set before the first layout leave x stale (y unverified, so unchecked).
    grid = grid2x2(-1);
    [grid setRowSpacing: 6], [grid setColumnSpacing: 6];
    laidOut(grid);
    expectAt(b, 380, 290, "spacings set before the first layout: x stale, b in a tight column 1 at the far edge");

    grid = grid2x2(-1);
    [grid setXPlacement: NSGridCellPlacementLeading];
    laidOut(grid);
    expectStale("grid xPlacement set before the first layout");
}

// X61 T:6-10: while a cell empty at the first layout stays empty nothing settles; filling it (row 0) settles both.
static void testEmptyCellBlocks(void) {
    NSGridView *grid = grid2x2(2);
    NSView *root = laidOut(grid);

    expectAt(d, 56, 0, "column 1 has fewer sizings and takes the extra width");
    expectAt(c, 0, 10, "row 0 has fewer sizings and takes the extra height");
    [grid setNeedsUpdateConstraints: YES], [root layoutSubtreeIfNeeded];
    [grid setRowSpacing: 20];
    [root layoutSubtreeIfNeeded];
    expectAt(c, 0, 10, "update and rowSpacing settle nothing while (1,0) is empty");
    [[grid cellAtColumnIndex: 1 rowIndex: 0] setContentView: e];
    [root layoutSubtreeIfNeeded];
    expectAt(e, 56, 290, "filled: x settled, e after a tight column 0");
    expectAt(c, 0, 245, "filled: y settled, rowSpacing 20 below a tight row 0");
}

// X61 T:16-19: filling a cell of the last row settles x but not y; filling (0,0) settles both (D3).
static void testFillLastRow(void) {
    NSGridView *grid = grid2x2(3);
    NSView *root = laidOut(grid);

    [[grid cellAtColumnIndex: 1 rowIndex: 1] setContentView: e];
    [root layoutSubtreeIfNeeded];
    expectAt(e, 56, 5, "x settled (stale, the tie would put e at 388)");
    expectAt(c, 0, 0, "y stale: the rows tie, row 0 takes the extra height");
    [grid setNeedsUpdateConstraints: YES], [root layoutSubtreeIfNeeded];
    expectAt(c, 0, 259, "settled by the update");

    // D3: macOS leaves x stale when an empty (0,0) is filled (X61 T:13); Darling settles it.
    grid = grid2x2(0);
    root = laidOut(grid);
    [[grid cellAtColumnIndex: 0 rowIndex: 0] setContentView: e];
    [root layoutSubtreeIfNeeded];
    expectAt(b, 56, 290, "D3: x settles");
    expectAt(c, 0, 269, "y settles below a 10 high row 0");
}

// R6.3 rows: a column setter settles y only; xPlacement Center (placed by C5) and replacing a view do not settle x.
static void testPartialSettling(void) {
    expectSettlesYOnly(^(NSGridView *grid) { [[grid columnAtIndex: 0] setLeadingPadding: 0]; }, "column 0 leadingPadding");
    expectSettlesYOnly(^(NSGridView *grid) { [[grid cellAtColumnIndex: 0 rowIndex: 0] setXPlacement: NSGridCellPlacementCenter]; },
                       "cell (0,0) xPlacement Center");
    expectSettlesYOnly(^(NSGridView *grid) { [[grid cellAtColumnIndex: 0 rowIndex: 0] setContentView: sized(30, 20)]; },
                       "cell (0,0) view replaced");
}

// Lines 1 and 2 tie with one sizing each, fewer than line 0: line 1 takes the extra space (X59 R:32's tie rule).
static void testLaterLinesTie(void) {
    SizedView *q = sized(10, 10), *r = sized(10, 10), *s = sized(10, 10), *t = sized(10, 10);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ sized(10, 10), q, t ], @[ r, [NSNull null], [NSNull null] ],
                                                         @[ s, [NSNull null], [NSNull null] ] ]];

    laidOut(grid);
    expectAt(t, 390, 290, "column 1 takes the extra width, column 2 at the far edge");
    expectAt(s, 0, 0, "row 1 takes the extra height, row 2 at the bottom");
    expectAt(r, 0, 274, "row 1 one spacing below a tight row 0");
}

// A laid-out grid freed with its window: NSView's -dealloc removes its constraints, which flags it once more.
static void testFreeLaidOutGrid(void) {
    @autoreleasepool {
        NSGridView *grid = grid2x2(-1);
        laidOut(grid);
        [grid removeFromSuperview];
    }
    expect(YES, "a laid-out grid freed");
}

static NSLayoutConstraint *placementOfA(NSGridView *grid) {
    for (NSLayoutConstraint *k in [grid constraints])
        if ([[k identifier] isEqualToString: @"GridView_leading_placement"] && [k secondItem] == a)
            return k;
    return nil;
}

static NSUInteger stillListed(NSArray *before, NSGridView *grid) {
    NSUInteger kept = 0;
    for (NSLayoutConstraint *k in before)
        kept += [k firstItem] == nil && [[grid constraints] indexOfObjectIdenticalTo: k] != NSNotFound;
    return kept;
}

// X65: the app's -addConstraint: on the grid neither settles nor rebuilds (item 1); deactivating a grid constraint
// (item 2) and -setNeedsUpdateConstraints:YES (item 3) rebuild the 16 nil-first ones and reset the placement to 0.
static void testOutsideChanges(void) {
    NSGridView *grid = grid2x2(-1);
    NSView *root = laidOut(grid);
    NSLayoutConstraint *placement = placementOfA(grid);
    NSArray *before = [[[grid constraints] copy] autorelease];

    [placement setConstant: 17];
    [grid addConstraint: [NSLayoutConstraint constraintWithItem: a attribute: NSLayoutAttributeWidth relatedBy: NSLayoutRelationGreaterThanOrEqual
                                                         toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: 1]];
    [root layoutSubtreeIfNeeded];
    expect([[grid constraints] count] == 25 && stillListed(before, grid) == 16, "item 1: 25 listed, 16 nil-first kept (%lu, %lu)",
           (unsigned long) [[grid constraints] count], (unsigned long) stillListed(before, grid));
    expect(placementOfA(grid) == placement && [placement constant] == 17, "item 1: the placement keeps 17 (%g)", [placement constant]);
    expectAt(a, -17, 280, "item 1: a moved by the edited placement");
    expectStale("item 1: an app constraint added to the grid");
    [grid setNeedsUpdateConstraints: YES], [root layoutSubtreeIfNeeded];
    expect(stillListed(before, grid) == 0 && placementOfA(grid) == placement && [placement constant] == 0,
           "item 3: nil-first rebuilt (%lu kept), placement kept and reset (%g)", (unsigned long) stillListed(before, grid), [placement constant]);
    expectSettled("item 3");

    grid = grid2x2(-1);
    root = laidOut(grid);
    placement = placementOfA(grid);
    before = [[[grid constraints] copy] autorelease];
    [placement setConstant: 17];
    for (NSLayoutConstraint *k in before)
        if ([[k identifier] isEqualToString: @"GridView.row_sizing"] && [k secondItem] == a)
            [k setActive: NO];
    [root layoutSubtreeIfNeeded];
    expect([[grid constraints] count] == 24 && stillListed(before, grid) == 0 && placementOfA(grid) == placement && [placement constant] == 0,
           "item 2: 24 listed, nil-first rebuilt (%lu kept), placement kept and reset (%g)", (unsigned long) stillListed(before, grid), [placement constant]);
    expectSettled("item 2: a deactivated grid constraint");
}

static void run(const char *name, void (*test)(void)) {
    printf("test: %s\n", name);
    @try {
        test();
    } @catch (NSException *x) {
        printf("FAIL %s: raised %s: %s\n", name, [[x name] UTF8String], [[x reason] UTF8String]);
        failures++;
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        run("testStaleUntilUpdate", testStaleUntilUpdate);
        run("testBeforeFirstLayout", testBeforeFirstLayout);
        run("testEmptyCellBlocks", testEmptyCellBlocks);
        run("testFillLastRow", testFillLastRow);
        run("testPartialSettling", testPartialSettling);
        run("testOutsideChanges", testOutsideChanges);
        run("testLaterLinesTie", testLaterLinesTie);
        run("testFreeLaidOutGrid", testFreeLaidOutGrid);
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    return failures ? 1 : 0;
}
