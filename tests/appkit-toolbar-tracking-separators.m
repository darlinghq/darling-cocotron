// Every tracking separator of a toolbar aligns with the divider of its split view: three panes, the sidebar separator
// and one for the second divider. The exact distance from a divider is Darling's own. Needs a display.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-tracking-separators.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Delegate : NSObject <NSToolbarDelegate>
@property NSMutableDictionary<NSString *, NSButton *> *buttons;
@property NSSplitView *splitView;
@property BOOL flexible; // a flexible space in the middle section
@end

@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    NSMutableArray *identifiers = [@[@"first", NSToolbarSidebarTrackingSeparatorItemIdentifier, @"second",
                                     @"third", @"second separator", @"last"] mutableCopy];
    if (self.flexible)
        [identifiers insertObject: NSToolbarFlexibleSpaceItemIdentifier atIndex: 3];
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
        CHECK(maxX(delegate.buttons[@"third"]) <= minX(delegate.buttons[@"last"]));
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
    }
    if (failures)
        return 1;
    printf("PASS: toolbar tracking separators\n");
    return 0;
}
