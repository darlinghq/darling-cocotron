/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window of the window system made with CGSNewWindow (the Window Manager's kind) on Wayland: a client cannot place its
// toplevels, but one that is not on the screen has no place yet, so a new shape with a new origin is taken as it is asked
// for and CGSGetWindowBounds reports that origin. Once the window is shown, a move is refused (kCGErrorNotImplemented) and
// the origin stays; after it is ordered out, a move is taken again. The program prints FAIL lines and "RESULT failures=n".
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <CoreGraphics/CGSServerSPI.h>
#include <stdio.h>

static int failures;

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static CGError reshape(CGSConnectionID cid, CGSWindowID wid, CGRect rect) {
    CGSRegionRef region = NULL;
    if (CGSNewRegionWithRect(&rect, &region) != kCGErrorSuccess)
        return kCGErrorFailure;
    CGError error = CGSSetWindowShape(cid, wid, 0, 0, region);
    CGSRegionRelease(region);
    return error;
}

static void expectOrigin(CGSConnectionID cid, CGSWindowID wid, CGFloat x, CGFloat y, const char *when) {
    CGRect bounds = CGRectZero;
    if (CGSGetWindowBounds(cid, wid, &bounds) != kCGErrorSuccess) {
        printf("FAIL %s: CGSGetWindowBounds failed\n", when);
        failures++;
    } else if (bounds.origin.x != x || bounds.origin.y != y) {
        printf("FAIL %s: the origin is (%g, %g), expected (%g, %g)\n", when, bounds.origin.x, bounds.origin.y, x, y);
        failures++;
    }
}

static void expectError(CGError got, CGError expected, const char *what) {
    if (got != expected) {
        printf("FAIL %s: error %d, expected %d\n", what, (int) got, (int) expected);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        CGSConnectionID cid = CGSMainConnectionID();
        CGRect first = CGRectMake(100, 100, 200, 100);
        CGSRegionRef region = NULL;
        CGSWindowID wid = 0;

        if (CGSNewRegionWithRect(&first, &region) != kCGErrorSuccess || CGSNewWindow(cid, 0, 0, 0, region, &wid) != kCGErrorSuccess) {
            printf("RESULT failures=1 (no window)\n");
            return 1;
        }
        CGSRegionRelease(region);
        expectOrigin(cid, wid, 100, 100, "a new window");

        // not shown yet: the move and the new size are both taken
        expectError(reshape(cid, wid, CGRectMake(300, 250, 220, 120)), kCGErrorSuccess, "a move before the window is shown");
        expectOrigin(cid, wid, 300, 250, "after a move before the window is shown");

        CGSOrderWindow(cid, wid, kCGSOrderAbove, 0);
        spin(1.5);
        expectOrigin(cid, wid, 300, 250, "the shown window");

        // shown: the compositor has placed it, a move is refused and the requested origin stays
        expectError(reshape(cid, wid, CGRectMake(500, 400, 220, 120)), kCGErrorNotImplemented, "a move of the shown window");
        expectOrigin(cid, wid, 300, 250, "after a refused move");

        CGSOrderWindow(cid, wid, kCGSOrderOut, 0);
        spin(0.5);
        expectError(reshape(cid, wid, CGRectMake(120, 140, 220, 120)), kCGErrorSuccess, "a move after the window is ordered out");
        expectOrigin(cid, wid, 120, 140, "after a move of the ordered-out window");

        CGSReleaseWindow(cid, wid);
        printf("RESULT failures=%d\n", failures);
        return failures == 0 ? 0 : 1;
    }
}
