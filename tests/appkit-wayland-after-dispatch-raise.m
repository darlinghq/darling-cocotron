/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Work the Wayland backend queued for after the event dispatch still runs when a call queued before it raises: the
// queue holds, among others, the configure that makes a window appear.
// Needs a compositor: run with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY set to the compositor's socket (a host
// path). Prints SKIP when the backend is not selected.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface NSObject (WaylandAfterDispatchProbe)
+ (id) currentDisplay;
- (void) performAfterDispatch: (void (^)(void)) block;
- (void) processPendingEvents;
@end

int main(void) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
            return 0;
        }
        [NSApplication sharedApplication];
        id display = [NSClassFromString(@"NSDisplay") currentDisplay];
        __block int before = 0, after = 0, caught = 0;
        [display performAfterDispatch: ^{ before++; }];
        [display performAfterDispatch: ^{ [NSException raise: NSGenericException format: @"expected by the test"]; }];
        [display performAfterDispatch: ^{ after++; }];
        [display performAfterDispatch: ^{ after++; }];
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5];
        while (after < 2 && [until timeIntervalSinceNow] > 0) {
            @try {
                [display processPendingEvents];
                [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                         beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
            } @catch (NSException *exception) {
                caught++;
            }
        }
        BOOL passed = before == 1 && after == 2 && caught == 1;
        if (!passed)
            fprintf(stderr, "FAIL: before %d, after %d, caught %d\n", before, after, caught);
        printf(passed ? "PASS\n" : "FAIL\n");
        return passed ? 0 : 1;
    }
}
