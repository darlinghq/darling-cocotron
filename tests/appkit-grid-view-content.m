// NSGridView under Auto Layout as its content changes. Counts from black-box Mac probes X59 and X72, macOS 26.1.
// Public API only.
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
        testReactivatedConstraintOfRemovedRow();
    }
    printf("%s (%d failures)\nrc=%d\n", failures ? "FAIL" : "PASS", failures, failures ? 1 : 0);
    fflush(stdout);
    return failures ? 1 : 0;
}
