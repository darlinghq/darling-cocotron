// CFLAGS: -framework Foundation -framework ApplicationServices
// Copyright (C) 2026 Darling contributors
// Guest test: CGEventSourceFlagsState does not report a modifier only because an event of the window system carried it
// (a pointer event made while the keyboard was elsewhere does), and does report the flags of an event the program
// posted. Run with nobody at the keyboard.
#include <ApplicationServices/ApplicationServices.h>
#include <stdio.h>
#include <unistd.h>

// What the backends post their input with.
extern void _CGSEventStreamPost(CGEventRef event);

static int failures;
#define CHECK(what) do { if (!(what)) { printf("FAIL line %d: %s\n", __LINE__, #what); failures++; } } while (0)

static void move(void (*post)(CGEventRef), CGEventSourceRef source) {
    CGEventRef event = CGEventCreateMouseEvent(source, kCGEventMouseMoved, CGPointMake(10, 10), kCGMouseButtonLeft);
    CGEventSetFlags(event, kCGEventFlagMaskShift);
    post(event);
    CFRelease(event);
    usleep(100000);
}
static void postByProgram(CGEventRef event) {
    CGEventPost(kCGHIDEventTap, event);
}
static int shift(CGEventSourceStateID state) {
    return (CGEventSourceFlagsState(state) & kCGEventFlagMaskShift) != 0;
}

int main(void) {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStateHIDSystemState);
    move(_CGSEventStreamPost, source);
    CHECK(!shift(kCGEventSourceStateHIDSystemState));
    CHECK(!shift(kCGEventSourceStateCombinedSessionState));
    move(postByProgram, source);
    CHECK(shift(kCGEventSourceStateHIDSystemState));
    CHECK(shift(kCGEventSourceStateCombinedSessionState));
    CFRelease(source);
    printf("%s (%d failures)\n", failures ? "FAILED" : "ALL PASSED", failures);
    return failures != 0;
}
