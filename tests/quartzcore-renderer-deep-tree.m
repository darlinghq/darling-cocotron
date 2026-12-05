// Copyright (C) 2026 Lubos Dolezel
//
// CARenderer draws a deep layer tree with the same matrices as a shallow one. The GL modelview stack is only 32 entries deep
// (GL_MAX_MODELVIEW_STACK_DEPTH of Mesa), so a renderer that pushes it twice per layer level overflows it below 16 levels; the
// pops of the ignored pushes then take the matrices of shallower levels, and the layers drawn after the deep subtree lose the
// flip of their ancestors.
// The root has a geometryFlipped layer S, which has two sublayers: a chain of 20 nested layers, then a layer G with a red 4 x 4
// child at (2, 2) of G's coordinates. G lies in the flipped coordinates of S, so the child belongs at the top left of the
// drawable: pixels y 58..61 counted from the bottom.
// Needs a GL-capable backend (X11 on Xvfb).
// Exit 2/3: no GL context; 5: the child is at the bottom (the flip of S is lost); 6: child missing; 4: GL error (checked last: an overflowing
// matrix stack also sets GL_STACK_OVERFLOW); 0: correct.
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static BOOL isRed(const unsigned char *p) { return p[0] > 200 && p[1] < 20 && p[2] < 20; }
static BOOL isBlack(const unsigned char *p) { return p[0] < 20 && p[1] < 20 && p[2] < 20; }

static CALayer *plainLayer(void) {
    CALayer *layer = [CALayer layer];
    layer.anchorPoint = CGPointZero;
    layer.position = CGPointZero;
    layer.bounds = CGRectMake(0, 0, 64, 64);
    return layer;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 64, 64);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                      styleMask: NSBorderlessWindowMask
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: frame];
        [window setContentView: view];
        [view release];
        NSOpenGLContext *context = [view openGLContext];
        if (context == nil || [context CGLContextObj] == NULL)
            return 2;
        [view lockFocus];
        if (CGLGetCurrentContext() != [context CGLContextObj])
            return 3;

        glViewport(0, 0, 64, 64);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 64, 0, 64, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);

        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        CALayer *root = plainLayer();
        CALayer *flipped = plainLayer();
        flipped.geometryFlipped = YES;

        CALayer *chain = plainLayer(), *deepest = chain;
        for (int level = 0; level < 20; level++) {
            CALayer *next = plainLayer();
            [deepest addSublayer: next];
            deepest = next;
        }

        CALayer *after = plainLayer();
        CALayer *marker = [CALayer layer];
        marker.anchorPoint = CGPointZero;
        marker.position = CGPointMake(2, 2);
        marker.bounds = CGRectMake(0, 0, 4, 4);
        marker.backgroundColor = red;
        CGColorRelease(red);
        [after addSublayer: marker];

        [flipped addSublayer: chain];
        [flipped addSublayer: after];
        [root addSublayer: flipped];

        CARenderer *renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj]
                                                          options: nil];
        renderer.bounds = CGRectMake(0, 0, 64, 64);
        renderer.layer = root;
        [renderer render];
        glFinish();

        unsigned char top[4], bottom[4];
        glReadPixels(4, 60, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, top);
        glReadPixels(4, 4, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, bottom);
        GLenum error = glGetError();
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];

        if (isRed(bottom)) {
            fprintf(stderr, "the layer after a deep subtree is drawn without the flip of its superlayer\n");
            return 5;
        }
        if (!isRed(top) || !isBlack(bottom)) {
            fprintf(stderr, "top=(%u,%u,%u) bottom=(%u,%u,%u)\n", top[0], top[1], top[2], bottom[0], bottom[1], bottom[2]);
            return 6;
        }
        if (error != GL_NO_ERROR) {
            fprintf(stderr, "OpenGL error: %u\n", error);
            return 4;
        }
        puts("PASS: CARenderer deep layer tree");
        return 0;
    }
}
