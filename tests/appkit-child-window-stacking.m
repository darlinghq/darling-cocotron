// Copyright (C) 2026 Lubos Dolezel
//
// A child window ordered above its parent stays in front of it when the parent is ordered to the front again (the
// documented contract of -addChildWindow:ordered:). The program shows a green titled window, attaches a borderless
// child window that is not opaque, has a clear background, ignores the mouse and draws a red square in its middle,
// and then orders the green window to the front again, as an application does when its document window becomes the
// key window. The red square must then be on the screen over the green window. On X11 such a child window is an
// override-redirect window, which a window manager raising the parent's frame covered.
// tests/appkit-child-window-stacking.sh runs it and checks the screen.
//   appkit-child-window-stacking [seconds]
// Prints "READY" once the windows are in their final state, then keeps them on the screen for the given time.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@interface Fill : NSView {
    NSColor *_color;
    NSRect _area;
}
- (void) setColor: (NSColor *) color area: (NSRect) area;
@end
@implementation Fill
- (void) setColor: (NSColor *) color area: (NSRect) area
{
    [_color release];
    _color = [color retain];
    _area = area;
}
- (void) drawRect: (NSRect) rect
{
    [_color setFill];
    NSRectFill(_area);
}
@end

static void spin(double seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSWindow *makeWindow(NSRect content, NSUInteger style, BOOL opaque, NSColor *color, NSRect area)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: content
                                                   styleMask: style
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    if (!opaque) {
        [window setOpaque: NO];
        [window setBackgroundColor: [NSColor clearColor]];
        [window setHasShadow: NO];
        [window setIgnoresMouseEvents: YES];
    }
    Fill *view = [[[Fill alloc] initWithFrame: NSMakeRect(0, 0, content.size.width, content.size.height)] autorelease];
    [view setColor: color area: area];
    [window setContentView: view];
    return window;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        double seconds = argc > 1 ? atof(argv[1]) : 10;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        NSRect content = NSMakeRect(300, 300, 400, 300);
        NSWindow *document = makeWindow(content, NSWindowStyleMaskTitled, YES, [NSColor greenColor],
                                        NSMakeRect(0, 0, 400, 300));
        NSWindow *overlay = makeWindow(content, NSWindowStyleMaskBorderless, NO, [NSColor redColor],
                                       NSMakeRect(170, 120, 60, 60));

        [document makeKeyAndOrderFront: nil];
        [document addChildWindow: overlay ordered: NSWindowAbove];
        [NSApp activateIgnoringOtherApps: YES];
        spin(2);
        [document makeKeyAndOrderFront: nil];
        spin(2);

        printf("READY\n");
        fflush(stdout);
        spin(seconds);
    }
    return 0;
}
