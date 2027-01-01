/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// An application without a window resigns when another process comes to the front. An exception of its
// applicationDidResignActive: goes to -reportException: and the application goes on, also the second time.
// The test starts itself as the other process. It takes the focus from other programs.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures, resigned, reported;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface RaisingApplication : NSApplication
@end

@implementation RaisingApplication
- (void) reportException: (NSException *) exception {
    if ([[exception reason] isEqualToString: @"resign"])
        reported++;
}
@end

@interface Delegate : NSObject
@end

@implementation Delegate
- (void) applicationDidResignActive: (NSNotification *) note {
    resigned++;
    [NSException raise: NSGenericException format: @"resign"];
}

- (void) next: (NSTimer *) timer {
    static int step;

    switch (step++) {
    case 0:
    case 3:
        [NSApp activateIgnoringOtherApps: YES];
        break;
    case 1:
    case 4:
        expect([NSApp isActive], "the application is active");
        [NSTask launchedTaskWithLaunchPath: [[NSBundle mainBundle] executablePath] arguments: @[ @"other" ]];
        break;
    case 2:
    case 5:
        expect(![NSApp isActive] && resigned == step / 3, "it resigns when another process comes to the front");
        expect(reported == step / 3, "the exception of its handler is reported");
        if (step < 6)
            break;
        printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
        exit(failures != 0);
    }
}

// The other process: comes to the front and ends before the next step of the first one.
- (void) comeToFront: (NSTimer *) timer {
    [NSApp activateIgnoringOtherApps: YES];
}
@end

int main(int argc, char **argv) {
    BOOL other = argc > 1 && strcmp(argv[1], "other") == 0;

    setvbuf(stdout, NULL, _IONBF, 0);
    alarm(other ? 4 : 40);
    @autoreleasepool {
        Delegate *delegate = [Delegate new];
        [RaisingApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        if (!other)
            [NSApp setDelegate: (id) delegate];
        [NSTimer scheduledTimerWithTimeInterval: other ? 0.5 : 3
                                         target: delegate
                                       selector: other ? @selector(comeToFront:) : @selector(next:)
                                       userInfo: nil
                                        repeats: !other];
        [NSApp run];
    }
    return 1;
}
