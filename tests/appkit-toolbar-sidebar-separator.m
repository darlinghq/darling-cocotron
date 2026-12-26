// The standard sidebar tracking separator: the toolbar makes it without asking its delegate, and what follows it starts
// at the sidebar's divider. The exact distance from the divider is Darling's own.
// Build: clang -fobjc-arc -framework AppKit appkit-toolbar-sidebar-separator.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface Delegate : NSObject <NSToolbarDelegate>
@property NSMutableDictionary<NSString *, NSButton *> *buttons;
@end

@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[@"before", NSToolbarSidebarTrackingSeparatorItemIdentifier, @"after"];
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

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];

        NSViewController *sidebar = pane();
        NSSplitViewController *split = [[NSSplitViewController alloc] init];
        [split addSplitViewItem: [NSSplitViewItem sidebarWithViewController: sidebar]];
        [split addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: pane()]];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered defer: NO];
        window.releasedWhenClosed = NO;
        window.contentViewController = split;
        [window setContentSize: NSMakeSize(600, 300)];

        Delegate *delegate = [[Delegate alloc] init];
        delegate.buttons = [NSMutableDictionary dictionary];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"sidebar separator test"];
        toolbar.delegate = delegate;
        window.toolbar = toolbar;
        [window orderFront: nil];
        settle(window);

        CHECK(toolbar.items.count == 3);
        CHECK([toolbar.items[1] isKindOfClass: [NSTrackingSeparatorToolbarItem class]]);

        for (CGFloat position = 180; position <= 240; position += 60) {
            [split.splitView setPosition: position ofDividerAtIndex: 0];
            settle(window);
            NSView *wrapper = split.splitView.arrangedSubviews[0];
            CGFloat divider = NSMaxX([wrapper convertRect: wrapper.bounds toView: nil]);
            NSButton *before = delegate.buttons[@"before"], *after = delegate.buttons[@"after"];
            CHECK(NSMaxX([before convertRect: before.bounds toView: nil]) <= divider);
            CGFloat start = NSMinX([after convertRect: after.bounds toView: nil]);
            CHECK(start >= divider && start <= divider + 20);
        }
    }
    if (failures)
        return 1;
    printf("PASS: sidebar tracking separator\n");
    return 0;
}
