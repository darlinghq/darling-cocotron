// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A nib-style order of events: titled windows are made while the application has no main menu items (the way windows of
// a loaded nib exist before its menu is set), then the main menu with items is set, and later emptied. Through the public
// API only: the content size of the window, of its content view and of a subview that fills it must never change, and
// never shrink. Where a window carries the menu inside its frame (an in-window menu strip) the frame grows by the strip
// and shrinks back; where the menu is in a global bar the frame stays. Both are accepted; "INFO" lines print the frames
// for comparing systems. Where only the main window carries the strip (Darling's main style of DarlingMenuBarStyle, and
// its default), a window made later that is not main has no strip in its frame. Prints one PASS or FAIL line per check,
// exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;
#define EXPECT(cond, ...) do { BOOL ok_ = (cond); printf("%s: ", ok_ ? "PASS" : "FAIL"); printf(__VA_ARGS__); printf("\n"); if (!ok_) failures++; } while (0)

typedef struct { NSSize content, view, fill; NSRect frame; } Snapshot;

static Snapshot snap(NSWindow *w, NSView *fill) {
    Snapshot s;
    s.frame = [w frame];
    s.content = [w contentRectForFrameRect: s.frame].size;
    s.view = [[w contentView] frame].size;
    s.fill = [fill frame].size;
    return s;
}

static void info(const char *what, Snapshot s) {
    printf("INFO %s: frame %gx%g at %g,%g content %gx%g view %gx%g fill %gx%g\n", what, s.frame.size.width, s.frame.size.height,
           s.frame.origin.x, s.frame.origin.y, s.content.width, s.content.height, s.view.width, s.view.height, s.fill.width,
           s.fill.height);
}

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSUInteger titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable;
        NSRect content = NSMakeRect(100, 100, 300, 200);

        NSWindow *a = [[NSWindow alloc] initWithContentRect: content styleMask: titled backing: NSBackingStoreBuffered defer: NO];
        NSView *fill = [[NSView alloc] initWithFrame: [[a contentView] bounds]];
        [fill setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [[a contentView] addSubview: fill];
        NSWindow *panel = [[NSPanel alloc] initWithContentRect: content styleMask: titled backing: NSBackingStoreBuffered defer: NO];
        NSWindow *borderless = [[NSWindow alloc] initWithContentRect: content styleMask: NSWindowStyleMaskBorderless
                                                             backing: NSBackingStoreBuffered defer: NO];
        [a orderFront: nil];
        spin();
        Snapshot before = snap(a, fill);
        Snapshot panelBefore = snap(panel, nil);
        Snapshot borderlessBefore = snap(borderless, nil);
        info("before the menu", before);

        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        for (NSString *title in @[ @"App", @"File", @"Edit" ]) {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: title action: NULL keyEquivalent: @""];
            [item setSubmenu: [[NSMenu alloc] initWithTitle: title]];
            [menu addItem: item];
        }
        [NSApp setMainMenu: menu];
        spin();
        Snapshot during = snap(a, fill);
        info("with the menu", during);
        EXPECT(NSEqualSizes(before.content, during.content), "content rect of the frame keeps its size");
        EXPECT(NSEqualSizes(before.view, during.view), "content view keeps its size");
        EXPECT(NSEqualSizes(before.fill, during.fill), "a subview that fills it keeps its size");
        EXPECT(during.content.width >= before.content.width && during.content.height >= before.content.height,
               "the content never shrinks");
        EXPECT(during.frame.origin.x == before.frame.origin.x && during.frame.origin.y == before.frame.origin.y,
               "the frame origin stays");
        EXPECT(during.frame.size.width == before.frame.size.width, "the frame keeps its width");
        EXPECT(during.frame.size.height >= before.frame.size.height, "the frame never shrinks when the menu appears");
        printf("INFO the frame grew by %g\n", during.frame.size.height - before.frame.size.height);
        Snapshot panelDuring = snap(panel, nil), borderlessDuring = snap(borderless, nil);
        EXPECT(NSEqualSizes(panelBefore.content, panelDuring.content), "a panel keeps its content size");
        EXPECT(NSEqualSizes(borderlessBefore.frame.size, borderlessDuring.frame.size), "a borderless window keeps its size");

        NSWindow *later = [[NSWindow alloc] initWithContentRect: content styleMask: titled backing: NSBackingStoreBuffered defer: NO];
        Snapshot laterSnap = snap(later, nil);
        info("window made after the menu", laterSnap);
        EXPECT(NSEqualSizes(laterSnap.content, content.size), "a window made after the menu has the content size asked for");
        SEL mainOnlySelector = NSSelectorFromString(@"_menuStripOnMainWindowOnly");
        BOOL mainOnly = [NSWindow respondsToSelector: mainOnlySelector] &&
                        ((BOOL(*)(id, SEL)) objc_msgSend)([NSWindow class], mainOnlySelector);
        if (mainOnly)
            EXPECT(laterSnap.frame.size.height == before.frame.size.height,
                   "and the frame of the window made before it, without the strip that only the main window has");
        else
            EXPECT(laterSnap.frame.size.height == during.frame.size.height, "and the frame of the window made before it");

        [NSApp setMainMenu: nil];
        spin();
        Snapshot after = snap(a, fill);
        info("menu removed", after);
        EXPECT(NSEqualSizes(before.content, after.content) && NSEqualSizes(before.fill, after.fill),
               "content keeps its size when the menu goes");
        EXPECT(after.frame.size.height == before.frame.size.height, "the frame is the same as before the menu");
    }
    return failures ? 1 : 0;
}
