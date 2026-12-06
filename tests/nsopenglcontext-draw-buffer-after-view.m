// CFLAGS: -framework Foundation -framework AppKit -framework OpenGL
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A context of a double-buffered pixel format draws into the back buffer of its view's drawable, also when it was made
// current before it had a view: once it has a view its draw and read buffers are GL_BACK, and a clear reaches the
// drawable.
// Observed on macOS 26.7.3 x86_64: GL_NONE before setView:, GL_BACK and the cleared colour read back after it, the
// same as for a context that got its view before it was first made current.
// Usage: no arguments; needs a window system (X11 or Wayland).
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#include <stdio.h>

static int failures;

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// The context is current: its draw and read buffers, and whether a clear to red reaches what it reads
static void checkDrawing(const char *what) {
    GLint draw = -1, read = -1;
    unsigned char pixel[4] = { 0, 0, 0, 0 };
    glGetIntegerv(GL_DRAW_BUFFER, &draw);
    glGetIntegerv(GL_READ_BUFFER, &read);
    glViewport(0, 0, 300, 200);
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glReadPixels(10, 10, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    BOOL ok = draw == GL_BACK && read == GL_BACK && pixel[0] == 255 && pixel[1] == 0 && pixel[2] == 0;
    printf("%s %s: draw buffer 0x%x, read buffer 0x%x, pixel %u,%u,%u\n", ok ? "PASS" : "FAIL", what, draw, read,
           pixel[0], pixel[1], pixel[2]);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window makeKeyAndOrderFront: nil];
        NSOpenGLPixelFormatAttribute attributes[] = { NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0 };
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes: attributes];
        NSOpenGLContext *early = format ? [[NSOpenGLContext alloc] initWithFormat: format shareContext: nil] : nil;
        NSOpenGLContext *late = format ? [[NSOpenGLContext alloc] initWithFormat: format shareContext: nil] : nil;
        if (early == nil || late == nil) {
            printf("FAIL no GL context\n");
            return 1;
        }

        // made current before it has a view: nothing to draw into yet (macOS reports GL_NONE as the draw buffer;
        // not checked, as an X11 host keeps GL_BACK)
        [early makeCurrentContext];
        GLint draw = -1;
        glGetIntegerv(GL_DRAW_BUFFER, &draw);
        printf("without a drawable the draw buffer is 0x%x\n", draw);
        while (glGetError() != GL_NO_ERROR)
            ;
        [early setView: [window contentView]];
        spin(0.5);
        [early makeCurrentContext];
        checkDrawing("made current before its view, then given one");
        [early flushBuffer];
        [NSOpenGLContext clearCurrentContext];
        [early clearDrawable];

        // given its view before it is first made current
        [late setView: [window contentView]];
        spin(0.5);
        [late makeCurrentContext];
        checkDrawing("given its view before it was made current");
        [late flushBuffer];
        [NSOpenGLContext clearCurrentContext];

        [window close];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
