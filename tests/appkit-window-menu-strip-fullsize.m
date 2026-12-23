// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Where the strips are the only menu (no menu bar window can be placed: a Wayland compositor without
// zwlr_layer_shell_v1, an X11 window manager whose _NET_SUPPORTED lists neither the dock type nor a strut; and no
// global menu), a titled window keeps its strip also under a full-size content view and an invisible title bar. The
// strip is inside the frame view and intersects neither the toolbar, the content, the content layout rect nor the
// standard buttons:
//   1. a window made with a full-size content view and a unified toolbar;
//   2. the full-size flag added after the window is shown, then a transparent title bar;
//   3. a transparent title bar with a full-size content view, set before the window is shown;
//   4. a transparent title bar with the title and buttons hidden, without a full-size content view.
// SKIPs where the menu can be shown outside the windows (see appkit-window-invisible-titlebar-menu.m).
// Needs a window system (X11 or Wayland). Prints one PASS or FAIL line per check; exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#import "test-menu-bar-placement.h"
#include <objc/message.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

@interface ToolbarSource : NSObject <NSToolbarDelegate>
@end

@implementation ToolbarSource
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"run" ];
}
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"run" ];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier
  willBeInsertedIntoToolbar: (BOOL) inserted {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    [item setLabel: @"Run"];
    [item setView: [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)] autorelease]];
    return item;
}
@end

static NSView *findView(NSView *view, NSString *className) {
    if ([NSStringFromClass([view class]) isEqualToString: className])
        return view;
    for (NSView *sub in [view subviews]) {
        NSView *found = findView(sub, className);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSRect inWindow(NSView *view) {
    return [view convertRect: [view bounds] toView: nil];
}

static NSWindow *makeWindow(NSUInteger style, ToolbarSource *source) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 200, 500, 300) styleMask: style
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSToolbar *toolbar = [[[NSToolbar alloc] initWithIdentifier: @"strip-fullsize"] autorelease];

    [window setReleasedWhenClosed: NO];
    [toolbar setDelegate: source];
    [window setToolbarStyle: NSWindowToolbarStyleUnified];
    [window setToolbar: toolbar];
    return window;
}

static void show(NSWindow *window) {
    [window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    spin(1.0);
}

static void checkStrip(NSWindow *window, NSString *name) {
    NSView *content = [window contentView];
    NSView *frameView = [content superview];
    NSView *strip = findView(frameView, @"NSMainMenuView");
    NSView *toolbar = findView(frameView, @"NSToolbarView");

    BOOL shown = strip != nil && ![strip isHiddenOrHasHiddenAncestor] && NSHeight([strip frame]) > 0;
    expect(shown, [name stringByAppendingString: @": the strip is shown"]);
    expect(toolbar != nil && ![toolbar isHidden], [name stringByAppendingString: @": the toolbar is shown"]);
    if (!shown)
        return;

    NSRect menu = inWindow(strip);
    printf("%s: strip %s toolbar %s content %s\n", [name UTF8String], [NSStringFromRect(menu) UTF8String],
           [NSStringFromRect(inWindow(toolbar)) UTF8String], [NSStringFromRect(inWindow(content)) UTF8String]);
    expect(NSContainsRect(inWindow(frameView), menu), [name stringByAppendingString: @": inside the frame view"]);
    expect(!NSIntersectsRect(menu, inWindow(toolbar)), [name stringByAppendingString: @": clear of the toolbar"]);
    expect(!NSIntersectsRect(menu, inWindow(content)), [name stringByAppendingString: @": clear of the content"]);
    expect(!NSIntersectsRect(menu, [window contentLayoutRect]),
           [name stringByAppendingString: @": outside the content layout rect"]);
    for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++) {
        NSButton *button = [window standardWindowButton: kind];

        // Buttons of a window with a visible title bar wait in a hidden view.
        if (button != nil && ![button isHiddenOrHasHiddenAncestor])
            expect(!NSIntersectsRect(menu, inWindow(button)),
                   [name stringByAppendingFormat: @": clear of window button %d", (int) kind]);
    }
}

static void hideTitle(NSWindow *window) {
    [window setTitlebarAppearsTransparent: YES];
    [window setTitleVisibility: NSWindowTitleHidden];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (!getenv("DISPLAY") && !getenv("WAYLAND_DISPLAY")) {
        printf("SKIP: no window system\n");
        return 0;
    }
    alarm(60);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        [menu addItemWithTitle: @"File" action: NULL keyEquivalent: @""];
        [NSApp setMainMenu: menu];
        [NSApp finishLaunching];
        spin(0.5);

        BOOL strips =
                ((BOOL(*)(id, SEL)) objc_msgSend)([NSWindow class], NSSelectorFromString(@"_usesInWindowMenuBar"));
        if (!strips || !TestPlacesNoMenuBar()) {
            printf("SKIP: the menu can be shown outside the windows\n");
            return 0;
        }

        ToolbarSource *source = [ToolbarSource new];
        NSUInteger titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable |
                            NSWindowStyleMaskResizable;
        NSUInteger fullSize = titled | NSWindowStyleMaskFullSizeContentView;

        NSWindow *window = makeWindow(fullSize, source);
        show(window);
        checkStrip(window, @"full-size content");
        [window close];

        window = makeWindow(titled, source);
        show(window);
        [window setStyleMask: fullSize];
        spin(0.5);
        checkStrip(window, @"full-size added later");
        hideTitle(window);
        spin(0.5);
        checkStrip(window, @"then a transparent title bar");
        [window close];

        window = makeWindow(fullSize, source);
        hideTitle(window);
        show(window);
        checkStrip(window, @"transparent title bar, full-size");
        [window close];

        window = makeWindow(titled, source);
        hideTitle(window);
        for (NSWindowButton kind = NSWindowCloseButton; kind <= NSWindowZoomButton; kind++)
            [[window standardWindowButton: kind] setHidden: YES];
        show(window);
        checkStrip(window, @"invisible title bar");
        [window close];
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
