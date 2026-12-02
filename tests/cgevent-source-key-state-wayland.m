// CFLAGS: -framework Foundation -framework AppKit -framework Carbon -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
//
// The state of the keyboard as the hardware state functions report it (CGEventSourceKeyState and the Carbon call
// GetKeys) on a window system whose seat tells the client about its keys (Wayland): a key the keyboard holds down is
// reported down for as long as it is held and up after, including a key that was already down when the window got the
// keyboard focus (the seat lists such keys in the focus event and sends no press for them), and keys nobody touches
// are up.
// Driven by cgevent-source-key-state-wayland.sh: the program prints READY and then watches the keys A (held while the
// window had no focus) and B (pressed while it has the focus), polling like an application does, until both were seen
// down and up again or 25 seconds have passed.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <ApplicationServices/ApplicationServices.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static BOOL getKeysDown(CGKeyCode key) {
    KeyMap map;
    GetKeys(map);
    return (((unsigned char *) map)[key >> 3] >> (key & 7)) & 1;
}

typedef struct {
    BOOL seenDown, upAfter;
    BOOL combinedWhenDown, hidWhenDown, getKeysWhenDown;
} Watch;

// Looks at the key once, with all three ways of asking
static void watch(Watch *w, CGKeyCode key) {
    BOOL combined = CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, key);
    BOOL hid = CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, key);
    BOOL getKeys = getKeysDown(key);
    if (!w->seenDown) {
        if (combined || hid || getKeys) {
            w->seenDown = YES;
            w->combinedWhenDown = combined;
            w->hidWhenDown = hid;
            w->getKeysWhenDown = getKeys;
        }
    } else if (!combined && !hid && !getKeys) {
        w->upAfter = YES;
    }
}

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"key-state-wayland"];
        [window makeKeyAndOrderFront: nil];
        [app finishLaunching];

        // Nothing is down before the harness types
        BOOL idleClean = YES;
        for (CGKeyCode key = 0; key < 128; key++)
            if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, key) || getKeysDown(key))
                idleClean = NO;
        printf("READY\n");
        fflush(stdout);

        Watch a = {0}, b = {0};
        BOOL strayKey = NO;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 25];
        while (!(a.upAfter && b.upAfter) && [deadline timeIntervalSinceNow] > 0) {
            NSEvent *event = [app nextEventMatchingMask: NSEventMaskAny
                                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
                                                 inMode: NSDefaultRunLoopMode
                                                dequeue: YES];
            if (event != nil)
                [app sendEvent: event];
            watch(&a, kVK_ANSI_A);
            watch(&b, kVK_ANSI_B);
            // keys the harness never touches
            for (CGKeyCode key = 0; key < 128; key++) {
                if (key == kVK_ANSI_A || key == kVK_ANSI_B)
                    continue;
                if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, key) || getKeysDown(key))
                    strayKey = YES;
            }
        }
        expect(idleClean, "no key is down before the keyboard is used");
        expect(a.seenDown, "a key held down when the window got the focus is reported down");
        expect(a.combinedWhenDown && a.hidWhenDown && a.getKeysWhenDown,
               "CGEventSourceKeyState (combined and HID state) and GetKeys agree that it is down");
        expect(a.upAfter, "it is reported up after it was released");
        expect(b.seenDown, "a key pressed while the window has the focus is reported down");
        expect(b.combinedWhenDown && b.hidWhenDown && b.getKeysWhenDown, "all three agree for it as well");
        expect(b.upAfter, "it is reported up after it was released");
        expect(!strayKey, "no other key is reported down");
        printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    }
    return failures != 0;
}
