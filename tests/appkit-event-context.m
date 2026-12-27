// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// -[NSEvent context] is the graphics context the event was made with, for every kind of event, and nil without one. A copy
// has the same one.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(const char *what, BOOL ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static NSEvent *event(int kind, NSGraphicsContext *context) {
    switch (kind) {
    case 0:
        return [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                              windowNumber: 0 context: context eventNumber: 0 clickCount: 1 pressure: 1];
    case 1:
        return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                            windowNumber: 0 context: context characters: @"a" charactersIgnoringModifiers: @"a"
                               isARepeat: NO keyCode: 0];
    case 2:
        return [NSEvent otherEventWithType: NSEventTypeApplicationDefined location: NSZeroPoint modifierFlags: 0 timestamp: 0
                              windowNumber: 0 context: context subtype: 0 data1: 0 data2: 0];
    default:
        return [NSEvent enterExitEventWithType: NSEventTypeMouseEntered location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                  windowNumber: 0 context: context eventNumber: 0 trackingNumber: 0 userData: NULL];
    }
}

int main(void) {
    const char *names[] = {"a mouse event", "a key event", "an application event", "an enter event"};
    char what[100];

    setbuf(stdout, NULL);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSGraphicsContext *context = [[NSGraphicsContext alloc] init];
        for (int kind = 0; kind < 4; kind++) {
            @try {
                snprintf(what, sizeof(what), "%s without a context has none", names[kind]);
                expect(what, [event(kind, nil) context] == nil);
                snprintf(what, sizeof(what), "%s has the context it was made with", names[kind]);
                expect(what, [event(kind, context) context] == context);
                snprintf(what, sizeof(what), "a copy of %s has the same context", names[kind]);
                expect(what, [[[event(kind, context) copy] autorelease] context] == context);
            } @catch (NSException *e) {
                printf("%s\n", [[e reason] UTF8String]);
                expect(names[kind], NO);
            }
        }
        CGEventRef cgEvent = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointZero, kCGMouseButtonLeft);
        @try {
            expect("an event made from a CGEvent has no context", [[NSEvent eventWithCGEvent: cgEvent] context] == nil);
        } @catch (NSException *e) {
            expect("an event made from a CGEvent has no context", NO);
        }
        CFRelease(cgEvent);
        [context release];
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
