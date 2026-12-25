// Copyright (C) 2026 Lubos Dolezel
//
// Radio buttons of a program built against an SDK older than 10.8 are not grouped: with three radio buttons a, b
// and c in one superview with the same target and action, turning b on by -setState:, -performClick:,
// -setObjectValue:, -setIntValue:, -setIntegerValue: or the cell's -setState: leaves a on. A radio button that is
// on stays on when -performClick: is sent again. Black-box observation on macOS 10.14.4 of a program built against
// the 10.6 SDK; the same program built against the 10.8 or 10.14 SDK groups the radios (appkit-radio-autogroup.m).
// Build without an SDK version newer than 10.7 recorded (the default of Darling's guest-cc.sh records 10.6).
// No display needed. No ARC.
#import <AppKit/AppKit.h>
#include <stdint.h>
#include <stdio.h>

extern uint32_t dyld_get_program_sdk_version(void);

static int failures;

static void expect(BOOL ok, const char *what, NSButton *a, NSButton *b) {
    printf("%s: %s (a=%ld b=%ld)\n", ok ? "ok" : "FAIL", what, (long) [a state], (long) [b state]);
    if (!ok)
        failures++;
}

@interface OldSdkSink : NSObject {
@public
    int _count;
}
- (void) pick: (id) sender;
@end

@implementation OldSdkSink
- (void) pick: (id) sender {
    _count++;
}
@end

static NSButton *radio(NSView *parent, CGFloat y, id target) {
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(10, y, 80, 20)] autorelease];
    [button setButtonType: NSRadioButton];
    [button setTitle: @"x"];
    [button setTarget: target];
    [button setAction: @selector(pick:)];
    [parent addSubview: button];
    return button;
}

int main(void) {
    if (dyld_get_program_sdk_version() >= 0x000a0800) {
        printf("FAIL: setup: built against SDK %#x; this test needs an SDK older than 10.8\nrc=1\n",
               dyld_get_program_sdk_version());
        return 1;
    }
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        NSView *root = [window contentView];
        OldSdkSink *sink = [[[OldSdkSink alloc] init] autorelease];
        NSButton *a = radio(root, 10, sink), *b = radio(root, 40, sink), *c = radio(root, 70, sink);

#define RESET()                               \
    do {                                      \
        [a setState: NSControlStateValueOn];  \
        [b setState: NSControlStateValueOff]; \
        [c setState: NSControlStateValueOff]; \
    } while (0)

        RESET();
        [b setState: NSControlStateValueOn];
        expect([a state] == NSControlStateValueOn && [b state] == NSControlStateValueOn, "-setState: leaves a on", a, b);
        RESET();
        [b performClick: nil];
        expect([a state] == NSControlStateValueOn && [b state] == NSControlStateValueOn && sink->_count == 1,
               "-performClick: leaves a on and sends the action", a, b);
        RESET();
        [b setObjectValue: [NSNumber numberWithInt: 1]];
        expect([a state] == NSControlStateValueOn, "-setObjectValue: leaves a on", a, b);
        RESET();
        [b setIntValue: 1];
        expect([a state] == NSControlStateValueOn, "-setIntValue: leaves a on", a, b);
        RESET();
        [b setIntegerValue: 1];
        expect([a state] == NSControlStateValueOn, "-setIntegerValue: leaves a on", a, b);
        RESET();
        [[b cell] setState: NSControlStateValueOn];
        expect([a state] == NSControlStateValueOn, "the cell's -setState: leaves a on", a, b);

        [a setState: NSControlStateValueOff];
        [b setState: NSControlStateValueOn];
        [b performClick: nil];
        expect([b state] == NSControlStateValueOn && sink->_count == 2, "an on radio stays on when clicked again", a, b);

        [window release];
    }
    printf("%s: appkit-radio-autogroup-old-sdk failures=%d\nrc=%d\n", failures ? "FAIL" : "PASS", failures,
           failures != 0);
    return failures != 0;
}
