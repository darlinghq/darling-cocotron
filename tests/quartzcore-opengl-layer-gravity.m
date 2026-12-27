// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A CAOpenGLLayer places its frame by contentsGravity and contentsRect, like the contents of any other layer: a frame that is
// kept while the bounds change stays in its corner or is stretched. The boxes are what macOS 26.7.3 draws. The frame is drawn
// by CARenderer into an offscreen framebuffer, so this needs a GL display (run it under X11); build against AppKit, OpenGL
// and QuartzCore.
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

// Red in the upper half of its viewport and green in the lower one, or sideways red on the left and green on the right.
@interface HalvesLayer : CAOpenGLLayer {
    BOOL _sideways;
}
@property BOOL sideways;
@end

@implementation HalvesLayer
@synthesize sideways = _sideways;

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
    if (_sideways)
        glScissor(0, 0, viewport[2] / 2, viewport[3]);
    else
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

typedef struct {
    NSString *const *gravity;
    int width, height; // of the layer, whose frame is drawn at 40 x 40
    BOOL rootFlipped;
    CGFloat scale;
    CGRect part;
    BOOL redraw;
    int red[4], green[4]; // first x and y, last x and y; y goes up; -1 for none
    BOOL sideways;
} Case;

static const Case cases[] = {
    { &kCAGravityResize, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 40, 89, 69 }, { 10, 10, 89, 39 } },
    { &kCAGravityResize, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 25, 29, 39 }, { 10, 10, 29, 24 } },
    { &kCAGravityResize, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 60, 89, 89 }, { 10, 30, 89, 59 } },
    { &kCAGravityResize, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 75, 29, 89 }, { 10, 60, 29, 74 } },
    { &kCAGravityTopLeft, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 50, 49, 69 }, { 10, 30, 49, 49 } },
    { &kCAGravityTopLeft, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 20, 49, 39 }, { 10, 0, 49, 19 } },
    { &kCAGravityTopLeft, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 50, 49, 69 }, { 10, 30, 49, 49 } },
    { &kCAGravityTopLeft, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 80, 49, 99 }, { 10, 60, 49, 79 } },
    { &kCAGravityBottomLeft, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 30, 49, 49 }, { 10, 10, 49, 29 } },
    { &kCAGravityBottomLeft, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 30, 49, 49 }, { 10, 10, 49, 29 } },
    { &kCAGravityBottomLeft, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 70, 49, 89 }, { 10, 50, 49, 69 } },
    { &kCAGravityBottomLeft, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 70, 49, 89 }, { 10, 50, 49, 69 } },
    { &kCAGravityTop, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 30, 50, 69, 69 }, { 30, 30, 69, 49 } },
    { &kCAGravityTop, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 0, 20, 39, 39 }, { 0, 0, 39, 19 } },
    { &kCAGravityTop, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 30, 50, 69, 69 }, { 30, 30, 69, 49 } },
    { &kCAGravityTop, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 0, 80, 39, 99 }, { 0, 60, 39, 79 } },
    { &kCAGravityCenter, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 30, 40, 69, 59 }, { 30, 20, 69, 39 } },
    { &kCAGravityCenter, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 0, 25, 39, 44 }, { 0, 5, 39, 24 } },
    { &kCAGravityCenter, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 30, 60, 69, 79 }, { 30, 40, 69, 59 } },
    { &kCAGravityCenter, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 0, 75, 39, 94 }, { 0, 55, 39, 74 } },
    { &kCAGravityBottomRight, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 50, 30, 89, 49 }, { 50, 10, 89, 29 } },
    { &kCAGravityBottomRight, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 0, 30, 29, 49 }, { 0, 10, 29, 29 } },
    { &kCAGravityBottomRight, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 50, 70, 89, 89 }, { 50, 50, 89, 69 } },
    { &kCAGravityBottomRight, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 0, 70, 29, 89 }, { 0, 50, 29, 69 } },
    { &kCAGravityResizeAspect, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 20, 40, 79, 69 }, { 20, 10, 79, 39 } },
    { &kCAGravityResizeAspect, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 25, 29, 34 }, { 10, 15, 29, 24 } },
    { &kCAGravityResizeAspect, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 20, 60, 79, 89 }, { 20, 30, 79, 59 } },
    { &kCAGravityResizeAspect, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 75, 29, 84 }, { 10, 65, 29, 74 } },
    { &kCAGravityResizeAspectFill, 80, 60, NO, 1, {{0, 0}, {1, 1}}, NO, { 10, 40, 89, 79 }, { 10, 0, 89, 39 } },
    { &kCAGravityResizeAspectFill, 20, 30, NO, 1, {{0, 0}, {1, 1}}, NO, { 5, 25, 34, 39 }, { 5, 10, 34, 24 } },
    { &kCAGravityResizeAspectFill, 80, 60, YES, 1, {{0, 0}, {1, 1}}, NO, { 10, 60, 89, 99 }, { 10, 20, 89, 59 } },
    { &kCAGravityResizeAspectFill, 20, 30, YES, 1, {{0, 0}, {1, 1}}, NO, { 5, 75, 34, 89 }, { 5, 60, 34, 74 } },
    { &kCAGravityTopLeft, 80, 60, NO, 2, {{0, 0}, {1, 1}}, NO, { 10, 50, 49, 69 }, { 10, 30, 49, 49 } },
    { &kCAGravityTopLeft, 80, 60, NO, 1, {{0, 0}, {1, 1}}, YES, { 10, 40, 89, 69 }, { 10, 10, 89, 39 } },
    { &kCAGravityResize, 40, 40, NO, 1, {{0, 0}, {1, 0.5}}, NO, { -1, -1, -1, -1 }, { 10, 10, 49, 49 } },
    { &kCAGravityResize, 40, 40, YES, 1, {{0, 0}, {1, 0.5}}, NO, { 10, 50, 49, 89 }, { -1, -1, -1, -1 } },
    { &kCAGravityResize, 40, 40, NO, 1, {{0, 0}, {1, 0.5}}, YES, { -1, -1, -1, -1 }, { 10, 10, 49, 49 } },
    { &kCAGravityTopLeft, 80, 60, NO, 1, {{0.25, 0.25}, {0.5, 0.75}}, NO, { 10, 40, 19, 69 }, { 20, 40, 29, 69 }, YES },
    { &kCAGravityTopLeft, 80, 60, NO, 1, {{0.25, 0.25}, {0.5, 0.75}}, NO, { 10, 50, 29, 69 }, { 10, 40, 29, 49 } },
    { &kCAGravityTopLeft, 80, 60, YES, 1, {{0.25, 0.25}, {0.5, 0.75}}, NO, { 10, 50, 29, 59 }, { 10, 30, 29, 49 } },
};

static void render(CARenderer *renderer, CGLContextObj context) {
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
}

static void boxOf(const GLubyte *pixels, int channel, int *box) {
    box[0] = box[1] = kSize;
    box[2] = box[3] = -1;
    for (int y = 0; y < kSize; y++) {
        for (int x = 0; x < kSize; x++) {
            const GLubyte *p = pixels + 4 * (y * kSize + x);
            if (p[channel] < 128 || p[1 - channel] > 128)
                continue;
            box[0] = MIN(box[0], x);
            box[1] = MIN(box[1], y);
            box[2] = MAX(box[2], x);
            box[3] = MAX(box[3], y);
        }
    }
    if (box[2] < 0)
        box[0] = box[1] = -1;
}

static void checkCase(CGLContextObj context, const Case *c) {
    static GLubyte pixels[4 * kSize * kSize];
    CALayer *root = [CALayer layer];
    HalvesLayer *layer = [HalvesLayer layer];

    place(root, CGRectMake(0, 0, kSize, kSize));
    root.geometryFlipped = c->rootFlipped;
    place(layer, CGRectMake(10, 10, 40, 40));
    layer.contentsGravity = *c->gravity;
    layer.contentsScale = c->scale;
    layer.contentsRect = c->part;
    layer.sideways = c->sideways;
    [root addSublayer: layer];
    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    renderer.layer = root;
    renderer.bounds = CGRectMake(0, 0, kSize, kSize);
    for (int i = 0; i < 3; i++) {
        [layer setNeedsDisplay];
        [layer displayIfNeeded];
        render(renderer, context);
    }

    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    place(layer, CGRectMake(10, 10, c->width, c->height));
    [CATransaction commit];
    if (c->redraw)
        [layer setNeedsDisplay];
    [layer displayIfNeeded];
    render(renderer, context);
    render(renderer, context);
    glReadPixels(0, 0, kSize, kSize, GL_RGBA, GL_UNSIGNED_BYTE, pixels);

    int red[4], green[4];
    BOOL same = YES;
    char what[200];
    boxOf(pixels, 0, red);
    boxOf(pixels, 1, green);
    for (int i = 0; i < 4; i++)
        same = same && abs(red[i] - c->red[i]) <= 1 && abs(green[i] - c->green[i]) <= 1;
    snprintf(what, sizeof(what), "%s, %d x %d, flipped %d, scale %g, part %g,%g %gx%g, redrawn %d: red %d,%d..%d,%d green %d,%d..%d,%d",
             [*c->gravity UTF8String], c->width, c->height, c->rootFlipped, c->scale,
             c->part.origin.x, c->part.origin.y, c->part.size.width, c->part.size.height, c->redraw,
             red[0], red[1], red[2], red[3], green[0], green[1], green[2], green[3]);
    expect(same, what);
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

        for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++)
            checkCase(context, &cases[i]);
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
