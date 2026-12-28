/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * NSClickGestureRecognizer, fed mouse events through the event queue: how many
 * clicks, how far, how long and with which buttons. macOS 26.7.3 agrees with
 * every check. Needs a window server.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

@interface ClickView : NSView
@end

@implementation ClickView
- (BOOL) acceptsFirstMouse: (NSEvent *) event { return YES; }
// They end here, so that no one looks for a menu.
- (void) mouseDown: (NSEvent *) event {}
- (void) mouseDragged: (NSEvent *) event {}
- (void) mouseUp: (NSEvent *) event {}
- (void) rightMouseDown: (NSEvent *) event {}
- (void) rightMouseUp: (NSEvent *) event {}
@end

static NSWindow *window;
static ClickView *view;
static char trace[64]; // a dot for each event, and what the recognizers report

@interface Recorder : NSObject
@end

@implementation Recorder
- (void) one: (NSClickGestureRecognizer *) recognizer {
    NSPoint location = [recognizer locationInView: view];
    strlcat(trace, recognizer.state == NSGestureRecognizerStateEnded && location.y == 60 ? "1" : "?", sizeof trace);
}
- (void) two: (NSClickGestureRecognizer *) recognizer {
    strlcat(trace, "2", sizeof trace);
}
@end

static void run(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: nil inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
        [NSApp sendEvent: event];
}

static void post(NSEventType type, double x, int clicks)
{
    static int number;
    strlcat(trace, ".", sizeof trace);
    [NSApp postEvent: [NSEvent mouseEventWithType: type location: NSMakePoint(x, 110) modifierFlags: 0
                                        timestamp: [NSProcessInfo processInfo].systemUptime windowNumber: window.windowNumber
                                          context: nil eventNumber: ++number clickCount: clicks pressure: 1]
             atStart: NO];
    run(0.03);
}

static void click(int clicks)
{
    post(NSEventTypeLeftMouseDown, 100, clicks);
    post(NSEventTypeLeftMouseUp, 100, clicks);
}

typedef void (^Events)(void);

// A recognizer that needs the given number of clicks, with one for two clicks beside it if asked for.
enum { Alone, SecondLast, SecondFirst };
static void checkTrace(const char *what, const char *expected, int clicks, NSUInteger mask, int second, Events events)
{
    Recorder *recorder = [[[Recorder alloc] init] autorelease];
    NSClickGestureRecognizer *one = [[[NSClickGestureRecognizer alloc] initWithTarget: recorder action: @selector(one:)] autorelease];
    NSClickGestureRecognizer *two = [[[NSClickGestureRecognizer alloc] initWithTarget: recorder action: @selector(two:)] autorelease];
    one.numberOfClicksRequired = clicks;
    one.buttonMask = mask;
    two.numberOfClicksRequired = 2;
    if (second == SecondFirst)
        [view addGestureRecognizer: two];
    [view addGestureRecognizer: one];
    if (second == SecondLast)
        [view addGestureRecognizer: two];
    trace[0] = 0;
    events();
    run(0.7); // Longer than a double click takes.
    if (strcmp(trace, expected) != 0) {
        printf("FAIL: %s: %s, not %s\n", what, trace, expected);
        failures++;
    }
    [view removeGestureRecognizer: one];
    [view removeGestureRecognizer: two];
}

static void drag(double to)
{
    post(NSEventTypeLeftMouseDown, 100, 1);
    post(NSEventTypeLeftMouseDragged, to, 1);
    post(NSEventTypeLeftMouseUp, to, 1);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered defer: NO];
        view = [[ClickView alloc] initWithFrame: NSMakeRect(50, 50, 200, 200)];
        [window.contentView addSubview: view];
        [window makeKeyAndOrderFront: nil];
        run(1);

        NSClickGestureRecognizer *recognizer = [[[NSClickGestureRecognizer alloc] init] autorelease];
        if (recognizer.numberOfClicksRequired != 1 || recognizer.buttonMask != 1) {
            printf("FAIL: the defaults\n");
            failures++;
        }

        for (int isSet = 0; isSet < 2; isSet++) {
            if (isSet) {
                recognizer.numberOfClicksRequired = 2;
                recognizer.buttonMask = 6;
            }
            NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initRequiringSecureCoding: NO] autorelease];
            [recognizer encodeWithCoder: archiver];
            [archiver finishEncoding];
            NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingFromData: archiver.encodedData error: NULL] autorelease];
            unarchiver.requiresSecureCoding = NO;
            BOOL hasClicks = [unarchiver containsValueForKey: @"NSClickGestureRecognizer.numberOfClicksRequired"];
            BOOL hasMask = [unarchiver containsValueForKey: @"NSClickGestureRecognizer.buttonMask"];
            NSClickGestureRecognizer *copy = [[[NSClickGestureRecognizer alloc] initWithCoder: unarchiver] autorelease];
            if (hasClicks != isSet || hasMask != isSet || copy.numberOfClicksRequired != (isSet ? 2 : 1) || copy.buttonMask != (isSet ? 6 : 1)) {
                printf("FAIL: archive %d\n", isSet);
                failures++;
            }
        }

        Events twice = ^{ click(1); click(2); };
        checkTrace("a click", "..1", 1, 1, Alone, ^{ click(1); });
        checkTrace("two clicks", "..1..1", 1, 1, Alone, twice);
        checkTrace("one of two clicks", "..", 2, 1, Alone, ^{ click(1); });
        checkTrace("a double click", "....1", 2, 1, Alone, twice);
        checkTrace("two slow clicks", "....", 2, 1, Alone, ^{ click(1); run(0.7); click(1); });
        checkTrace("a triple click", "....1..", 2, 1, Alone, ^{ click(1); click(2); click(3); });
        checkTrace("a second click without a first", "..", 2, 1, Alone, ^{ click(2); });
        checkTrace("a click for both", "..1", 1, 1, SecondLast, ^{ click(1); });
        checkTrace("a double click for both", "..1..2", 1, 1, SecondLast, twice);
        checkTrace("a double click for both, in the other order", "..1..2", 1, 1, SecondFirst, twice);

        checkTrace("5 points away", "...1", 1, 1, Alone, ^{ drag(105); });
        checkTrace("7 points away", "...", 1, 1, Alone, ^{ drag(107); });
        checkTrace("there and back", "....", 1, 1, Alone, ^{
            post(NSEventTypeLeftMouseDown, 100, 1);
            post(NSEventTypeLeftMouseDragged, 160, 1);
            post(NSEventTypeLeftMouseDragged, 100, 1);
            post(NSEventTypeLeftMouseUp, 100, 1);
        });
        checkTrace("away without a drag", "..", 1, 1, Alone, ^{
            post(NSEventTypeLeftMouseDown, 100, 1);
            post(NSEventTypeLeftMouseUp, 160, 1);
        });
        checkTrace("out of the view", "...1", 1, 1, Alone, ^{
            post(NSEventTypeLeftMouseDown, 51, 1);
            post(NSEventTypeLeftMouseDragged, 49, 1);
            post(NSEventTypeLeftMouseUp, 49, 1);
        });
        checkTrace("a long press", "..", 1, 1, Alone, ^{
            post(NSEventTypeLeftMouseDown, 100, 1);
            run(1.5);
            post(NSEventTypeLeftMouseUp, 100, 1);
        });

        Events both = ^{
            post(NSEventTypeLeftMouseDown, 100, 1);
            post(NSEventTypeRightMouseDown, 100, 1);
            post(NSEventTypeLeftMouseUp, 100, 1);
            post(NSEventTypeRightMouseUp, 100, 1);
        };
        checkTrace("another button", "..", 1, 2, Alone, ^{ click(1); });
        checkTrace("one of two buttons", "..", 1, 3, Alone, ^{ click(1); });
        checkTrace("two buttons", "....1", 1, 3, Alone, both);
        checkTrace("settings that stay the same", "..1", 1, 1, Alone, ^{
            NSClickGestureRecognizer *pressed = [view.gestureRecognizers objectAtIndex: 0];
            post(NSEventTypeLeftMouseDown, 100, 1);
            pressed.enabled = YES;
            pressed.buttonMask = 1;
            post(NSEventTypeLeftMouseUp, 100, 1);
        });
        checkTrace("a disabled recognizer", "..", 1, 1, Alone, ^{
            [[view.gestureRecognizers objectAtIndex: 0] setEnabled: NO];
            click(1);
        });
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures ? 1 : 0;
}
