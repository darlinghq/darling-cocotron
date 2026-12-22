// Copyright (C) 2026 Lubos Dolezel
//
// The private class method +[NSWindow _postActiveFirstResponderChanged], which SwiftUI's FocusBridge sends while it moves focus during
// NSHostingView layout; without it the message raised unrecognized selector and aborted the application (Xcode's Welcome window).
// The test needs no window server: it sends the message to the class and checks that it returns. Prints PASS.
// Build: clang -framework AppKit appkit-window-post-active-first-responder-changed.m
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        if (![NSWindow respondsToSelector: @selector(_postActiveFirstResponderChanged)]) {
            printf("FAIL: +[NSWindow _postActiveFirstResponderChanged] is missing\n");
            return 1;
        }
        @try {
            [NSWindow performSelector: @selector(_postActiveFirstResponderChanged)];
        } @catch (NSException *e) {
            printf("FAIL: %s\n", [[e description] UTF8String]);
            return 1;
        }
        printf("PASS\n");
    }
    return 0;
}
