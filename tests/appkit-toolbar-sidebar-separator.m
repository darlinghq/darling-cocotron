// The standard sidebar tracking separator: the toolbar makes it without asking its delegate, and what follows it starts
// at the sidebar's divider. The exact distance from the divider is Darling's own.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-sidebar-separator.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Delegate : NSObject <NSToolbarDelegate>
@property NSMutableDictionary<NSString *, NSButton *> *buttons;
@property BOOL flexible; // a flexible space in front
@end

@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    NSArray *identifiers = @[@"before", NSToolbarSidebarTrackingSeparatorItemIdentifier, @"after"];
    if (self.flexible)
        return [@[NSToolbarFlexibleSpaceItemIdentifier] arrayByAddingObjectsFromArray: identifiers];
    return identifiers;
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier
  willBeInsertedIntoToolbar: (BOOL) inserted {
    CHECK(![identifier isEqualToString: NSToolbarSidebarTrackingSeparatorItemIdentifier]);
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

// A window with a toolbar of the delegate's, and no split view yet.
static NSWindow *makeWindow(Delegate *delegate) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
    window.releasedWhenClosed = NO;
    delegate.buttons = [NSMutableDictionary dictionary];
    NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"sidebar separator test"];
    toolbar.delegate = delegate;
    window.toolbar = toolbar;
    [window orderFront: nil];
    settle(window);
    return window;
}

static NSSplitViewController *makeSplit(void) {
    NSSplitViewController *split = [[NSSplitViewController alloc] init];
    [split addSplitViewItem: [NSSplitViewItem sidebarWithViewController: pane()]];
    [split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: pane()]];
    return split;
}

// The button after the separator starts at the divider of the first pane.
static void checkAt(NSWindow *window, NSSplitView *splitView, Delegate *delegate) {
    NSView *first = splitView.arrangedSubviews[0];
    CGFloat divider = maxX(first), start = minX(delegate.buttons[@"after"]);
    CHECK(maxX(delegate.buttons[@"before"]) <= divider);
    CHECK(start >= divider && start <= divider + 20);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

        // The toolbar first and the split view later.
        Delegate *delegate = [[Delegate alloc] init];
        NSWindow *window = makeWindow(delegate);
        NSSplitViewController *split = makeSplit();
        window.contentViewController = split;
        [window setContentSize: NSMakeSize(600, 300)];
        settle(window);
        CHECK(window.toolbar.items.count == 3);
        CHECK([window.toolbar.items[1] isKindOfClass: [NSTrackingSeparatorToolbarItem class]]);
        for (CGFloat position = 180; position <= 240; position += 60) {
            [split.splitView setPosition: position ofDividerAtIndex: 0];
            settle(window);
            checkAt(window, split.splitView, delegate);
        }

        // Collapsed, the separator takes no room.
        split.splitViewItems[0].collapsed = YES;
        settle(window);
        CHECK(minX(delegate.buttons[@"after"]) < 100);
        split.splitViewItems[0].collapsed = NO;
        settle(window);
        checkAt(window, split.splitView, delegate);

        // A flexible space takes the room in front of the divider.
        Delegate *spaced = [[Delegate alloc] init];
        spaced.flexible = YES;
        NSWindow *second = makeWindow(spaced);
        NSSplitViewController *other = makeSplit();
        second.contentViewController = other;
        [second setContentSize: NSMakeSize(600, 300)];
        [other.splitView setPosition: 220 ofDividerAtIndex: 0];
        settle(second);
        CGFloat divider = maxX(other.splitView.arrangedSubviews[0]);
        CHECK(maxX(spaced.buttons[@"before"]) <= divider && maxX(spaced.buttons[@"before"]) >= divider - 20);

        // A vertical split view without a split view controller.
        Delegate *plain = [[Delegate alloc] init];
        NSWindow *third = nil;
        @autoreleasepool { // nothing may keep this toolbar beyond the window
            third = makeWindow(plain);
        }
        NSSplitView *bare = [[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)];
        bare.vertical = YES;
        [bare addSubview: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)]];
        [bare addSubview: [[NSView alloc] initWithFrame: NSMakeRect(201, 0, 399, 300)]];
        third.contentView = bare;
        [bare setPosition: 210 ofDividerAtIndex: 0];
        settle(third);
        checkAt(third, bare, plain);

        // Darling only, as it walks to the toolbar's view and asks it for its toolbar: on a Mac those are Apple's private
        // views. A replaced toolbar dies while its view is still around: the view lets go of it and follows no more.
        if (access("/Volumes/SystemRoot", F_OK) == 0) { // only there in Darling
            NSView *oldView = plain.buttons[@"after"];
            while (oldView != nil && ![oldView respondsToSelector: @selector(toolbar)])
                oldView = oldView.superview.superview == nil ? nil : oldView.superview;
            CHECK(oldView != nil);
            @autoreleasepool {
                NSToolbar *replacement = [[NSToolbar alloc] initWithIdentifier: @"replacement"];
                third.toolbar = replacement;
            }
            if (oldView != nil) {
                void *(*toolbarOf)(id, SEL) = (void *(*)(id, SEL)) [oldView methodForSelector: @selector(toolbar)];
                CHECK(toolbarOf(oldView, @selector(toolbar)) == NULL);
            }
        }
        [bare setPosition: 250 ofDividerAtIndex: 0];
        settle(third);
    }
    if (failures)
        return 1;
    printf("PASS: sidebar tracking separator\n");
    return 0;
}
