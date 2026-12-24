// Copyright (C) 2026 Lubos Dolezel
//
// A child window does not take its parent's alpha: on macOS 26.7.3 a borderless child window attached to a titled
// window whose alpha is 0 is on screen with alpha 1 (CGWindowListCopyWindowInfo), and stays on screen while the
// parent's alpha goes to 1 and back to 0. The program shows a green titled window with alpha 0, attaches a borderless
// child window that is not opaque, has a clear background and draws a red square in its middle, and shows another
// window as the key window. Then, as an application that keeps its document window invisible until it is ready
// would, it closes the other window and gives the green window alpha 1. It also takes the green window's alpha to 0
// and back to 1 once more. The red square must then be on the screen over the green window.
// A Wayland compositor shows a popup only with its parent, so there the child is shown once the parent is.
// tests/appkit-child-window-hidden-parent.sh runs it and checks the screen.
//   appkit-child-window-hidden-parent [seconds]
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
        NSWindow *other = makeWindow(NSMakeRect(800, 300, 300, 200), NSWindowStyleMaskTitled, YES, [NSColor blueColor],
                                     NSMakeRect(0, 0, 300, 200));

        [document setAlphaValue: 0];
        [document orderFront: nil];
        [document addChildWindow: overlay ordered: NSWindowAbove];
        [other makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        spin(2);
        printf("overlay visible %d parent %d\n", [overlay isVisible], [overlay parentWindow] == document);

        [other close];
        [document setAlphaValue: 1];
        [document makeKeyAndOrderFront: nil];
        spin(2);
        [document setAlphaValue: 0];
        spin(1);
        [document setAlphaValue: 1];
        spin(2);

        printf("READY\n");
        fflush(stdout);
        spin(seconds);
    }
    return 0;
}
