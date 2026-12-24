// Copyright (C) 2026 Lubos Dolezel
//
// Releasing the last reference of a window is safe while its deallocation asks for the application's windows: no list
// made then keeps a pointer to the dead window. The program runs itself again with NSZombieEnabled, so that a message
// to a freed object stops it. Needs a display. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
static BOOL asked;
static void *released;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        @autoreleasepool {
            NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                                untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode
                                                  dequeue: YES];
            if (event != nil)
                [NSApp sendEvent: event];
        }
    }
}

// The window releases its content view while it is deallocated.
@interface AskingView : NSView
@end
@implementation AskingView
- (void) dealloc {
    // A list made now must not hold a window that is being deallocated.
    asked = [NSArray arrayWithArray: [NSApp windows]] != nil;
    [super dealloc];
}
@end

int main(int argc, char **argv) {
    if (getenv("NSZombieEnabled") == NULL) {
        setenv("NSZombieEnabled", "YES", 1);
        execv(argv[0], argv);
        printf("FAILED to run again\n");
        return 1;
    }
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        NSWindow *window;
        @autoreleasepool {
            window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                 styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
            [window setReleasedWhenClosed: NO];
            AskingView *view = [[AskingView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
            [window setContentView: view];
            [view release];
            [window makeKeyAndOrderFront: nil];
            spin(1.0);
            [window orderOut: nil];
            spin(0.5);
        }
        released = window;
        [window release];
        spin(1.0);
        expect(asked, "the window was deallocated and asked for the windows meanwhile");
        @autoreleasepool {
            expect([[NSApp windows] indexOfObjectIdenticalTo: released] == NSNotFound,
                   "the window left the application's list");
        }
        spin(0.5);
        printf(failures ? "FAILED %d\n" : "PASS\n", failures);
    }
    return failures != 0;
}
