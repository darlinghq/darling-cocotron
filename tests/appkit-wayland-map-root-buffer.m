/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// Regression coverage for darlinghq/darling#4474 (Godot shows no window on Wayland): a toplevel maps only once its
// root wl_surface has a buffer, and a window whose content draws only through its own GL surface never asks for the
// backend's drawing context, so the root surface used to get no buffer and the window never appeared. The content
// view here is an opaque NSOpenGLView, which is what keeps -[NSWindow flushWindow] from flushing.
// The backend reports a window as mapped as soon as it has made its role, before any buffer, so the observable is
// the wire: run it with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DEBUG=1 (the trace goes to stderr) and give the
// trace to appkit-wayland-map-root-buffer-check.py, which fails when the surface of the xdg_toplevel has no
// wl_surface.attach of a buffer.
// Usage: appkit-wayland-map-root-buffer [seconds]. Prints READY once the window is ordered in, DONE after the spin.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setTitle: @"Map root buffer fixture"];
        // As in a game engine's window: an opaque OpenGL view is the content view, so -[NSWindow flushWindow] skips the
        // flush and nothing asks the backend for its drawing context.
        NSOpenGLView *content = [[NSOpenGLView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
        [window setContentView: content];
        [window makeKeyAndOrderFront: nil];
        printf("READY\n");
        fflush(stdout);
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: argc > 1 ? atof(argv[1]) : 4];
        while ([until timeIntervalSinceNow] > 0) {
            NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                                untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode
                                                  dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
        }
        printf("DONE\n");
    }
    return 0;
}
