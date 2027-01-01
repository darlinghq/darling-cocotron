// Copyright (C) 2026 Lubos Dolezel
//
// NSEvent conforms to NSCopying. -copy gives a new event of the same class with the same type and values (macOS 27.3,
// arm64 and x86_64: a distinct object, never the receiver), and the copy outlives the event it was made from. Events
// of every kind are copied: mouse, keyboard, application-defined and those made from a CGEvent.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, what) do { if (!(cond)) { printf("FAIL %s (line %d)\n", what, __LINE__); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK([NSEvent conformsToProtocol: @protocol(NSCopying)], "NSEvent conforms to NSCopying");

        NSEvent *mouse = [[NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(3, 4)
                                        modifierFlags: NSEventModifierFlagShift timestamp: 5 windowNumber: 0
                                              context: nil eventNumber: 7 clickCount: 2 pressure: 1] retain];
        NSEvent *copy = [mouse copy];
        CHECK(copy != nil && copy != mouse, "mouse: a new object");
        CHECK([copy class] == [mouse class], "mouse: the same class");
        [mouse release];
        CHECK([copy type] == NSEventTypeLeftMouseDown, "mouse: type");
        CHECK(NSEqualPoints([copy locationInWindow], NSMakePoint(3, 4)), "mouse: location");
        CHECK([copy modifierFlags] == NSEventModifierFlagShift, "mouse: modifier flags");
        CHECK([copy timestamp] == 5, "mouse: timestamp");
        CHECK([copy clickCount] == 2 && [copy eventNumber] == 7, "mouse: click count and event number");
        [copy release];

        NSEvent *key = [[NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                        timestamp: 1 windowNumber: 0 context: nil
                                       characters: [NSString stringWithFormat: @"%c", 'a']
                      charactersIgnoringModifiers: [NSString stringWithFormat: @"%c", 'A']
                                        isARepeat: YES keyCode: 12] retain];
        copy = [key copy];
        CHECK(copy != nil && copy != key && [copy class] == [key class], "key: a new object of the same class");
        [key release];
        @autoreleasepool {
            CHECK([[copy characters] isEqualToString: @"a"], "key: characters");
            CHECK([[copy charactersIgnoringModifiers] isEqualToString: @"A"], "key: characters ignoring modifiers");
            CHECK([copy isARepeat] && [copy keyCode] == 12, "key: repeat and key code");
        }
        [copy release];

        NSEvent *other = [NSEvent otherEventWithType: NSEventTypeApplicationDefined location: NSZeroPoint
                                       modifierFlags: 0 timestamp: 1 windowNumber: 0 context: nil
                                             subtype: 3 data1: 11 data2: 12];
        copy = [other copy];
        CHECK(copy != nil && copy != other && [copy class] == [other class], "other: a new object of the same class");
        CHECK([copy subtype] == 3 && [copy data1] == 11 && [copy data2] == 12, "other: subtype and data");
        [copy release];

        CGEventRef cg = CGEventCreateMouseEvent(NULL, kCGEventRightMouseDown, CGPointMake(10, 20), kCGMouseButtonRight);
        NSEvent *fromCG = [[NSEvent eventWithCGEvent: cg] retain];
        CFRelease(cg);
        copy = [fromCG copy];
        CHECK(copy != nil && copy != fromCG, "CGEvent: a new object");
        [fromCG release];
        CHECK([copy type] == NSEventTypeRightMouseDown, "CGEvent: type");
        CHECK([copy CGEvent] != NULL, "CGEvent: the copy has a CGEvent");
        [copy release];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
