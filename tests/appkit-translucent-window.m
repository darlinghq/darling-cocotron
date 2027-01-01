// Copyright (C) 2026 Lubos Dolezel
//
// A window that is not opaque and has a clear background shows what is below it where it draws nothing. The program
// puts an opaque green window on the screen and, over the same frame, a borderless window that is not opaque, has a
// clear background and draws only a red square in its middle. On the screen the frame must then be green around a red
// square, not black: an X11 server without a compositing manager shows the transparent pixels of a window as black
// unless the window takes the outline of what it draws. tests/appkit-translucent-window-x11.sh and
// tests/appkit-translucent-window-wayland.sh run it and check the screen.
//   appkit-translucent-window [seconds]
// Prints "READY" once both windows are shown and drawn, then keeps them on the screen for the given time (default 10).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@interface Fill : NSView
@property (retain) NSColor *color;
@property NSRect area;
@end
@implementation Fill
- (void) drawRect: (NSRect) rect
{
    [_color setFill];
    NSRectFill(_area);
}
@end

static NSWindow *makeWindow(NSRect frame, BOOL opaque, NSColor *color, NSRect area)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setOpaque: opaque];
    [window setBackgroundColor: opaque ? [NSColor blackColor] : [NSColor clearColor]];
    [window setHasShadow: NO];
    Fill *view = [[[Fill alloc] initWithFrame: NSMakeRect(0, 0, frame.size.width, frame.size.height)] autorelease];
    [view setColor: color];
    [view setArea: area];
    [window setContentView: view];
    return window;
}

static void spin(double seconds)
{
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    double seconds = argc > 1 ? atof(argv[1]) : 10;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSRect frame = NSMakeRect(200, 300, 300, 200);
        NSWindow *below = makeWindow(frame, YES, [NSColor greenColor], NSMakeRect(0, 0, 300, 200));
        NSWindow *above = makeWindow(frame, NO, [NSColor redColor], NSMakeRect(120, 70, 60, 60));
        [below setTitle: @"translucent-below"];
        [above setTitle: @"translucent-above"];
        [below orderFront: nil];
        spin(0.5);
        [above orderFront: nil];
        spin(1.0);
        [below display];
        [above display];
        spin(0.5);
        printf("frame %g %g %g %g\n", frame.origin.x, frame.origin.y, frame.size.width, frame.size.height);
        printf("READY\n");
        spin(seconds);
    }
    return 0;
}
