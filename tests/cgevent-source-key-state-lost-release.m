// CFLAGS: -framework Foundation -framework AppKit -framework Carbon -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
//
// The hardware key state (CGEventSourceKeyState and the Carbon call GetKeys) of a key whose release the process never
// heard of: the keyboard focus was in another program (or nowhere) when the key was let go, so no key-up event reached
// the process. On macOS the state is the hardware's, whichever window has the focus, so once the process looks again the key
// is up; a key that stays down all the while is still down. A state that only followed the events the process saw would
// keep the first key down for ever (a game that waits for Return to be released, or one that reads the keys every frame,
// would see Return held for the rest of the run).
// Driven by cgevent-source-key-state-lost-release-x11.sh and -wayland.sh: the program prints READY once its window has the
// keyboard focus; the driver presses Return and N; the program prints SEEN when it sees both down, then waits ten seconds
// while the driver takes the keyboard focus away from the window, releases Return, and gives the focus back; N stays down
// until the program prints CHECKED. Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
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

static BOOL keyDownHID(CGKeyCode key) {
    return CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, key);
}

// Turns the run loop until the condition holds: YES when it did in time (30 seconds).
static BOOL waitFor(BOOL (^condition)(void)) {
    for (int i = 0; i < 3000; i++) {
        if (condition())
            return YES;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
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
        [window setTitle: @"key-state-lost-release"];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        expect(waitFor(^BOOL { return [window isKeyWindow]; }), "the window has the keyboard focus");
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1.0, false);
        expect(!keyDownGetKeys(kVK_Return) && !keyDownEventSource(kVK_Return) && !keyDownGetKeys(kVK_ANSI_N),
               "nothing is down at first");
        announce("READY");

        expect(waitFor(^BOOL { return keyDownEventSource(kVK_Return) && keyDownEventSource(kVK_ANSI_N); }),
               "Return and N are reported down");
        announce("SEEN");

        // In these ten seconds the driver takes the keyboard focus from the window, lets go of Return and gives the focus back,
        // while N stays down. The process hears of none of it but the focus changes (which a window system may even keep from
        // the framework, so the window is not asked about it).
        for (int i = 0; i < 1000; i++)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
        expect(waitFor(^BOOL { return [window isKeyWindow]; }), "the window has the keyboard focus");
        announce("BACK");
        // The driver let go of Return while the window had no focus, and still holds N.
        expect(waitFor(^BOOL { return !keyDownEventSource(kVK_Return); }),
               "CGEventSourceKeyState reports Return up (its release was never seen)");
        expect(!keyDownHID(kVK_Return), "the HID state reports it up too");
        expect(!keyDownGetKeys(kVK_Return), "GetKeys reports it up too");
        expect(keyDownEventSource(kVK_ANSI_N) && keyDownGetKeys(kVK_ANSI_N), "N, which is still held, is down");
        announce("CHECKED");
        if (failures) {
            printf("FAILED %d\n", failures);
            return 1;
        }
        printf("ALL PASSED\n");
    }
    return 0;
}
