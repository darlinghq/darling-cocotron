// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// The client-side frame on Wayland draws the three window buttons only for a window that is closable, miniaturizable
// or resizable. A sheet or a titled window with none of these bits has no dots, and its title starts where they would
// be. The mask of a shown window is changed, and the presented buffer is read without asking for a redisplay.
// Needs a Wayland compositor (DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY). Prints PASS or FAIL lines.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

static int failures;
static id watched;
static NSMutableData *shot;
static size_t shotWidth, shotRowBytes;

static void expect(const char *window, const char *name, BOOL ok) {
    printf("%s %s: %s\n", ok ? "PASS" : "FAIL", window, name);
    if (!ok)
        failures++;
}

// Stands in for -[CGSWindowWayland presentBackingBytes:...] and keeps what the watched window presented last.
static BOOL (*present)(id, SEL, const void *, size_t, size_t, size_t, CGRect, BOOL, id);
static BOOL keepPresent(id self, SEL _cmd, const void *bytes, size_t width, size_t height, size_t rowBytes,
                        CGRect damage, BOOL opaque, id owner) {
    if (self == watched) {
        [shot setLength: 0];
        [shot appendBytes: bytes length: rowBytes * height];
        shotWidth = width;
        shotRowBytes = rowBytes;
    }
    return present(self, _cmd, bytes, width, height, rowBytes, damage, opaque, owner);
}

static void spin(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

// Points are measured from the top left of the surface: a 6 point border, then a 28 point title bar.
static const unsigned char *pixel(CGFloat scale, CGFloat x, CGFloat y) {
    size_t px = (size_t) (x * scale), py = (size_t) (y * scale);
    return (const unsigned char *) [shot bytes] + py * shotRowBytes + px * 4;
}

static int difference(const unsigned char *a, const unsigned char *b) {
    int most = 0;
    for (int i = 0; i < 3; i++)
        if (abs(a[i] - b[i]) > most)
            most = abs(a[i] - b[i]);
    return most;
}

// Whether anything in the title bar between two x positions stands out from the background.
static BOOL drawnBetween(CGFloat scale, const unsigned char *background, CGFloat from, CGFloat to) {
    for (CGFloat y = 9; y < 31; y += 1 / scale)
        for (CGFloat x = from; x < to; x += 1 / scale)
            if (difference(pixel(scale, x, y), background) > 60)
                return YES;
    return NO;
}

// Starts with an empty title, so that only the dots can be in the title bar, and leaves it empty. Nothing here asks
// for a redraw before the dots are read: after a mask change, the frame has to redraw by itself.
// dots: 0 for none, 1 for a red and two grey ones (a window that is only closable).
static void checkFrame(NSWindow *window, const char *name, int dots) {
    CGFloat surfaceWidth = [window frame].size.width + 12;
    if (shotWidth == 0) {
        expect(name, "the window presented", NO);
        return;
    }
    CGFloat scale = shotWidth / surfaceWidth;
    unsigned char background[4];
    memcpy(background, pixel(scale, surfaceWidth - 10, 20), 4);
    for (int i = 0; i < 3; i++) {
        const unsigned char *dot = pixel(scale, 19 + i * 20, 20);
        int most = MAX(dot[0], MAX(dot[1], dot[2])), least = MIN(dot[0], MIN(dot[1], dot[2]));
        char what[32];
        snprintf(what, sizeof(what), "dot %d", i);
        if (dots == 0)
            expect(name, what, difference(dot, background) < 20);
        else if (i == 0)
            expect(name, what, most - least > 80);
        else
            expect(name, what, difference(dot, background) > 40 && most - least < 20);
    }

    [window setTitle: @"MMMMMMMM"];
    spin(0.3);
    if (dots == 0) {
        expect(name, "the title starts at the left", drawnBetween(scale, background, 13, 30));
    } else {
        expect(name, "nothing between the dots and the title", !drawnBetween(scale, background, 67, 80));
        expect(name, "the title starts after the dots", drawnBetween(scale, background, 82, 106));
    }
    [window setTitle: @""];
    spin(0.3);
}

static NSWindow *show(NSWindowStyleMask mask) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                   styleMask: mask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setTitle: @""];
    [window makeKeyAndOrderFront: nil];
    spin(1);
    shotWidth = 0;
    id platform = [window performSelector: @selector(platformWindow)];
    Ivar ivar = class_getInstanceVariable([platform class], "_cgsWindow");
    watched = ivar != NULL ? object_getIvar(platform, ivar) : nil;
    // A new title presents the frame to the watched window.
    [window setTitle: @"M"];
    [window setTitle: @""];
    spin(0.3);
    return window;
}

int main(void) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            puts("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY");
            return 0;
        }
        alarm(60);
        setenv("DARLING_WAYLAND_DECORATIONS", "client", 1);
        [NSApplication sharedApplication];
        shot = [NSMutableData new];

        Class cgsClass = NSClassFromString(@"CGSWindowWayland");
        Method method = class_getInstanceMethod(cgsClass,
                NSSelectorFromString(@"presentBackingBytes:width:height:bytesPerRow:damage:opaque:owner:"));
        if (method == NULL) {
            puts("FAIL: no present method to watch");
            return 1;
        }
        present = (void *) method_setImplementation(method, (IMP) keepPresent);

        NSWindow *sheet = show(NSDocModalWindowMask);
        checkFrame(sheet, "sheet", 0);
        [sheet orderOut: nil];

        NSWindow *plain = show(NSWindowStyleMaskTitled);
        checkFrame(plain, "titled without buttons", 0);
        [plain orderOut: nil];

        NSWindow *window = show(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable);
        checkFrame(window, "closable", 1);
        [window setStyleMask: NSDocModalWindowMask];
        spin(1);
        checkFrame(window, "became a sheet", 0);
        [window setStyleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable];
        spin(1);
        checkFrame(window, "no longer a sheet", 1);
    }
    printf("SUMMARY failures=%d\n", failures);
    return failures != 0;
}
