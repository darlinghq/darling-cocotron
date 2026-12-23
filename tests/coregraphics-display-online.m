// Copyright (C) 2026 Lubos Dolezel
// guest test: CGDisplayIsOnline is true for every display of CGGetOnlineDisplayList and for the main display, and
// not true for an identifier no display has (https://developer.apple.com/documentation/coregraphics/1455444-cgdisplayisonline).
// For that identifier macOS 26.7.3 returns -1 rather than false, so the check only requires a result other than true.
// Needs a display. Build: clang -framework CoreGraphics coregraphics-display-online.m
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void)
{
    CGDirectDisplayID displays[32];
    uint32_t count = 0;
    CHECK(CGGetOnlineDisplayList(32, displays, &count) == kCGErrorSuccess);
    CHECK(count >= 1);
    CGDirectDisplayID unused = 0x7fff1234;
    for (uint32_t i = 0; i < count; i++) {
        CHECK(CGDisplayIsOnline(displays[i]));
        if (displays[i] == unused)
            unused++;
    }
    CHECK(CGDisplayIsOnline(CGMainDisplayID()));
    CHECK(CGDisplayIsOnline(unused) != true);
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
