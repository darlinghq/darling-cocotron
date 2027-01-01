// Copyright (C) 2026 Darling contributors
//
// Contract: -[NSScreen visibleFrame] leaves out the menu bar, which is on the first screen, and the frame of a titled
// window that reaches above the visible frame is moved below the menu bar, so that the top of the window, by which the
// user moves it, is not covered. The part before "show" opens no window and also passes on macOS.
//   appkit-screen-visible-frame-menu-bar [show]
// "show" (Darling only) shows a window whose content covers its title bar, which is placed below the menu bar, and hides the
// menu bar, which makes the visible frame the whole frame.
// Needs a window system that places a menu bar window (a compositor with wlr-layer-shell, an X11 window manager that
// handles docks); with any other the visible frame is the whole frame.
#import <AppKit/AppKit.h>
#include "test-menu-bar-placement.h"
#include <stdio.h>
#include <string.h>

static int checks, failures;

static void expect(BOOL ok, const char *what, NSRect got) {
    checks++;
    if (!ok) {
        failures++;
        printf("FAIL: %s: %s\n", what, [NSStringFromRect(got) UTF8String]);
    }
}

static NSWindow *windowAtTop(NSRect screen, NSUInteger style) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                              styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | style
                                                backing: NSBackingStoreBuffered
                                                  defer: YES];
    [w setReleasedWhenClosed: NO];
    [w setFrameTopLeftPoint: NSMakePoint(NSMinX(screen) + 100, NSMaxY(screen))];
    return w;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle: @""] autorelease];
    NSMenuItem *item = [menu addItemWithTitle: @"Test" action: NULL keyEquivalent: @""];
    NSMenu *submenu = [[[NSMenu alloc] initWithTitle: @"Test"] autorelease];
    [submenu addItemWithTitle: @"Quit" action: @selector(terminate:) keyEquivalent: @"q"];
    [item setSubmenu: submenu];
    [NSApp setMainMenu: menu];

    BOOL placed = !TestPlacesNoMenuBar();
    NSScreen *screen = [[NSScreen screens] objectAtIndex: 0];
    NSRect frame = [screen frame], visible = [screen visibleFrame];
    printf("frame %s visible %s, menu bar on the screen: %d\n", [NSStringFromRect(frame) UTF8String],
           [NSStringFromRect(visible) UTF8String], placed);
    expect(placed ? NSMaxY(visible) <= NSMaxY(frame) - 20 : NSEqualRects(visible, frame), "visible frame", visible);
    expect(NSContainsRect(frame, visible), "the visible frame is inside the frame", visible);

    NSWindow *w = windowAtTop(frame, NSWindowStyleMaskFullSizeContentView);
    NSRect r = [w constrainFrameRect: [w frame] toScreen: screen];
    expect(NSMaxY(r) == NSMaxY(visible), "a frame at the top of the screen is moved to the visible frame", r);

    if (argc > 1 && strcmp(argv[1], "show") == 0) {
        [w setTitlebarAppearsTransparent: YES];
        [w setTitleVisibility: NSWindowTitleHidden];
        [w orderFront: nil];
        expect(NSMaxY([w frame]) == NSMaxY(visible), "a window shown at the top is below the menu bar", [w frame]);
        [w setFrameTopLeftPoint: NSMakePoint(NSMinX(frame) + 200, NSMaxY(frame))];
        expect(NSMaxY([w frame]) == NSMaxY(visible), "a shown window moved to the top is below the menu bar", [w frame]);

        [NSApp setPresentationOptions: NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar];
        expect(NSEqualRects([screen visibleFrame], frame), "visible frame with the menu bar hidden", [screen visibleFrame]);
        [NSApp setPresentationOptions: NSApplicationPresentationDefault];
        expect(NSEqualRects([screen visibleFrame], visible), "visible frame with the menu bar back", [screen visibleFrame]);
        [w close];
    }
    printf("%s: %d checks, %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    [pool release];
    return failures != 0;
}
