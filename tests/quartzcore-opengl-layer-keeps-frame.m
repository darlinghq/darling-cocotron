// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A CAOpenGLLayer that answers NO to -canDrawInCGLContext:... keeps showing its last frame, as JavaFX's layer does when it
// has nothing new. The frame is drawn by CARenderer into an offscreen framebuffer, so this needs a GL display (run it under
// X11); build against AppKit, OpenGL and QuartzCore.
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

static BOOL canDraw = YES;
static int asked, drawn;

@interface OneColorLayer : CAOpenGLLayer
@end

@implementation OneColorLayer
// any renderer will do: the default format may want one that a virtual machine does not have
- (CGLPixelFormatObj) copyCGLPixelFormatForDisplayMask: (uint32_t) mask {
    CGLPixelFormatAttribute attributes[] = {kCGLPFAColorSize, 24, kCGLPFAAlphaSize, 8, 0};
    CGLPixelFormatObj format = NULL;
    GLint screens;
    CGLChoosePixelFormat(attributes, &format, &screens);
    return format;
}

- (BOOL) canDrawInCGLContext: (CGLContextObj) context
                 pixelFormat: (CGLPixelFormatObj) format
                forLayerTime: (CFTimeInterval) time
                 displayTime: (const CVTimeStamp *) stamp
{
    asked++;
    return canDraw;
}

// red the first time, then green
- (void) drawInCGLContext: (CGLContextObj) context
              pixelFormat: (CGLPixelFormatObj) format
             forLayerTime: (CFTimeInterval) time
              displayTime: (const CVTimeStamp *) stamp
{
    glClearColor(drawn == 0, drawn > 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    drawn++;
    [super drawInCGLContext: context pixelFormat: format forLayerTime: time displayTime: stamp];
}
@end

static void place(CALayer *layer, CGRect frame) {
    layer.anchorPoint = CGPointZero;
    layer.position = frame.origin;
    layer.bounds = CGRectMake(0, 0, frame.size.width, frame.size.height);
}

// Shows the tree once more and compares the middle of the layer.
static void show(CARenderer *renderer, CGLContextObj context, CALayer *layer, int red, int green, const char *what) {
    GLubyte pixel[4] = {0};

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
    glReadPixels(kSize / 2, kSize / 2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    printf("INFO %s: %d,%d,%d asked %d drawn %d\n", what, pixel[0], pixel[1], pixel[2], asked, drawn);
    expect(abs(pixel[0] - red) < 8 && abs(pixel[1] - green) < 8 && pixel[2] < 8, what);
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

        CALayer *root = [CALayer layer];
        OneColorLayer *layer = [OneColorLayer layer];
        place(root, CGRectMake(0, 0, kSize, kSize));
        place(layer, CGRectMake(10, 10, 80, 80));
        [root addSublayer: layer];
        CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
        renderer.layer = root;
        renderer.bounds = CGRectMake(0, 0, kSize, kSize);

        show(renderer, context, layer, 255, 0, "the first frame is shown");
        canDraw = NO;
        int before = asked;
        for (int i = 0; i < 4; i++)
            show(renderer, context, layer, 255, 0, "it stays while the layer cannot draw");
        expect(asked > before && drawn == 1, "the layer was asked and did not draw");
        canDraw = YES;
        show(renderer, context, layer, 0, 255, "the next frame replaces it");
        renderer.layer = nil;
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
