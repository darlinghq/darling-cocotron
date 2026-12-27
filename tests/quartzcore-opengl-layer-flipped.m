// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// The frame of a CAOpenGLLayer is upright whatever the geometryFlipped of the layer and of its superlayers is, like the
// contents of any other layer. AppKit sets it on the layer that a flipped view hosts (as a window of JavaFX does). The
// frame is drawn by CARenderer into an offscreen framebuffer, so this needs a GL display (run it under X11); build against
// AppKit, OpenGL and QuartzCore.
#define GL_GLEXT_PROTOTYPES
#define GL_SILENCE_DEPRECATION
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { kSize = 100 };

static int failures;
static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    failures += !condition;
}

// Red in the upper half of its viewport, green in the lower one.
@interface HalvesLayer : CAOpenGLLayer
@end

@implementation HalvesLayer
// any renderer will do: the default format may want one that a virtual machine does not have
- (CGLPixelFormatObj) copyCGLPixelFormatForDisplayMask: (uint32_t) mask {
    CGLPixelFormatAttribute attributes[] = {kCGLPFAColorSize, 24, kCGLPFAAlphaSize, 8, 0};
    CGLPixelFormatObj format = NULL;
    GLint screens;
    CGLChoosePixelFormat(attributes, &format, &screens);
    return format;
}

- (void) drawInCGLContext: (CGLContextObj) context
              pixelFormat: (CGLPixelFormatObj) format
             forLayerTime: (CFTimeInterval) time
              displayTime: (const CVTimeStamp *) stamp
{
    GLint viewport[4];
    glGetIntegerv(GL_VIEWPORT, viewport);
    glClearColor(0, 1, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, viewport[3] / 2, viewport[2], viewport[3]);
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glDisable(GL_SCISSOR_TEST);
    [super drawInCGLContext: context pixelFormat: format forLayerTime: time displayTime: stamp];
}
@end

static void place(CALayer *layer, CGRect frame) {
    layer.anchorPoint = CGPointZero;
    layer.position = frame.origin;
    layer.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
}

// Where the GL layer shows red and green, in rows from the top of the picture.
static void checkTree(CGLContextObj context, BOOL rootFlipped, BOOL layerFlipped, const char *what) {
    static GLubyte pixels[4 * kSize * kSize];
    CALayer *root = [CALayer layer];
    HalvesLayer *layer = [HalvesLayer layer];

    place(root, CGRectMake(0, 0, kSize, kSize));
    root.geometryFlipped = rootFlipped;
    // 40 x 40 at (30, 10): near the bottom, or near the top of a flipped root
    place(layer, CGRectMake(30, 10, 40, 40));
    layer.geometryFlipped = layerFlipped;
    [root addSublayer: layer];
    [CATransaction flush];

    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    renderer.layer = root;
    renderer.bounds = CGRectMake(0, 0, kSize, kSize);
    for (int frame = 0; frame < 3; frame++) {
        [layer setNeedsDisplay];
        [layer displayIfNeeded];
        [CATransaction flush];
        CGLSetCurrentContext(context);
        glViewport(0, 0, kSize, kSize);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, kSize, 0, kSize, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glClearColor(0, 0, 1, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
        // macOS draws only what is marked; Darling draws everything and does not have the method
        if ([renderer respondsToSelector: @selector(addUpdateRect:)])
            [renderer addUpdateRect: renderer.bounds];
        [renderer render];
        [renderer endFrame];
        glFinish();
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
    }
    CGLSetCurrentContext(context);
    memset(pixels, 0, sizeof(pixels));
    glReadPixels(0, 0, kSize, kSize, GL_RGBA, GL_UNSIGNED_BYTE, pixels);

    int top = rootFlipped ? 10 : 50; // of the layer
    const GLubyte *upper = pixels + 4 * ((kSize - 1 - (top + 10)) * kSize + 50);
    const GLubyte *lower = pixels + 4 * ((kSize - 1 - (top + 30)) * kSize + 50);
    printf("INFO %s: upper %d,%d,%d lower %d,%d,%d\n", what, upper[0], upper[1], upper[2], lower[0], lower[1], lower[2]);
    expect(upper[0] > 200 && upper[1] < 50 && lower[0] < 50 && lower[1] > 200, what);
    renderer.layer = nil;
}

int main(void) {
    setbuf(stdout, NULL);
    @autoreleasepool {
        [NSApplication sharedApplication]; // registers the window system's display with CGL

        CGLPixelFormatAttribute attributes[] = {0};
        CGLPixelFormatObj format = NULL;
        GLint screens;
        CGLContextObj context = NULL;
        GLuint framebuffer, colorbuffer;

        if (CGLChoosePixelFormat(attributes, &format, &screens) != kCGLNoError ||
            CGLCreateContext(format, NULL, &context) != kCGLNoError || CGLSetCurrentContext(context) != kCGLNoError) {
            puts("FAIL: no OpenGL context");
            return 1;
        }
        glGenFramebuffers(1, &framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        glGenRenderbuffers(1, &colorbuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, colorbuffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, kSize, kSize);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, colorbuffer);
        expect(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "offscreen framebuffer");

        checkTree(context, NO, NO, "upright in an unflipped tree");
        checkTree(context, NO, YES, "upright when the layer is flipped");
        checkTree(context, YES, NO, "upright when the superlayer is flipped");
        checkTree(context, YES, YES, "upright when both are flipped");
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
