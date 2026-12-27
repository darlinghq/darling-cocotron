// Copyright (C) 2026 Darling contributors
//
// A gesture recognizer that fails between two events (a timer ran out, for one) is reset and gets the next press. A
// failed recognizer still ignores the rest of a press. Not run on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface Presses : NSGestureRecognizer {
@public
    int downs, ups, resets;
}
@end
@implementation Presses
- (void) mouseDown: (NSEvent *) event { downs++; }
- (void) mouseUp: (NSEvent *) event { ups++; }
- (void) reset { resets++; }
@end

static int failures;
static void expect(BOOL ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void send(NSWindow *window, NSEventType type) {
    [window sendEvent: [NSEvent mouseEventWithType: type location: NSMakePoint(50, 50) modifierFlags: 0 timestamp: 1
                                      windowNumber: [window windowNumber] context: nil eventNumber: 1 clickCount: 1
                                          pressure: 1]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSPanel *window = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                     styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered defer: NO];
        Presses *recognizer = [[Presses alloc] initWithTarget: nil action: NULL];
        [[window contentView] addGestureRecognizer: recognizer];

        send(window, NSEventTypeLeftMouseDown);
        send(window, NSEventTypeLeftMouseUp);
        expect(recognizer->downs == 1 && recognizer->ups == 1 && recognizer->resets == 0, "the first press");

        [recognizer setState: NSGestureRecognizerStateFailed];
        send(window, NSEventTypeLeftMouseDown);
        expect(recognizer->resets == 1, "the failed recognizer is reset");
        expect(recognizer->downs == 2, "it gets the next press");
        [recognizer setState: NSGestureRecognizerStateFailed];
        send(window, NSEventTypeLeftMouseUp);
        expect(recognizer->ups == 1, "a failed recognizer does not get the release");
    }
    printf("%s\n", failures ? "FAILED" : "PASS");
    return failures != 0;
}
