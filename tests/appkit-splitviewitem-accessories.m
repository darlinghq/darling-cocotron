// Copyright (C) 2026 Darling Developers
//
// The accessory views of an NSSplitViewItem (macOS 26). The first part expects only what follows from the values recorded
// on macOS 26.7.3 (https://github.com/cristim/darling/actions/runs/51998759136) and should pass there too.
// Build: clang -fobjc-arc -fobjc-exceptions -framework AppKit appkit-splitviewitem-accessories.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// An item in a split view controller, in a window with a content size of 400 x 400.
@interface Fixture : NSObject
@property NSWindow *window;
@property NSSplitViewController *split;
@property NSViewController *pane;
@property NSSplitViewItem *item;
- (void) settle;
- (BOOL) view: (NSView *) view isAt: (CGFloat) y height: (CGFloat) height; // in the split view controller's view
- (BOOL) usableAt: (CGFloat) y height: (CGFloat) height; // the safe area of the item's view, there too
@end

@implementation Fixture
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

    // Content added later, then a changed constant.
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

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        recorded();
    }
    if (failures)
        return 1;
    printf("PASS: splitview item accessories\n");
    return 0;
}
