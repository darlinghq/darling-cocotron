// Copyright (C) 2026 Darling Developers
//
// The accessory views of an NSSplitViewItem (macOS 26). The first part expects only what follows from the values recorded
// on macOS 26.7.3 (https://github.com/cristim/darling/actions/runs/51998759136) and should pass there too.
// The second part is Darling's own: guesses, and the item's view being made smaller where macOS gives it safe area insets.
// It runs only in Darling.
// Build: clang -fobjc-arc -fobjc-exceptions -framework AppKit appkit-splitviewitem-accessories.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// An item in a split view controller, in a window with a content size of 400 x 400.
// the 32-bit runtime needs the instance variables declared
@interface Fixture : NSObject {
    NSWindow *_window;
    NSSplitViewController *_split;
    NSViewController *_pane;
    NSSplitViewItem *_item;
}
@property NSWindow *window;
@property NSSplitViewController *split;
@property NSViewController *pane;
@property NSSplitViewItem *item;
- (void) settle;
- (BOOL) view: (NSView *) view isAt: (CGFloat) y height: (CGFloat) height; // in the split view controller's view
- (BOOL) usableAt: (CGFloat) y height: (CGFloat) height; // the safe area of the item's view, there too
@end

@implementation Fixture
@synthesize window = _window, split = _split, pane = _pane, item = _item;
- (instancetype) init {
    self = [super init];
    _pane = [[NSViewController alloc] init];
    _pane.view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)];
    _item = [NSSplitViewItem splitViewItemWithViewController: _pane];
    _split = [[NSSplitViewController alloc] init];
    [_split addSplitViewItem: _item];
    _window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 400) styleMask: NSWindowStyleMaskTitled
                                            backing: NSBackingStoreBuffered defer: NO];
    _window.releasedWhenClosed = NO;
    _window.contentViewController = _split;
    [_window setContentSize: NSMakeSize(400, 400)];
    [_window orderFront: nil];
    [self settle];
    return self;
}
- (void) settle {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    [_window.contentView layoutSubtreeIfNeeded];
}
- (BOOL) view: (NSView *) view isAt: (CGFloat) y height: (CGFloat) height {
    NSRect frame = [view convertRect: view.bounds toView: _split.view];
    return view.window == _window && NSMinY(frame) == y && NSHeight(frame) == height;
}
- (BOOL) usableAt: (CGFloat) y height: (CGFloat) height {
    NSRect frame = [_pane.view convertRect: _pane.view.safeAreaRect toView: _split.view];
    return NSMinY(frame) == y && NSHeight(frame) == height;
}
@end

// A bar with a view that has only a frame.
static NSSplitViewItemAccessoryViewController *frameBar(CGFloat height) {
    NSSplitViewItemAccessoryViewController *bar = [[NSSplitViewItemAccessoryViewController alloc] init];
    bar.view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, height)];
    return bar;
}

// Fills the view with a child of a constrained height and returns that constraint.
static NSLayoutConstraint *fill(NSView *view, CGFloat height) {
    NSView *child = [[NSView alloc] initWithFrame: NSZeroRect];
    child.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview: child];
    NSLayoutConstraint *constraint = [child.heightAnchor constraintEqualToConstant: height];
    [NSLayoutConstraint activateConstraints: @[
        constraint,
        [child.leadingAnchor constraintEqualToAnchor: view.leadingAnchor],
        [child.trailingAnchor constraintEqualToAnchor: view.trailingAnchor],
        [child.topAnchor constraintEqualToAnchor: view.topAnchor],
        [child.bottomAnchor constraintEqualToAnchor: view.bottomAnchor]]];
    return constraint;
}

static BOOL raises(NSString *name, void (^block)(void)) {
    @try {
        block();
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: name];
    }
    return NO;
}

static void recorded(void) {
    // The height comes from constraints, whether or not the view translates its autoresizing mask.
    for (int translates = 0; translates < 2; translates++) {
        Fixture *f = [[Fixture alloc] init];
        NSSplitViewItemAccessoryViewController *bar = frameBar(0);
        bar.view.translatesAutoresizingMaskIntoConstraints = translates;
        fill(bar.view, 40);
        [f.item addTopAlignedAccessoryViewController: bar];
        [f settle];
        CHECK([f view: bar.view isAt: 351 height: 40]);
    }

    Fixture *f = [[Fixture alloc] init];
    NSSplitViewItemAccessoryViewController *bar = frameBar(30);
    [f.item addTopAlignedAccessoryViewController: bar];
    [f settle];
    CHECK([f view: bar.view isAt: 391 height: 0]);
    [bar.view setFrameSize: NSMakeSize(bar.view.frame.size.width, 50)];
    [f settle];
    CHECK([f view: bar.view isAt: 391 height: 0]);

    // Content added later, then a changed constant, in a bar that starts empty.
    f = [[Fixture alloc] init];
    bar = frameBar(0);
    [f.item addTopAlignedAccessoryViewController: bar];
    [f settle];
    CHECK([f view: bar.view isAt: 391 height: 0]);
    NSLayoutConstraint *height = fill(bar.view, 20);
    [f settle];
    CHECK([f view: bar.view isAt: 371 height: 20]);
    height.constant = 55;
    [f settle];
    CHECK([f view: bar.view isAt: 336 height: 55]);

    // Both lists run from top to bottom.
    f = [[Fixture alloc] init];
    NSSplitViewItemAccessoryViewController *a = frameBar(20), *b = frameBar(30), *c = frameBar(20), *d = frameBar(30);
    [f.item addTopAlignedAccessoryViewController: a];
    [f.item addTopAlignedAccessoryViewController: b];
    [f.item addBottomAlignedAccessoryViewController: c];
    [f.item addBottomAlignedAccessoryViewController: d];
    [f settle];
    CHECK([f view: a.view isAt: 391 height: 0]);
    CHECK([f view: b.view isAt: 373 height: 0]);
    CHECK([f view: c.view isAt: 27 height: 0]);
    CHECK([f view: d.view isAt: 9 height: 0]);
    CHECK(raises(NSRangeException, ^{ [f.item removeTopAlignedAccessoryViewControllerAtIndex: 2]; }));
    CHECK(raises(NSRangeException, ^{ [f.item insertBottomAlignedAccessoryViewController: frameBar(5) atIndex: 3]; }));

    // One bar on each side: what is left of the item's view, and the parent of an accessory.
    f = [[Fixture alloc] init];
    bar = frameBar(30);
    [f.item addTopAlignedAccessoryViewController: bar];
    [f.item addBottomAlignedAccessoryViewController: frameBar(20)];
    [f settle];
    CHECK([f usableAt: 18 height: 364]);
    CHECK(bar.parentViewController == f.pane);

    f = [[Fixture alloc] init];
    bar = frameBar(30);
    f.item.topAlignedAccessoryViewControllers = @[bar, bar];
    CHECK(f.item.topAlignedAccessoryViewControllers.count == 2);
}

// A view with a height of its own, as a label has one.
@interface IntrinsicView : NSView {
@public
    CGFloat height;
}
@end
@implementation IntrinsicView
- (NSSize) intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, height);
}
@end

static void darlingOnly(void) {
    Fixture *f = [[Fixture alloc] init];
    NSView *content = f.pane.view;
    NSSplitViewItemAccessoryViewController *bar = frameBar(30);
    fill(bar.view, 40);
    [f.item addTopAlignedAccessoryViewController: bar];
    [f settle];
    CHECK([f view: content isAt: 0 height: 342]);
    CHECK(content.safeAreaInsets.top == 0);

    bar.hidden = YES;
    [f settle];
    CHECK(bar.view.window == f.window);
    CHECK([f view: content isAt: 0 height: 400]);
    bar.hidden = NO;
    [f settle];
    CHECK([f view: bar.view isAt: 351 height: 40]);

    [bar removeFromParentViewController];
    [f settle];
    CHECK(f.item.topAlignedAccessoryViewControllers.count == 0);
    CHECK(bar.parentViewController == nil);
    CHECK(bar.view.window == nil);
    CHECK(NSHeight(bar.view.frame) == 30);
    CHECK([f view: content isAt: 0 height: 400]);

    // Listed twice, shown once, and attached while one entry is left.
    f.item.bottomAlignedAccessoryViewControllers = @[bar, bar];
    [f settle];
    CHECK([f view: f.pane.view isAt: 58 height: 342]);
    [f.item removeBottomAlignedAccessoryViewControllerAtIndex: 0];
    [f settle];
    CHECK([f view: bar.view isAt: 9 height: 40]);
    CHECK(bar.parentViewController == f.pane);

    CHECK(raises(NSInvalidArgumentException, ^{ f.item.bottomAlignedAccessoryViewControllers = (id) @[frameBar(1), @"no"]; }));
    CHECK(([f.item.bottomAlignedAccessoryViewControllers isEqual: @[bar]]));

    // To another item and back.
    Fixture *other = [[Fixture alloc] init];
    [other.item addTopAlignedAccessoryViewController: bar];
    CHECK(f.item.bottomAlignedAccessoryViewControllers.count == 0);
    CHECK(bar.parentViewController == other.pane);
    CHECK(f.pane.childViewControllers.count == 0);
    [f.item addTopAlignedAccessoryViewController: bar];

    // A view with an intrinsic size.
    IntrinsicView *label = [[IntrinsicView alloc] initWithFrame: NSZeroRect];
    label->height = 25;
    NSSplitViewItemAccessoryViewController *labelled = frameBar(0);
    labelled.view = label;
    f.item.topAlignedAccessoryViewControllers = @[labelled];
    [f settle];
    CHECK([f view: label isAt: 366 height: 25]);
    label->height = 15;
    [label invalidateIntrinsicContentSize];
    [f settle];
    CHECK([f view: label isAt: 376 height: 15]);

    // The bars follow the item to the view of another view controller.
    NSViewController *newPane = [[NSViewController alloc] init];
    newPane.view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)];
    [f.split removeSplitViewItem: f.item];
    f.item.viewController = newPane;
    [f.split addSplitViewItem: f.item];
    [f settle];
    CHECK(labelled.parentViewController == newPane);
    CHECK([f view: label isAt: 376 height: 15]);

    // Collapsed and expanded, next to another item.
    NSViewController *side = [[NSViewController alloc] init];
    side.view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    [f.split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: side]];
    f.item.collapsed = YES;
    [f settle];
    CHECK([newPane.view isHiddenOrHasHiddenAncestor]);
    f.item.collapsed = NO;
    [f settle];
    CHECK(![newPane.view isHiddenOrHasHiddenAncestor]);
    CHECK([f view: label isAt: 376 height: 15]);

    // An item whose view controller is a split view controller: the bar is its child, not one more item.
    NSSplitViewController *inner = [[NSSplitViewController alloc] init];
    inner.view.frame = NSMakeRect(0, 0, 400, 400);
    NSSplitViewItem *outer = [NSSplitViewItem splitViewItemWithViewController: inner];
    NSSplitViewItemAccessoryViewController *nested = frameBar(10);
    [outer addTopAlignedAccessoryViewController: nested];
    CHECK(nested.parentViewController == inner);
    CHECK(inner.splitViewItems.count == 0);

    // Its children are its items and then the bar: adding one more item, and removing the bar as a child.
    NSViewController *(^controller)(void) = ^{
        NSViewController *made = [[NSViewController alloc] init];
        made.view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        return made;
    };
    NSViewController *first = controller(), *second = controller();
    [inner addChildViewController: first];
    [inner addChildViewController: second];
    CHECK(inner.splitViewItems.count == 2);
    CHECK(([inner.childViewControllers isEqual: @[first, second, nested]]));
    CHECK(([outer.topAlignedAccessoryViewControllers isEqual: @[nested]]));
    [inner removeChildViewControllerAtIndex: 2];
    CHECK(inner.splitViewItems.count == 2);
    CHECK(outer.topAlignedAccessoryViewControllers.count == 0);
    CHECK(nested.parentViewController == nil);

    // Replacing the children takes the bar along.
    [outer addTopAlignedAccessoryViewController: nested];
    NSViewController *third = controller();
    inner.childViewControllers = @[third];
    CHECK(inner.splitViewItems.count == 1);
    CHECK(inner.splitViewItems.firstObject.viewController == third);
    CHECK(([inner.childViewControllers isEqual: @[third]]));
    CHECK(outer.topAlignedAccessoryViewControllers.count == 0);
    CHECK(nested.parentViewController == nil);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        recorded();
        if (access("/Volumes/SystemRoot", F_OK) == 0) // only there in Darling
            darlingOnly();
    }
    if (failures)
        return 1;
    printf("PASS: splitview item accessories\n");
    return 0;
}
