// Every tracking separator of a toolbar aligns with the divider of its split view: three panes, the sidebar separator
// and one for the second divider. The exact distance from a divider is Darling's own. Needs a display.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-tracking-separators.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Delegate : NSObject <NSToolbarDelegate> {
    NSMutableDictionary<NSString *, NSButton *> *_buttons;
    NSSplitView *_splitView;
    BOOL _flexible, _crowded, _filled;
}
@property NSMutableDictionary<NSString *, NSButton *> *buttons;
@property NSSplitView *splitView;
@property BOOL flexible; // a flexible space in the middle section
@property BOOL crowded; // more items after the second separator than its section holds, the last of high priority
@property BOOL filled; // only the separator for the second divider, behind more narrow items than the toolbar holds
@end

@implementation Delegate
@synthesize buttons = _buttons, splitView = _splitView, flexible = _flexible, crowded = _crowded, filled = _filled;
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    NSMutableArray *identifiers = [@[@"first", NSToolbarSidebarTrackingSeparatorItemIdentifier, @"second",
                                     @"third", @"second separator", @"last"] mutableCopy];
    if (self.flexible)
        [identifiers insertObject: NSToolbarFlexibleSpaceItemIdentifier atIndex: 3];
    if (self.crowded) {
        for (int i = 0; i < 12; i++)
            [identifiers addObject: [NSString stringWithFormat: @"more %d", i]];
        [identifiers addObject: @"high"];
    }
    if (self.filled) {
        [identifiers removeAllObjects];
        for (int i = 0; i < 40; i++)
            [identifiers addObject: [NSString stringWithFormat: @"fill %d", i]];
        [identifiers addObjectsFromArray: @[@"second separator", @"last"]];
    }
    return identifiers;
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier
  willBeInsertedIntoToolbar: (BOOL) inserted {
    if ([identifier isEqualToString: @"second separator"])
        return [NSTrackingSeparatorToolbarItem trackingSeparatorToolbarItemWithIdentifier: identifier
                                                                                splitView: self.splitView
                                                                             dividerIndex: 1];
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier: identifier];
    NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 30, 24)];
    item.view = button;
    item.minSize = item.maxSize = NSMakeSize(30, 24);
    if ([identifier isEqualToString: @"high"])
        item.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
    if ([identifier hasPrefix: @"fill "]) // as narrow as a separator: where one more does not fit, neither does it
        item.minSize = item.maxSize = NSMakeSize(1, 24);
    self.buttons[identifier] = button;
    return item;
}
@end

static NSViewController *pane(void) {
    NSViewController *controller = [[NSViewController alloc] init];
    controller.view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)];
    return controller;
}

static void settle(NSWindow *window) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    [window.contentView layoutSubtreeIfNeeded];
}

static CGFloat minX(NSView *view) {
    return NSMinX([view convertRect: view.bounds toView: nil]);
}

static CGFloat maxX(NSView *view) {
    return NSMaxX([view convertRect: view.bounds toView: nil]);
}

static NSWindow *makeWindow(Delegate *delegate) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
    window.releasedWhenClosed = NO;
    NSSplitViewController *split = [[NSSplitViewController alloc] init];
    [split addSplitViewItem: [NSSplitViewItem sidebarWithViewController: pane()]];
    [split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: pane()]];
    [split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: pane()]];
    window.contentViewController = split;
    [window setContentSize: NSMakeSize(600, 300)];
    delegate.buttons = [NSMutableDictionary dictionary];
    delegate.splitView = split.splitView;
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"tracking separators test"];
    toolbar.delegate = delegate;
    window.toolbar = toolbar;
    [window orderFront: nil];
    settle(window);
    return window;
}

static void setDividers(NSWindow *window, Delegate *delegate, CGFloat first, CGFloat second) {
    [delegate.splitView setPosition: first ofDividerAtIndex: 0];
    [delegate.splitView setPosition: second ofDividerAtIndex: 1];
    settle(window);
}

static CGFloat dividerAt(Delegate *delegate, NSUInteger index) {
    return maxX(delegate.splitView.arrangedSubviews[index]);
}

// The view starts at the divider.
static BOOL startsAt(NSView *view, CGFloat divider) {
    return minX(view) >= divider && minX(view) <= divider + 20;
}

static void checkAligned(Delegate *delegate) {
    CHECK(maxX(delegate.buttons[@"first"]) <= dividerAt(delegate, 0));
    CHECK(startsAt(delegate.buttons[@"second"], dividerAt(delegate, 0)));
    CHECK(maxX(delegate.buttons[@"third"]) <= dividerAt(delegate, 1));
    CHECK(startsAt(delegate.buttons[@"last"], dividerAt(delegate, 1)));
    // The separator the delegate made takes no more room than the standard one.
    CHECK(minX(delegate.buttons[@"last"]) - dividerAt(delegate, 1) <=
          minX(delegate.buttons[@"second"]) - dividerAt(delegate, 0) + 1);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

        Delegate *delegate = [[Delegate alloc] init];
        NSWindow *window = makeWindow(delegate);
        CGFloat positions[][2] = {{150, 360}, {190, 360}, {190, 430}};
        for (int i = 0; i < 3; i++) {
            setDividers(window, delegate, positions[i][0], positions[i][1]);
            checkAligned(delegate);
        }

        // Guard, passes on the old code too. The middle section is too narrow for its items: nothing overlaps
        // and the later items stay.
        setDividers(window, delegate, 190, 230);
        CHECK(dividerAt(delegate, 1) - dividerAt(delegate, 0) < 68); // two buttons and their spacing
        CHECK(startsAt(delegate.buttons[@"second"], dividerAt(delegate, 0)));
        CHECK(maxX(delegate.buttons[@"second"]) <= minX(delegate.buttons[@"third"]));
        // an item that does not fit is taken out of the window, and its frame is stale
        CHECK(delegate.buttons[@"third"].window != window ||
              maxX(delegate.buttons[@"third"]) <= minX(delegate.buttons[@"last"]));
        CHECK(delegate.buttons[@"last"].window == window && maxX(delegate.buttons[@"last"]) <= 600);

        // The first pane collapsed. The old layout aligned the second separator here too; only the last check, which
        // needs the separator to be narrow, fails on the old code.
        setDividers(window, delegate, 190, 400);
        ((NSSplitViewController *) window.contentViewController).splitViewItems[0].collapsed = YES;
        settle(window);
        CHECK(minX(delegate.buttons[@"second"]) < 100);
        CHECK(maxX(delegate.buttons[@"third"]) <= dividerAt(delegate, 1));
        CHECK(startsAt(delegate.buttons[@"last"], dividerAt(delegate, 1)));

        // A flexible space takes the room of the middle section.
        Delegate *spaced = [[Delegate alloc] init];
        spaced.flexible = YES;
        NSWindow *second = makeWindow(spaced);
        setDividers(second, spaced, 160, 400);
        checkAligned(spaced);
        CHECK(maxX(spaced.buttons[@"third"]) >= dividerAt(spaced, 1) - 20);

        // A window that cannot show everything: the sections stay at their dividers, and of the items after the
        // last one, which has room for two, the high priority one and the leftmost stay.
        Delegate *full = [[Delegate alloc] init];
        full.crowded = YES;
        NSWindow *third = makeWindow(full);
        setDividers(third, full, 190, 470);
        checkAligned(full);
        NSArray *visible = [third.toolbar.visibleItems valueForKey: @"itemIdentifier"];
        CHECK([visible containsObject: @"second"] && [visible containsObject: @"third"]);
        CHECK([visible containsObject: @"last"] && [visible containsObject: @"high"]);
        CHECK(![visible containsObject: @"more 0"] && ![visible containsObject: @"more 11"]);
        CHECK(maxX(full.buttons[@"last"]) <= minX(full.buttons[@"high"]) && maxX(full.buttons[@"high"]) <= 600);

        // With the trailing pane collapsed the separator's divider is at the window's edge and the separator finds no
        // room. Opening the pane alone brings it back.
        Delegate *late = [[Delegate alloc] init];
        late.filled = YES;
        NSWindow *fourth = makeWindow(late);
        setDividers(fourth, late, 190, 400);
        NSSplitViewItem *trailing = ((NSSplitViewController *) fourth.contentViewController).splitViewItems[2];
        trailing.collapsed = YES;
        settle(fourth);
        CHECK(dividerAt(late, 1) > 580);
        CHECK(![[fourth.toolbar.visibleItems valueForKey: @"itemIdentifier"] containsObject: @"second separator"]);
        trailing.collapsed = NO;
        settle(fourth);
        CHECK(dividerAt(late, 1) < 500);
        CHECK(late.buttons[@"last"].window == fourth && startsAt(late.buttons[@"last"], dividerAt(late, 1)));
    }
    if (failures)
        return 1;
    printf("PASS: toolbar tracking separators\n");
    return 0;
}
