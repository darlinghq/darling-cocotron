// Copyright (C) 2026 Lubos Dolezel
// Copyright (C) 2026 Georgii Dryndin (zitaker)
//
// QUIRK test: -[NSApplication _isRunningAppModal] is a private BOOL method (type encoding c16@0:8 on x86_64).
// Observed on macOS 15.8.3 (Intel), reported on darling-cocotron#2064: it is 0 outside a modal session, 1 right
// after beginModalSessionForWindow: (and after one runModalSession:), and 0 again after endModalSession:. It
// differs from _isRunningModal (see appkit-application-is-running-modal.m) in one state: with a sheet attached and
// no modal session it is 0, and with a sheet and a session it is 1. Checked here: the method exists, those states.
// Needs a window server: DARLING_APPKIT_BACKEND=x11 on Xvfb.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;

static BOOL isRunningModal(SEL selector) {
    return ((BOOL (*)(id, SEL)) objc_msgSend)(NSApp, selector);
}

static void expect(const char *what, BOOL got, BOOL want) {
    if (got != want) {
        failures++;
        printf("FAIL: %s: got %d, want %d\n", what, got, want);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        SEL selector = NSSelectorFromString(@"_isRunningAppModal");
        BOOL responds = [NSApp respondsToSelector: selector];
        expect("respondsToSelector:", responds, YES);
        if (responds) {
            expect("outside a modal session", isRunningModal(selector), NO);
            NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-10000, -10000, 100, 100)
                                                           styleMask: NSWindowStyleMaskBorderless
                                                             backing: NSBackingStoreBuffered
                                                               defer: YES];
            [window setAlphaValue: 0];
            [window setReleasedWhenClosed: NO];
            NSModalSession session = [NSApp beginModalSessionForWindow: window];
            expect("after beginModalSessionForWindow:", isRunningModal(selector), YES);
            [NSApp runModalSession: session];
            expect("after runModalSession:", isRunningModal(selector), YES);
            [NSApp endModalSession: session];
            [window orderOut: nil];
            expect("after endModalSession:", isRunningModal(selector), NO);

            // A sheet is not a modal session.
            NSWindow *host = [[NSWindow alloc] initWithContentRect: NSMakeRect(-10000, -10000, 200, 200)
                                                         styleMask: NSWindowStyleMaskTitled
                                                           backing: NSBackingStoreBuffered
                                                             defer: YES];
            NSWindow *sheet = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 50)
                                                          styleMask: NSWindowStyleMaskTitled
                                                            backing: NSBackingStoreBuffered
                                                              defer: YES];
            [host setReleasedWhenClosed: NO];
            [sheet setReleasedWhenClosed: NO];
            [NSApp beginSheet: sheet modalForWindow: host modalDelegate: nil didEndSelector: NULL contextInfo: NULL];
            expect("a sheet is attached, no session", isRunningModal(selector), NO);
            NSModalSession second = [NSApp beginModalSessionForWindow: window];
            expect("a sheet and a session", isRunningModal(selector), YES);
            [NSApp endModalSession: second];
            [window orderOut: nil];
            expect("the session has ended, the sheet is still attached", isRunningModal(selector), NO);
            [NSApp endSheet: sheet];
            [sheet orderOut: nil];
            [host orderOut: nil];
        }
    }
    if (failures == 0)
        puts("PASS: _isRunningAppModal tracks the modal session");
    return failures != 0;
}
