// Copyright (C) 2026 Lubos Dolezel
//
// Tracking areas get mouseEntered:, mouseMoved: and mouseExited: also in a window that does not accept mouse-moved
// events (the default), and such a window still queues no mouse-moved events of its own
// (https://developer.apple.com/documentation/appkit/nstrackingarea,
// https://developer.apple.com/documentation/appkit/nswindow/acceptsmousemovedevents). The pointer is moved with
// CGWarpMouseCursorPosition. Needs a display with a window manager. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static NSInteger queuedMoves;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static BOOL waitFor(BOOL (^condition)(void), NSTimeInterval timeout) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
    while (!condition()) {
        if ([end timeIntervalSinceNow] <= 0)
            return NO;
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if ([event type] == NSEventTypeMouseMoved)
            queuedMoves++;
        if (event != nil)
            [NSApp sendEvent: event];
    }
    return YES;
}

@interface Recorder : NSObject {
@public
    NSInteger entered, moved, exited;
}
@end
@implementation Recorder
- (void) mouseEntered: (NSEvent *) event {
    entered++;
}
- (void) mouseMoved: (NSEvent *) event {
    moved++;
}
- (void) mouseExited: (NSEvent *) event {
    exited++;
}
@end

static NSWindow *window;
static CGFloat screenHeight;

static void movePointer(CGFloat x, CGFloat y) {
    NSPoint screen = [window convertBaseToScreen: [[window contentView] convertPoint: NSMakePoint(x, y) toView: nil]];
    CGWarpMouseCursorPosition(CGPointMake(screen.x, screenHeight - screen.y));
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
        NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        [content addSubview: view];
        [window setContentView: content];
        [NSApp activateIgnoringOtherApps: YES];
        [window makeKeyAndOrderFront: nil];
        if (!waitFor(^BOOL { return [window isVisible]; }, 5.0)) {
            printf("FAILED\n");
            return 1;
        }
        movePointer(300, 250);
        waitFor(^BOOL { return NO; }, 1.0);
        Recorder *recorder = [[Recorder alloc] init];
        NSTrackingArea *area = [[NSTrackingArea alloc]
                initWithRect: [view bounds]
                     options: NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways
                       owner: recorder
                    userInfo: nil];
        [view addTrackingArea: area];
        expect(![window acceptsMouseMovedEvents], "the window does not accept mouse-moved events");
        queuedMoves = 0;

        movePointer(40, 40);
        expect(waitFor(^BOOL { return recorder->entered > 0; }, 3.0), "mouseEntered: arrives");
        movePointer(50, 50);
        expect(waitFor(^BOOL { return recorder->moved > 0; }, 3.0), "mouseMoved: arrives");
        movePointer(300, 250);
        expect(waitFor(^BOOL { return recorder->exited > 0; }, 3.0), "mouseExited: arrives");
        expect(queuedMoves == 0, "no mouse-moved event is queued for the window");

        printf(failures ? "FAILED %d\n" : "PASS\n", failures);
    }
    return failures != 0;
}
