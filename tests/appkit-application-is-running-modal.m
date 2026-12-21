// Copyright (C) 2026 Lubos Dolezel
//
// -[NSApplication _isRunningModal] is a private BOOL method (Firefox's GeckoNSApplication calls it). Observed
// on macOS 26.1: it exists on NSApplication, has type encoding B16@0:8 (c16@0:8 on x86_64), is 0 outside a
// modal session, 1 right after beginModalSessionForWindow: (and after one runModalSession:), and 0 again
// after endModalSession:.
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
        SEL selector = NSSelectorFromString(@"_isRunningModal");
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
        }
    }
    if (failures == 0)
        puts("PASS: _isRunningModal tracks the modal session");
    return failures != 0;
}
