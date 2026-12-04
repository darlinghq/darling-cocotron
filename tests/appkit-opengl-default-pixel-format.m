// CFLAGS: -framework Foundation -framework AppKit -framework OpenGL
/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The pixel format of an NSOpenGLView made without one, and what a window pixel format reports.
 *
 * On macOS the format of +[NSOpenGLView defaultPixelFormat] (an empty attribute list) reports a
 * color size of 32 and an alpha size of 8, no depth, no stencil and no double buffering, and the
 * context made from it has 8-bit red, green, blue and alpha channels (observed on macOS 10.14.4
 * and 26.7.3 through the public API). The same holds for window pixel formats made from other
 * attribute lists (a requested color size of 16 or 24, an alpha size of 0): the reported color
 * size is always 32 and the alpha size 8. The values are read through NSOpenGLPixelFormat and
 * through the CGL pixel format object underneath, which must agree. -getValues:forAttribute:
 * forVirtualScreen: stores a GLint (the SDK's signature), so the int next to the result stays
 * untouched.
 *
 * The context also has a destination alpha: GL_ALPHA_BITS is 8 and a cleared alpha reads back.
 * With PIXEL_GRAB set (a command taking the window title and "label x y" triples, window points
 * with a top-left origin, and printing "pixel <label> RRGGBB", such as
 *   PIXEL_GRAB="/Volumes/SystemRoot/usr/bin/python3 -I <host path>/quartzcore-metal-layer-plane-grab.py"
 * with SWAYSOCK set for Wayland) the window shows the GL surface opaque, as macOS does with its
 * default surface opacity, though the cleared alpha is 0.5. Without it that part prints SKIP.
 *
 * Needs a display (X11 or Wayland). Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TITLE "opengl-default-pixel-format"

static int failures;

static void expectEqual(const char *what, long got, long expected) {
    BOOL ok = got == expected;
    printf("%s %s: %ld (expected %ld)\n", ok ? "PASS" : "FAIL", what, got, expected);
    if (!ok)
        failures++;
}

struct guarded {
    GLint value;
    GLint guard;
};

static GLint described(NSOpenGLPixelFormat *format, NSOpenGLPixelFormatAttribute attribute) {
    struct guarded g = {-7, 0x5a5a5a5a};
    [format getValues:&g.value forAttribute:attribute forVirtualScreen:0];
    if (g.guard != 0x5a5a5a5a) {
        printf("FAIL getValues stored beyond a GLint\n");
        failures++;
    }
    return g.value;
}

static void expectFormat(const char *name, NSOpenGLPixelFormat *format, GLint depth) {
    char label[128];
    if (format == nil) {
        printf("FAIL %s: no pixel format\n", name);
        failures++;
        return;
    }
    snprintf(label, sizeof label, "%s ColorSize", name);
    expectEqual(label, described(format, NSOpenGLPFAColorSize), 32);
    snprintf(label, sizeof label, "%s AlphaSize", name);
    expectEqual(label, described(format, NSOpenGLPFAAlphaSize), 8);
    snprintf(label, sizeof label, "%s DepthSize", name);
    if (depth == 0)
        expectEqual(label, described(format, NSOpenGLPFADepthSize), 0);
    snprintf(label, sizeof label, "%s StencilSize", name);
    expectEqual(label, described(format, NSOpenGLPFAStencilSize), 0);

    // the CGL pixel format underneath gives the same values
    CGLPixelFormatObj cgl = [format CGLPixelFormatObj];
    GLint color = -1, alpha = -1;
    CGLError e1 = CGLDescribePixelFormat(cgl, 0, kCGLPFAColorSize, &color);
    CGLError e2 = CGLDescribePixelFormat(cgl, 0, kCGLPFAAlphaSize, &alpha);
    snprintf(label, sizeof label, "%s CGL ColorSize", name);
    expectEqual(label, e1 == kCGLNoError ? color : -1, 32);
    snprintf(label, sizeof label, "%s CGL AlphaSize", name);
    expectEqual(label, e2 == kCGLNoError ? alpha : -1, 8);
}

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSOpenGLPixelFormat *standard = [NSOpenGLView defaultPixelFormat];
        expectFormat("defaultPixelFormat", standard, 0);
        expectEqual("defaultPixelFormat DoubleBuffer", described(standard, NSOpenGLPFADoubleBuffer), 0);

        NSOpenGLPixelFormatAttribute color24[] = {NSOpenGLPFAColorSize, 24, 0};
        NSOpenGLPixelFormatAttribute color16[] = {NSOpenGLPFAColorSize, 16, 0};
        NSOpenGLPixelFormatAttribute noAlpha[] = {NSOpenGLPFAColorSize, 24, NSOpenGLPFAAlphaSize, 0, 0};
        NSOpenGLPixelFormatAttribute doubleBuffered[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFADepthSize, 24, 0};
        expectFormat("ColorSize 24", [[[NSOpenGLPixelFormat alloc] initWithAttributes:color24] autorelease], 0);
        expectFormat("ColorSize 16", [[[NSOpenGLPixelFormat alloc] initWithAttributes:color16] autorelease], 0);
        expectFormat("AlphaSize 0", [[[NSOpenGLPixelFormat alloc] initWithAttributes:noAlpha] autorelease], 0);
        NSOpenGLPixelFormat *db = [[[NSOpenGLPixelFormat alloc] initWithAttributes:doubleBuffered] autorelease];
        expectEqual("double buffered DoubleBuffer", described(db, NSOpenGLPFADoubleBuffer), 1);

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 120, 100)
                                                       styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [window setTitle:@TITLE];
        [window setBackgroundColor:[NSColor whiteColor]];
        NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 120, 100)] autorelease];
        [window setContentView:root];
        NSOpenGLView *view = [[[NSOpenGLView alloc] initWithFrame:NSMakeRect(0, 0, 120, 100)
                                                      pixelFormat:[NSOpenGLView defaultPixelFormat]] autorelease];
        [root addSubview:view];
        [window orderFront:nil];
        [window display];
        spin(0.5);

        NSOpenGLContext *context = [view openGLContext];
        if (context == nil) {
            printf("FAIL no OpenGL context\n");
            return 1;
        }
        [context makeCurrentContext];
        GLint red = -1, green = -1, blue = -1, alpha = -1;
        glGetIntegerv(GL_RED_BITS, &red);
        glGetIntegerv(GL_GREEN_BITS, &green);
        glGetIntegerv(GL_BLUE_BITS, &blue);
        glGetIntegerv(GL_ALPHA_BITS, &alpha);
        expectEqual("GL_RED_BITS", red, 8);
        expectEqual("GL_GREEN_BITS", green, 8);
        expectEqual("GL_BLUE_BITS", blue, 8);
        expectEqual("GL_ALPHA_BITS", alpha, 8);

        // the surface opacity parameter defaults to 1 and keeps 0 or 1 (macOS 10.14.4 and 26.7.3)
        GLint opacity = -1;
        [context getValues:&opacity forParameter:NSOpenGLContextParameterSurfaceOpacity];
        expectEqual("default surface opacity", opacity, 1);

        glViewport(0, 0, 120, 100);
        glClearColor(0.25f, 0.5f, 0.75f, 0.5f);
        glClear(GL_COLOR_BUFFER_BIT);
        unsigned char pixel[4] = {0, 0, 0, 0};
        glReadPixels(1, 1, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
        BOOL near = abs(pixel[0] - 64) <= 2 && abs(pixel[1] - 128) <= 2 && abs(pixel[2] - 191) <= 2 && abs(pixel[3] - 128) <= 2;
        printf("%s cleared pixel reads back %d %d %d %d (expected about 64 128 191 128)\n", near ? "PASS" : "FAIL", pixel[0],
               pixel[1], pixel[2], pixel[3]);
        if (!near)
            failures++;
        [context flushBuffer];
        spin(1.5);

        const char *grab = getenv("PIXEL_GRAB");
        if (grab == NULL) {
            printf("SKIP pixels: PIXEL_GRAB is not set\n");
        } else {
            char command[1024];
            snprintf(command, sizeof command, "%s %s inside 60 50", grab, TITLE);
            FILE *pipe = popen(command, "r");
            char line[256];
            unsigned value = 0;
            BOOL seen = NO;
            while (pipe != NULL && fgets(line, sizeof line, pipe) != NULL) {
                char label[64];
                if (sscanf(line, "pixel %63s %x", label, &value) == 2 && strcmp(label, "inside") == 0)
                    seen = YES;
            }
            if (pipe != NULL)
                pclose(pipe);
            // opaque: the color (64, 128, 191), not blended with the white behind the window
            BOOL opaque = seen && abs((int) ((value >> 16) & 0xFF) - 64) <= 12 && abs((int) ((value >> 8) & 0xFF) - 128) <= 12 &&
                          abs((int) (value & 0xFF) - 191) <= 12;
            printf("%s window shows the GL surface opaque: %06X (expected about 4080BF)\n", opaque ? "PASS" : "FAIL", seen ? value : 0);
            if (!opaque)
                failures++;
        }
        GLint set = 5;
        [context setValues:&set forParameter:NSOpenGLContextParameterSurfaceOpacity];
        [context getValues:&opacity forParameter:NSOpenGLContextParameterSurfaceOpacity];
        expectEqual("surface opacity set to 5", opacity, 1);
        set = 0;
        [context setValues:&set forParameter:NSOpenGLContextParameterSurfaceOpacity];
        [context getValues:&opacity forParameter:NSOpenGLContextParameterSurfaceOpacity];
        expectEqual("surface opacity set to 0", opacity, 0);

        [window orderOut:nil];
        [window release];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
