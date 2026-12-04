// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A window without NSWindowStyleMaskResizable is given a bigger frame with -setFrame:display:. The X11 backend hints
// PMinSize == PMaxSize for it, and a window manager that checks a resize request against the hints in force when the
// request arrives refuses a request that the hints do not yet allow, so the hints have to be sent first. The window
// has to take the new size, and its drawing has to follow it.
// Driver: appkit-x11-fixed-size-window-resize-x11.sh (which supplies such a window manager and looks at the window).
// Prints READY when the 400x300 window is up and RESIZED when it has been given 640x480.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface RedView : NSView
@end
@implementation RedView
- (void) drawRect: (NSRect) rect {
    [[NSColor redColor] set];
    NSRectFill([self bounds]);
}
@end

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"fixed-size-resize"];
        [window setContentView: [[[RedView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease]];
        [window makeKeyAndOrderFront: nil];
        spin(1.0);
        printf("READY\n");
        fflush(stdout);
        spin(0.5);

        NSRect frame = [window frame];
        NSRect content = [window contentRectForFrameRect: frame];
        frame.size = NSMakeSize(frame.size.width + 240, frame.size.height + 180);
        [window setFrame: frame display: YES];
        printf("CONTENT %.0f %.0f\n", content.size.width + 240, content.size.height + 180);
        spin(1.5);
        [[window contentView] setNeedsDisplay: YES];
        spin(1.0);
        printf("RESIZED\n");
        fflush(stdout);
        spin(4.0);
    }
    return 0;
}
