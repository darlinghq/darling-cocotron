// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A window takes mouse events over all of its content, also over the part it grew after it stopped ignoring mouse
// events (-setIgnoresMouseEvents: YES, then NO) and after its alpha value went to 0 and back to 1. A window
// manager that frames the window may copy the window's input region onto its frame; the region must follow the
// window's size, or the grown part lets the clicks through to what is below.
// Driven by appkit-window-grown-takes-clicks-x11.sh (XTest; $DISPLAY must have a reparenting window manager): the
// program shows the window "grown-clicks", ignores mouse events and stops, goes to alpha 0 and back, grows the
// window by 200 points at the bottom, then prints READY and the window's content rectangle in root coordinates
// (top left origin) as "CONTENT x y width height". The driver clicks near the top and near the bottom of the
// content. The program expects both clicks within 30 seconds.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int clicksTop, clicksBottom;

@interface ClickView : NSView
@end

@implementation ClickView
- (void)mouseDown:(NSEvent *)event
{
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    if (point.y > NSMidY([self bounds]))
        clicksTop++;
    else
        clicksBottom++;
    printf("click at %g %g\n", point.x, point.y);
    fflush(stdout);
}
@end

static void spin(NSTimeInterval seconds)
{
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event)
            [NSApp sendEvent:event];
    }
}

static int failed;

static void report(const char *name, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok)
        failed = 1;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 500, 400, 200)
                                                       styleMask:NSWindowStyleMaskTitled
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [window setTitle:@"grown-clicks"];
        [window setContentView:[[[ClickView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)] autorelease]];
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        spin(1);

        [window setIgnoresMouseEvents:YES];
        spin(0.5);
        [window setIgnoresMouseEvents:NO];
        spin(0.5);
        [window setAlphaValue:0];
        spin(0.5);
        [window setAlphaValue:1];
        spin(0.5);

        NSRect frame = [window frame];
        frame.origin.y -= 200;
        frame.size.height += 200;
        [window setFrame:frame display:YES];
        spin(1.5);

        NSRect content = [window contentRectForFrameRect:[window frame]];
        CGFloat screenHeight = [[[NSScreen screens] objectAtIndex:0] frame].size.height;
        printf("READY\nCONTENT %ld %ld %ld %ld\n", lround(NSMinX(content)), lround(screenHeight - NSMaxY(content)),
               lround(NSWidth(content)), lround(NSHeight(content)));
        fflush(stdout);

        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
        while ((clicksTop == 0 || clicksBottom == 0) && [deadline timeIntervalSinceNow] > 0)
            spin(0.2);

        report("a click near the top of the content reaches the window", clicksTop > 0);
        report("a click in the part the window grew reaches the window", clicksBottom > 0);
        [window close];
    }
    printf(failed ? "FAILED\n" : "ALL PASSED\n");
    return failed;
}
