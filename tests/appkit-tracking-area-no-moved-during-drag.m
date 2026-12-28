// Copyright (C) 2026 Lubos Dolezel
//
// While a mouse button is held, an area with NSTrackingMouseMoved sends no mouseMoved: (the movement is a drag). The button
// is pressed with CGEventPost and the pointer moved with CGWarpMouseCursorPosition. Needs an X server with a window manager.
// Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static void pump(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

@interface Recorder : NSObject {
@public
    NSInteger moved;
}
@end
@implementation Recorder
- (void) mouseMoved: (NSEvent *) event {
    moved++;
}
@end

static NSWindow *window;
static CGFloat screenHeight;

static CGPoint pointAt(CGFloat x, CGFloat y) {
    NSPoint screen = [window convertBaseToScreen: NSMakePoint(x, y)];
    return CGPointMake(screen.x, screenHeight - screen.y);
}

static void button(CGEventType type, CGPoint at) {
    CGEventRef event = CGEventCreateMouseEvent(NULL, type, at, kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        screenHeight = [[NSScreen mainScreen] frame].size.height;
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        [NSApp activateIgnoringOtherApps: YES];
        [window makeKeyAndOrderFront: nil];
        pump(1.0);
        Recorder *recorder = [[Recorder alloc] init];
        NSTrackingArea *area = [[NSTrackingArea alloc]
                initWithRect: [[window contentView] bounds]
                     options: NSTrackingMouseMoved | NSTrackingActiveAlways
                       owner: recorder
                    userInfo: nil];
        [[window contentView] addTrackingArea: area];

        CGWarpMouseCursorPosition(pointAt(40, 40));
        pump(0.3);
        CGWarpMouseCursorPosition(pointAt(60, 60));
        pump(0.5);
        expect(recorder->moved > 0, "mouseMoved: without a button");

        button(kCGEventLeftMouseDown, pointAt(60, 60));
        pump(0.5);
        expect([NSEvent pressedMouseButtons] == 1, "the button is down");
        NSInteger before = recorder->moved;
        for (int i = 1; i <= 3; i++) {
            CGWarpMouseCursorPosition(pointAt(60 + 40 * i, 60));
            pump(0.3);
        }
        expect(recorder->moved == before, "no mouseMoved: while the button is held");

        button(kCGEventLeftMouseUp, pointAt(180, 60));
        pump(0.5);
        before = recorder->moved;
        CGWarpMouseCursorPosition(pointAt(100, 100));
        pump(0.5);
        expect(recorder->moved > before, "mouseMoved: again after the release");

        printf(failures ? "FAILED %d\n" : "PASS\n", failures);
    }
    return failures != 0;
}
