// Copyright (C) 2026 Lubos Dolezel
//
// CGContextConvertRectToDeviceSpace and CGContextConvertRectToUserSpace give the rectangle that holds the given one once it is
// put through the context's user-to-device transform (or its inverse), the box around the transformed corners, as
// CGRectApplyAffineTransform does. Reference: Apple's CGContext documentation of the two functions.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

static int near(CGFloat a, CGFloat b) {
    return fabs(a - b) < 1e-6;
}

static void expectRect(const char *what, CGRect got, CGRect want) {
    if (!near(got.origin.x, want.origin.x) || !near(got.origin.y, want.origin.y) ||
        !near(got.size.width, want.size.width) || !near(got.size.height, want.size.height)) {
        failures++;
        printf("FAIL %s: got {%g, %g, %g, %g}, expected {%g, %g, %g, %g}\n", what, got.origin.x, got.origin.y, got.size.width,
               got.size.height, want.origin.x, want.origin.y, want.size.width, want.size.height);
    }
}

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 100, 100, 8, 400, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (context == NULL) {
        printf("FAIL no bitmap context\n");
        return 1;
    }
    CGRect rect = CGRectMake(1, 2, 10, 20);

    // The values are those that macOS 10.14.4 (x86_64) gave for the same calls on a 100 by 100 bitmap context, whose device
    // space has its origin at the top left (the user-to-device transform flips y).
    expectRect("to device", CGContextConvertRectToDeviceSpace(context, rect), CGRectMake(1, 78, 10, 20));
    expectRect("to user", CGContextConvertRectToUserSpace(context, rect), CGRectMake(1, 78, 10, 20));

    // scale and translate: the rectangle follows the transform both ways
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, 5, 7);
    CGContextScaleCTM(context, 2, 3);
    CGRect device = CGContextConvertRectToDeviceSpace(context, rect);
    expectRect("scaled to device", device, CGRectMake(7, 27, 20, 60));
    expectRect("scaled to device, as CGRectApplyAffineTransform", device,
               CGRectApplyAffineTransform(rect, CGContextGetUserSpaceToDeviceSpaceTransform(context)));
    expectRect("scaled back to user", CGContextConvertRectToUserSpace(context, device), rect);
    CGContextRestoreGState(context);

    // a rotation gives the box around the turned rectangle
    CGContextSaveGState(context);
    CGContextRotateCTM(context, M_PI / 2);
    device = CGContextConvertRectToDeviceSpace(context, rect);
    expectRect("rotated to device", device, CGRectMake(-22, 89, 20, 10));
    expectRect("rotated back to user", CGContextConvertRectToUserSpace(context, device), rect);
    CGContextRotateCTM(context, -M_PI / 4);
    expectRect("45 degrees to device", CGContextConvertRectToDeviceSpace(context, CGRectMake(0, 0, 1, 1)),
               CGRectMake(-sqrt(0.5), 100 - 2 * sqrt(0.5), 2 * sqrt(0.5), 2 * sqrt(0.5)));
    CGContextRestoreGState(context);

    // a rectangle of negative size comes back with a positive one; the null rectangle stays null
    expectRect("negative size to device", CGContextConvertRectToDeviceSpace(context, CGRectMake(10, 10, -4, -6)), CGRectMake(6, 90, 4, 6));
    if (!CGRectIsNull(CGContextConvertRectToDeviceSpace(context, CGRectNull))) {
        failures++;
        printf("FAIL the null rectangle is not null in device space\n");
    }

    CGContextRelease(context);
    if (failures)
        return 1;
    printf("PASS cg-context-convert-rect\n");
    return 0;
}
