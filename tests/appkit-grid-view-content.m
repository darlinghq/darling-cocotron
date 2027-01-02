// NSGridView under Auto Layout as its content changes: an app's own constraint on a content view, an inserted row,
// a replaced content view, removed rows and columns. Counts and shapes from black-box Mac probes X57 (O:408-555),
// X59, X72, X43 p10 and X46 p14, macOS 26.1; X57's sizes are its label alignment sizes. Public API only.
// Build: clang -framework AppKit appkit-grid-view-content.m (no ARC)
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
    fflush(stdout);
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

// Pins the grid top and leading in an unshown window and lays it out once.
static NSGridView *host(NSGridView *grid, NSView **root) {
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

// X57's 2x2 grid (a, b / c, d; column widths 93 and 16 from c and d, rows 16), laid out once.
static NSGridView *x57Grid(NSView **views, NSView **root) {
    views[0] = sized(33, 16), views[1] = sized(8, 16), views[2] = sized(93, 16), views[3] = sized(16, 16);
    return host([NSGridView gridViewWithViews: @[ @[ views[0], views[1] ], @[ views[2], views[3] ] ]], root);
}

// X72's 3x3 grid, laid out once.
static NSGridView *x72Grid(NSView **views, NSView **root) {
    for (int i = 0; i < 9; i++)
        views[i] = sized(20 + i, 16);
    NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ views[0], views[1], views[2] ], @[ views[3], views[4], views[5] ],
                                                         @[ views[6], views[7], views[8] ] ]];

    return host(grid, root);
}

static NSLayoutConstraint *find(NSGridView *grid, NSString *identifier, NSView *view) {
    for (NSLayoutConstraint *c in [grid constraints])
        if ([[c identifier] isEqualToString: identifier] && [c secondItem] == view)
            return c;
    return nil;
}

static void expectCount(NSGridView *grid, NSUInteger count, const char *what) {
    expect([[grid constraints] count] == count, "%s: %lu constraints, want %lu", what, (unsigned long) [[grid constraints] count],
           (unsigned long) count);
}

static BOOL names(NSGridView *grid, NSView *view) {
    for (NSLayoutConstraint *c in [grid constraints])
        if ([c firstItem] == view || [c secondItem] == view)
            return YES;
    return NO;
}

static void expectFitting(NSGridView *grid, CGFloat width, CGFloat height, const char *what) {
    NSSize size = [grid fittingSize];

    expect(fabs(size.width - width) < .01 && fabs(size.height - height) < .01, "%s: fitting %gx%g, want %gx%g", what, size.width,
           size.height, width, height);
}

static void expectStart(NSGridView *grid, NSString *identifier, NSView *view, NSLayoutAttribute attribute, const char *what) {
    NSLayoutConstraint *c = find(grid, identifier, view);

    expect(c && [c firstItem] == grid && [c firstAttribute] == attribute, "%s: first item grid.%ld, want grid.%ld", what,
           c ? (long) [c firstAttribute] : -1L, (long) attribute);
}

// X57 (f), O:408-474: the app's width 200 on a stays a's; the grid lists 24 and makes column 0 200 wide.
static void testAppConstraint(void) {
    NSView *v[4], *root;
    NSGridView *grid = x57Grid(v, &root);
    NSLayoutConstraint *width = [[v[0] widthAnchor] constraintEqualToConstant: 200];

    expectCount(grid, 24, "base");
    expectFitting(grid, 115, 38, "base");
    [width setActive: YES];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "(f) the grid does not copy the app's constraint");
    expect([[v[0] constraints] indexOfObjectIdenticalTo: width] != NSNotFound && ![[grid constraints] containsObject: width],
           "(f) the constraint is in a's constraints only");
    expectFitting(grid, 222, 38, "(f) 200 + 6 + 16");
    expect(fabs(NSWidth([v[0] frame]) - 200) < .01, "(f) a is 200 wide: %g", NSWidth([v[0] frame]));
}

// X57 (g), O:479-555: a row inserted at 1 gets 6 constraints per cell; its start shows as grid.0, row 0 keeps grid.3.
static void testInsertedRow(void) {
    NSView *v[4], *root;
    NSGridView *grid = x57Grid(v, &root);
    NSView *e = sized(20, 16), *f = sized(10, 16);

    [grid insertRowAtIndex: 1 withViews: @[ e, f ]];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 36, "(g) six cells");
    expectStart(grid, @"GridView_top_placement", e, NSLayoutAttributeNotAnAttribute, "(g) e's top placement");
    expectStart(grid, @"GridView_top_placement", f, NSLayoutAttributeNotAnAttribute, "(g) f's top placement");
    expectStart(grid, @"GridView_leading_placement", e, NSLayoutAttributeLeading, "(g) e's leading placement");
    expectStart(grid, @"GridView_leading_placement", f, NSLayoutAttributeNotAnAttribute, "(g) f's leading placement");
    expectStart(grid, @"GridView_top_placement", v[0], NSLayoutAttributeTop, "(g) row 0 keeps grid.3");
    expectStart(grid, @"GridView_top_placement", v[2], NSLayoutAttributeNotAnAttribute, "(g) c in row 2");
    expectFitting(grid, 115, 60, "(g) 3 x 16 + 2 x 6");
}

// X72 item 2 and X46 p14-out:18-27 (replaced the content of a visible cell): the count stays (54 for 3x3), the old view's
// 6 constraints go inactive and the new one gets 6; the old view stays a visible subview with no cell.
static void testReplacedContent(void) {
    NSView *v[9], *root;
    NSGridView *grid = x72Grid(v, &root);
    NSView *replacement = sized(40, 16);
    NSArray *old = [[[grid constraints] copy] autorelease];
    int oldNaming = 0, newNaming = 0;

    [[grid cellAtColumnIndex: 1 rowIndex: 1] setContentView: replacement];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 54, "replaced");
    for (NSLayoutConstraint *c in old)
        if ([c secondItem] == v[4])
            oldNaming++, expect(![c isActive], "the old view's %s is inactive", [[c identifier] UTF8String]);
    for (NSLayoutConstraint *c in [grid constraints])
        newNaming += [c secondItem] == replacement;
    expect(oldNaming == 6 && newNaming == 6, "6 constraints on the old view before, 6 on the new one now: %d, %d", oldNaming, newNaming);
    expect(!names(grid, v[4]) && names(grid, replacement), "the grid names the new view, not the old one");
    expect([v[4] superview] == grid && ![v[4] isHidden] && [grid cellForView: v[4]] == nil, "the old view stays, visible, in no cell");
}

// X72 item 3: removeRowAtIndex:1 then removeColumnAtIndex:1 of the 3x3 grid give 36 then 24; the removed views stay.
static void testRemovedRowThenColumn(void) {
    NSView *v[9], *root;
    NSGridView *grid = x72Grid(v, &root);

    [grid removeRowAtIndex: 1];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 36, "X72 row 1 removed");
    [grid removeColumnAtIndex: 1];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "X72 then column 1");
    expect([v[3] superview] == grid && [v[4] superview] == grid && [v[1] superview] == grid && [v[7] superview] == grid,
           "the removed views stay subviews");
}

// X43 p10-out:8-9 and X46 p14-out:4-17: a removed line's views stay subviews in no cell, hidden ones still hidden. The
// counts are derived from 6 per placed cell.
static void testRemovedLines(void) {
    for (int column = 0; column < 2; column++) {
        NSView *v[4], *root;
        NSGridView *grid = x57Grid(v, &root);
        NSView *gone = column ? v[1] : v[2];

        if (column)
            [[grid columnAtIndex: 1] setHidden: YES];
        if (column)
            [grid removeColumnAtIndex: 1];
        else
            [grid removeRowAtIndex: 1];
        [root layoutSubtreeIfNeeded];
        expectCount(grid, 12, column ? "a hidden column removed" : "row 1 removed");
        expect(!names(grid, gone) && [gone superview] == grid && [grid cellForView: gone] == nil, "%s: its views stay, in no cell",
               column ? "the column" : "the row");
        expect([gone isHidden] == column, "%s: a removed view keeps its hidden state (p14)", column ? "the column" : "the row");
    }
}

// Derived from Auto Layout (no grid probe): a content view's new intrinsic size reaches the grid at the next layout;
// the grid view's own intrinsic size stays {-1, -1} (X57 O:71, 473, 555).
static void testIntrinsicSizeChange(void) {
    NSView *v[4], *root;
    NSGridView *grid = x57Grid(v, &root);

    ((SizedView *) v[2])->_size = NSMakeSize(120, 16);
    [v[2] invalidateIntrinsicContentSize];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 24, "after an intrinsic size change");
    expectFitting(grid, 142, 38, "120 + 6 + 16");
    NSSize intrinsic = [grid intrinsicContentSize];

    expect(intrinsic.width == NSViewNoIntrinsicMetric && intrinsic.height == NSViewNoIntrinsicMetric, "the grid view has no intrinsic size");
}

// X72 item 1 (3x3 grid, 54 constraints): v11's top placement, deactivated (the update makes a new one, 54) and
// activated again (55), is the app's; it outlives removeRowAtIndex:1 active and listed (37), and the layout solves it.
static void testReactivatedConstraintOfRemovedRow(void) {
    NSView *v[9], *root;
    NSGridView *grid = x72Grid(v, &root);
    NSLayoutConstraint *top = find(grid, @"GridView_top_placement", v[4]);
    BOOL raised = NO;

    expectCount(grid, 54, "X72 start");
    [top setActive: NO];
    expect(![top isActive] && ![[grid constraints] containsObject: top], "deactivated: unlisted");
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 54, "the update makes a new one");
    [top setActive: YES];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 55, "reactivated: listed beside it");
    [grid removeRowAtIndex: 1];
    @try {
        [root layoutSubtreeIfNeeded];
    } @catch (NSException *exception) {
        raised = YES;
        printf("raised: %s\n", [[exception reason] UTF8String]);
    }
    expect(top != nil && !raised, "the layout after the removal does not raise");
    expect([top isActive] && [[grid constraints] containsObject: top], "the reactivated constraint stays active and listed");
    expectCount(grid, 37, "two rows and the app's one");
    expect([v[4] superview] == grid, "v11 stays a subview");
    [top setActive: NO];
    [root layoutSubtreeIfNeeded];
    expectCount(grid, 36, "once it goes: two rows");
}

int main(void) {
    @autoreleasepool {
        testAppConstraint();
        testInsertedRow();
        testReplacedContent();
        testRemovedLines();
        testRemovedRowThenColumn();
        testReactivatedConstraintOfRemovedRow();
        testIntrinsicSizeChange();
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    fflush(stdout);
    return failures ? 1 : 0;
}
