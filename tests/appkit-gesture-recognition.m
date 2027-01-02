/*
 This file is part of Darling.

 Copyright (C) 2027 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// What the magnification, rotation and press gesture recognizers of a view send for the events of its window. The
// sequences are those of macOS 27.3 (black-box observation with this program). macOS 26.7.3 gives the same ones for a
// press; its recognizers ignore the made-up magnification and rotation events below.

#import <AppKit/AppKit.h>
#include <stdio.h>

static unsigned failures;

// A gesture event; AppKit has no public call that makes one.
@interface GestureTestEvent : NSEvent {
@public
    NSEventType _kind;
    NSEventPhase _step;
    double _amount;
    NSWindow *_target;
}
@end

@implementation GestureTestEvent
- (NSEventType) type {
    return _kind;
}
- (NSEventPhase) phase {
    return _step;
}
- (CGFloat) magnification {
    return _amount;
}
- (float) rotation {
    return _amount;
}
- (NSPoint) locationInWindow {
    return NSMakePoint(50, 50);
}
- (NSWindow *) window {
    return _target;
}
- (NSInteger) windowNumber {
    return [_target windowNumber];
}
- (NSTimeInterval) timestamp {
    return [[NSProcessInfo processInfo] systemUptime];
}
- (NSEventModifierFlags) modifierFlags {
    return 0;
}
- (NSSet *) touchesMatchingPhase: (NSTouchPhase) phase inView: (NSView *) view {
    return [NSSet set];
}
@end

@interface GestureTestRecorder : NSObject {
@public
    NSMutableString *_log;
}
- (void) fired: (NSGestureRecognizer *) recognizer;
@end

@implementation GestureTestRecorder
- (instancetype) init {
    if ((self = [super init]) != nil)
        _log = [[NSMutableString alloc] init];
    return self;
}

- (void) fired: (NSGestureRecognizer *) recognizer {
    [_log appendFormat: @"%ld", (long) [recognizer state]];
    if ([recognizer isKindOfClass: [NSMagnificationGestureRecognizer class]])
        [_log appendFormat: @"(%.2f)", [(NSMagnificationGestureRecognizer *) recognizer magnification]];
    if ([recognizer isKindOfClass: [NSRotationGestureRecognizer class]])
        [_log appendFormat: @"(%.3f)", [(NSRotationGestureRecognizer *) recognizer rotation]];
    [_log appendString: @" "];
}

- (void) dealloc {
    [_log release];
    [super dealloc];
}
@end

static NSWindow *window;
static GestureTestRecorder *recorder;

static void runFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void sendGesture(NSEventType type, NSEventPhase phase, double amount) {
    GestureTestEvent *event = [[[GestureTestEvent alloc] init] autorelease];
    event->_kind = type;
    event->_step = phase;
    event->_amount = amount;
    event->_target = window;
    [window sendEvent: event];
}

static void sendMouse(NSEventType type, CGFloat x) {
    [window sendEvent: [NSEvent mouseEventWithType: type location: NSMakePoint(x, 50) modifierFlags: 0
                                         timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [window windowNumber]
                                           context: nil eventNumber: 1 clickCount: 1 pressure: 1]];
}

static id begin(Class recognizerClass) {
    recorder = [[[GestureTestRecorder alloc] init] autorelease];
    NSGestureRecognizer *recognizer = [[[recognizerClass alloc] initWithTarget: recorder action: @selector(fired:)] autorelease];
    [[window contentView] addGestureRecognizer: recognizer];
    return recognizer;
}

static void finish(NSGestureRecognizer *recognizer, const char *name, NSString *expected) {
    runFor(0.05);
    if (![recorder->_log isEqualToString: expected]) {
        printf("FAIL: %s: %s, expected %s\n", name, [recorder->_log UTF8String], [expected UTF8String]);
        failures++;
    }
    if ([recognizer state] != NSGestureRecognizerStatePossible) {
        printf("FAIL: %s is in state %ld afterwards\n", name, (long) [recognizer state]);
        failures++;
    }
    [[window contentView] removeGestureRecognizer: recognizer];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200) styleMask: NSWindowStyleMaskBorderless
                                           backing: NSBackingStoreBuffered defer: NO];
    [window setAlphaValue: 0];
    [window orderBack: nil];
    runFor(0.2);

    NSMagnificationGestureRecognizer *magnify = begin([NSMagnificationGestureRecognizer class]);
    sendGesture(NSEventTypeMagnify, NSEventPhaseBegan, 0.1);
    sendGesture(NSEventTypeMagnify, NSEventPhaseChanged, 0.2);
    sendGesture(NSEventTypeMagnify, NSEventPhaseChanged, 0.3);
    sendGesture(NSEventTypeMagnify, NSEventPhaseChanged, 0);
    sendGesture(NSEventTypeMagnify, NSEventPhaseEnded, 0);
    finish(magnify, "magnification", @"1(0.10) 2(0.30) 2(0.60) 2(0.60) 3(0.60) ");

    magnify = begin([NSMagnificationGestureRecognizer class]);
    sendGesture(NSEventTypeMagnify, NSEventPhaseBegan, 0.1);
    sendGesture(NSEventTypeMagnify, NSEventPhaseChanged, 0.2);
    [magnify setMagnification: 0];
    sendGesture(NSEventTypeMagnify, NSEventPhaseChanged, 0.3);
    sendGesture(NSEventTypeMagnify, NSEventPhaseCancelled, 0);
    finish(magnify, "magnification, set in between and cancelled", @"1(0.10) 2(0.30) 2(0.30) 4(0.30) ");

    NSRotationGestureRecognizer *rotate = begin([NSRotationGestureRecognizer class]);
    sendGesture(NSEventTypeRotate, NSEventPhaseBegan, 1);
    sendGesture(NSEventTypeRotate, NSEventPhaseChanged, 10);
    sendGesture(NSEventTypeRotate, NSEventPhaseChanged, 20);
    sendGesture(NSEventTypeRotate, NSEventPhaseEnded, 0);
    finish(rotate, "rotation", @"1(0.017) 2(0.192) 2(0.541) 3(0.541) ");

    NSPressGestureRecognizer *press = begin([NSPressGestureRecognizer class]);
    sendMouse(NSEventTypeLeftMouseDown, 50);
    runFor([press minimumPressDuration] + 0.2);
    sendMouse(NSEventTypeLeftMouseDragged, 52);
    sendMouse(NSEventTypeLeftMouseDragged, 120);
    sendMouse(NSEventTypeLeftMouseUp, 120);
    finish(press, "press, then a long way", @"1 2 2 3 ");

    press = begin([NSPressGestureRecognizer class]);
    sendMouse(NSEventTypeLeftMouseDown, 50);
    sendMouse(NSEventTypeLeftMouseDragged, 120);
    runFor([press minimumPressDuration] + 0.2);
    sendMouse(NSEventTypeLeftMouseUp, 120);
    finish(press, "press that moves too early", @"");

    press = begin([NSPressGestureRecognizer class]);
    sendMouse(NSEventTypeLeftMouseDown, 50);
    sendMouse(NSEventTypeLeftMouseUp, 50);
    finish(press, "press that is too short", @"");

    [window orderOut: nil];
    [pool drain];
    if (failures != 0)
        return 1;
    puts("PASS: gesture recognizers");
    return 0;
}
