// SPDX-License-Identifier: MIT
// Copyright (C) 2027 Lubos Dolezel
//
// A sheet has the keyboard while it is attached (NSWindow: -beginSheet:completionHandler: makes it the key window): it
// is key and stays key, and its window is key again when it ends. Two rounds, the second with a sheet
// attached to the sheet. Needs a display; on X11 run it with and without a window manager, which gives the focus only to
// windows it manages.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

// Runs the event loop until the window is key, at most five seconds
static BOOL becomesKey(NSWindow *window) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 5];
    do {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    } while (![window isKeyWindow] && [end timeIntervalSinceNow] > 0);
    return [window isKeyWindow];
}

static void settle(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
        [NSApp sendEvent: event];
}

static NSWindow *makeWindow(CGFloat width, CGFloat height) {
    NSWindow *window = [[[NSPanel alloc] initWithContentRect: NSMakeRect(100, 100, width, height)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 150, 22)] autorelease];
    [[window contentView] addSubview: field];
    [window setInitialFirstResponder: field];
    return window;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];

    NSWindow *parent = makeWindow(500, 400), *sheet = makeWindow(300, 200), *second = makeWindow(200, 100);
    [parent makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    expect(becomesKey(parent), "the window is key");

    for (int round = 0; round < 2; round++) {
        [parent beginSheet: sheet completionHandler: ^(NSModalResponse response) {}];
        expect(becomesKey(sheet), "the sheet is key");
        settle(1); // what the window system reports meanwhile does not take it away
        expect([sheet isKeyWindow] && ![parent isKeyWindow], "the sheet stays key");
        expect([NSApp isActive], "the application is active");
        [parent makeKeyAndOrderFront: nil];
        settle(0.5);
        expect([sheet isKeyWindow], "the sheet is key after its window was asked to be");

        if (round == 1) {
            [sheet beginSheet: second completionHandler: ^(NSModalResponse response) {}];
            expect(becomesKey(second), "a sheet on the sheet is key");
            [sheet endSheet: second];
            [second orderOut: nil];
            expect(becomesKey(sheet), "the first sheet is key again");
        }

        [parent endSheet: sheet];
        [sheet orderOut: nil];
        expect(becomesKey(parent), "the window is key after the sheet");
    }
    if (failures == 0)
        printf("PASS appkit-sheet-takes-keys\n");
    [pool drain];
    return failures != 0;
}
