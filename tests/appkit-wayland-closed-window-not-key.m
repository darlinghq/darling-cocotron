// Copyright (C) 2026 Lubos Dolezel
//
// A window that is ordered out before the application has heard of the focus it got does not become the key window
// afterwards. A window that shows progress for a moment is one: with no visible key window the next click on the menu of
// the window below only made that one key. The focus is reported in a pass of the event handling of its own, so the
// window is ordered out between two of them. A window that is still fully transparent, to be faded in, gets no focus from the
// compositor and is reported in a pass of its own too.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CGSNativeConnection.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures, seen;

@interface Observer : NSObject
@end

@implementation Observer
+ (void) becameKey: (NSNotification *) notification {
    NSWindow *window = [notification object];

    seen++;
    if (![window isVisible]) {
        printf("FAIL: \"%s\" became key after it was ordered out\n", [[window title] UTF8String]);
        failures++;
    }
}
@end

static void pump(NSTimeInterval duration) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: duration];
    NSEvent *event;

    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]))
        [NSApp sendEvent: event];
}

static NSWindow *makeWindow(Class class, NSString *title, NSRect rect) {
    NSWindow *window = [[class alloc] initWithContentRect: rect
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered
                                                    defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setTitle: title];
    return window;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    if (getenv("WAYLAND_DISPLAY") == NULL) {
        printf("SKIP: not a Wayland session\n");
        return 0;
    }
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    [[NSNotificationCenter defaultCenter] addObserver: [Observer class]
                                             selector: @selector(becameKey:)
                                                 name: NSWindowDidBecomeKeyNotification
                                               object: nil];

    NSWindow *main = makeWindow([NSWindow class], @"main", NSMakeRect(100, 100, 600, 400));
    [main makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    pump(1.5);
    if (seen == 0) {
        printf("SKIP: the compositor does not give the window the focus\n");
        return 0;
    }

    for (int i = 0; i < 16; i++) {
        // The window before it had the keys and gives them back.
        NSWindow *before = makeWindow([NSPanel class], @"before", NSMakeRect(200, 200, 250, 150));
        [main addChildWindow: before ordered: NSWindowAbove];
        [before makeKeyAndOrderFront: nil];
        pump(0.3);
        [before orderOut: nil];
        [main makeKeyAndOrderFront: nil];

        NSWindow *brief = makeWindow([NSPanel class], @"brief", NSMakeRect(220, 220, 200, 100));
        if (i & 4)
            [main addChildWindow: brief ordered: NSWindowAbove];
        if (i >= 12)
            [brief setAlphaValue: 0];
        [brief makeKeyAndOrderFront: nil];
        for (int pass = 0; pass < i % 4; pass++)
            _CGSProcessNativeConnectionEvents();
        [brief orderOut: nil];
        [brief close];
        pump(0.3);
        if (![main isKeyWindow]) {
            printf("FAIL: the main window is not key again (%d)\n", i);
            failures++;
        }
        [main makeKeyAndOrderFront: nil];
        pump(0.1);
        [brief release];
        [before release];
    }
    [pool release];
    if (failures == 0)
        printf("PASS: appkit-wayland-closed-window-not-key\n");
    return failures != 0;
}
