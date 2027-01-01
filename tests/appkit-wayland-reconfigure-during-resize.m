/*
 Copyright (C) 2026 Marco Rolappe

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window is not presented before it has drawn the size it has: when the compositor's next configure arrives while the
// window still draws the previous one, a view displayed by itself before the window has redrawn must not show a window with
// the rest of it empty. The compositor of tests/wayland-reconfigure-server.c configures a new size when the window's title
// asks for it, and reports of every buffer whether the right half, which only the window's own display draws, is empty.
// The program receives the second configure in -windowDidResize: of the first, with +[NSEvent modifierFlags], which asks the
// window system for the keyboard state and so reads what it has sent meanwhile. It then displays the left view alone as soon
// as the window has a new, empty backing for the second size. An application gets there with a timer, in a pass of the run
// loop before the window hears of the size; where that pass falls is up to the run loop, so the program hooks the private
// -platformWindowDidInvalidateCGContext: instead. Usage: appkit-wayland-reconfigure-during-resize; for
// appkit-wayland-reconfigure-during-resize.sh. Needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (SKIP otherwise).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

@interface Fill : NSView
@end
@implementation Fill
- (BOOL) isOpaque { return YES; }
- (void) drawRect: (NSRect) rect {
    [[NSColor redColor] set];
    NSRectFill([self bounds]);
}
@end

@interface NSWindow (Backend)
- (void) platformWindowDidInvalidateCGContext: (id) platformWindow;
@end

@interface Window : NSWindow {
@public
    NSView *displayOnNewBacking;
    int displayed;
}
@end
@implementation Window
- (void) platformWindowDidInvalidateCGContext: (id) platformWindow {
    [super platformWindowDidInvalidateCGContext: platformWindow];
    if (displayOnNewBacking != nil) {
        displayed++;
        [displayOnNewBacking display];
    }
}
@end

@interface Resizer : NSObject <NSWindowDelegate> {
@public
    NSView *left;
    int resizes;
}
@end
@implementation Resizer
- (void) windowDidResize: (NSNotification *) notification {
    Window *window = [notification object];
    if (++resizes == 1) {
        [window setTitle: @"configure 600 300"];
        usleep(200000); // the compositor has answered; +modifierFlags reads what is there without waiting
        [NSEvent modifierFlags];
        window->displayOnNewBacking = left;
    }
}
@end

static void spin(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

int main(void) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
            return 0;
        }
        [NSApplication sharedApplication];
        if (![NSStringFromClass([[NSClassFromString(@"NSDisplay") performSelector: @selector(currentDisplay)] class])
                    isEqualToString: @"WaylandDisplay"]) {
            printf("SKIP: the Wayland backend is not in use\n");
            return 0;
        }
        Window *window = [[Window alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                                       styleMask: NSWindowStyleMaskBorderless | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *left = [[Fill alloc] initWithFrame: NSMakeRect(0, 0, 150, 200)];
        NSView *right = [[Fill alloc] initWithFrame: NSMakeRect(150, 0, 150, 200)];
        [left setAutoresizingMask: NSViewWidthSizable | NSViewMaxXMargin | NSViewHeightSizable];
        [right setAutoresizingMask: NSViewWidthSizable | NSViewMinXMargin | NSViewHeightSizable];
        [[window contentView] addSubview: left];
        [[window contentView] addSubview: right];
        [window orderFront: nil];
        spin(1.0);

        Resizer *resizer = [[Resizer alloc] init];
        resizer->left = left;
        [window setDelegate: resizer];
        [window setTitle: @"configure 450 250"];
        spin(1.0);
        window->displayOnNewBacking = nil;
        // Both configures arrived and were applied; the frame the compositor draws is not part of the window.
        BOOL passed = resizer->resizes == 2 && window->displayed > 0 && [window frame].size.width > 500;
        printf("%s: the window took both sizes (%d resizes, %d displays of the left view, width %d)\n",
               passed ? "PASS" : "FAIL", resizer->resizes, window->displayed, (int) [window frame].size.width);
        [window setDelegate: nil];
        [window close];
        printf(passed ? "PASS\n" : "FAILED\n");
        return passed ? 0 : 1;
    }
}
