// Copyright (C) 2026 Lubos Dolezel
//
// A window that was asked to become key waits for the window system to give it the input focus. A window
// system may refuse (focus stealing prevention, a window shown without an activation token): the window
// then stays unfocused, and must not keep the application from resigning when the focus leaves its other
// window. This program opens a window, then a second one that the compositor is configured not to focus
// (title "activation-refused"; sway: `no_focus [title="activation-refused"]`, see
// appkit-window-activation-refused-wayland.sh) and checks that the second no longer awaits the focus once the
// compositor has answered. On a backend without this notion the test prints SKIP.
// Build: clang -framework AppKit appkit-window-activation-refused.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSObject (Awaits)
- (BOOL) awaitsActivation;
@end

static void spin(NSTimeInterval seconds, BOOL (^done)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];

    while ([end timeIntervalSinceNow] > 0 && !(done != nil && done()))
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    int failures = 0;

    [NSApplication sharedApplication];
    NSWindow *first = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 400, 300)
                                                  styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [first makeKeyAndOrderFront: nil];
    spin(5.0, ^BOOL { return [first isKeyWindow] && [NSApp isActive]; });
    spin(0.5, nil);

    NSWindow *second = [[NSWindow alloc] initWithContentRect: NSMakeRect(500, 400, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [second setTitle: @"activation-refused"];
    [second makeKeyAndOrderFront: nil];
    spin(1.5, nil);

    id platform = [second platformWindow];
    if (![platform respondsToSelector: @selector(awaitsActivation)]) {
        printf("SKIP: the backend has no pending activation\n");
        return 0;
    }
    if ([platform awaitsActivation]) {
        fprintf(stderr, "FAIL: the second window still awaits the focus\n");
        failures++;
    } else {
        printf("PASS: a refused activation is not awaited\n");
    }
    printf("INFO: second window key=%d first key=%d\n", [second isKeyWindow], [first isKeyWindow]);
    [pool drain];
    return failures;
}
