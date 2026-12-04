// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// ControlKeyActsAsCommand (a boolean of org.darlinghq.AppKit, off by default): Control+C, V and X without Command or
// Option arrive as Command+C, V and X; every other Control chord is unchanged. Run with the argument "ctrl" to set the
// preference. Prints READY, then "KEY <charactersIgnoringModifiers> <control> <command>" for each key down of the
// window "control-acts-as-command". A driver (tests/appkit-control-acts-as-command-wayland.sh, -x11.sh) types
// Ctrl+C, Ctrl+V, Ctrl+A; the program ends after 12 seconds and checks them.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static NSMutableArray *keys;

@interface KeyView : NSView
@end

@implementation KeyView
- (BOOL) acceptsFirstResponder { return YES; }
- (BOOL) performKeyEquivalent: (NSEvent *) event { return NO; }
- (void) keyDown: (NSEvent *) event {
    NSEventModifierFlags f = [event modifierFlags];
    NSString *line = [NSString stringWithFormat: @"%@ %d %d", [event charactersIgnoringModifiers],
                      (f & NSEventModifierFlagControl) != 0, (f & NSEventModifierFlagCommand) != 0];
    [keys addObject: line];
    printf("KEY %s\n", [line UTF8String]);
    fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL ctrlMode = argc > 1 && strcmp(argv[1], "ctrl") == 0;
        // The preference lives in the user's defaults, so the plain mode clears what an earlier run left.
        CFPreferencesSetAppValue(CFSTR("ControlKeyActsAsCommand"), ctrlMode ? kCFBooleanTrue : NULL,
                                 CFSTR("org.darlinghq.AppKit"));
        CFPreferencesAppSynchronize(CFSTR("org.darlinghq.AppKit"));
        keys = [[NSMutableArray alloc] init];
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"control-acts-as-command"];
        KeyView *view = [[[KeyView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
        [window setContentView: view];
        [window makeKeyAndOrderFront: nil];
        [app activateIgnoringOtherApps: YES];
        [window makeFirstResponder: view];
        printf("READY\n");
        fflush(stdout);
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 12];
        while ([end timeIntervalSinceNow] > 0) {
            NSEvent *event = [app nextEventMatchingMask: NSEventMaskAny
                                              untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                                 inMode: NSDefaultRunLoopMode
                                                dequeue: YES];
            if (event != nil)
                [app sendEvent: event];
        }
        // The driver typed Ctrl+C, Ctrl+V, Ctrl+A, in this order.
        int failures = 0;
        NSArray *expected = ctrlMode ? @[@"c 0 1", @"v 0 1", @"a 1 0"] : @[@"c 1 0", @"v 1 0", @"a 1 0"];
        if (![keys isEqualToArray: expected]) {
            printf("FAIL: got %s, expected %s\n", [[keys description] UTF8String], [[expected description] UTF8String]);
            failures++;
        }
        CFPreferencesSetAppValue(CFSTR("ControlKeyActsAsCommand"), NULL, CFSTR("org.darlinghq.AppKit"));
        CFPreferencesAppSynchronize(CFSTR("org.darlinghq.AppKit"));
        if (failures == 0)
            printf("PASS: control %s\n", ctrlMode ? "acts as command" : "stays control");
        return failures != 0;
    }
}
