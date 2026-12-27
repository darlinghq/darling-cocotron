// Copyright (C) 2026 Lubos Dolezel
//
// CGSCopyDisplayColorSpace(display, &space): the window-server spelling of CGDisplayCopyColorSpace. Observed on
// macOS 15.8.4 (arm64 and x86_64): the colour space is written through the second argument and the function
// returns 0; it succeeds for the main display and for ids that name no display (0, a connection id).
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CGSDisplaySPI.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static void checkDisplay(CGDirectDisplayID display)
{
    CGColorSpaceRef space = NULL;
    CHECK(CGSCopyDisplayColorSpace(display, &space) == kCGErrorSuccess);
    CHECK(space != NULL);
    if (space != NULL) {
        CHECK(CGColorSpaceGetModel(space) == kCGColorSpaceModelRGB);
        // retained for the caller: the same colour space that the public function returns
        CGColorSpaceRef pub = CGDisplayCopyColorSpace(display);
        CHECK(pub != NULL && CFEqual(space, pub));
        if (pub != NULL)
            CFRelease(pub);
        CFRelease(space);
    }
}

int main(void)
{
    checkDisplay(CGMainDisplayID());
    checkDisplay(0);
    checkDisplay(0x2d145b);

    CHECK(CGSCopyDisplayColorSpace(CGMainDisplayID(), NULL) == kCGErrorIllegalArgument);

    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
