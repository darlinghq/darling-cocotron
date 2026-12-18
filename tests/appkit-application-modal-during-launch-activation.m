// Copyright (C) 2026 Lubos Dolezel
//
// An application whose first window is shown, and whose first modal alert runs, while launching is still
// going on (here from applicationWillFinishLaunching:) is the active, front application and owns the menu
// bar while the alert is up, whether or not the window system ever gave it a keyboard. Observed on macOS
// 26.7.3: isActive, NSWorkspace.frontmostApplication and menuBarOwningApplication all name the
// application during the alert.
// Needs a window server: DARLING_APPKIT_BACKEND=x11 on Xvfb, or wayland on a compositor (a headless sway
// has no keyboard until a virtual one is made, which is the case this pins).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

@interface Delegate : NSObject <NSApplicationDelegate>
@end

static int failures;

@implementation Delegate
- (void) check: (NSTimer *) timer {
    NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
    pid_t me = getpid();
    if (![NSApp isActive]) { failures++; puts("FAIL: the application is not active during the alert"); }
    if ([[workspace frontmostApplication] processIdentifier] != me) {
        failures++;
        puts("FAIL: the application is not the frontmost application during the alert");
    }
    if ([[workspace menuBarOwningApplication] processIdentifier] != me) {
        failures++;
        puts("FAIL: the application does not own the menu bar during the alert");
    }
    [NSApp abortModal];
}

- (void) applicationWillFinishLaunching: (NSNotification *) notification {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window makeKeyAndOrderFront: nil];
    NSTimer *timer = [NSTimer timerWithTimeInterval: 2 target: self selector: @selector(check:) userInfo: nil repeats: NO];
    [[NSRunLoop mainRunLoop] addTimer: timer forMode: NSRunLoopCommonModes];
    NSAlert *alert = [[NSAlert alloc] init];
    [alert setMessageText: @"Question"];
    [alert addButtonWithTitle: @"OK"];
    [alert runModal];
    if (failures == 0)
        puts("PASS: active, frontmost and menu bar owner during a launch-time alert");
    exit(failures != 0);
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
