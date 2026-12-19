// Copyright (C) 2026 Lubos Dolezel
//
// -[NSApplication accessibilityFocusedUIElement] answers the element that has the accessibility focus: the first
// responder of the key window, the window itself when it has no other first responder, and nothing without a key window.
// The expectation follows the documentation of the NSAccessibility attributes (AXFocusedUIElement of the application).
//
//   guest-cc.sh -a x86_64 -o appkit-accessibility-focused-element tests/appkit-accessibility-focused-element.m -fno-objc-arc -framework AppKit -framework Foundation
// Needs a window system (X11 or Wayland). Exits 77 without one, 1 on failure.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface FocusableView : NSView
@end
@implementation FocusableView
- (BOOL)acceptsFirstResponder { return YES; }
@end

static int failures;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        if ([[NSScreen screens] count] == 0) {
            printf("no screen\n");
            return 77;
        }
        CHECK([NSApp accessibilityFocusedUIElement] == nil, "without a key window there is no focused element");

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 200, 100) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        FocusableView *view = [[[FocusableView alloc] initWithFrame:NSMakeRect(0, 0, 100, 50)] autorelease];
        [[window contentView] addSubview:view];
        [window makeKeyAndOrderFront:nil];
        for (int i = 0; i < 20 && ![window isKeyWindow]; i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        CHECK([window isKeyWindow], "the window became key");

        CHECK([window makeFirstResponder:view], "the view took the first responder");
        CHECK([NSApp accessibilityFocusedUIElement] == view, "the first responder of the key window is the focused element");
        [window makeFirstResponder:nil];
        CHECK([NSApp accessibilityFocusedUIElement] == window, "the window is the focused element when nothing else is the first responder");
        [window close];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
