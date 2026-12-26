// Copyright (C) 2026 Lubos Dolezel
// guest test: CGDisplayIsOnline is true for every display of CGGetOnlineDisplayList and for the main display,
// and the null display is not
// (https://developer.apple.com/documentation/coregraphics/1454963-cgdisplayisonline).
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
    for (uint32_t i = 0; i < count; i++)
        CHECK(CGDisplayIsOnline(displays[i]));
    CHECK(CGDisplayIsOnline(CGMainDisplayID()));
    CHECK(!CGDisplayIsOnline(kCGNullDirectDisplay));
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
