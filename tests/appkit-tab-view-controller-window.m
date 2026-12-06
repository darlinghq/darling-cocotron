// Copyright (C) 2026 Lubos Dolezel
//
// A window that shows the view of a toolbar style NSTabViewController gets a toolbar of its tabs (selected one marked, kept in
// step with the selection) unless it has a toolbar already; the segmented control styles leave the window alone.
// Needs a window server (run under a compositor), unlike appkit-tab-view-controller.
#import <AppKit/AppKit.h>
#import <AppKit/NSTabViewController.h>
#include <stdio.h>

static int failures;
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

        NSWindow *window = newWindow();
        [window setContentView: [t view]];
        [t viewWillAppear];
        CHECK([window toolbar] != nil && [[window toolbar] delegate] == t);
        CHECK([[[window toolbar] selectedItemIdentifier] isEqual: @"beta"]);
        [t setSelectedTabViewItemIndex: 0];
        CHECK([[[window toolbar] selectedItemIdentifier] isEqual: @"alpha"]);

        NSTabViewController *seg = [[NSTabViewController alloc] init];
        NSWindow *window2 = newWindow();
        [window2 setContentView: [seg view]];
        [seg viewWillAppear];
        CHECK([window2 toolbar] == nil);

        NSTabViewController *other = [[NSTabViewController alloc] init];
        [other setTabStyle: NSTabViewControllerTabStyleToolbar];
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
