// Copyright (C) 2026 Lubos Dolezel
//
// The segmented control styles of an NSTabViewController leave the window's toolbar alone, whether it has one or not.
// Not checked, because Darling does not do it yet: on macOS 26.7.3 the toolbar style gives the window the controller's
// toolbar and replaces one it had.
// Needs a window server (run under a compositor), unlike appkit-tab-view-controller.
#import <AppKit/AppKit.h>
#import <AppKit/NSTabViewController.h>
#include <stdio.h>

static int failures;

@interface TitleCounter : NSObject { @public int count; }
@end
@implementation TitleCounter
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    count++;
}
@end

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSViewController *makeChild(NSString *title) {
    NSViewController *vc = [[NSViewController alloc] init];
    [vc setTitle: title];
    [vc setView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)]];
    return vc;
}

static NSWindow *newWindow(void) {
    return [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
                                         backing: NSBackingStoreBuffered defer: YES];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTabViewController *t = [[NSTabViewController alloc] init];
        [t setTabStyle: NSTabViewControllerTabStyleToolbar];
        NSTabViewItem *ia = [NSTabViewItem tabViewItemWithViewController: makeChild(@"Alpha")];
        NSTabViewItem *ib = [NSTabViewItem tabViewItemWithViewController: makeChild(@"Beta")];
        [ia setIdentifier: @"alpha"];
        [ib setIdentifier: @"beta"];
        [t addTabViewItem: ia];
        [t addTabViewItem: ib];
        [t setSelectedTabViewItemIndex: 1];

        // Until the view is loaded, macOS keeps the tab view without items and selecting one through it raises.
        [t view];
        // A selection made through the tab view reaches title observers once.
        TitleCounter *counter = [[TitleCounter alloc] init];
        [t addObserver: counter forKeyPath: @"title" options: 0 context: NULL];
        [[t tabView] selectTabViewItemAtIndex: 0];
        CHECK(counter->count == 1);
        [t setSelectedTabViewItemIndex: 1];
        CHECK(counter->count == 2);
        [t removeObserver: counter forKeyPath: @"title"];

        NSWindow *window = newWindow();
        [window setContentView: [t view]];
        [t viewWillAppear];
        [t setSelectedTabViewItemIndex: 0];
        CHECK([t selectedTabViewItemIndex] == 0);

        NSTabViewController *seg = [[NSTabViewController alloc] init];
        NSWindow *window2 = newWindow();
        [window2 setContentView: [seg view]];
        [seg viewWillAppear];
        CHECK([window2 toolbar] == nil);

        NSTabViewController *other = [[NSTabViewController alloc] init];
        NSWindow *window3 = newWindow();
        NSToolbar *mine = [[NSToolbar alloc] initWithIdentifier: @"mine"];
        [window3 setToolbar: mine];
        [window3 setContentView: [other view]];
        [other viewWillAppear];
        CHECK([window3 toolbar] == mine);

        if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
        printf("PASS\n");
    }
    return 0;
}
