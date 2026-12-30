/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Windows that ask for places on the screen: the guest side of
// AppKit/Wayland.backend/tests/wayland-window-placement.sh, which runs it against a compositor that reports
// what it is asked. Usage: appkit-window-placement <mode> <seconds>
//   placement  independent windows (the steps below)
//   owned      windows that belong to another window: "own-a" (titled, 400 x 300 content, top left corner at
//              100,100), a child window (150 x 80 at 300,200, added with -addChildWindow:ordered: above), a floating
//              utility panel (100 x 60 at 150,150) and a child window ordered below its owner (80 x 50 at 130,150).
//              The windows have title bars; with the server-side decorations the placement server offers, the owner's
//              surface is its content and the others draw their own frames (6 points border, 28 title). Then the
//              above child moves to 320,230. A fifth, "child-outside" (150 x 80 at 450,150), reaches past the owner's right
//              edge (the owner's content ends at 500): it cannot be attached. At the end the above child is moved to
//              480,150, past that edge too (CROSSED).
//              The line SHOWN follows the first showing and MOVED the move.
//   1. "place-a" (300 x 200, top left corner at 200,100 in the displays' space, y down) is shown
//   2. "place-b" (250 x 150, top left corner at 500,350) is shown
//   3. place-a moves to 320,140 (-setFrameOrigin:)
//   4. place-b is made taller with its top edge kept (-setFrame:display:, the origin moves down in Cocoa's y up
//      space): the window did not move
//   5. place-b is made taller with its origin kept, as when a menu bar appears inside a window: not a move either
// The lines SHOWN, MOVED, RESIZED and GROWN say how far it got. Run with DARLING_APPKIT_BACKEND=wayland and
// WAYLAND_DISPLAY set.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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
    case 7: {
        NSRect frame = [b frame];
        frame.size.height += 22;
        [b setFrame: frame display: YES];
        puts("GROWN");
        break;
    }
    default:
        break;
    }
    fflush(stdout);
}
@end

@interface OwnedDriver : NSObject {
@public
    NSWindow *owner, *child, *below, *outside;
    NSPanel *panel;
    int stage;
}
- (void) step: (NSTimer *) timer;
@end

@implementation OwnedDriver
- (void) step: (NSTimer *) timer {
    CGFloat screenHeight = [[[NSScreen screens] objectAtIndex: 0] frame].size.height;
    switch (stage++) {
    case 0:
        [owner makeKeyAndOrderFront: nil];
        break;
    case 2:
        [owner addChildWindow: child ordered: NSWindowAbove];
        [owner addChildWindow: below ordered: NSWindowBelow];
        [owner addChildWindow: outside ordered: NSWindowAbove];
        [child orderFront: nil];
        [outside orderFront: nil];
        [below orderFront: nil];
        [panel orderFront: nil];
        puts("SHOWN");
        break;
    case 5:
        [child setFrameOrigin: NSMakePoint(320, screenHeight - 230 - [child frame].size.height)];
        puts("MOVED");
        break;
    case 8:
        // Past the owner's right edge: the window cannot stay attached to it
        [child setFrameOrigin: NSMakePoint(480, screenHeight - 150 - [child frame].size.height)];
        puts("CROSSED");
        break;
    default:
        break;
    }
    fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *mode = argc > 1 ? argv[1] : "placement";
        double seconds = argc > 2 ? atof(argv[2]) : 10;
        [NSApplication sharedApplication];
        if (strcmp(mode, "owned") == 0) {
            OwnedDriver *driver = [OwnedDriver new];
            driver->owner = makeWindow(@"own-a", 100, 100, 400, 300, NSWindowStyleMaskTitled);
            driver->child = makeWindow(@"child-above", 300, 200, 150, 80, NSWindowStyleMaskTitled);
            driver->below = makeWindow(@"child-below", 130, 150, 80, 50, NSWindowStyleMaskTitled);
            driver->outside = makeWindow(@"child-outside", 450, 150, 150, 80, NSWindowStyleMaskTitled);
            driver->panel = [[NSPanel alloc] initWithContentRect: [makeWindow(@"panel", 150, 150, 100, 60,
                                                                              NSWindowStyleMaskTitled) frame]
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
            [driver->panel setTitle: @"panel"];
            [driver->panel setFloatingPanel: YES];
            [NSTimer scheduledTimerWithTimeInterval: 0.5 target: driver selector: @selector(step:) userInfo: nil
                                            repeats: YES];
            [NSTimer scheduledTimerWithTimeInterval: seconds target: NSApp selector: @selector(terminate:) userInfo: nil
                                            repeats: NO];
            [NSApp run];
            return 0;
        }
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
