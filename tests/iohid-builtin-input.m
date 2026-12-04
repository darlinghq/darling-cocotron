// CFLAGS: -framework Foundation -framework AppKit -framework IOKit
// Copyright (C) 2026 Lubos Dolezel
//
// The keyboard and the pointer of a machine whose input devices cannot be read (iokitd publishes a
// built-in keyboard and a built-in pointer then), as a program that looks at HID devices sees them
// while the user types and moves the mouse over the program's window: the keys, the buttons, the
// motion and the wheel the window system delivers are the values of the elements of those devices
// (value callbacks of IOHIDManager, IOHIDDeviceGetValue), as the values of a real keyboard and mouse
// would be.
// Driven by iohid-builtin-input-x11.sh and -wayland.sh: the program prints READY once its window has the
// keyboard focus, then asks for one thing at a time, each announced by a line, 20 seconds for each:
//   WAITKEY     the key A is held for a while (Keyboard page usage 4)
//   WAITSHIFT   the left shift key is held (usage 0xe1)
//   WAITKEYS    Return, Space, Up Arrow, Left Arrow, 1 and Escape are tapped in this order
//   WAITBUTTONS the left, then the right, then the middle button is clicked (Button page 1, 2, 3)
//   WAITMOVE    the pointer moves right and down; WAITMOVE2 it moves left and up
//   WAITSCROLL  the wheel turns up one detent, then down one
// A device that is not a built-in one (Built-In property) is not fed by the window system: the program
// prints SKIP then. Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <IOKit/hid/IOHIDLib.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

typedef struct {
    uint32_t page, usage;
    int64_t value;
    BOOL keyboard;
} Entry;

static Entry g_log[4096];
static int g_count;
static IOHIDDeviceRef g_keyboard, g_pointer;
static BOOL g_keyboardValueMatchesCallback = YES;

static void valueCallback(void *context, IOReturn result, void *sender, IOHIDValueRef value) {
    IOHIDElementRef element = IOHIDValueGetElement(value);
    IOHIDDeviceRef device = IOHIDElementGetDevice(element);

    if (g_count < 4096) {
        g_log[g_count].page = IOHIDElementGetUsagePage(element);
        g_log[g_count].usage = IOHIDElementGetUsage(element);
        g_log[g_count].value = IOHIDValueGetIntegerValue(value);
        g_log[g_count].keyboard = context != NULL;
        g_count++;
    }
    if (context != NULL) {
        IOHIDValueRef current = NULL;

        if (IOHIDDeviceGetValue(device, element, &current) != kIOReturnSuccess || current == NULL ||
            IOHIDValueGetIntegerValue(current) != IOHIDValueGetIntegerValue(value))
            g_keyboardValueMatchesCallback = NO;
    }
}

// The context of the callback is non-NULL for the keyboard manager
static IOHIDManagerRef makeManager(int page, int usage, void *context) {
    IOHIDManagerRef manager = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];

    dictionary[@kIOHIDDeviceUsagePageKey] = @(page);
    dictionary[@kIOHIDDeviceUsageKey] = @(usage);
    IOHIDManagerSetDeviceMatching(manager, (CFDictionaryRef) dictionary);
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    IOHIDManagerRegisterInputValueCallback(manager, valueCallback, context);
    IOHIDManagerOpen(manager, kIOHIDOptionsTypeNone);
    return manager;
}

static IOHIDDeviceRef firstBuiltIn(IOHIDManagerRef manager) {
    CFSetRef devices = IOHIDManagerCopyDevices(manager);
    IOHIDDeviceRef found = NULL;

    if (devices) {
        const void *values[64];
        CFIndex count = CFSetGetCount(devices);

        if (count > 64)
            count = 64;
        CFSetGetValues(devices, values);
        for (CFIndex i = 0; i < count && !found; i++)
            if (IOHIDDeviceGetProperty((IOHIDDeviceRef) values[i], CFSTR("Built-In")) == kCFBooleanTrue)
                found = (IOHIDDeviceRef) CFRetain(values[i]);
        CFRelease(devices);
    }
    return found;
}

// Turns the run loop for the time; the call returns at once when the loop has nothing to wait for
static void spin(double seconds) {
    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + seconds;

    do {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
        usleep(5000);
    } while (CFAbsoluteTimeGetCurrent() < end);
}

static void announce(const char *what) {
    printf("%s\n", what);
    fflush(stdout);
}

// Waits until the log, from entry `from`, has a value of the usage on the page with the value; the index, or -1
static int waitForValue(int from, uint32_t page, uint32_t usage, int64_t value) {
    for (int i = 0; i < 400; i++) {
        for (int j = from; j < g_count; j++)
            if (g_log[j].page == page && g_log[j].usage == usage && g_log[j].value == value)
                return j;
        spin(0.05);
    }
    return -1;
}

// The sum of the values of a usage in the log from `from`, after the log was quiet for a second
static int64_t sumAfterQuiet(int from, uint32_t page, uint32_t usage, int *quietCount) {
    int seen = g_count, quiet = 0;

    for (int i = 0; i < 400 && quiet < 20; i++) {
        spin(0.05);
        if (g_count != seen) {
            seen = g_count;
            quiet = 0;
        } else if (g_count > from) {
            quiet++;
        }
    }
    int64_t sum = 0;
    for (int j = from; j < g_count; j++)
        if (g_log[j].page == page && g_log[j].usage == usage)
            sum += g_log[j].value;
    *quietCount = g_count - from;
    return sum;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"iohid-builtin-input"];
        // The window system sends pointer motion over a window that has asked for it (X11)
        [window setAcceptsMouseMovedEvents: YES];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];

        IOHIDManagerRef keyboardManager = makeManager(kHIDPage_GenericDesktop, kHIDUsage_GD_Keyboard, (void *) 1);
        IOHIDManagerRef pointerManager = makeManager(kHIDPage_GenericDesktop, kHIDUsage_GD_Mouse, NULL);

        g_keyboard = firstBuiltIn(keyboardManager);
        g_pointer = firstBuiltIn(pointerManager);
        if (g_keyboard == NULL || g_pointer == NULL) {
            // No device at all is a failure (every machine has a keyboard and a pointer); real devices are not fed
            // by the window system and are not what this test is about
            CFSetRef keyboards = IOHIDManagerCopyDevices(keyboardManager), pointers = IOHIDManagerCopyDevices(pointerManager);
            BOOL none = keyboards == NULL || pointers == NULL;

            printf(none ? "FAIL the machine has no keyboard or no pointer\nFAILED 1\n" : "SKIP the keyboard or the pointer is a real device\n");
            return none ? 1 : 0;
        }

        double end = CFAbsoluteTimeGetCurrent() + 30;
        while (![window isKeyWindow] && CFAbsoluteTimeGetCurrent() < end)
            spin(0.05);
        spin(1.0);
        expect([window isKeyWindow], "the window has the keyboard focus");
        expect(g_count == 0, "no value arrived before anything was typed or moved");
        announce("READY");

        // A key held down: its element reads 1 while it is down, 0 after the release
        announce("WAITKEY");
        int down = waitForValue(0, kHIDPage_KeyboardOrKeypad, kHIDUsage_KeyboardA, 1);
        expect(down >= 0 && g_log[down].keyboard, "the key A arrives as the value 1 of the Keyboard page usage 4");
        int up = waitForValue(down < 0 ? 0 : down, kHIDPage_KeyboardOrKeypad, kHIDUsage_KeyboardA, 0);
        expect(up > down && down >= 0, "its release arrives as the value 0, after it");
        int count = 0;
        for (int i = 0; i < g_count; i++)
            if (g_log[i].usage == kHIDUsage_KeyboardA)
                count++;
        expect(count == 2, "a held key is one press and one release, not repeated");
        CFArrayRef elements = IOHIDDeviceCopyMatchingElements(g_keyboard, (CFDictionaryRef) @{
            @kIOHIDElementUsagePageKey: @(kHIDPage_KeyboardOrKeypad), @kIOHIDElementUsageKey: @(kHIDUsage_KeyboardA) }, 0);
        IOHIDValueRef value = NULL;
        expect(elements && CFArrayGetCount(elements) == 1 &&
               IOHIDDeviceGetValue(g_keyboard, (IOHIDElementRef) CFArrayGetValueAtIndex(elements, 0), &value) == kIOReturnSuccess &&
               value && IOHIDValueGetIntegerValue(value) == 0, "IOHIDDeviceGetValue reads the key as released");
        expect(g_keyboardValueMatchesCallback, "inside the callback IOHIDDeviceGetValue returns the value the callback got");
        int start = g_count;

        announce("WAITSHIFT");
        expect(waitForValue(start, kHIDPage_KeyboardOrKeypad, kHIDUsage_KeyboardLeftShift, 1) >= 0, "the left shift key arrives as usage 0xe1, value 1");
        expect(waitForValue(start, kHIDPage_KeyboardOrKeypad, kHIDUsage_KeyboardLeftShift, 0) >= 0, "and its release as 0");
        start = g_count;

        announce("WAITKEYS");
        static const uint32_t keys[] = { kHIDUsage_KeyboardReturnOrEnter, kHIDUsage_KeyboardSpacebar, kHIDUsage_KeyboardUpArrow,
            kHIDUsage_KeyboardLeftArrow, kHIDUsage_Keyboard1, kHIDUsage_KeyboardEscape };
        int from = start;
        BOOL ordered = YES;
        for (unsigned i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) {
            int pressed = waitForValue(from, kHIDPage_KeyboardOrKeypad, keys[i], 1);
            int released = pressed < 0 ? -1 : waitForValue(pressed, kHIDPage_KeyboardOrKeypad, keys[i], 0);
            char what[96];

            snprintf(what, sizeof what, "the key with the usage 0x%x is pressed and released", keys[i]);
            expect(pressed >= 0 && released > pressed, what);
            if (pressed < from || released < 0)
                ordered = NO;
            else
                from = released;
        }
        expect(ordered, "in the order they were typed");
        start = g_count;

        announce("WAITBUTTONS");
        for (uint32_t button = 1; button <= 3; button++) {
            int pressed = waitForValue(start, kHIDPage_Button, button, 1);
            int released = pressed < 0 ? -1 : waitForValue(pressed, kHIDPage_Button, button, 0);
            char what[96];

            snprintf(what, sizeof what, "button %u of the pointer is pressed and released", button);
            expect(pressed >= 0 && released > pressed && !g_log[pressed].keyboard, what);
            if (released >= 0)
                start = released;
        }
        start = g_count;

        announce("WAITMOVE");
        int entries;
        int64_t x = sumAfterQuiet(start, kHIDPage_GenericDesktop, kHIDUsage_GD_X, &entries);
        int64_t y = sumAfterQuiet(start, kHIDPage_GenericDesktop, kHIDUsage_GD_Y, &entries);
        printf("INFO moved right and down: x %lld, y %lld (%d values)\n", (long long) x, (long long) y, entries);
        expect(x > 0 && y > 0, "motion right and down is positive on X and on Y");
        expect(x >= 40 && x <= 80 && y >= 25 && y <= 55, "and as far as the pointer moved (60 and 40 points)");
        start = g_count;

        announce("WAITMOVE2");
        x = sumAfterQuiet(start, kHIDPage_GenericDesktop, kHIDUsage_GD_X, &entries);
        y = sumAfterQuiet(start, kHIDPage_GenericDesktop, kHIDUsage_GD_Y, &entries);
        printf("INFO moved left and up: x %lld, y %lld (%d values)\n", (long long) x, (long long) y, entries);
        expect(x < 0 && y < 0, "motion left and up is negative on X and on Y");
        expect(x >= -45 && x <= -15 && y >= -35 && y <= -10, "and as far as the pointer moved (30 and 20 points)");
        start = g_count;

        announce("WAITSCROLL");
        int firstWheel = -1, secondWheel = -1;
        for (int i = 0; i < 400 && secondWheel < 0; i++) {
            for (int j = start; j < g_count; j++) {
                if (g_log[j].page != kHIDPage_GenericDesktop || g_log[j].usage != kHIDUsage_GD_Wheel || g_log[j].value == 0)
                    continue;
                if (firstWheel < 0)
                    firstWheel = j;
                else if ((g_log[j].value > 0) != (g_log[firstWheel].value > 0))
                    secondWheel = j;
            }
            spin(0.05);
        }
        expect(firstWheel >= 0 && g_log[firstWheel].value > 0, "the wheel turned up arrives as a positive value of the Wheel usage");
        expect(secondWheel >= 0 && g_log[secondWheel].value < 0, "and turned down as a negative one");

        if (failures) {
            printf("FAILED %d\n", failures);
            return 1;
        }
        printf("ALL PASSED\n");
    }
    return 0;
}
