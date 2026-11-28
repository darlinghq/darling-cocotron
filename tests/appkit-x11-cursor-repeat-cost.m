// Copyright (C) 2026 Lubos Dolezel
//
// Selecting the cursor that is already shown, as the UI layer does with every pointer motion, must be cheap: the
// X11 connection must not repeat its requests (a request per window and a walk of the window under the pointer, a
// round trip for each of the window manager's frame windows) when nothing changed. A resize drag of a split view
// spent about 20 ms of CPU on each motion on that before.
// Needs the X11 backend and a window manager (the walk is over its frame windows); prints SKIP otherwise.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
        if (strstr(object_getClassName([NSClassFromString(@"NSDisplay") performSelector: @selector(currentDisplay)]), "X11") == NULL) {
            printf("SKIP: not the X11 backend\n");
            return 0;
        }

        // The pointer over the window, so that the connection looks at the window manager's frame around it
        NSRect frame = [window frame];
        CGFloat screenHeight = CGDisplayBounds(CGMainDisplayID()).size.height;
        CGWarpMouseCursorPosition(CGPointMake(NSMidX(frame), screenHeight - NSMidY(frame)));
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];

        NSCursor *cursor = [NSCursor pointingHandCursor];
        const int count = 300;

        [cursor set];       // the first one changes the cursor
        NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
        for (int i = 0; i < count; i++)
            [cursor set];
        NSTimeInterval each = ([NSDate timeIntervalSinceReferenceDate] - start) / count;

        // A call that changes the cursor still takes effect
        [[NSCursor crosshairCursor] set];
        if (![[NSCursor currentCursor] isEqual: [NSCursor crosshairCursor]]) {
            fprintf(stderr, "FAIL: the cursor did not change\n");
            printf("FAIL\n");
            return 1;
        }

        printf("repeated cursor set: %.3f ms each\n", each * 1000);
        if (each > 0.0002) {
            fprintf(stderr, "FAIL: a repeated cursor selection takes %.3f ms, expected under 0.2 ms\n", each * 1000);
            printf("FAIL\n");
            return 1;
        }
    }
    printf("PASS\n");
    return 0;
}
