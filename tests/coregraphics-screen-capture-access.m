// Copyright (C) 2026 Lubos Dolezel
//
// CGPreflightScreenCaptureAccess() and CGRequestScreenCaptureAccess() agree with what a capture gives: Darling keeps no
// screen recording permission, so they say no only where the screen cannot be read (Wayland without the capture backend).
// Built with CAPTURE_BACKEND, the capture may still fail (no ScreenCast portal, or the user declines), so yes with no
// image is accepted. Needs a display (exit 77 without).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    if (getenv("DISPLAY") == NULL && getenv("WAYLAND_DISPLAY") == NULL) {
        printf("SKIP: no display\n");
        return 77;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 120, 80)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setBackgroundColor: [NSColor redColor]];
        [window makeKeyAndOrderFront: nil];
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 1];
        NSEvent *event;
        while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES]))
            [NSApp sendEvent: event];

        bool allowed = CGPreflightScreenCaptureAccess();
#ifdef CAPTURE_BACKEND
        CGRequestScreenCaptureAccess(); // the host may answer at once
#else
        CHECK(CGRequestScreenCaptureAccess() == allowed);
#endif
        CGImageRef image = CGDisplayCreateImageForRect(CGMainDisplayID(), CGRectMake(0, 0, 16, 16));
        CGImageRef own = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow,
            (CGWindowID) [window windowNumber], kCGWindowImageDefault);
        printf("screen capture access %d, screen image %d, own window image %d\n", allowed, image != NULL, own != NULL);
#ifdef CAPTURE_BACKEND
        if (image != NULL)
            CHECK(allowed);
#else
        CHECK(allowed == (image != NULL));
#endif
        // The Wayland backend keeps the contents of windows drawn through CGSWindow only: it has none of an NSWindow when
        // capture is off, or when the host gave no capture session.
        if (image != NULL)
            CHECK(own != NULL);
        CGImageRelease(image);
        CGImageRelease(own);
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
