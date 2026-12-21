// Copyright (C) 2026 Lubos Dolezel
//
// -[NSApplication _isRunningAppModal] is a private BOOL method that Firefox's GeckoNSApplication calls. It must be
// there, and it must give what _isRunningModal gives (see appkit-application-is-running-modal.m): 0 outside a modal
// session, 1 right after beginModalSessionForWindow: (and after one runModalSession:), and 0 again after
// endModalSession:. No observation of macOS itself.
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
        }
    }
    if (failures == 0)
        puts("PASS: _isRunningAppModal tracks the modal session");
    return failures != 0;
}
