// CFLAGS: -framework Foundation -framework AppKit -framework Carbon -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
//
// The state of the keyboard and of the mouse buttons as the hardware state functions report it (CGEventSourceKeyState,
// CGEventSourceButtonState and the Carbon call GetKeys) for a program that polls them in a loop of its own and never
// turns the run loop (a wait for a key to be released, as a game does between two screens): a press and the release that
// follows are seen, as on macOS, where the window server keeps the state and not the program's event loop. A window
// system backend that only hears of the keys and buttons through events the process reads would show the state of the last
// time the run loop turned, and a program waiting for the release would wait for ever.
// Driven by cgevent-source-key-state-no-runloop-wayland.sh and -x11.sh: the program prints READY once its window has the
// keyboard focus, then asks for four things, each announced by a line, with 20 seconds for each: WAITKEY (the harness types
// the key B and the program polls without turning the run loop at all), WAITKEY2 (the key N: the run loop turns until the
// press is reported, as it does when a program polls between its events, and then stops while the program waits for the
// release), WAITBUTTON and WAITBUTTON2 (the same for a click of the left mouse button over the window).
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static BOOL keyDownGetKeys(CGKeyCode key) {
    KeyMap map;
    GetKeys(map);
    return (((unsigned char *) map)[key >> 3] >> (key & 7)) & 1;
}

static BOOL keyDownEventSource(CGKeyCode key) {
    return CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, key);
}

static BOOL buttonDown(void) {
    return CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft);
}

// Polls until the state is the one asked for: YES when it was reached in time. With turn, the run loop turns between the
// looks.
static BOOL waitFor(BOOL (^state)(void), BOOL wanted, BOOL turn) {
    for (int i = 0; i < 2000; i++) {
        if (state() == wanted)
            return YES;
        if (turn)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
        else
            usleep(10000);
    }
    return NO;
}

static void announce(const char *what) {
    printf("%s\n", what);
    fflush(stdout);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"key-state-no-runloop"];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        double end = CFAbsoluteTimeGetCurrent() + 30;
        while (![window isKeyWindow] && CFAbsoluteTimeGetCurrent() < end)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, false);
        expect([window isKeyWindow], "the window has the keyboard focus");
        expect(!keyDownGetKeys(kVK_ANSI_B) && !keyDownEventSource(kVK_ANSI_B) && !buttonDown(), "nothing is down at first");
        announce("READY");

        announce("WAITKEY");
        expect(waitFor(^BOOL { return keyDownGetKeys(kVK_ANSI_B); }, YES, NO), "GetKeys reports the key down without a turn of the run loop");
        expect(keyDownEventSource(kVK_ANSI_B), "CGEventSourceKeyState reports it down too");
        expect(waitFor(^BOOL { return keyDownGetKeys(kVK_ANSI_B); }, NO, NO), "GetKeys reports the key up after its release, without a turn of the run loop");
        expect(!keyDownEventSource(kVK_ANSI_B), "CGEventSourceKeyState reports it up too");

        announce("WAITKEY2");
        expect(waitFor(^BOOL { return keyDownGetKeys(kVK_ANSI_N); }, YES, YES), "GetKeys reports the second key down while the run loop turns");
        expect(waitFor(^BOOL { return keyDownGetKeys(kVK_ANSI_N); }, NO, NO), "GetKeys reports it up after its release, once the run loop stopped");
        expect(!keyDownEventSource(kVK_ANSI_N), "CGEventSourceKeyState reports it up too");

        announce("WAITBUTTON");
        expect(waitFor(^BOOL { return buttonDown(); }, YES, NO), "the left button is reported down without a turn of the run loop");
        expect(waitFor(^BOOL { return buttonDown(); }, NO, NO), "the left button is reported up after its release, without a turn of the run loop");

        announce("WAITBUTTON2");
        expect(waitFor(^BOOL { return buttonDown(); }, YES, YES), "the left button is reported down while the run loop turns");
        expect(waitFor(^BOOL { return buttonDown(); }, NO, NO), "the left button is reported up after its release, once the run loop stopped");
        if (failures) {
            printf("FAILED %d\n", failures);
            return 1;
        }
        printf("ALL PASSED\n");
    }
    return 0;
}
