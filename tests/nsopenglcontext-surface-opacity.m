// CFLAGS: -framework Foundation -framework AppKit -framework OpenGL
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The surface of an NSOpenGLContext is opaque unless NSOpenGLCPSurfaceOpacity is set to 0: the window system shows
// what the context draws without blending it with the window below, whatever its alpha. A borderless blue window has
// a context with an 8 bit alpha channel on its content view, which clears to red with alpha 0 and flushes:
//   STAGE 1  default opacity (1): the window is red
//   STAGE 2  opacity set to 0 (with the context made current on the main thread): red is blended with the blue window,
//            so no pixel of it is plain red
//   STAGE 3  opacity set back to 1: the window is red again
// The harness takes a screenshot at each stage (nsopenglcontext-surface-opacity-wayland.sh). Usage: no arguments; needs a
// compositor.
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#include <stdio.h>

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void drawRed(NSOpenGLContext *context) {
    [context makeCurrentContext];
    glViewport(0, 0, 300, 200);
    glClearColor(1, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [context flushBuffer];
}

static void stage(NSOpenGLContext *context, int number) {
    // a few frames, so the window system has one of them whatever buffer it is on
    for (int i = 0; i < 3; i++) {
        drawRed(context);
        spin(0.3);
    }
    spin(1.0);
    printf("STAGE %d\n", number);
    fflush(stdout);
    spin(2.0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setBackgroundColor: [NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1]];
        [window makeKeyAndOrderFront: nil];

        NSOpenGLPixelFormatAttribute attributes[] = {
            NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, NSOpenGLPFAAlphaSize, 8, 0
        };
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes: attributes];
        NSOpenGLContext *context = format ? [[NSOpenGLContext alloc] initWithFormat: format shareContext: nil] : nil;
        if (context == nil) {
            printf("FAIL no GL context\n");
            return 1;
        }
        [context setView: [window contentView]];
        spin(1.0);

        GLint opacity = -1;
        [context getValues: &opacity forParameter: NSOpenGLCPSurfaceOpacity];
        if (opacity != 1) {
            printf("FAIL the default surface opacity is %d, expected 1\n", opacity);
            return 1;
        }
        stage(context, 1);

        [context makeCurrentContext];
        opacity = 0;
        [context setValues: &opacity forParameter: NSOpenGLCPSurfaceOpacity];
        stage(context, 2);

        [context makeCurrentContext];
        opacity = 1;
        [context setValues: &opacity forParameter: NSOpenGLCPSurfaceOpacity];
        stage(context, 3);
        printf("DONE\n");
        return 0;
    }
}
