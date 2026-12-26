// NSGridView keeps some of its listed constraints as the same objects across a constraint update: those whose first
// item is not nil and whose second item is a content view. Counts from black-box Mac probes X58 (Qb:2-8), X59
// (R:23-24, R:81-88), X61 (T:38-41) and X64, macOS 26.1; the row move is derived from X57's first-row shape. Public API only.
// Build: clang -framework AppKit appkit-grid-view-identity.m (no ARC)
#import <AppKit/AppKit.h>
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

// A 2x2 grid in an unshown window, pinned top and leading, laid out once.
static NSGridView *laidOutGrid(NSView **root) {
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ sized(30, 20), sized(10, 10) ], @[ sized(50, 15), sized(20, 25) ] ]];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];

    *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [window setContentView: *root];
    [grid setTranslatesAutoresizingMaskIntoConstraints: NO];
    [*root addSubview: grid];
    [[[grid topAnchor] constraintEqualToAnchor: [*root topAnchor]] setActive: YES];
    [[[grid leadingAnchor] constraintEqualToAnchor: [*root leadingAnchor]] setActive: YES];
    [*root layoutSubtreeIfNeeded];
    return grid;
}

static NSArray *withIdentifier(NSArray *constraints, NSString *identifier) {
    NSMutableArray *found = [NSMutableArray array];

    for (NSLayoutConstraint *c in constraints)
        if ([[c identifier] isEqualToString: identifier])
            [found addObject: c];
    return found;
}

// Of the grid's constraints with the identifier now, `kept` are objects of `before` and `total` in all.
static void expectKept(NSArray *before, NSGridView *grid, NSString *identifier, NSUInteger kept, NSUInteger total) {
    NSArray *now = withIdentifier([grid constraints], identifier);
    NSUInteger same = 0;

    for (NSLayoutConstraint *c in now)
        same += [before indexOfObjectIdenticalTo: c] != NSNotFound;
    expect(same == kept && [now count] == total, "%s: %lu of %lu kept, want %lu of %lu", [identifier UTF8String], (unsigned long) same,
           (unsigned long) [now count], (unsigned long) kept, (unsigned long) total);
}

static NSArray *rowSpacingUpdate(NSGridView *grid, NSView *root) {
    NSArray *before = [[[grid constraints] copy] autorelease];

    [grid setRowSpacing: 20];
    [root layoutSubtreeIfNeeded];
    return before;
}

static void testRowSpacingKeepsLineStarts(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSArray *before = rowSpacingUpdate(grid, root);

    expect([[grid constraints] count] == 24, "24 after the update (%lu)", (unsigned long) [[grid constraints] count]);
    expectKept(before, grid, @"GridView_top_placement", 4, 4);
    expectKept(before, grid, @"GridView_leading_placement", 4, 4);
    expectKept(before, grid, @"GridView.row_sizing", 0, 4);
    expectKept(before, grid, @"GridView.column_sizing", 0, 4);
    expectKept(before, grid, @"GridView.bottom_containment", 0, 4);
    expectKept(before, grid, @"GridView.trailing_containment", 0, 4);
}

static void testPaddedStartsAreRecreated(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);

    [[grid rowAtIndex: 0] setTopPadding: 7];
    [[grid columnAtIndex: 0] setLeadingPadding: 5];
    [root layoutSubtreeIfNeeded];
    NSArray *before = rowSpacingUpdate(grid, root);
    expectKept(before, grid, @"GridView_top_placement", 2, 4);
    expectKept(before, grid, @"GridView_leading_placement", 2, 4);
}

// X59 R:81-88: cell (0,0) Trailing + Bottom, cell (1,0) Center + Center.
static void testTrailingBottomCenterCells(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0], *centred = [grid cellAtColumnIndex: 1 rowIndex: 0];

    [cell setXPlacement: NSGridCellPlacementTrailing];
    [cell setYPlacement: NSGridCellPlacementBottom];
    [centred setXPlacement: NSGridCellPlacementCenter];
    [centred setYPlacement: NSGridCellPlacementCenter];
    [root layoutSubtreeIfNeeded];
    NSArray *before = rowSpacingUpdate(grid, root);
    expect([before count] == 28 && [[grid constraints] count] == 28, "28 before and after (%lu, %lu)", (unsigned long) [before count],
           (unsigned long) [[grid constraints] count]);
    expectKept(before, grid, @"GridView_leading_placement", 2, 2);
    expectKept(before, grid, @"GridView_top_placement", 2, 2);
    expectKept(before, grid, @"GridView.leading_containment", 2, 2);
    expectKept(before, grid, @"GridView.top_containment", 2, 2);
    expectKept(before, grid, @"GridView.column_sizing", 2, 5);
    expectKept(before, grid, @"GridView.row_sizing", 2, 5);
    expectKept(before, grid, @"GridView_trailing_placement", 0, 1);
    expectKept(before, grid, @"GridView_bottom_placement", 0, 1);
    expectKept(before, grid, @"GridView_X_centering", 0, 1);
    expectKept(before, grid, @"GridView_Y_centering", 0, 1);
    expectKept(before, grid, @"GridView.trailing_containment", 0, 3);
    expectKept(before, grid, @"GridView.bottom_containment", 0, 3);
}

// Derived by the rule: row 0 hidden and shown again, each with an update. a's and b's constraints go with the row and
// return anew; c's and d's top placements change start (grid.3, then grid.0) and are new; their leading ones are kept.
static void testHiddenRowRoundTrip(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSArray *before = [[[grid constraints] copy] autorelease];

    [[grid rowAtIndex: 0] setHidden: YES];
    [root layoutSubtreeIfNeeded];
    [[grid rowAtIndex: 0] setHidden: NO];
    [root layoutSubtreeIfNeeded];
    expectKept(before, grid, @"GridView_top_placement", 0, 4);
    expectKept(before, grid, @"GridView_leading_placement", 2, 4);
}

// X61 T:40-41: an empty column's NSGridColumn.empty_size (first item the grid, second nil) is made anew.
static void testEmptySizeIsRecreated(void) {
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ [NSNull null], sized(10, 10), sized(20, 10) ] ]];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];

    [window setContentView: root];
    [grid setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: grid];
    [root layoutSubtreeIfNeeded];
    NSArray *before = rowSpacingUpdate(grid, root);
    expectKept(before, grid, @"NSGridColumn.empty_size", 0, 1);
}

// A kept constraint the app deactivated is not reused: the grid makes a new one (X59 R:23-24).
static NSLayoutConstraint *constraintOf(NSGridView *grid, NSString *identifier, NSView *view) {
    for (NSLayoutConstraint *c in withIdentifier([grid constraints], identifier))
        if ([c secondItem] == view)
            return c;
    return nil;
}

static NSUInteger countOf(NSGridView *grid, NSString *identifier) {
    return [withIdentifier([grid constraints], identifier) count];
}

static void testDeactivatedIsReplaced(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSLayoutConstraint *victim = constraintOf(grid, @"GridView_top_placement", [[grid cellAtColumnIndex: 0 rowIndex: 0] contentView]);

    [victim setActive: NO];
    expect([[grid constraints] count] == 23, "23 after deactivating a's top placement (%lu)", (unsigned long) [[grid constraints] count]);
    rowSpacingUpdate(grid, root);
    expect([[grid constraints] count] == 24, "24 after the update (%lu)", (unsigned long) [[grid constraints] count]);
    expect(![victim isActive] && ![[grid constraints] containsObject: victim], "the victim stays inactive and unlisted");
    // Derived by the same rule: reactivated, the victim is the app's; it stays beside the grid's new one.
    [victim setActive: YES];
    rowSpacingUpdate(grid, root);
    expect([[grid constraints] count] == 25 && [victim isActive] && countOf(grid, @"GridView_top_placement") == 5,
           "a reactivated placement stays beside the new one: %lu, %lu top placements", (unsigned long) [[grid constraints] count],
           (unsigned long) countOf(grid, @"GridView_top_placement"));
}

// X59 R:25-26: a sizing deactivated and reactivated is listed once (24); the next update adds the grid's own (25).
static void testReactivatedSizingIsDuplicated(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSLayoutConstraint *victim = constraintOf(grid, @"GridView.row_sizing", [[grid cellAtColumnIndex: 0 rowIndex: 0] contentView]);

    [victim setActive: NO];
    [victim setActive: YES];
    expect([[grid constraints] count] == 24 && [[grid constraints] indexOfObjectIdenticalTo: victim] != NSNotFound,
           "reactivated: 24, listed (%lu)", (unsigned long) [[grid constraints] count]);
    rowSpacingUpdate(grid, root);
    expect([[grid constraints] count] == 25 && countOf(grid, @"GridView.row_sizing") == 5 && [victim isActive],
           "after the update: %lu, %lu row sizings, victim active", (unsigned long) [[grid constraints] count],
           (unsigned long) countOf(grid, @"GridView.row_sizing"));
}

// A content view replaced, removed from the grid and freed before the update: its constraints went with it.
static void testFreedContentView(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSGridCell *cell = [grid cellAtColumnIndex: 0 rowIndex: 0];
    SizedView *old = [[SizedView alloc] initWithFrame: NSZeroRect];

    old->_size = NSMakeSize(30, 20);
    @autoreleasepool {
        [cell setContentView: old];
        [root layoutSubtreeIfNeeded];
        [cell setContentView: sized(30, 20)];
        [old removeFromSuperview];
    }
    [old release];
    [root layoutSubtreeIfNeeded];
    expect([[grid constraints] count] == 24, "the update after freeing it: %lu constraints", (unsigned long) [[grid constraints] count]);
}

// Derived: after a row move the moved rows' starts change (grid.3 and grid.0 swap, X57 O:152-153 shape), so all four
// top placements are new; one kept with its old item and attribute would still show attribute 0 for c.
static void testMovedRowGetsNewStart(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSView *c = [[grid cellAtColumnIndex: 0 rowIndex: 1] contentView];
    NSArray *before = [[[grid constraints] copy] autorelease];

    [grid moveRowAtIndex: 0 toIndex: 1];
    [root layoutSubtreeIfNeeded];
    for (NSLayoutConstraint *k in withIdentifier([grid constraints], @"GridView_top_placement"))
        if ([k secondItem] == c)
            expect([k firstItem] == grid && [k firstAttribute] == NSLayoutAttributeTop && [before indexOfObjectIdenticalTo: k] == NSNotFound,
                   "c's top placement is a new grid.Top one (attribute %ld)", (long) [k firstAttribute]);
    expectKept(before, grid, @"GridView_top_placement", 0, 4);
}

// X64 (macOS 26.1): an edited constant survives a layout pass; an update keeps a placement with its constant back
// at 0 and replaces a nil-first sizing, leaving the old one inactive with its constant.
static void testEditedConstants(void) {
    NSView *root;
    NSGridView *grid = laidOutGrid(&root);
    NSView *a = [[grid cellAtColumnIndex: 0 rowIndex: 0] contentView];
    NSLayoutConstraint *placement = constraintOf(grid, @"GridView_leading_placement", a);

    [placement setConstant: 17];
    [grid setNeedsLayout: YES];
    [root layoutSubtreeIfNeeded];
    // grid.leading == a.leading + 17: X64 printed x -19 for a label (alignment inset -2); a plain view has none.
    expect(constraintOf(grid, @"GridView_leading_placement", a) == placement && [placement isActive] && [placement constant] == 17 &&
               [[grid constraints] count] == 24 && NSMinX([a frame]) == -17,
           "item 1: kept with constant %g, a at x %g, %lu constraints", [placement constant], NSMinX([a frame]),
           (unsigned long) [[grid constraints] count]);

    [[grid rowAtIndex: 0] setTopPadding: 5];
    [root layoutSubtreeIfNeeded];
    expect(constraintOf(grid, @"GridView_leading_placement", a) == placement && [placement isActive] && [placement constant] == 0 &&
               [[grid constraints] count] == 24,
           "item 3: an update keeps the placement and resets its constant to %g", [placement constant]);

    NSLayoutConstraint *sizing = constraintOf(grid, @"GridView.row_sizing", a);
    [sizing setConstant: 17];
    [[grid rowAtIndex: 0] setTopPadding: 6];
    [root layoutSubtreeIfNeeded];
    NSLayoutConstraint *replacement = constraintOf(grid, @"GridView.row_sizing", a);
    expect(![[grid constraints] containsObject: sizing] && ![sizing isActive] && [sizing constant] == 17 && replacement != nil &&
               [replacement constant] == 0 && countOf(grid, @"GridView.row_sizing") == 4 && [[grid constraints] count] == 24,
           "item 3b: the sizing is replaced by a new one at %g; the old one keeps %g", [replacement constant], [sizing constant]);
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
        run("testRowSpacingKeepsLineStarts", testRowSpacingKeepsLineStarts);
        run("testPaddedStartsAreRecreated", testPaddedStartsAreRecreated);
        run("testTrailingBottomCenterCells", testTrailingBottomCenterCells);
        run("testEmptySizeIsRecreated", testEmptySizeIsRecreated);
        run("testHiddenRowRoundTrip", testHiddenRowRoundTrip);
        run("testDeactivatedIsReplaced", testDeactivatedIsReplaced);
        run("testReactivatedSizingIsDuplicated", testReactivatedSizingIsDuplicated);
        run("testFreedContentView", testFreedContentView);
        run("testEditedConstants", testEditedConstants);
        run("testMovedRowGetsNewStart", testMovedRowGetsNewStart);
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    return failures ? 1 : 0;
}
