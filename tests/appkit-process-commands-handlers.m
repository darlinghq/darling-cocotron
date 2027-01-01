/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSRunningApplication hide], -unhide and -terminate run the handlers of the application they name like any other event
// of it: an exception goes to -reportException: and the application goes on, and the main dispatch queue is served while
// a termination waits for its answer (NSTerminateLater). The application sends the commands to itself. Where the system
// refuses to hide it (macOS does for a program outside a bundle), hiding is not checked.
// Usage: appkit-process-commands-handlers [raise]. With "raise", the question whether to terminate raises. This is a run
// of its own: macOS 26.7.3 does not ask again after that.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static NSMutableArray *reported;
static int failures;
static BOOL raises;

static void finish(void) {
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
}

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface CommandedApplication : NSApplication
@end

@implementation CommandedApplication
- (void) reportException: (NSException *) exception {
    [reported addObject: [exception reason]];
}
@end

@interface Delegate : NSObject
@end

@implementation Delegate
// Raises once: the application is hidden by the second command, so that it can be shown again.
- (void) applicationWillHide: (NSNotification *) note {
    static BOOL raised;
    if (raised)
        return;
    raised = YES;
    [NSException raise: NSGenericException format: @"hide"];
}

- (void) applicationWillUnhide: (NSNotification *) note {
    [NSException raise: NSGenericException format: @"unhide"];
}

- (NSApplicationTerminateReply) applicationShouldTerminate: (NSApplication *) sender {
    if (raises)
        [NSException raise: NSGenericException format: @"terminate"];
    dispatch_async(dispatch_get_main_queue(), ^{ [sender replyToApplicationShouldTerminate: YES]; });
    return NSTerminateLater;
}

- (void) applicationWillTerminate: (NSNotification *) note {
    expect(YES, "an answer from the main dispatch queue ends the application");
    finish();
}

- (void) next: (NSTimer *) timer {
    static int step;
    static BOOL hidden;
    NSRunningApplication *me = [NSRunningApplication currentApplication];

    switch (step++) {
    case 0:
        hidden = !raises && [me hide];
        break;
    case 1:
        if (hidden) {
            expect([reported containsObject: @"hide"], "an exception while hiding is reported");
            [me hide];
        }
        break;
    case 2:
        if (hidden)
            [me unhide];
        break;
    case 3:
        if (hidden)
            expect([reported containsObject: @"unhide"], "an exception while unhiding is reported");
        [me terminate];
        break;
    case 4:
        // Only an application whose delegate raised is still here.
        expect(raises && [reported containsObject: @"terminate"], "an exception while asked to terminate is reported");
        finish();
        exit(failures != 0);
    }
}
@end

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    raises = argc > 1 && strcmp(argv[1], "raise") == 0;
    alarm(20); // a termination that never gets its answer
    @autoreleasepool {
        reported = [NSMutableArray new];
        [CommandedApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        Delegate *delegate = [Delegate new];
        [NSApp setDelegate: (id) delegate];
        [NSTimer scheduledTimerWithTimeInterval: 1 target: delegate selector: @selector(next:) userInfo: nil repeats: YES];
        [NSApp run];
    }
    return 1;
}
