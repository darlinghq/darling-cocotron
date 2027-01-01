/* Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * What is on the screen, not only in the back buffer: a small layer that moves shows at its new place and no longer at
 * the old one, though only that part of the window is presented. Then another window covers the first one, whose layers
 * do not change, and goes away: the layers show again, although they have no reason of their own for a frame. An X
 * server without a compositor does not keep the pixels of the covered part.
 *
 * Exit 77: no window system, or the screen cannot be read.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [pool drain];
    }
}

// The colour on the screen at a point of the window: 0xRRGGBB, or -1.
static int shownAt(NSWindow *window, CGFloat x, CGFloat y) {
    NSRect frame = [window frame];
    CGFloat height = NSMaxY([[[NSScreen screens] objectAtIndex: 0] frame]);
    CGRect place = CGRectMake(floor(NSMinX(frame) + x), floor(height - NSMinY(frame) - y), 1, 1);
    CGImageRef screen = CGDisplayCreateImageForRect(CGMainDisplayID(), place);
    if (screen == NULL)
        return -1;
    unsigned char pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(bitmap, CGRectMake(0, 0, 1, 1), screen);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    CGImageRelease(screen);
    return pixel[0] << 16 | pixel[1] << 8 | pixel[2];
}

static BOOL looksLike(int color, int red, int green, int blue) {
    return color >= 0 && abs((color >> 16) - red) < 8 && abs((color >> 8 & 255) - green) < 8 && abs((color & 255) - blue) < 8;
}

// Waits for the colour, for a busy computer; one that never comes is the failure.
static int shownSoon(NSWindow *window, CGFloat x, CGFloat y, int color) {
    int now = -1;
    for (int i = 0; i < 50; i++) {
        run(0.1);
        now = shownAt(window, x, y);
        if (looksLike(now, color >> 16, color >> 8 & 255, color & 255))
            break;
    }
    return now;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if ([NSApplication sharedApplication] == nil || [NSScreen mainScreen] == nil)
        return 77;
    NSRect rect = NSMakeRect(120, 120, 240, 180);
    NSWindow *window = [[NSWindow alloc] initWithContentRect: rect styleMask: NSBorderlessWindowMask backing: NSBackingStoreBuffered defer: NO];
    NSView *view = [window contentView];
    [view setWantsLayer: YES];
    CGColorRef blue = CGColorCreateGenericRGB(0, 0.2, 1, 1);
    [CATransaction setDisableActions: YES];
    [view layer].backgroundColor = blue;
    CGColorRelease(blue);
    [window orderFront: nil];
    const CGFloat x = 120, y = 90;
    if (shownAt(window, x, y) == -1)
        return 77;
    int before = shownSoon(window, x, y, 0x0033ff);
    int failures = 0;
    CALayer *small = [CALayer layer];
    CGColorRef green = CGColorCreateGenericRGB(0, 1, 0, 1);
    small.backgroundColor = green;
    CGColorRelease(green);
    [[view layer] addSublayer: small];
    for (int i = 0; i < 6; i++) {
        [CATransaction setDisableActions: YES];
        small.frame = CGRectMake(20 + 30 * i, 15 + 10 * i, 12, 8);
        int now = shownSoon(window, 26 + 30 * i, 19 + 10 * i, 0x00ff00);
        int old = i > 0 ? shownSoon(window, 26 + 30 * (i - 1), 19 + 10 * (i - 1), 0x0033ff) : 0x0033ff;
        if (!looksLike(now, 0, 255, 0) || !looksLike(old, 0, 51, 255)) {
            printf("move %d: %06x at the new place, %06x at the old one\n", i, now, old);
            failures++;
        }
    }
    NSWindow *cover = [[NSWindow alloc] initWithContentRect: rect styleMask: NSBorderlessWindowMask backing: NSBackingStoreBuffered defer: NO];
    [cover setLevel: NSFloatingWindowLevel];
    [cover setBackgroundColor: [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1]];
    for (int i = 0; i < 3; i++) {
        [cover orderFront: nil];
        int covered = shownSoon(window, x, y, 0xff0000);
        [cover orderOut: nil];
        int after = shownSoon(window, x, y, 0x0033ff);
        printf("%06x, covered %06x, uncovered %06x\n", before, covered, after);
        if (!looksLike(before, 0, 51, 255) || !looksLike(covered, 255, 0, 0) || !looksLike(after, 0, 51, 255))
            failures++;
    }
    puts(failures ? "FAIL" : "PASS");
    [pool drain];
    return failures != 0;
}
