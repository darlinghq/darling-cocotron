/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>
#include <stdlib.h>

static void requireCondition(BOOL condition, const char *description)
{
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", description);
        exit(1);
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *back = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
        NSWindow *front = [[NSWindow alloc] initWithContentRect: NSMakeRect(130, 120, 200, 150)
            styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
        [back setReleasedWhenClosed: NO];
        [front setReleasedWhenClosed: NO];
        [back orderFrontRegardless];
        [front orderFrontRegardless];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];

        CGSConnectionID connection = CGSMainConnectionID();
        CGSWindowID backID = (CGSWindowID) [back windowNumber];
        CGSWindowID frontID = (CGSWindowID) [front windowNumber];
        CGRect frontBounds, backBounds;
        requireCondition(connection != 0 && frontID != 0 && backID != 0 && frontID != backID, "distinct registered windows");
        requireCondition(CGSGetScreenRectForWindow(connection, frontID, &frontBounds) == kCGErrorSuccess &&
              CGSGetScreenRectForWindow(connection, backID, &backBounds) == kCGErrorSuccess, "window bounds");
        CGRect overlap = CGRectIntersection(frontBounds, backBounds);
        requireCondition(!CGRectIsEmpty(overlap), "overlapping window bounds");
        CGPoint screenPoint = CGPointMake((int) CGRectGetMidX(overlap), (int) CGRectGetMidY(overlap));
        CGPoint local;
        CGSWindowID result;
        CGSConnectionID owner;

        requireCondition(CGSFindWindowAndOwner(connection, 0, kCGSOrderAbove, 0, &screenPoint, &local, &result, &owner)
              == kCGErrorSuccess && result == frontID && owner == connection, "frontmost window and owner");
        requireCondition(CGPointEqualToPoint(local, CGPointMake(screenPoint.x - frontBounds.origin.x,
                                                     screenPoint.y - frontBounds.origin.y)), "window-local point");
        requireCondition(CGSFindWindowAndOwner(connection, frontID, kCGSOrderBelow, 0, &screenPoint, &local, &result, &owner)
              == kCGErrorSuccess && result == backID && owner == connection, "strictly below the reference");
        requireCondition(CGSFindWindowAndOwner(connection, backID, kCGSOrderAbove, 0, &screenPoint, &local, &result, NULL)
              == kCGErrorSuccess && result == backID, "inclusive anchor and optional owner");
        requireCondition(CGSFindWindowAndOwner(connection, UINT32_MAX, kCGSOrderBelow, 0, &screenPoint, &local, &result, &owner)
              == kCGErrorSuccess && result == frontID && owner == connection, "unknown reference starts at the front");

        CGPoint outside = CGPointMake(100000, 100000);
        requireCondition(CGSFindWindowAndOwner(connection, 0, kCGSOrderAbove, 0, &outside, &local, &result, &owner)
              == kCGErrorSuccess && result == 0 && owner == 0 && CGPointEqualToPoint(outside, local),
              "empty hit preserves the screen point");
        requireCondition(CGSFindWindowAndOwner(0, 0, kCGSOrderAbove, 0, &screenPoint, &local, &result, &owner)
              == kCGErrorFailure, "invalid connection");
        [front close];
        [back close];
        [front release];
        [back release];
        puts("PASS: CGS window selection, relative order, local coordinates and owner");
    }
    return 0;
}
