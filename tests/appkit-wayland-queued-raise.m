/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// An exception in work that the Wayland connection runs for the framework above and the program reaches the caller of the
// run loop, where NSApplication reports it and goes on, and the connection goes on delivering events after it:
//  - in work queued outside a dispatch, which waits for a pass of its own (libdispatch would end the process for it);
//  - in work that runs after events arrived on the connection (its socket calls back again only when it is told to).
// Work queued outside a dispatch may turn the run loop itself, as menus and modal sessions do: what is queued meanwhile
// runs inside, in order.
// Needs a compositor: run with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY set to the compositor's socket (a host
// path). Prints SKIP when the backend is not selected.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface NSObject (WaylandQueuedRaiseProbe)
+ (id) currentDisplay;
- (void) performAfterDispatch: (void (^)(void)) block;
@end

extern id _CGSConnectionForID(uint32_t connection);
extern uint32_t CGSMainConnectionID(void);

static int caught;

static void turnFor(NSTimeInterval seconds, BOOL (^done)(void)) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while (!done() && [until timeIntervalSinceNow] > 0) {
        @try {
            [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                     beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        } @catch (NSException *exception) {
            caught++;
        }
    }
}

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", what);
    fflush(stdout);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
            return 0;
        }
        [NSApplication sharedApplication];
        id display = [NSClassFromString(@"NSDisplay") currentDisplay];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window orderFront: nil];

        // Work of the framework above that runs when events have arrived: here the compositor's answers to a new image
        // of the window. Nothing else is on its way after a second.
        int rounds = 0;
        for (; rounds < 3; rounds++) {
            turnFor(1, ^{ return NO; });
            __block BOOL raised = NO;
            [display performAfterDispatch: ^{
                raised = YES;
                [NSException raise: NSGenericException format: @"expected by the test"];
            }];
            caught = 0;
            [window display];
            turnFor(5, ^{ return raised; });
            if (!raised || caught != 1)
                break;
        }
        expect(rounds == 3, "events arrive again after an exception in the work that follows them");

        turnFor(1, ^{ return NO; });
        __block int after = 0;
        caught = 0;
        id connection = _CGSConnectionForID(CGSMainConnectionID());
        [connection performAfterDispatch: ^{ [NSException raise: NSGenericException format: @"expected by the test"]; }];
        [connection performAfterDispatch: ^{ after++; }];
        turnFor(5, ^{ return (BOOL) (after == 1); });
        expect(after == 1 && caught == 1, "an exception in work queued outside a dispatch reaches the caller of the run loop");

        NSMutableString *order = [NSMutableString string];
        __block BOOL done = NO;
        [connection performAfterDispatch: ^{
            [connection performAfterDispatch: ^{ [order appendString: @"1"]; }];
            [connection performAfterDispatch: ^{ [order appendString: @"2"]; }];
            dispatch_async(dispatch_get_main_queue(), ^{ [order appendString: @"m"]; });
            turnFor(5, ^{ return (BOOL) ([order length] == 3); });
            [order appendString: @"."];
            done = YES;
        }];
        turnFor(10, ^{ return done; });
        expect([order hasSuffix: @"."] && [order length] == 4 &&
                       [order rangeOfString: @"1"].location < [order rangeOfString: @"2"].location,
               "work queued in a nested run loop runs in it, in order, and so does the main queue");

        printf(failures == 0 ? "PASS\n" : "FAIL\n");
        return failures == 0 ? 0 : 1;
    }
}
