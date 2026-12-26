// Copyright (C) 2026 Darling Developers
//
// When a virtual keyboard attaches to a keyboardless Wayland seat (headless sway + wtype), delivers a key,
// and exits (wl_keyboard.leave followed by wl_seat.capabilities dropping keyboard), an application whose
// toplevel window remains activated must stay active, frontmost, menu bar owner, and keep its NSMenuBarWindow
// visible past NSMenuBarController's hide delay (0.5 s).
// Provenance: Wayland protocol (wl_seat.capabilities, wl_keyboard.leave) and xdg-shell activated state.
// Driven by tests/appkit-wayland-virtual-keyboard-menubar.sh.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
static BOOL sawKey;

static BOOL hasVisibleMenuBarWindow(void) {
    Class barClass = NSClassFromString(@"NSMenuBarWindow");
    if (barClass == Nil)
        return NO;
    for (NSWindow *window in [NSApp windows]) {
        if ([window isKindOfClass: barClass] && [window isVisible])
            return YES;
    }
    return NO;
}

static void checkOwnership(const char *when) {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    pid_t me = getpid();
    if (![NSApp isActive]) {
        failures++;
        printf("FAIL: not active (%s)\n", when);
    }
    if ([[workspace frontmostApplication] processIdentifier] != me) {
        failures++;
        printf("FAIL: not frontmostApplication (%s)\n", when);
    }
    if ([[workspace menuBarOwningApplication] processIdentifier] != me) {
        failures++;
        printf("FAIL: not menuBarOwningApplication (%s)\n", when);
    }
    if (!hasVisibleMenuBarWindow()) {
        failures++;
        printf("FAIL: NSMenuBarWindow not visible (%s)\n", when);
    }
    fflush(stdout);
}

@interface KeyCaptureView : NSView
@end

@implementation KeyCaptureView
- (BOOL) acceptsFirstResponder {
    return YES;
}

- (void) keyDown: (NSEvent *) event {
    (void) event;
    if (sawKey)
        return;
    sawKey = YES;
    puts("KEY_RECEIVED");
    fflush(stdout);
    NSTimer *timer = [NSTimer timerWithTimeInterval: 1.5
                                             target: [NSApp delegate]
                                           selector: @selector(checkAfterVirtualKeyboardExit:)
                                           userInfo: nil
                                            repeats: NO];
    [[NSRunLoop mainRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
}
@end

@interface Delegate : NSObject <NSApplicationDelegate> {
    NSWindow *_window;
    BOOL _readyPrinted;
}
@end

@implementation Delegate
- (void) checkAfterVirtualKeyboardExit: (NSTimer *) timer {
    (void) timer;
    checkOwnership("after virtual keyboard exit");
    if (failures == 0)
        puts("PASS: kept active, frontmost, menu bar owner, and visible NSMenuBarWindow");
    fflush(stdout);
    exit(failures != 0);
}

- (void) timedOut: (NSTimer *) timer {
    (void) timer;
    puts("FAIL: timed out waiting for virtual keyboard key event");
    fflush(stdout);
    exit(1);
}

- (void) checkReady: (NSTimer *) timer {
    (void) timer;
    if (_readyPrinted)
        return;
    int saved = failures;
    failures = 0;
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    pid_t me = getpid();
    BOOL ready = [NSApp isActive] &&
                 [[workspace frontmostApplication] processIdentifier] == me &&
                 [[workspace menuBarOwningApplication] processIdentifier] == me &&
                 hasVisibleMenuBarWindow();
    failures = saved;
    if (!ready) {
        NSTimer *retry = [NSTimer timerWithTimeInterval: 0.5
                                                  target: self
                                                selector: @selector(checkReady:)
                                                userInfo: nil
                                                 repeats: NO];
        [[NSRunLoop mainRunLoop] addTimer: retry forMode: NSRunLoopCommonModes];
        return;
    }
    _readyPrinted = YES;
    puts("READY");
    fflush(stdout);
}

- (void) applicationDidFinishLaunching: (NSNotification *) notification {
    (void) notification;
    _window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 480, 320)
                                          styleMask: NSTitledWindowMask | NSClosableWindowMask
                                            backing: NSBackingStoreBuffered
                                              defer: NO];
    [_window setTitle: @"vkbd-menubar"];
    KeyCaptureView *view = [[KeyCaptureView alloc] initWithFrame: NSMakeRect(0, 0, 480, 320)];
    [_window setContentView: view];
    [_window makeFirstResponder: view];
    [_window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];

    NSTimer *readyTimer = [NSTimer timerWithTimeInterval: 1.0
                                                  target: self
                                                selector: @selector(checkReady:)
                                                userInfo: nil
                                                 repeats: NO];
    [[NSRunLoop mainRunLoop] addTimer: readyTimer forMode: NSRunLoopCommonModes];

    NSTimer *watchdog = [NSTimer timerWithTimeInterval: 15.0
                                                target: self
                                              selector: @selector(timedOut:)
                                              userInfo: nil
                                               repeats: NO];
    [[NSRunLoop mainRunLoop] addTimer: watchdog forMode: NSRunLoopCommonModes];
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyRegular];
        Delegate *delegate = [[Delegate alloc] init];
        [app setDelegate: delegate];
        NSMenu *bar = [[NSMenu alloc] init];
        NSMenuItem *appItem = [[NSMenuItem alloc] init];
        [bar addItem: appItem];
        NSMenu *appMenu = [[NSMenu alloc] initWithTitle: @"Test"];
        [appMenu addItemWithTitle: @"Quit" action: @selector(terminate:) keyEquivalent: @"q"];
        [appItem setSubmenu: appMenu];
        [app setMainMenu: bar];
        [app run];
    }
    return 1;
}
