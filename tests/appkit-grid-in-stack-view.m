/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An NSGridView arranged by an NSStackView under Auto Layout. The stack view is pinned top and leading in a
// never-shown window and laid out once with -layoutSubtreeIfNeeded; the grid view has no frame or intrinsic size of
// its own and is sized by its constraints. Pinned to black-box Mac probe X43 p09 (macOS 26.1); the section numbers
// are derived from p09 and the stack's spacing. Sizes are those of fixed-size stand-ins, so no font metrics matter.
// Build: clang -framework AppKit appkit-grid-in-stack-view.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_NEAR(a, b) do { double a_ = (a), b_ = (b); if (fabs(a_ - b_) > 0.01) { fprintf(stderr, "FAIL line %d: %s = %g, want %g\n", __LINE__, #a, a_, b_); failures++; } } while (0)

@interface FixedSizeView : NSView {
    NSSize _size;
}
- (instancetype) initWithSize: (NSSize) size;
@end
@implementation FixedSizeView
- (instancetype) initWithSize: (NSSize) size {
    if ((self = [super initWithFrame: NSMakeRect(0, 0, size.width, size.height)]))
        _size = size;
    return self;
}
- (NSSize) intrinsicContentSize {
    return _size;
}
@end

// Pins the view's top-leading corner in a never-shown window and lays it out once.
static NSView *host(NSView *view) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: YES] autorelease];
    NSView *root = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];

    [window setContentView: root];
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [root addSubview: view];
    [[[view topAnchor] constraintEqualToAnchor: [root topAnchor]] setActive: YES];
    [[[view leadingAnchor] constraintEqualToAnchor: [root leadingAnchor]] setActive: YES];
    [root layoutSubtreeIfNeeded];
    return root;
}

static FixedSizeView *fixed(CGFloat width, CGFloat height) {
    return [[[FixedSizeView alloc] initWithSize: NSMakeSize(width, height)] autorelease];
}

static void expectRect(NSRect rect, CGFloat x, CGFloat y, CGFloat width, CGFloat height, int line) {
    if (fabs(NSMinX(rect) - x) > .01 || fabs(NSMinY(rect) - y) > .01 || fabs(NSWidth(rect) - width) > .01 || fabs(NSHeight(rect) - height) > .01) {
        fprintf(stderr, "FAIL line %d: %s, want {{%g, %g}, {%g, %g}}\n", line, [NSStringFromRect(rect) UTF8String], x, y, width, height);
        failures++;
    }
}

#define EXPECT_RECT(r, x, y, w, h) expectRect((r), (x), (y), (w), (h), __LINE__)

// X43 p09-out:4-25: a 2x2 grid (40x20, 30x10 / 50x30, 20x20) in a vertical stack view that Auto Layout places, alone
// (mode 0), under a 44.5x16 header (1), with the grid hidden (2) and with row 0 hidden (3).
static void test_grid_in_a_stack_view_p09(void) {
    for (int mode = 0; mode < 4; mode++) {
        NSView *v[4] = { fixed(40, 20), fixed(30, 10), fixed(50, 30), fixed(20, 20) }, *header = fixed(44.5, 16);
        NSGridView *grid = [NSGridView gridViewWithViews: @[ @[ v[0], v[1] ], @[ v[2], v[3] ] ]];
        NSStackView *stack = [NSStackView stackViewWithViews: mode == 0 ? @[ grid ] : @[ header, grid ]];

        [stack setOrientation: NSUserInterfaceLayoutOrientationVertical];
        // macOS 26.1 detached the hidden grid with the default setting (p09-out:15); Darling's stack view keeps the
        // older default NO (NSStackView.m, -_setUpStackView), so the setting is made explicit.
        [stack setDetachesHiddenViews: YES];
        if (mode == 2)
            [grid setHidden: YES];
        if (mode == 3)
            [[grid rowAtIndex: 0] setHidden: YES];
        host(stack);
        // Divergence: macOS also clears it for the detached hidden grid (p09-out:15); Darling's stack view only for the
        // views it arranges (NSStackView.m, -_applyArrangementMode:).
        if (mode != 2)
            CHECK(![grid translatesAutoresizingMaskIntoConstraints]);
        if (mode == 0 || mode == 1) {
            EXPECT_RECT([stack frame], 0, mode ? 220 : 244, 86, mode ? 80 : 56);
            EXPECT_RECT([grid frame], 0, 0, 86, 56);
            EXPECT_RECT([v[0] frame], 0, 36, 40, 20), EXPECT_RECT([v[1] frame], 56, 46, 30, 10);
            EXPECT_RECT([v[2] frame], 0, 0, 50, 30), EXPECT_RECT([v[3] frame], 56, 10, 20, 20);
            if (mode)
                CHECK_NEAR(NSMinY([header frame]), 64);
        } else if (mode == 2) {
            EXPECT_RECT([stack frame], 0, 284, 44.5, 16);
            CHECK_NEAR(NSMinY([header frame]), 0);
        } else {
            EXPECT_RECT([stack frame], 0, 246, 76, 54);
            EXPECT_RECT([grid frame], 0, 0, 76, 30);
            EXPECT_RECT([v[2] frame], 0, 0, 50, 30), EXPECT_RECT([v[3] frame], 56, 10, 20, 20);
            CHECK_NEAR(NSMinY([header frame]), 38);
        }
    }
}

static const CGFloat headerHeight = 20, labelWidth = 60, controlWidth = 100, rowHeight = 22, rowSpacing = 6, sectionSpacing = 4;

static NSGridView *makeGrid(NSUInteger rows) {
    NSMutableArray *content = [NSMutableArray array];

    for (NSUInteger i = 0; i < rows; i++)
        [content addObject: [NSArray arrayWithObjects: [[[FixedSizeView alloc] initWithSize: NSMakeSize(labelWidth, 16)] autorelease],
                                                       [[[FixedSizeView alloc] initWithSize: NSMakeSize(controlWidth, rowHeight)] autorelease],
                                                       nil]];
    return [NSGridView gridViewWithViews: content];
}

static CGFloat gridHeight(NSUInteger rows) {
    return rows * rowHeight + (rows - 1) * rowSpacing;
}

// A section: a header and a body, one under the other.
static NSStackView *makeSection(NSView *header, NSView *body) {
    NSStackView *section = [NSStackView stackViewWithViews: [NSArray arrayWithObjects: header, body, nil]];

    [section setOrientation: NSUserInterfaceLayoutOrientationVertical];
    [section setAlignment: NSLayoutAttributeLeading];
    [section setSpacing: sectionSpacing];
    [section setDetachesHiddenViews: YES];
    return section;
}

// The distance of a view's top edge from the top of its (not flipped) superview.
static CGFloat fromTop(NSView *view) {
    return NSMaxY([[view superview] bounds]) - NSMaxY([view frame]);
}

static void test_grid_in_a_section_takes_its_rows(void) {
    NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
    NSGridView *grid = makeGrid(2);
    NSStackView *section = makeSection(header, grid);

    host(section);
    CHECK_NEAR([grid fittingSize].height, gridHeight(2));
    CHECK_NEAR([section fittingSize].height, headerHeight + sectionSpacing + gridHeight(2));
    CHECK_NEAR(NSHeight([grid frame]), gridHeight(2));
    CHECK_NEAR(fromTop(header), 0);
    CHECK_NEAR(fromTop(grid), headerHeight + sectionSpacing);
}

// Hiding the body collapses the section; showing it restores it.
static void test_hiding_the_body_collapses_the_section(void) {
    NSView *header = [[[FixedSizeView alloc] initWithSize: NSMakeSize(80, headerHeight)] autorelease];
    NSGridView *grid = makeGrid(3);
    NSStackView *section = makeSection(header, grid);
    NSView *root = host(section);

    [grid setHidden: YES];
    [root layoutSubtreeIfNeeded];
    CHECK([[section detachedViews] count] == 1);
    CHECK_NEAR(NSHeight([section frame]), headerHeight);
    CHECK_NEAR(fromTop(header), 0);

    [grid setHidden: NO];
    [root layoutSubtreeIfNeeded];
    CHECK([grid superview] == section);
    CHECK_NEAR(NSHeight([section frame]), headerHeight + sectionSpacing + gridHeight(3));
    CHECK_NEAR(fromTop(grid), headerHeight + sectionSpacing);
}

int main(void) {
    @autoreleasepool {
        test_grid_in_a_stack_view_p09();
        test_grid_in_a_section_takes_its_rows();
        test_hiding_the_body_collapses_the_section();
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures != 0);
    fflush(stdout);
    return failures != 0;
}
