/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// This probe moves and restores the cursor. Run in a private X11 display or an
// owned native graphical session.
extern uint32_t CGSMainConnectionID(void);
extern CGError CGSGetCurrentCursorLocation(uint32_t cid, CGPoint *outLocation);

static int matches(CGPoint point, CGPoint expected)
{
    return fabs(point.x - expected.x) <= 1 && fabs(point.y - expected.y) <= 1;
}

static int verifyLocation(uint32_t connection, CGPoint target)
{
    if (CGWarpMouseCursorPosition(target) != kCGErrorSuccess)
        return 0;

    for (unsigned attempt = 0; attempt < 100; ++attempt) {
        CGPoint current;
        CGError error = CGSGetCurrentCursorLocation(connection, &current);
        if (error == kCGErrorSuccess && matches(current, target)) {
            CGEventRef event = CGEventCreate(NULL);
            if (!event)
                return 0;
            int agrees = matches(CGEventGetLocation(event), current);
            CFRelease(event);
            if (agrees)
                return 1;
        }
        usleep(10000);
    }
    fprintf(stderr, "Cursor did not reach %.0f, %.0f\n", target.x, target.y);
    return 0;
}

int main(int argc, char **argv)
{
    uint32_t connection = CGSMainConnectionID();
    CGPoint original;
    if (!connection || CGSGetCurrentCursorLocation(connection, &original) != kCGErrorSuccess) {
        fputs("FAIL: no initial cursor location\n", stderr);
        return 1;
    }

    CGRect screen = CGDisplayBounds(CGMainDisplayID());
    CGPoint first = CGPointMake(CGRectGetMidX(screen), CGRectGetMidY(screen));
    CGPoint second = CGPointMake(first.x + 23, first.y + 31);
    int moved = CGRectContainsPoint(screen, second) &&
        verifyLocation(connection, first) && verifyLocation(connection, second);
    CGError restored = CGWarpMouseCursorPosition(original);
    if (!moved || restored != kCGErrorSuccess)
        return 1;

    puts("PASS: cursor SPI tracks the live pointer in global display coordinates");
    if (argc == 2 && strcmp(argv[1], "--darling-errors") == 0) {
        CGPoint untouched = CGPointMake(-17, -29);
        if (CGSGetCurrentCursorLocation(UINT32_MAX, &untouched) != kCGErrorInvalidConnection ||
            !CGPointEqualToPoint(untouched, CGPointMake(-17, -29)) ||
            CGSGetCurrentCursorLocation(connection, NULL) != kCGErrorIllegalArgument) {
            fputs("FAIL: Darling connection and output validation\n", stderr);
            return 1;
        }
        puts("PASS: invalid connection and NULL output return errors");
    }
    return 0;
}
