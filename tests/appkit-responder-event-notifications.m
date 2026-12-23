// Copyright (C) 2026 Lubos Dolezel
//
// SPI that WebKit's WebView sends to its window, so a WebView in a window (or in a nib with one) needs it.
// Same results on macOS 26.7.3:
// - the application, windows and views respond to -_setShouldPostEventNotifications:, and it returns;
// - a window that is not key reports NO for -_hasKeyAppearance;
// - a new window reports YES for -_needsToResetDragMargins, which keeps the value it is set to, NO for
//   -_wrapsCarbonWindow and 0 for -_childWindowOrderingPriority;
// - -_disableDelayedWindowDisplay, -_enableDelayedWindowDisplay, -_enableScreenUpdatesIfNeeded and
//   -_setForceActiveControls: return;
// - inside -resignFirstResponder, -_newFirstResponderAfterResigning is the responder -makeFirstResponder: was
//   passed (nil too); inside -becomeFirstResponder, -_oldFirstResponderBeforeBecoming is the previous first
//   responder, the window itself at first.
// Build: clang -framework AppKit appkit-responder-event-notifications.m
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int fail;

static void expect(BOOL ok, const char *what) {
    if (!ok) {
        printf("FAIL: %s\n", what);
        fail = 1;
    }
}

static id send0(id object, const char *name) {
    return ((id (*)(id, SEL)) objc_msgSend)(object, sel_registerName(name));
}

static BOOL sendBool(id object, const char *name) {
    return ((BOOL (*)(id, SEL)) objc_msgSend)(object, sel_registerName(name));
}

@interface Recorder : NSView {
    id _seenBeforeBecoming;
    id _seenAfterResigning;
}
@property(assign) id seenBeforeBecoming;
@property(assign) id seenAfterResigning;
@end

@implementation Recorder
@synthesize seenBeforeBecoming = _seenBeforeBecoming;
@synthesize seenAfterResigning = _seenAfterResigning;
- (BOOL) acceptsFirstResponder {
    return YES;
}
- (BOOL) becomeFirstResponder {
    self.seenBeforeBecoming = send0([self window], "_oldFirstResponderBeforeBecoming");
    return YES;
}
- (BOOL) resignFirstResponder {
    self.seenAfterResigning = send0([self window], "_newFirstResponderAfterResigning");
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        NSView *view = [[NSView alloc] initWithFrame: NSZeroRect];
        const char *names[] = {"_setShouldPostEventNotifications:", "_hasKeyAppearance", "_needsToResetDragMargins",
                               "_setNeedsToResetDragMargins:", "_wrapsCarbonWindow", "_childWindowOrderingPriority",
                               "_disableDelayedWindowDisplay", "_enableDelayedWindowDisplay",
                               "_enableScreenUpdatesIfNeeded", "_setForceActiveControls:",
                               "_oldFirstResponderBeforeBecoming", "_newFirstResponderAfterResigning", NULL};

        for (int i = 0; names[i] != NULL; i++)
            if (![window respondsToSelector: sel_registerName(names[i])]) {
                printf("FAIL: a window does not respond to %s\n", names[i]);
                fail = 1;
            }
        expect([view respondsToSelector: sel_registerName("_setShouldPostEventNotifications:")] &&
                  [NSApp respondsToSelector: sel_registerName("_setShouldPostEventNotifications:")],
              "a view or the application does not respond to _setShouldPostEventNotifications:");
        if (fail) {
            printf("FAIL\n");
            return 1;
        }

        @try {
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(window, sel_registerName("_setShouldPostEventNotifications:"), YES);
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(view, sel_registerName("_setShouldPostEventNotifications:"), YES);
            send0(window, "_disableDelayedWindowDisplay");
            send0(window, "_enableDelayedWindowDisplay");
            send0(window, "_enableScreenUpdatesIfNeeded");
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(window, sel_registerName("_setForceActiveControls:"), YES);
        } @catch (NSException *e) {
            printf("FAIL: raised %s\n", [[e reason] UTF8String]);
            fail = 1;
        }

        expect(!sendBool(window, "_hasKeyAppearance"), "a window that is not key has the key appearance");
        expect(!sendBool(window, "_wrapsCarbonWindow"), "a new window wraps a Carbon window");
        expect(((NSInteger (*)(id, SEL)) objc_msgSend)(window, sel_registerName("_childWindowOrderingPriority")) == 0,
              "a new window has a child window ordering priority");
        expect(sendBool(window, "_needsToResetDragMargins"), "a new window does not need its drag margins reset");
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(window, sel_registerName("_setNeedsToResetDragMargins:"), NO);
        expect(!sendBool(window, "_needsToResetDragMargins"), "_setNeedsToResetDragMargins:NO is not kept");
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(window, sel_registerName("_setNeedsToResetDragMargins:"), YES);
        expect(sendBool(window, "_needsToResetDragMargins"), "_setNeedsToResetDragMargins:YES is not kept");

        Recorder *a = [[Recorder alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        Recorder *b = [[Recorder alloc] initWithFrame: NSMakeRect(20, 0, 10, 10)];
        [[window contentView] addSubview: a];
        [[window contentView] addSubview: b];
        [window makeFirstResponder: a];
        expect(a.seenBeforeBecoming == window, "the first responder before the first change is not the window");
        [window makeFirstResponder: b];
        expect(a.seenAfterResigning == b, "the responder resigning does not see the one it switches to");
        expect(b.seenBeforeBecoming == a, "the responder becoming does not see the one it switches from");
        b.seenAfterResigning = window;
        [window makeFirstResponder: nil];
        expect(b.seenAfterResigning == nil, "resigning for nil does not see nil");

        printf(fail ? "FAIL\n" : "PASS: windows accept the SPI a WebView sends them\n");
        [a release];
        [b release];
        [view release];
        [window release];
        return fail;
    }
}
