// Copyright (C) 2026 Lubos Dolezel
//
// Standalone AppKit regression (QUIRK in -[NSWindow constrainFrameRect:toScreen:]): a frame set on a titled window
// that is on screen goes through -constrainFrameRect:toScreen:, which then only keeps the top edge on the visible
// frame of the screen (and fits a resizable window that is taller than it); a window that is ordered in has all four
// edges moved into the visible frame, and a frame set on a hidden window is not constrained at all.
// Observed on macOS 26.7.3 x86_64 (visible frame {{0, 63}, {1280, 706}}, numbers relative to it here):
//  - shown window, top 6 points below the visible top, made 22 points taller with -setFrame:display: keeping its
//    origin: moved down 16 points, top on the visible top; -setFrame:display:animate: and -setFrameOrigin: alike;
//    a frame 100 points taller than the visible frame, starting 50 points below it: the visible frame;
//  - shown window moved left of and below the visible frame: unchanged;
//  - shown resizable window taller than the visible frame: the visible frame; not resizable: top on the visible top,
//    height kept;
//  - (not checked here, as a window manager may move a window it frames) window ordered in left of and below the
//    visible frame: moved to the visible frame's bottom left corner, and ordered in 16 points past the top: top on
//    the visible top;
//  - (not checked here; Darling leaves borderless windows alone) a borderless window of the normal level whose frame
//    reaches 16 points past the top of the visible frame is moved down to it, shown or ordered in, but not one at the
//    status level or one entirely above the screen;
//  - -constrainFrameRect:toScreen: of a subclass is sent for a shown window's new frame, not for a hidden one's, and
//    what it returns is the frame.
// Also checks that a titled window that becomes the main window keeps its top edge on the visible frame (in Darling
// the window's in-window menu strip, added when it becomes main, grows its frame upwards).
//   appkit-window-constrain-shown
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>

static int checks, failures;
static int constrainCalls;
static BOOL passThrough;

@interface CountingWindow : NSWindow
@end
@implementation CountingWindow
- (NSRect) constrainFrameRect: (NSRect) rect toScreen: (NSScreen *) screen {
    constrainCalls++;
    return passThrough ? rect : [super constrainFrameRect: rect toScreen: screen];
}
@end

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void expect(const char *what, NSRect got, NSRect want) {
    checks++;
    if (fabs(got.origin.x - want.origin.x) > 0.5 || fabs(got.origin.y - want.origin.y) > 0.5 ||
        fabs(got.size.width - want.size.width) > 0.5 || fabs(got.size.height - want.size.height) > 0.5) {
        failures++;
        printf("FAIL: %s: got %s, want %s\n", what, [NSStringFromRect(got) UTF8String], [NSStringFromRect(want) UTF8String]);
    } else {
        printf("PASS: %s\n", what);
    }
}

static void expectTrue(const char *what, BOOL ok) {
    checks++;
    if (!ok)
        failures++;
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
}

static CountingWindow *titled(BOOL resizable) {
    NSUInteger style = NSWindowStyleMaskTitled | (resizable ? NSWindowStyleMaskResizable : 0);
    return [[CountingWindow alloc] initWithContentRect: NSMakeRect(200, 200, 400, 300) styleMask: style
                                               backing: NSBackingStoreBuffered defer: NO];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        NSScreen *screen = [NSScreen mainScreen];
        if (screen == nil) {
            printf("FAIL: no screen\n");
            return 1;
        }
        NSRect vis = [screen visibleFrame];
        CGFloat top = NSMaxY(vis);
        NSRect f, want;

        // Shown, grown upwards past the top.
        CountingWindow *a = titled(YES);
        f = [a frame];
        f.origin.y = top - 6 - f.size.height;
        constrainCalls = 0;
        [a setFrame: f display: NO];
        expectTrue("a hidden window's new frame is not constrained", constrainCalls == 0);
        [a orderFront: nil];
        spin(0.5);
        // A window manager may have moved the window down to keep its frame on the screen: grow it by the room left
        // above it and 16 points more.
        f = [a frame];
        f.size.height += (top - NSMaxY(f)) + 16;
        constrainCalls = 0;
        [a setFrame: f display: YES];
        expectTrue("a shown window's new frame is constrained", constrainCalls > 0);
        want = f;
        want.origin.y -= 16;
        expect("shown, grown 16 points past the top", [a frame], want);

        // Shown, moved left of and below the visible frame.
        f = [a frame];
        f.origin.x = NSMinX(vis) - 100;
        f.origin.y = NSMinY(vis) - 53;
        [a setFrame: f display: YES];
        expect("shown, moved left of and below the visible frame", [a frame], f);

        // Shown, moved past the top with -setFrame:display:animate: and -setFrameOrigin:.
        f = [a frame];
        f.origin.x = NSMinX(vis) + 200;
        f.origin.y = top + 16 - f.size.height;
        [a setFrame: f display: YES animate: NO];
        want = f;
        want.origin.y = top - f.size.height;
        expect("shown, -setFrame:display:animate: past the top", [a frame], want);
        [a setFrameOrigin: NSMakePoint(f.origin.x, top + 30 - f.size.height)];
        expect("shown, -setFrameOrigin: past the top", [a frame], want);

        // Shown, resizable and taller than the visible frame.
        f = [a frame];
        f.size.height = vis.size.height + 100;
        f.origin.y = NSMinY(vis) - 50;
        [a setFrame: f display: YES];
        want = NSMakeRect(f.origin.x, NSMinY(vis), f.size.width, vis.size.height);
        expect("shown, resizable, taller than the visible frame", [a frame], want);

        // A subclass that returns the frame it is given.
        passThrough = YES;
        f = [a frame];
        f.origin.y = top + 16 - f.size.height;
        [a setFrame: f display: YES];
        expect("shown, the subclass's constrained frame is used", [a frame], f);
        passThrough = NO;
        [a orderOut: nil];

        // Shown, not resizable and taller than the visible frame.
        CountingWindow *h = titled(NO);
        [h orderFront: nil];
        spin(0.3);
        f = [h frame];
        f.size.height = vis.size.height + 100;
        f.origin.y = NSMinY(vis) - 50;
        [h setFrame: f display: YES];
        want = f;
        want.origin.y = top - f.size.height;
        expect("shown, not resizable, taller than the visible frame", [h frame], want);
        [h orderOut: nil];

        // A titled window 6 points below the top that becomes the main window of an application with a main menu.
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        NSMenuItem *item = [menu addItemWithTitle: @"Probe" action: NULL keyEquivalent: @""];
        [item setSubmenu: [[NSMenu alloc] initWithTitle: @"Probe"]];
        [NSApp setMainMenu: menu];
        CountingWindow *m = titled(YES);
        f = [m frame];
        f.origin.y = top - 6 - f.size.height;
        [m setFrame: f display: NO];
        [m makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        spin(2);
        printf("main window frame %s, main %d\n", [NSStringFromRect([m frame]) UTF8String], [m isMainWindow]);
        expectTrue("the main window's top edge is on the visible frame", NSMaxY([m frame]) <= top + 0.5);
        [m orderOut: nil];
    }
    printf("%d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
