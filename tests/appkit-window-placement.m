/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Windows that ask for places on the screen: the guest side of
// AppKit/Wayland.backend/tests/wayland-window-placement.sh, which runs it against a compositor that reports
// what it is asked. Usage: appkit-window-placement <seconds>
//   1. "place-a" (300 x 200, top left corner at 200,100 in the displays' space, y down) is shown
//   2. "place-b" (250 x 150, top left corner at 500,350) is shown
//   3. place-a moves to 320,140 (-setFrameOrigin:)
//   4. place-b is made taller with its top edge kept (-setFrame:display:, the origin moves down in Cocoa's y up
//      space): the window did not move
// The lines SHOWN and RESIZED say how far it got. Run with DARLING_APPKIT_BACKEND=wayland and
// WAYLAND_DISPLAY set.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static NSWindow *makeWindow(NSString *title, CGFloat left, CGFloat top, CGFloat width, CGFloat height, NSUInteger style) {
    CGFloat screenHeight = [[[NSScreen screens] objectAtIndex: 0] frame].size.height;
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(left, screenHeight - top - height, width, height)
                                                   styleMask: style
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setTitle: title];
    [window setReleasedWhenClosed: NO];
    return window;
}

@interface Driver : NSObject {
@public
    NSWindow *a, *b;
    int stage;
}
- (void) step: (NSTimer *) timer;
@end

@implementation Driver
- (void) step: (NSTimer *) timer {
    CGFloat screenHeight = [[[NSScreen screens] objectAtIndex: 0] frame].size.height;
    switch (stage++) {
    case 0:
        [a orderFront: nil];
        break;
    case 1:
        [b orderFront: nil];
        puts("SHOWN");
        break;
    case 3:
        [a setFrameOrigin: NSMakePoint(320, screenHeight - 140 - [a frame].size.height)];
        puts("MOVED");
        break;
    case 5: {
        NSRect frame = [b frame];
        frame.size.height += 100;
        frame.origin.y -= 100;
        [b setFrame: frame display: YES];
        puts("RESIZED");
        break;
    }
    default:
        break;
    }
    fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        double seconds = argc > 1 ? atof(argv[1]) : 10;
        [NSApplication sharedApplication];
        Driver *driver = [Driver new];
        driver->a = makeWindow(@"place-a", 200, 100, 300, 200, NSWindowStyleMaskBorderless);
        driver->b = makeWindow(@"place-b", 500, 350, 250, 150, NSWindowStyleMaskBorderless);
        [NSTimer scheduledTimerWithTimeInterval: 0.5 target: driver selector: @selector(step:) userInfo: nil repeats: YES];
        [NSTimer scheduledTimerWithTimeInterval: seconds target: NSApp selector: @selector(terminate:) userInfo: nil
                                        repeats: NO];
        [NSApp run];
    }
    return 0;
}
