// Copyright (C) 2026 Lubos Dolezel
//
// Layers that touch at half points and clip to their bounds leave no gap between them, like layers that don't clip.
// The columns are: plain layers, clipping layers, and clipping layers whose sublayer has the color; then the same as rows.
// Needs a GL-capable backend.
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

enum { SIZE = 128, LAYERS = 4, LENGTH = 10 };

static void addLayers(CALayer *root, int kind, BOOL rows, CGColorRef color) {
    for (int i = 0; i < LAYERS; i++) {
        CGFloat along = 4.5 + i * LENGTH, across = 4 + kind * 14;
        CALayer *layer = [CALayer layer], *painted = layer;
        layer.frame = rows ? CGRectMake(64 + along, across, LENGTH, 10) : CGRectMake(across, along, 10, LENGTH);
        layer.masksToBounds = kind > 0;
        if (kind == 2) {
            painted = [CALayer layer];
            painted.frame = layer.bounds;
            [layer addSublayer: painted];
        }
        painted.backgroundColor = color;
        [root addSublayer: layer];
    }
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, SIZE, SIZE);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                      styleMask: NSBorderlessWindowMask
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        NSOpenGLView *view = [[[NSOpenGLView alloc] initWithFrame: frame] autorelease];
        [window setContentView: view];
        NSOpenGLContext *context = [view openGLContext];
        if ([context CGLContextObj] == NULL) {
            puts("FAIL: no OpenGL context");
            return 2;
        }
        [view lockFocus];
        glViewport(0, 0, SIZE, SIZE);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, SIZE, 0, SIZE, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);

        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(0, 0, SIZE, SIZE);
        for (int kind = 0; kind < 3; kind++) {
            addLayers(root, kind, NO, red);
            addLayers(root, kind, YES, red);
        }
        CGColorRelease(red);
        CARenderer *renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj] options: nil];
        renderer.bounds = CGRectMake(0, 0, SIZE, SIZE);
        renderer.layer = root;
        [renderer render];
        glFinish();
        static unsigned char pixels[SIZE][SIZE][4];
        glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        GLenum error = glGetError();
        [view unlockFocus];
        if (error != GL_NO_ERROR) {
            printf("FAIL: OpenGL error %u\n", error);
            failures++;
        }
        for (int kind = 0; kind < 3; kind++) {
            for (int rows = 0; rows < 2; rows++) {
                // The outermost half points may go either way.
                for (int i = 5; i < 4 + LAYERS * LENGTH; i++) {
                    int across = 4 + kind * 14 + 5;
                    const unsigned char *pixel = rows ? pixels[across][64 + i] : pixels[i][across];
                    if (pixel[0] < 200) {
                        printf("FAIL: kind %d %s: gap at %d\n", kind, rows ? "across" : "up", i);
                        failures++;
                    }
                }
            }
        }
        [NSOpenGLContext clearCurrentContext];
        [window release];
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
