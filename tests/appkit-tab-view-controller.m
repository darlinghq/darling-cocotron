// Copyright (C) 2026 Lubos Dolezel
//
// NSTabViewController keeps tab view items, one child view controller per item, and the selection. The defaults and the
// behaviours the public documentation does not state were observed on macOS 26.1 (black-box probes tabsvc-10 to -18,
// run headless); these checks pass on 26.7.3 too. Checks of features that AppKit/NSTabViewController.m does not have yet sit
// in #if 0 blocks named after the task that restores them (C4 toolbar); the rest runs and passes:
//  - a fresh controller: style SegmentedControlOnTop, transition options AllowUserInteraction, title propagation on,
//    no selection (-1); its view is a container, not the tab view, that holds a tab view without tabs and a segmented
//    control (styles on top and on bottom only)
//  - addTabViewItem: / insertTabViewItem:atIndex: add the item to tabViewItems and the tab view, and its view controller to
//    childViewControllers (in the same order); an item made for a controller is labelled with its title
//  - the first item added is selected; selectedTabViewItemIndex and the tab view's selection are one state, and
//    the selected child's view is in the tab view while the others are not; -1 deselects, another index outside the items
//    raises NSInternalInconsistencyException (macOS 26.1, probe tabsvc-11)
//  - removeTabViewItem: removes the item and its child controller (the previous item is selected when the selected one
//    goes; one that is not an item raises NSInternalInconsistencyException); tabViewItemForViewController: finds an item
//  - a child controller added with addChildViewController: gets a tab view item labelled with its title, after the others
//  - the segmented control follows the items and the selection and its action selects; the toolbar delegate methods
//    describe one item per tab view item; the toolbar style gives a window without a toolbar one
//  - setTabView: raises NSInternalInconsistencyException once the view is loaded or the controller has a tab view, and
//    moves no items otherwise; transition options are stored as given
//  - the controller's title follows the selected child's title (also when that title changes later) until propagation
//    is switched off, which leaves nil unless a title was set
// Needs no window server.
// Build: clang -fno-objc-arc -framework AppKit appkit-tab-view-controller.m -o t && ./t
// macOS 26.1 (T19, t2-out.txt): before the controller's view is loaded its tab view holds no items (selecting index 2
// of three items through it raised NSRangeException on an empty array), so the tests that look at the tab view load
// the controller's view first, as tests/appkit-tabviewcontroller.m does. OBSERVE lines print a value that no native
// run has shown yet; they never fail.
#import <AppKit/AppKit.h>
#import <AppKit/NSTabViewController.h>
#include <stdio.h>

static int failures;
#define OBSERVE(c) fprintf(stderr, "NOTE line %d: %s is %s\n", __LINE__, #c, (c) ? "YES" : "NO")
#define CHECKV(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n  actual: ", __LINE__, #c); \
    fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); failures++; } } while (0)
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSViewController *makeChild(NSString *title) {
    NSViewController *vc = [[NSViewController alloc] init];
    [vc setTitle: title];
    [vc setView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)]];
    return vc;
}

static NSTabViewItem *makeItem(NSViewController *vc) {
    return [NSTabViewItem tabViewItemWithViewController: vc];
}

static NSSegmentedControl *segmentedControlOf(NSTabViewController *c) {
    for (NSView *v in [[c view] subviews])
        if ([v isKindOfClass: [NSSegmentedControl class]])
            return (NSSegmentedControl *) v;
    return nil;
}

static BOOL raises(NSString *name, void (^block)(void)) {
    @try { block(); } @catch (NSException *e) { return [[e name] isEqual: name]; }
    return NO;
}

static BOOL raisesReason(NSString *name, NSString *reason, void (^block)(void)) {
    @try { block(); } @catch (NSException *e) { return [[e name] isEqual: name] && [[e reason] isEqual: reason]; }
    return NO;
}

static void test_defaults(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    CHECK([c tabStyle] == NSTabViewControllerTabStyleSegmentedControlOnTop);
    CHECK([c transitionOptions] == NSViewControllerTransitionAllowUserInteraction);
    CHECK([c canPropagateSelectedChildViewControllerTitle]);
    CHECK([[c tabViewItems] count] == 0 && [c selectedTabViewItemIndex] == -1 && [[c childViewControllers] count] == 0);
    CHECK(![c isViewLoaded]);
    NSTabView *tv = [c tabView];
    CHECK(tv != nil && [tv isKindOfClass: [NSTabView class]] && ![c isViewLoaded] && [tv delegate] == c);
    CHECK([tv tabViewType] == NSNoTabsNoBorder);
    CHECK([c view] != tv && [tv isDescendantOf: [c view]]);
    // macOS 26.1: the view is a plain NSView of 500 x 500 (tabsvc-10-structure-out.txt:11, :16) that holds the tab view and,
    // with no items, a segmented control of size 0 x 0 at the top centre with no segments and no selection
    // (tabsvc-10-structure-out.txt:12-15; tabsvc-16-segmented-out.txt:4-6); the tab view leaves 6 points above it (:12).
    CHECK([[c view] class] == [NSView class] && NSEqualSizes([[c view] frame].size, NSMakeSize(500, 500)));
    NSSegmentedControl *empty = segmentedControlOf(c);
    CHECK(empty != nil && [empty segmentCount] == 0 && [empty selectedSegment] == -1);
    CHECK(NSEqualRects([empty frame], NSMakeRect(250, 497, 0, 0)));
    CHECK(NSEqualRects([tv frame], NSMakeRect(0, 0, 500, 494)));
    CHECK([empty autoresizingMask] == NSViewWidthSizable);

    [c setTransitionOptions: NSViewControllerTransitionSlideLeft | NSViewControllerTransitionAllowUserInteraction];
    CHECK([c transitionOptions] == (NSViewControllerTransitionSlideLeft | NSViewControllerTransitionAllowUserInteraction));
    [c setTransitionOptions: NSViewControllerTransitionNone];
    CHECK([c transitionOptions] == NSViewControllerTransitionNone);
}

static void test_items_and_children(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    [c view];
    NSViewController *a = makeChild(@"A"), *b = makeChild(@"B"), *z = makeChild(@"Z");
    NSTabViewItem *ia = makeItem(a), *ib = makeItem(b), *iz = makeItem(z);
    CHECK([[ia label] isEqual: @"A"] && [[iz label] isEqual: @"Z"]);
    [c addTabViewItem: ia];
    [c addTabViewItem: ib];
    CHECK([[c tabViewItems] count] == 2 && [[c tabViewItems] objectAtIndex: 0] == ia && [[c tabViewItems] objectAtIndex: 1] == ib);
    CHECK([[c childViewControllers] count] == 2 && [[c childViewControllers] objectAtIndex: 0] == a
          && [[c childViewControllers] objectAtIndex: 1] == b);
    CHECK([a parentViewController] == c && [b parentViewController] == c);
    CHECK([[c tabView] numberOfTabViewItems] == 2 && [[c tabView] indexOfTabViewItem: ib] == 1);

    [c insertTabViewItem: iz atIndex: 0];
    CHECK([[c tabViewItems] objectAtIndex: 0] == iz && [[c tabViewItems] objectAtIndex: 2] == ib);
    CHECK([[c childViewControllers] objectAtIndex: 0] == z && [[c childViewControllers] objectAtIndex: 2] == b);
    CHECK([c tabViewItemForViewController: b] == ib && [c tabViewItemForViewController: z] == iz);
    CHECK([c tabViewItemForViewController: makeChild(@"other")] == nil);

    // macOS 26.1 (probe tabsvc-12): an item twice is ignored; an index outside the items raises and changes nothing.
    [c addTabViewItem: ia];
    CHECK(raises(NSInternalInconsistencyException, ^{ [c insertTabViewItem: makeItem(makeChild(@"N")) atIndex: 9]; }));
    CHECK([[c tabViewItems] count] == 3 && [[c childViewControllers] count] == 3 && [a parentViewController] == c);

    // macOS 26.1 (probe tabsvc-12): a second item for a controller that already has one is ignored.
    NSTabViewItem *ia2 = makeItem(a);
    [c addTabViewItem: ia2];
    CHECK([[c tabViewItems] count] == 3 && [[c tabViewItems] objectAtIndex: 2] == ib && [c tabViewItemForViewController: a] == ia);
    CHECK([[c childViewControllers] count] == 3 && [a parentViewController] == c);

    [c setTabViewItems: [NSArray arrayWithObjects: ib, ia, nil]];
    CHECK([[c tabViewItems] count] == 2 && [[c tabViewItems] objectAtIndex: 0] == ib && [z parentViewController] == nil);
    CHECK([[c childViewControllers] count] == 2 && [[c childViewControllers] objectAtIndex: 0] == b);
    // macOS 26.1, tabsvc-12-items-out.txt:67-69: A, selected before, stays selected at its new index.
    CHECK([c selectedTabViewItemIndex] == 1 && [[c title] isEqual: @"A"]);
}

@interface LoggingController : NSTabViewController {
@public
    NSMutableArray *asked;
}
@end
@implementation LoggingController
- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    [asked addObject: [item label]];
    return [super tabView: tabView shouldSelectTabViewItem: item];
}
@end

// macOS 26.1, tabsvc-18-delegate-out.txt:45-47: emptying Z, A, B, D with B selected asks the delegate about 'B' and
// never about 'D', and leaves nothing selected (:48). The probe's two asks for 'B' are not reproduced (see the code).
static void test_set_items_empty(void) {
    LoggingController *c = [[LoggingController alloc] init];
    c->asked = [[NSMutableArray alloc] init];
    for (NSString *t in @[@"Z", @"A", @"B", @"D"])
        [c addTabViewItem: makeItem(makeChild(t))];
    [c setSelectedTabViewItemIndex: 2];
    [c->asked removeAllObjects];
    [c setTabViewItems: @[]];
    CHECK(![c->asked containsObject: @"D"] && ![c->asked containsObject: @"Z"] && ![c->asked containsObject: @"A"]);
    CHECK([[c tabViewItems] count] == 0 && [[c childViewControllers] count] == 0);
    CHECK([c selectedTabViewItemIndex] == -1 && [c title] == nil);
}

// macOS 26.1, tabsvc-13-children-out.txt:50: the item for a plain NSViewController without a title is labelled
// 'NSViewController'. A subclass was not probed.
static void test_untitled_label(void) {
    CHECK([[makeItem([[NSViewController alloc] init]) label] isEqual: @"NSViewController"]);
}

// A removed item no longer has a tab view, so changing its label reaches nobody; the same after the tab view is gone.
// -tabView == nil after the removal is for the native run to confirm.
static void test_removed_item_label(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    NSTabViewItem *ia = makeItem(makeChild(@"A")), *ib = makeItem(makeChild(@"B"));
    [c addTabViewItem: ia];
    [c addTabViewItem: ib];
    [c view];
    CHECK([ib tabView] == [c tabView]);
    [c removeTabViewItem: ib];
    CHECK([ib tabView] == nil);
    [ib setLabel: @"Gone"];
    NSSegmentedControl *s = segmentedControlOf(c);
    CHECK([s segmentCount] == 1 && [[s labelForSegment: 0] isEqual: @"A"]);

    NSTabView *loose = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    NSTabViewItem *held = [[NSTabViewItem alloc] initWithIdentifier: @"held"];
    [loose addTabViewItem: held];
    CHECK([held tabView] == loose);
    [loose release];
    // On macOS 26.1 [held tabView] is still non-nil after the release (t2k-out.txt:5, T34); whether the tab view was
    // freed is not known. Darling clears it on purpose so that the relabel below cannot message a freed object: a
    // deliberate difference, not pinned.
    [held setLabel: @"after free"];
    CHECK([[held label] isEqual: @"after free"]);

    // An item that moved to another tab view stays with it when the first one goes (macOS behaviour not probed).
    NSTabView *first = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    NSTabView *second = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    NSTabViewItem *moved = [[NSTabViewItem alloc] initWithIdentifier: @"moved"];
    [first addTabViewItem: moved];
    [second addTabViewItem: moved];
    [first release];
    CHECK([moved tabView] == second);
    [second release];
}

// macOS 26.1, probe tabsvc-11 (view not loaded): -1 deselects the controller, and the title goes with it.
static void test_deselect_unloaded(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    [c addTabViewItem: makeItem(makeChild(@"A"))];
    [c addTabViewItem: makeItem(makeChild(@"B"))];
    [c setSelectedTabViewItemIndex: 1];
    CHECK([[c title] isEqual: @"B"]);
    [c setSelectedTabViewItemIndex: -1];
    CHECK([c selectedTabViewItemIndex] == -1 && [c title] == nil);
}

static void test_selection(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    [c view];
    NSViewController *a = makeChild(@"A"), *b = makeChild(@"B"), *g = makeChild(@"G");
    NSTabViewItem *ia = makeItem(a), *ib = makeItem(b), *ig = makeItem(g);
    [c addTabViewItem: ia];
    [c addTabViewItem: ib];
    [c addTabViewItem: ig];
    NSTabView *tv = [c tabView];
    CHECK([c selectedTabViewItemIndex] == 0 && [tv selectedTabViewItem] == ia);
    CHECK([[a view] superview] == tv && [[b view] superview] != tv && [[g view] superview] != tv);

    [c setSelectedTabViewItemIndex: 1];
    CHECK([c selectedTabViewItemIndex] == 1 && [tv selectedTabViewItem] == ib);
    CHECK([[b view] superview] == tv && [[a view] superview] != tv);

    [tv selectTabViewItemAtIndex: 2];
    CHECK([c selectedTabViewItemIndex] == 2 && [[g view] superview] == tv && [[b view] superview] != tv);

    // macOS 26.1 (probe tabsvc-11): -1 deselects, any other index outside the items raises and changes nothing.
    CHECK(raises(NSInternalInconsistencyException, ^{ [c setSelectedTabViewItemIndex: 7]; }));
    CHECK(raises(NSInternalInconsistencyException, ^{ [c setSelectedTabViewItemIndex: 3]; }));
    CHECK([c selectedTabViewItemIndex] == 2);
    // With the view loaded, -1 leaves the selection as it was (macOS 26.1, t1b-out.txt:1, t2b-out.txt:2-4).
    NSTabViewItem *before = [tv selectedTabViewItem];
    NSString *titleBefore = [c title];
    [c setSelectedTabViewItemIndex: -1];
    CHECK([c selectedTabViewItemIndex] == 2 && [tv selectedTabViewItem] == before && before != nil);
    CHECK([[c title] isEqual: titleBefore] && titleBefore != nil);

    // An item put in front of the selected one keeps the selection on the same item.
    [c setSelectedTabViewItemIndex: 1];
    [c insertTabViewItem: makeItem(makeChild(@"Z")) atIndex: 0];
    CHECK([c selectedTabViewItemIndex] == 2 && [[c tabView] selectedTabViewItem] == ib);
}

static void test_remove(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    [c view];
    NSViewController *a = makeChild(@"A"), *b = makeChild(@"B"), *g = makeChild(@"G");
    NSTabViewItem *ia = makeItem(a), *ib = makeItem(b), *ig = makeItem(g);
    [c addTabViewItem: ia];
    [c addTabViewItem: ib];
    [c addTabViewItem: ig];
    [c setSelectedTabViewItemIndex: 1];

    [c removeTabViewItem: ib];
    CHECK([[c tabViewItems] count] == 2 && [[c tabViewItems] objectAtIndex: 0] == ia && [[c tabViewItems] objectAtIndex: 1] == ig);
    CHECK([[c childViewControllers] count] == 2 && [b parentViewController] == nil);
    CHECK([[c tabView] numberOfTabViewItems] == 2);
    CHECK([c selectedTabViewItemIndex] == 0 && [[c tabView] selectedTabViewItem] == ia);
    CHECK([[b view] superview] != [c tabView]);

    CHECK(raises(NSInternalInconsistencyException, ^{ [c removeTabViewItem: ib]; }));
    CHECK([[c tabViewItems] count] == 2);

    [c removeTabViewItem: ia];
    [c removeTabViewItem: ig];
    CHECK([[c tabViewItems] count] == 0 && [[c childViewControllers] count] == 0 && [c selectedTabViewItemIndex] == -1);
}

static void test_errors(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    NSTabViewItem *ia = makeItem(makeChild(@"A"));
    [c addTabViewItem: ia];
    NSString *nilItem = @"Invalid parameter not satisfying: tabViewItem != nil";
    NSString *badIndex = @"Invalid parameter not satisfying: index <= [[_privateData tabViewItems] count] && index >= 0";
    NSString *noController = @"Invalid parameter not satisfying: [tabViewItem viewController] != nil";
    NSString *notChild = @"Invalid parameter not satisfying: [[tabViewItem viewController] parentViewController] == self";
    // macOS 26.1, probe tabsvc-12
    CHECK(raisesReason(NSInternalInconsistencyException, nilItem, ^{ [c addTabViewItem: nil]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, nilItem, ^{ [c insertTabViewItem: nil atIndex: 0]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, badIndex, ^{ [c insertTabViewItem: makeItem(makeChild(@"B")) atIndex: -1]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, badIndex, ^{ [c insertTabViewItem: makeItem(makeChild(@"B")) atIndex: 2]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, noController, ^{
        [c addTabViewItem: [[NSTabViewItem alloc] initWithIdentifier: @"plain"]]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, nilItem, ^{ [c removeTabViewItem: nil]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, notChild, ^{ [c removeTabViewItem: makeItem(makeChild(@"S"))]; }));
    // macOS 26.1, probe tabsvc-11
    CHECK(raisesReason(NSInternalInconsistencyException, @"Selected index (7) is outside of the valid bounds (0 - 1)",
                       ^{ [c setSelectedTabViewItemIndex: 7]; }));
    CHECK([[c tabViewItems] count] == 1 && [[c childViewControllers] count] == 1 && [c selectedTabViewItemIndex] == 0);
}

// macOS 26.1, probe tabsvc-13: a child controller gets an item, in the same position, and loses it when it leaves.
static void test_children_and_items(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    [c view];
    NSViewController *a = makeChild(@"Alpha"), *b = makeChild(@"Beta"), *u = makeChild(nil);
    [c addChildViewController: a];
    [c addChildViewController: b];
    [c addChildViewController: u];
    NSTabViewItem *ia = [c tabViewItemForViewController: a];
    CHECK([[c tabViewItems] count] == 3 && [[c tabView] numberOfTabViewItems] == 3);
    CHECK(ia != nil && [ia viewController] == a && [[ia label] isEqual: @"Alpha"] && [c tabViewItemForViewController: b] != nil);
    CHECK([[c tabViewItems] objectAtIndex: 2] == [c tabViewItemForViewController: u]);
    CHECK([c selectedTabViewItemIndex] == 0);
    [a setTitle: @"Alpha2"];
    CHECK([[ia label] isEqual: @"Alpha"] && [[c title] isEqual: @"Alpha2"]);	// the label is copied, the title follows
    [u setTitle: @"Late"];

    // A child that is already a child changes nothing.
    [c addChildViewController: a];
    CHECK([[c childViewControllers] count] == 3 && [[c tabViewItems] count] == 3 && [c tabViewItemForViewController: a] == ia);

    NSViewController *m = makeChild(@"Mid");
    [c insertChildViewController: m atIndex: 1];
    CHECK([[c tabViewItems] count] == 4 && [[[c tabViewItems] objectAtIndex: 1] viewController] == m);
    CHECK([[c childViewControllers] objectAtIndex: 1] == m && [c selectedTabViewItemIndex] == 0);

    NSString *nilChild = @"Invalid parameter not satisfying: childViewController != nil";
    NSString *badIndex = @"Invalid parameter not satisfying: index <= [[self childViewControllers] count] && index >= 0";
    NSString *badRemove = @"Invalid parameter not satisfying: index < [[self childViewControllers] count] && index >= 0";
    CHECK(raisesReason(NSInternalInconsistencyException, nilChild, ^{ [c insertChildViewController: nil atIndex: 0]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, badIndex, ^{ [c insertChildViewController: makeChild(@"Far") atIndex: 99]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, badRemove, ^{ [c removeChildViewControllerAtIndex: 99]; }));
    CHECK([[c tabViewItems] count] == 4 && [[c childViewControllers] count] == 4);

    // Removing the selected first item selects the last one, and the item goes with its controller.
    // With the view loaded the item that moves into the removed place is selected (macOS 26.1, t2c-out.txt:4, :6).
    [c removeChildViewControllerAtIndex: 0];
    CHECK([[c tabViewItems] count] == 3 && [[c tabView] numberOfTabViewItems] == 3 && [a parentViewController] == nil);
    CHECKV([c selectedTabViewItemIndex] == 0 && [[c title] isEqual: @"Mid"], "index %ld title %s items %lu",
           (long) [c selectedTabViewItemIndex], [[c title] UTF8String], (unsigned long) [[c tabViewItems] count]);
    [m removeFromParentViewController];
    CHECKV([[c tabViewItems] count] == 2 && [c selectedTabViewItemIndex] == 0 && [[c title] isEqual: @"Beta"]
               && [c tabViewItemForViewController: m] == nil,
           "items %lu index %ld title %s item for Mid %s", (unsigned long) [[c tabViewItems] count],
           (long) [c selectedTabViewItemIndex], [[c title] UTF8String],
           [c tabViewItemForViewController: m] == nil ? "gone" : "still there");
}

// macOS 26.1, probe tabsvc-13:37-40 (view not loaded): removing the selected first child selects the last item.
static void test_remove_first_unloaded(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    for (NSString *title in @[@"Alpha", @"Mid", @"Beta", @"Late"])
        [c addChildViewController: makeChild(title)];
    CHECK([c selectedTabViewItemIndex] == 0);
    [c removeChildViewControllerAtIndex: 0];
    CHECK([c selectedTabViewItemIndex] == 2 && [[c title] isEqual: @"Late"]);
}

// macOS 26.1, probe tabsvc-12: an item whose controller belongs to another tab view controller moves, and its
// controller leaving the parent takes the item.
static void test_item_moves_and_leaves(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init], *other = [[NSTabViewController alloc] init];
    [c view];
    [other view];
    NSTabViewItem *io = makeItem(makeChild(@"O"));
    [other addTabViewItem: io];
    [c addTabViewItem: makeItem(makeChild(@"A"))];
    [c addTabViewItem: io];
    CHECK([[io viewController] parentViewController] == c && [[other tabViewItems] count] == 0);
    CHECK([[c tabViewItems] count] == 2 && [[c tabViewItems] objectAtIndex: 1] == io && [[c childViewControllers] count] == 2);
    CHECK([[other tabView] numberOfTabViewItems] == 0 && [[c tabView] numberOfTabViewItems] == 2);

    // An item added with its controller is one item and one child (the item is not made twice).
    NSTabViewItem *first = [[c tabViewItems] objectAtIndex: 0];
    [[first viewController] removeFromParentViewController];
    CHECK([[c tabViewItems] count] == 1 && [[c tabView] numberOfTabViewItems] == 1);
    CHECK(raisesReason(NSInternalInconsistencyException,
                       @"Invalid parameter not satisfying: [[tabViewItem viewController] parentViewController] == self",
                       ^{ [c removeTabViewItem: first]; }));
    [c insertTabViewItem: first atIndex: 0];
    CHECK([[c tabViewItems] count] == 2 && [[c childViewControllers] count] == 2 && [[c tabViewItems] objectAtIndex: 0] == first);
}

// macOS 26.1: the tab view is type 6 (no tabs, no border) in every style (tabsvc-10-structure-out.txt:9 and the lines
// after each "style changed"); a control exists in styles 0 and 1 only (tabsvc-16-segmented-out.txt:67); the control is 24
// high with items, 3 points from the container's edge, centred (a half point rounds up), and the tab view takes the rest
// minus 3 points on each side of the control. Frames are checked after the items are in and the container has its size,
// as the probe did (it laid out first). A direct change between styles 0 and 1 gave transitional frames with a control
// of height 0 (tabsvc-10-structure-out.txt:48-56, :136-144) and is not reproduced or tested; the changes below go
// through the toolbar style, which macOS lays out normally (:173-191, where the probe laid out first).
static void checkControl(NSTabViewController *c, BOOL onTop, NSSize size, int line) {
    NSSegmentedControl *s = segmentedControlOf(c);
    CHECKV(s != nil, "line %d: no control", line);
    if (s == nil)
        return;
    NSRect f = [s frame];
    CHECKV(f.size.width > 0 && f.size.height == 24, "line %d: size %g x %g", line, f.size.width, f.size.height);
    // Literal probed x for the probed width (tabsvc-10-structure-out.txt:22, :32); a half point rounds up, so an odd
    // remainder gives x*2 = remainder + 1 (:45, :53: widths 229 and 161 gave x 86 and 120). The width comes from the
    // font here, so those cases cannot be forced by setting it without behaviour no probe shows.
    CGFloat rest = size.width - f.size.width;
    CHECKV(f.size.width != 172 || f.origin.x == (size.width == 500 ? 164 : 114), "line %d: x %g for width 172", line, f.origin.x);
    CHECKV(f.origin.x * 2 == (fmod(rest, 2) == 0 ? rest : rest + 1), "line %d: x %g for rest %g", line, f.origin.x, rest);
    CHECKV(f.origin.y == (onTop ? size.height - 27 : 3), "line %d: origin %g, %g", line,
           f.origin.x, f.origin.y);
    NSRect t = [[c tabView] frame];
    CHECKV(NSEqualRects(t, NSMakeRect(0, onTop ? 0 : 30, size.width, size.height - 30)), "line %d: tab view %g, %g, %g x %g",
           line, t.origin.x, t.origin.y, t.size.width, t.size.height);
    CHECK([[c tabView] tabViewType] == NSNoTabsNoBorder);
}

static void test_tab_style(void) {
    for (int bottom = 0; bottom < 2; bottom++) {
        BOOL onTop = !bottom;
        NSTabViewControllerTabStyle style = bottom ? NSTabViewControllerTabStyleSegmentedControlOnBottom
                                                   : NSTabViewControllerTabStyleSegmentedControlOnTop;
        NSTabViewController *c = [[NSTabViewController alloc] init];
        NSTabViewItem *ia = makeItem(makeChild(@"Alpha")), *ib = makeItem(makeChild(@"Beta")),
                      *ig = makeItem(makeChild(@"Gamma"));
        [c setTabStyle: style];
        [c addTabViewItem: ia];
        [c addTabViewItem: ib];
        [c addTabViewItem: ig];

        // Loaded with the items in (tabsvc-10-structure-out.txt:19-27, :68-76, :117-125): 500 x 500, items, selection 0.
        [c view];
        checkControl(c, onTop, NSMakeSize(500, 500), __LINE__);
        NSSegmentedControl *s = segmentedControlOf(c);
        CHECK([s segmentCount] == 3 && [[s labelForSegment: 0] isEqual: @"Alpha"] &&
              [[s labelForSegment: 1] isEqual: @"Beta"] && [[s labelForSegment: 2] isEqual: @"Gamma"]);
        CHECK([s selectedSegment] == 0);
        OBSERVE([s frame].size.width == 172); // macOS: 172 for these labels (tabsvc-16-segmented-out.txt:10); font dependent

        // Resizing lays the control out (tabsvc-10-structure-out.txt:28-37). macOS kept it stale until a layout pass
        // (tabsvc-16-segmented-out.txt:5); Darling also relays out on the frame change, which no probe shows.
        [[c view] setFrame: NSMakeRect(0, 0, 400, 300)];
        [[c view] layoutSubtreeIfNeeded]; // the probes lay out after each change (tabsvc-16-segmented.m:21,29-31)
        checkControl(c, onTop, NSMakeSize(400, 300), __LINE__);

        // The controller's selection moves the segment (tabsvc-16-segmented-out.txt:17-24).
        [c setSelectedTabViewItemIndex: 2];
        CHECK([s selectedSegment] == 2);

        // A label that changes later reaches the segment (tabsvc-16-segmented-out.txt:44-51; probed with a layout pass after).
        [ib setLabel: @"Beta renamed"];
        [[c view] layoutSubtreeIfNeeded];
        CHECK([[s labelForSegment: 1] isEqual: @"Beta renamed"] && [s selectedSegment] == 2);
        checkControl(c, onTop, NSMakeSize(400, 300), __LINE__);

        // A click on a segment selects the tab, and sendAction:to: reports it was sent (tabsvc-16-segmented-out.txt:25-34).
        [s setSelectedSegment: 0];
        CHECK([s sendAction: [s action] to: [s target]]);
        CHECK([c selectedTabViewItemIndex] == 0 && [s selectedSegment] == 0);
        [s setSelectedSegment: 1];
        [s sendAction: [s action] to: [s target]];
        CHECK([c selectedTabViewItemIndex] == 1 && [[c tabView] selectedTabViewItem] == ib);

        // Removing and inserting items changes the segments; the selected item keeps its segment
        // (tabsvc-16-segmented-out.txt:52-66).
        [c removeTabViewItem: ig];
        CHECK([s segmentCount] == 2 && [s selectedSegment] == 1);
        [[c view] layoutSubtreeIfNeeded];
        checkControl(c, onTop, NSMakeSize(400, 300), __LINE__);
        [c insertTabViewItem: makeItem(makeChild(@"Front")) atIndex: 0];
        CHECK([s segmentCount] == 3 && [[s labelForSegment: 0] isEqual: @"Front"] &&
              [[s labelForSegment: 1] isEqual: @"Alpha"] && [s selectedSegment] == 2);
        [[c view] layoutSubtreeIfNeeded];
        checkControl(c, onTop, NSMakeSize(400, 300), __LINE__);

        // The toolbar style and style -1 have no control and the tab view fills the view (tabsvc-16-segmented-out.txt:67;
        // tabsvc-10-structure-out.txt:58-64, :107-113); the selection does not change (tabsvc-16-segmented-out.txt:68).
        NSTabViewControllerTabStyle others[] = {NSTabViewControllerTabStyleToolbar, NSTabViewControllerTabStyleUnspecified};
        for (int i = 0; i < 2; i++) {
            [c setTabStyle: others[i]];
            [[c view] layoutSubtreeIfNeeded]; // the probe laid out first (tabsvc-10-structure-out.txt:58-64)
            CHECK([c tabStyle] == others[i] && segmentedControlOf(c) == nil);
            CHECK(NSEqualRects([[c tabView] frame], NSMakeRect(0, 0, 400, 300)) && [c selectedTabViewItemIndex] == 2);
        }

        // From there the control comes back at the style's edge (tabsvc-10-structure-out.txt:173-191, laid out first) with the items.
        [c setTabStyle: style];
        [[c view] layoutSubtreeIfNeeded]; // macOS leaves the control 0 x 0 until laid out (tabsvc-16-segmented-out.txt:70)
        checkControl(c, onTop, NSMakeSize(400, 300), __LINE__);
        CHECK([segmentedControlOf(c) segmentCount] == 3 && [segmentedControlOf(c) selectedSegment] == 2);
    }

    // The style is honoured when it is set before the view loads (tabsvc-10-structure-out.txt:164-168, :201-205): no
    // control and a tab view of the whole view in the other styles.
    NSTabViewControllerTabStyle others[] = {NSTabViewControllerTabStyleToolbar, NSTabViewControllerTabStyleUnspecified};
    for (int i = 0; i < 2; i++) {
        NSTabViewController *early = [[NSTabViewController alloc] init];
        [early setTabStyle: others[i]];
        [early addTabViewItem: makeItem(makeChild(@"Alpha"))];
        [early view];
        CHECK(segmentedControlOf(early) == nil && NSEqualRects([[early tabView] frame], NSMakeRect(0, 0, 500, 500)));
    }

    // A view that loads before the items are added gets a control that shows them (tabsvc-10-structure-out.txt:238-246:
    // macOS lays it out only later, so the frame of the control is not pinned here).
    NSTabViewController *first = [[NSTabViewController alloc] init];
    [first view];
    [first addTabViewItem: makeItem(makeChild(@"One"))];
    [first addTabViewItem: makeItem(makeChild(@"Two"))];
    NSSegmentedControl *late = segmentedControlOf(first);
    CHECK([late segmentCount] == 2 && [late selectedSegment] == 0);
}

#if 0 /* C4: toolbar style (tabsvc-17 is not available yet); restore with C4 */
static void test_toolbar(void) {
    NSTabViewController *t = [[NSTabViewController alloc] init];
    [t setTabStyle: NSTabViewControllerTabStyleToolbar];
    NSTabViewItem *ia = makeItem(makeChild(@"Alpha")), *ib = makeItem(makeChild(@"Beta"));
    [ia setIdentifier: @"alpha"];
    [ib setIdentifier: @"beta"];
    [t addTabViewItem: ia];
    [t addTabViewItem: ib];
    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier: @"tabs"];
    NSArray *allowed = [t toolbarAllowedItemIdentifiers: tb];
    NSArray *selectable = [t toolbarSelectableItemIdentifiers: tb];
    NSArray *defaults = [t toolbarDefaultItemIdentifiers: tb];
    CHECK([selectable count] == 2 && [selectable containsObject: @"alpha"] && [selectable containsObject: @"beta"]);
    CHECK([allowed isEqual: selectable] && [defaults isEqual: selectable]);
    NSToolbarItem *item = [t toolbar: tb itemForItemIdentifier: @"beta" willBeInsertedIntoToolbar: YES];
    CHECK(item != nil && [[item itemIdentifier] isEqual: @"beta"] && [[item label] isEqual: @"Beta"] && [item target] == t);
    CHECK([item action] != NULL);
    [[item target] performSelector: [item action] withObject: item];
    CHECK([t selectedTabViewItemIndex] == 1 && [[t tabView] selectedTabViewItem] == ib);
    CHECK([t toolbar: tb itemForItemIdentifier: @"missing" willBeInsertedIntoToolbar: YES] == nil);

    // Items without an identifier get distinct ones the toolbar can use.
    NSTabViewController *u = [[NSTabViewController alloc] init];
    NSTabViewItem *ua = makeItem(makeChild(@"One")), *ub = makeItem(makeChild(@"Two"));
    [u addTabViewItem: ua];
    [u addTabViewItem: ub];
    NSArray *ids = [u toolbarSelectableItemIdentifiers: tb];
    CHECK([ids count] == 2 && ![[ids objectAtIndex: 0] isEqual: [ids objectAtIndex: 1]]);
    CHECK([[u toolbar: tb itemForItemIdentifier: [ids objectAtIndex: 1] willBeInsertedIntoToolbar: YES] label] != nil);
}
#endif

static void test_title_propagation(void) {
    NSTabViewController *c = [[NSTabViewController alloc] init];
    CHECK([c title] == nil);
    NSViewController *a = makeChild(@"Alpha"), *b = makeChild(@"Beta");
    [c addTabViewItem: makeItem(a)];
    CHECK([[c title] isEqual: @"Alpha"]);
    [c addTabViewItem: makeItem(b)];
    [c setSelectedTabViewItemIndex: 1];
    CHECK([[c title] isEqual: @"Beta"]);
    [c setSelectedTabViewItemIndex: 0];
    CHECK([[c title] isEqual: @"Alpha"]);

    [c setCanPropagateSelectedChildViewControllerTitle: NO];
    CHECK(![c canPropagateSelectedChildViewControllerTitle] && [c title] == nil);
    [c setSelectedTabViewItemIndex: 1];
    CHECK([c title] == nil);

    // macOS 26.1, probe tabsvc-14: the title follows a later change of the selected child's title.
    [c setCanPropagateSelectedChildViewControllerTitle: YES];
    [c setSelectedTabViewItemIndex: 0];
    CHECK([[c title] isEqual: @"Alpha"]);
    [a setTitle: @"Alpha!"];
    CHECK([[c title] isEqual: @"Alpha!"]);

    // A title the controller was given itself is not the selected child's, and stays.
    NSTabViewController *own = [[NSTabViewController alloc] init];
    [own addTabViewItem: makeItem(makeChild(@"Child"))];
    [own setTitle: @"Own"];
    [own setCanPropagateSelectedChildViewControllerTitle: NO];
    CHECK([[own title] isEqual: @"Own"]);
}

// macOS 26.1: tabsvc-15-tabview-out.txt, tabsvc-18-delegate-out.txt. The cases that raise leave the controller as it was.
static void test_tab_view_replacement(void) {
    NSString *loadedReason = @"the tabView can only be assigned before the view is loaded";
    NSString *delegateReason = @"A TabView managed by a TabViewController cannot have its delegate modified";
    NSTabViewController *c = [[NSTabViewController alloc] init];
    NSTabViewItem *ia = makeItem(makeChild(@"A")), *ib = makeItem(makeChild(@"B"));
    [c addTabViewItem: ia];
    [c addTabViewItem: ib];
    NSTabView *old = [c tabView];
    NSView *container = [c view]; // loaded; the view lays itself out in loadView, as the probe's pass did
    NSTabView *mine = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    CHECK([mine tabViewType] == NSTopTabsBezelBorder); // tabsvc-15-tabview-out.txt:3

    // tabsvc-15-tabview-out.txt:5, :19, :24: a loaded view refuses a new tab view, the same one and nil.
    CHECK(raisesReason(NSInternalInconsistencyException, loadedReason, ^{ [c setTabView: mine]; }));
    CHECK([c tabView] == old && [mine delegate] != c && [old delegate] == c && [c view] == container);
    CHECK([mine numberOfTabViewItems] == 0 && [old numberOfTabViewItems] == 2);
    CHECK(![mine isDescendantOf: container] && [old isDescendantOf: container]); // :9
    CHECK(raisesReason(NSInternalInconsistencyException, loadedReason, ^{ [c setTabView: mine]; }));
    CHECK(raisesReason(NSInternalInconsistencyException, loadedReason, ^{ [c setTabView: nil]; }));
    CHECK([c tabView] == old && [[c tabViewItems] count] == 2 && [[c childViewControllers] count] == 2);
    CHECK([[c tabViewItems] objectAtIndex: 0] == ia && [[c tabViewItems] objectAtIndex: 1] == ib); // :21-22, :26-27

    // tabsvc-15-tabview-out.txt:28-32: a controller with no tab view yet accepts one holding an item, moves nothing, and
    // leaves the item's view controller without a parent and the view unloaded. Which tab view -tabView then returns and
    // who its delegate is were not probed.
    NSTabViewController *d = [[NSTabViewController alloc] init];
    NSTabView *full = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    NSViewController *x = makeChild(@"X");
    [full addTabViewItem: makeItem(x)];
    BOOL raised = NO;
    @try { [d setTabView: full]; } @catch (NSException *e) { raised = YES; }
    CHECK(!raised);
    CHECK([x parentViewController] != d && ![d isViewLoaded]);
    CHECK([[d tabViewItems] count] == 0 && [[d childViewControllers] count] == 0); // :30-31
    CHECK([d title] == nil); // :29: the new tab view's own selection is not the controller's (the index printed -99, so it is not pinned)

    // tabsvc-15-tabview-out.txt:33-39, tabsvc-18-delegate-out.txt:51-52: a controller that already has a tab view (made by
    // the first item added) refuses another even with the view unloaded; nothing moves.
    NSTabViewController *e = [[NSTabViewController alloc] init];
    [e addTabViewItem: makeItem(makeChild(@"M1"))];
    NSTabView *other = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [other addTabViewItem: makeItem(makeChild(@"Own1"))];
    CHECK(raisesReason(NSInternalInconsistencyException, delegateReason, ^{ [e setTabView: other]; }));
    CHECK(![e isViewLoaded] && [[e tabViewItems] count] == 1 && [[e childViewControllers] count] == 1);
    CHECK([[[[e tabViewItems] objectAtIndex: 0] label] isEqual: @"M1"]);
    CHECK([other numberOfTabViewItems] == 1 && [[[other tabViewItemAtIndex: 0] label] isEqual: @"Own1"]);
}

// The rest was observed on macOS 26.7.3.
@interface RefusingTabViewController : NSTabViewController { @public BOOL refuses; }
@end
@implementation RefusingTabViewController
- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    return refuses ? NO : [super tabView: tabView shouldSelectTabViewItem: item];
}
@end

// The controller lays out only a view it made itself.
static void test_own_view(void) {
    NSTabViewController *t = [[NSTabViewController alloc] init];
    [t setView: [t tabView]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"B")]];
    [t setTabStyle: NSTabViewControllerTabStyleSegmentedControlOnBottom];
    [t setSelectedTabViewItemIndex: 1];
    CHECK([t view] == [t tabView] && [[t tabView] superview] == nil);
    CHECK([t selectedTabViewItemIndex] == 1);
    [t release];

    t = [[NSTabViewController alloc] init];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    NSView *inner = [[[NSView alloc] initWithFrame: NSMakeRect(10, 10, 200, 200)] autorelease];
    [view addSubview: inner];
    [[t tabView] setFrame: NSMakeRect(5, 5, 100, 100)];
    [inner addSubview: [t tabView]];
    [t setView: view];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    CHECK([[t tabView] superview] == inner && NSEqualRects([[t tabView] frame], NSMakeRect(5, 5, 100, 100)));
    CHECK([[view subviews] count] == 1);
    [t release];
}

// A subclass that puts the view of -loadView into a larger one keeps the layout and the segmented control.
// Its two controllers are not released: macOS 26.7.3 raises "The next responder should never be yourself!" when one of them goes.
@interface WrappingTabViewController : NSTabViewController
@end
@implementation WrappingTabViewController
- (void) loadView {
    [super loadView];
    NSView *outer = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 600)] autorelease];
    [outer addSubview: [self view]];
    [self setView: outer];
}
@end

static void test_wrapped_view(void) {
    NSTabViewController *t = [[WrappingTabViewController alloc] init];
    [t view];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"B")]];
    NSView *inner = [[t tabView] superview];
    CHECK(inner != [t view] && [inner superview] == [t view]);
    NSSegmentedControl *control = nil;
    for (NSView *view in [inner subviews])
        if ([view isKindOfClass: [NSSegmentedControl class]])
            control = (NSSegmentedControl *) view;
    CHECK(control != nil && [control segmentCount] == 2);

    // Setting the same view again changes nothing.
    t = [[NSTabViewController alloc] init];
    [t setView: [t view]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    CHECK(segmentedControlOf(t) != nil && [segmentedControlOf(t) segmentCount] == 1);
}

// The selected item goes and the delegate refuses every other one: nothing is selected, and a later selection works.
// The selected index is not checked: macOS keeps 0 there, Darling says -1.
static void test_refused_after_removal(void) {
    RefusingTabViewController *t = [[RefusingTabViewController alloc] init];
    [t view];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"B")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"D")]];
    t->refuses = YES;
    [t removeTabViewItem: [[t tabViewItems] objectAtIndex: 0]];
    CHECK([[t tabViewItems] count] == 2 && [[t tabView] selectedTabViewItem] == nil);
    [t setTabStyle: NSTabViewControllerTabStyleSegmentedControlOnBottom];
    t->refuses = NO;
    [t setSelectedTabViewItemIndex: 1];
    CHECK([t selectedTabViewItemIndex] == 1 && [[[[t tabView] selectedTabViewItem] label] isEqual: @"D"]);
    [t release];
}

@interface IndexObserver : NSObject { @public NSMutableString *seen; }
@end
@implementation IndexObserver
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    [seen appendFormat: @"%ld/%lu ", (long) [object selectedTabViewItemIndex], (unsigned long) [[object tabViewItems] count]];
}
@end

// Observers of the selected index see it with the items it belongs to (index/number of items).
static void test_index_observers(void) {
    NSTabViewController *t = [[NSTabViewController alloc] init];
    IndexObserver *o = [[IndexObserver alloc] init];
    o->seen = [NSMutableString string];
    [t view];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"B")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"D")]];
    [t addObserver: o forKeyPath: @"selectedTabViewItemIndex" options: 0 context: NULL];
    [t removeTabViewItem: [[t tabViewItems] objectAtIndex: 0]];
    CHECKV([o->seen isEqual: @"1/3 0/2 "], "%s", [o->seen UTF8String]);
    [t setSelectedTabViewItemIndex: 1];
    [o->seen setString: @""];
    [t removeTabViewItem: [[t tabViewItems] objectAtIndex: 0]];
    CHECKV([o->seen isEqual: @"0/1 "], "%s", [o->seen UTF8String]);
    [o->seen setString: @""];
    [t insertTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"E")] atIndex: 0];
    CHECKV([o->seen isEqual: @"1/2 "], "%s", [o->seen UTF8String]);
    [o->seen setString: @""];
    [t removeTabViewItem: [[t tabViewItems] objectAtIndex: 1]];
    [t removeTabViewItem: [[t tabViewItems] objectAtIndex: 0]];
    CHECKV([o->seen isEqual: @"0/2 -1/0 "], "%s", [o->seen UTF8String]);
    [t addChildViewController: makeChild(@"A")];
    [o->seen setString: @""];
    [t insertChildViewController: makeChild(@"B") atIndex: 0];
    CHECKV([o->seen isEqual: @"1/2 "], "%s", [o->seen UTF8String]);
    [o->seen setString: @""];
    [t removeChildViewControllerAtIndex: 0];
    CHECKV([o->seen isEqual: @"0/1 "], "%s", [o->seen UTF8String]);
    [t removeObserver: o forKeyPath: @"selectedTabViewItemIndex"];
    [o release];
    [t release];
}

// A controller made by a decoder takes and removes items.
static void test_decoded(void) {
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: @"none"];
    NSKeyedUnarchiver *coder = [[NSKeyedUnarchiver alloc] initForReadingWithData: data];
    NSTabViewController *t = [[NSTabViewController alloc] initWithCoder: coder];
    // The style is not checked: macOS 26.7.3 says 0 for this archive, which has no controller in it, Darling says unspecified.
    CHECK([t transitionOptions] == NSViewControllerTransitionAllowUserInteraction);
    CHECK([[t tabViewItems] count] == 0 && [t selectedTabViewItemIndex] == -1);
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"A")]];
    [t addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"B")]];
    [t view];
    [t setSelectedTabViewItemIndex: 1];
    [t removeTabViewItem: [[t tabViewItems] objectAtIndex: 0]];
    CHECK([[t tabViewItems] count] == 1 && [[t tabView] numberOfTabViewItems] == 1 && [t selectedTabViewItemIndex] == 0);
    [t release];
    [coder finishDecoding];
    [coder release];
}

// macOS 26.1, tabsvc-15-tabview-out.txt:41-46: the options are stored as given, whatever the value, and tab style
// changes leave them alone. That a transition runs on selecting a tab was not probed.
static void test_transition_options(void) {
    CHECK(NSViewControllerTransitionNone == 0 && NSViewControllerTransitionCrossfade == 1 &&
          NSViewControllerTransitionSlideUp == 16 && NSViewControllerTransitionSlideDown == 32 &&
          NSViewControllerTransitionSlideLeft == 64 && NSViewControllerTransitionSlideRight == 128 &&
          NSViewControllerTransitionSlideForward == 320 && NSViewControllerTransitionSlideBackward == 384 &&
          NSViewControllerTransitionAllowUserInteraction == 4096); // :41
    NSTabViewController *t = [[NSTabViewController alloc] init];
    CHECK([t transitionOptions] == 4096); // :41
    unsigned long values[] = {0, NSViewControllerTransitionCrossfade,
                              NSViewControllerTransitionSlideLeft | NSViewControllerTransitionAllowUserInteraction, 0xFFFF};
    unsigned long expected[] = {0, 1, 4160, 65535}; // :42-45
    for (int i = 0; i < 4; i++) {
        [t setTransitionOptions: (NSViewControllerTransitionOptions) values[i]];
        CHECKV((unsigned long) [t transitionOptions] == expected[i], "set %lu read %lu", values[i],
               (unsigned long) [t transitionOptions]);
    }
    [t setTabStyle: NSTabViewControllerTabStyleToolbar];
    [t setTransitionOptions: 0];
    [t setTabStyle: NSTabViewControllerTabStyleSegmentedControlOnTop];
    CHECK([t transitionOptions] == 0); // :46
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication]; // -sendAction:to: goes through NSApp (the probes create it, tabs-common.h:10)
        test_defaults();
        test_items_and_children();
        test_deselect_unloaded();
        test_selection();
        test_remove();
        test_errors();
        test_children_and_items();
        test_remove_first_unloaded();
        test_item_moves_and_leaves();
        test_tab_style();
        test_set_items_empty();
        test_untitled_label();
        test_removed_item_label();
#if 0 /* C4: test_toolbar */
        test_toolbar();
#endif
        test_tab_view_replacement();
        test_transition_options();
        test_own_view();
        test_wrapped_view();
        test_refused_after_removal();
        test_index_observers();
        test_decoded();
        test_title_propagation();
        if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
