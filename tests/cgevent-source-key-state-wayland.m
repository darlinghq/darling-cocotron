// CFLAGS: -framework Foundation -framework AppKit -framework Carbon -framework ApplicationServices
// Copyright (C) 2026 Lubos Dolezel
//
// The state of the keyboard as the hardware state functions report it (CGEventSourceKeyState and the Carbon call
// GetKeys) on a window system whose seat tells the client about its keys (Wayland): a key the keyboard holds down is
// reported down for as long as it is held and up after, including a key that was already down when the window got the
// keyboard focus (the seat lists such keys in the focus event and sends no press for them), and keys nobody touches
// are up.
// Driven by cgevent-source-key-state-wayland.sh: the program prints READY and then watches the keyboard, polling like an
// application does, while the harness holds the key A (during which the window has no focus) and types the key B (with
// the focus), until both were seen down and up again or 25 seconds have passed.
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

// One look at the keyboard with the three ways of asking: which of the key codes are down
typedef struct {
    BOOL combined[128], hid[128], getKeys[128];
} Look;

static int downCount(const BOOL *keys, int *first) {
    int n = 0;
    for (int key = 0; key < 128; key++) {
        if (keys[key]) {
            if (n == 0)
                *first = key;
            n++;
        }
    }
    return n;
}

static void look(Look *l) {
    KeyMap map;
    GetKeys(map);
    for (CGKeyCode key = 0; key < 128; key++) {
        l->combined[key] = CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, key);
        l->hid[key] = CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, key);
        l->getKeys[key] = (((unsigned char *) map)[key >> 3] >> (key & 7)) & 1;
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

        Look l;
        look(&l);
        int first = -1;
        BOOL idleClean = downCount(l.combined, &first) == 0 && downCount(l.hid, &first) == 0 &&
                         downCount(l.getKeys, &first) == 0;
        printf("READY\n");
        fflush(stdout);

        // The harness holds A and then types B: each stretch in which some key is down is one episode.
        int episodes = 0, agreed = 0, single = 0, up = 0, expected = 0;
        static const int order[2] = {kVK_ANSI_A, kVK_ANSI_B};
        BOOL inEpisode = NO;
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 25];
        while (episodes < 2 || inEpisode) {
            if ([deadline timeIntervalSinceNow] <= 0)
                break;
            NSEvent *event = [app nextEventMatchingMask: NSEventMaskAny
                                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
                                                 inMode: NSDefaultRunLoopMode
                                                dequeue: YES];
            if (event != nil)
                [app sendEvent: event];
            look(&l);
            int k1 = -1, k2 = -1, k3 = -1;
            int n1 = downCount(l.combined, &k1), n2 = downCount(l.hid, &k2), n3 = downCount(l.getKeys, &k3);
            BOOL anyDown = n1 || n2 || n3;
            if (anyDown && !inEpisode) {
                inEpisode = YES;
                episodes++;
                // the three agree: the same single key is down in all of them
                if (n1 == 1 && n2 == 1 && n3 == 1 && k1 == k2 && k2 == k3)
                    agreed++;
                if (episodes <= 2 && k1 == order[episodes - 1] && k2 == k1 && k3 == k1)
                    expected++;
                if (n1 <= 1 && n2 <= 1 && n3 <= 1)
                    single++;
            } else if (!anyDown && inEpisode) {
                inEpisode = NO;
                up++;
            }
        }
        expect(idleClean, "no key is down before the keyboard is used");
        expect(episodes >= 1, "a key held down when the window got the focus is reported down");
        expect(episodes >= 2, "a key pressed while the window has the focus is reported down");
        expect(agreed == episodes && episodes > 0,
               "CGEventSourceKeyState (combined and HID state) and GetKeys report the same key");
        expect(expected == 2, "the keys are A and then B");
        expect(single == episodes && episodes > 0, "only the key the harness holds is reported down");
        expect(up == episodes && episodes > 0 && !inEpisode, "each key is reported up after it was released");
        printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    }
    return failures != 0;
}
