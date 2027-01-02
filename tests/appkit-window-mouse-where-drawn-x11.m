// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework QuartzCore
/*
 Copyright (C) 2027 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Which windows keep the mouse where they draw nothing. A borderless window that is not opaque and was never sent
// -setIgnoresMouseEvents: lets a press through there, whether it draws by itself or with layers; every other window takes it
// (the QUIRK in CoreGraphics/CGSDrawnMask.h, whose observations on macOS are of a borderless window that draws by itself).
// The presses are posted with CGEventPost(), which are real ones for the X server. On Wayland that needs the desktop's
// permission: there tests/appkit-window-transparent-part-mouse.sh covers the same. Exits with 77 when it is not on X11.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

// Of Darling: whether the window is cut to what it shows for want of a compositing manager
@interface NSObject (DarlingX11Window)
- (id) _platformWindow;
- (BOOL) isCutToContents;
@end

enum { plain, drawnLayer, clearLayer, hiddenLayer };

static int failures;
static NSWindow *below, *window;
static const char *kind;

// Runs the loop until an event of one of these types comes, or for the time.
static NSEvent *waitFor(NSEventMask mask, NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]) != nil) {
        if (NSEventMaskFromType([event type]) & mask)
            return event;
        [NSApp sendEvent: event];
    }
    return nil;
}

static void post(CGEventType type, CGPoint point) {
    CGEventRef event = CGEventCreateMouseEvent(NULL, type, point, kCGMouseButtonLeft);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

// A press at a point of the window's frame, from its upper left corner
static void expect(CGFloat x, CGFloat y, NSWindow *wanted) {
    NSPoint at = NSMakePoint(NSMinX([window frame]) + x, NSMaxY([window frame]) - y);
    CGPoint point = CGPointMake(at.x, NSMaxY([[[NSScreen screens] objectAtIndex: 0] frame]) - at.y);
    post(kCGEventMouseMoved, point);
    waitFor(0, 0.05);
    post(kCGEventLeftMouseDown, point);
    NSEvent *event = waitFor(NSEventMaskLeftMouseDown, 4);
    waitFor(0, 0.05);
    post(kCGEventLeftMouseUp, point);
    waitFor(NSEventMaskLeftMouseUp, 2);
    BOOL pressed = event != nil && [event window] == wanted;
    BOOL found = [NSWindow windowNumberAtPoint: at belowWindowWithWindowNumber: 0] == [wanted windowNumber];
    printf("%s: %s: a press at %g, %g goes %s%s\n", pressed && found ? "PASS" : "FAIL", kind, x, y,
           event == nil ? "nowhere" : [event window] == window ? "to the window" : [event window] == below ? "below" : "elsewhere",
           found ? "" : ", and the lookup names another window");
    failures += !(pressed && found);
}

static void check(const char *name, NSUInteger style, int content, BOOL opaque, BOOL clearBackground, BOOL through) {
    kind = name;
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(300, 300, 300, 200)
                                         styleMask: style
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setLevel: NSFloatingWindowLevel];
    [window setOpaque: opaque];
    if (clearBackground)
        [window setBackgroundColor: [NSColor clearColor]];
    NSView *view = [window contentView];
    if (content != plain) {
        [view setWantsLayer: YES];
        CALayer *layer = [CALayer layer];
        [layer setFrame: CGRectMake(20, 20, 100, 60)];
        [layer setBackgroundColor: CGColorGetConstantColor(content == clearLayer ? kCGColorClear : kCGColorBlack)];
        if (content == hiddenLayer)
            [layer setOpacity: 0];
        [[view layer] addSublayer: layer];
    }
    [window orderFrontRegardless];
    waitFor(0, 0.8);
    CGFloat height = [window frame].size.height;
    expect(250, height - 90, through ? below : window);
    expect(60, height - 40, through && content != drawnLayer ? below : window);

    // A new size, and shown again
    [window setFrame: NSMakeRect(300, 300, 400, height + 40) display: YES];
    waitFor(0, 0.6);
    expect(380, 140, through ? below : window);
    [window orderOut: nil];
    waitFor(0, 0.3);
    [window orderFrontRegardless];
    waitFor(0, 0.6);
    expect(250, 140, through ? below : window);

    if (through) {
        [window setOpaque: YES];
        waitFor(0, 0.4);
        expect(250, 140, window);
        [window setOpaque: NO];
        waitFor(0, 0.6);
        expect(250, 140, below);
        // Without a compositing manager only the shape of the window makes it see-through, and X gives no press to the parts
        // that are cut out. With one it takes them all.
        [window setIgnoresMouseEvents: NO];
        waitFor(0, 0.4);
        expect(250, 140, [(id) [window _platformWindow] isCutToContents] ? below : window);
        if (content == drawnLayer)
            expect(60, [window frame].size.height - 40, window);
    }
    [window close];
    [window release];
    waitFor(0, 0.2);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    const char *backend = getenv("DARLING_APPKIT_BACKEND");
    if (getenv("DISPLAY") == NULL || getenv("WAYLAND_DISPLAY") != NULL || (backend != NULL && strcmp(backend, "wayland") == 0))
        return 77;
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(170);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    below = [[NSWindow alloc] initWithContentRect: NSMakeRect(150, 150, 800, 550)
                                        styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered
                                            defer: NO];
    [below orderFrontRegardless];
    waitFor(0, 0.8);

    const NSUInteger titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable;
    check("titled", titled, plain, YES, NO, NO);
    check("titled, layers", titled, drawnLayer, YES, NO, NO);
    check("titled, clear layers and background", titled, clearLayer, YES, YES, NO);
    check("opaque, clear layers and background", 0, clearLayer, YES, YES, NO);
    check("not opaque, with a background", 0, plain, NO, NO, NO);
    check("not opaque, with a background, clear layers", 0, clearLayer, NO, NO, NO);
    check("clear", 0, plain, NO, YES, YES);
    check("clear, clear layers", 0, clearLayer, NO, YES, YES);
    check("clear, layers of opacity 0", 0, hiddenLayer, NO, YES, YES);
    check("clear, one layer that draws", 0, drawnLayer, NO, YES, YES);

    if (failures != 0)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    [pool drain];
    return failures != 0;
}
