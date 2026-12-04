// Copyright (C) 2026 Lubos Dolezel
// guest test: CGDisplayIsActive is true for every display of CGGetActiveDisplayList and for the main display, which
// is one of them (https://developer.apple.com/documentation/coregraphics/1455640-cgdisplayisactive).
// Needs a display. Build: clang -framework CoreGraphics coregraphics-display-active.m
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void)
{
    CGDirectDisplayID displays[32];
    uint32_t count = 0;
    CHECK(CGGetActiveDisplayList(32, displays, &count) == kCGErrorSuccess);
    CHECK(count >= 1);
    for (uint32_t i = 0; i < count; i++)
        CHECK(CGDisplayIsActive(displays[i]));
    CHECK(CGDisplayIsActive(CGMainDisplayID()));
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
