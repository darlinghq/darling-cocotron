// Copyright (C) 2026 Lubos Dolezel
//
// -[CARenderer addUpdateRect:], -updateBounds and -nextFrameTime through public API, into an offscreen
// framebuffer. Expected values: Apple's documentation of the three methods, and observation of the same
// calls on macOS 26.7.3 (the null region, the rounding and the union of rectangles).
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

enum { W = 200, H = 100 };
static int failures;

static void expect(BOOL ok, const char *name) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    failures += !ok;
}

static void expectRegion(CARenderer *renderer, CGRect expected, const char *name) {
    CGRect got = [renderer updateBounds];
    BOOL ok = CGRectEqualToRect(got, expected);
    expect(ok, name);
    if (!ok)
        printf("       got %g,%g %gx%g\n", got.origin.x, got.origin.y, got.size.width, got.size.height);
}

static CALayer *box(CGRect frame) {
    CALayer *layer = [CALayer layer];
    [layer setFrame: frame];
    CGColorRef color = CGColorCreateGenericRGB(1, 0, 0, 1);
    [layer setBackgroundColor: color];
    CGColorRelease(color);
    return layer;
}

static void begin(CARenderer *renderer, CFTimeInterval time) {
    [renderer beginFrameAtTime: time timeStamp: NULL];
}

static void draw(CARenderer *renderer) {
    [renderer render];
    [renderer endFrame];
    glFinish();
}

int main(void) {
    @autoreleasepool {
        CGLPixelFormatAttribute attributes[] = {0};
        CGLPixelFormatObj format = NULL;
        CGLContextObj context = NULL;
        GLint count = 0;
        GLuint framebuffer, renderbuffer;

        CGLChoosePixelFormat(attributes, &format, &count);
        CGLCreateContext(format, NULL, &context);
        CGLReleasePixelFormat(format);
        CGLSetCurrentContext(context);
        glGenFramebuffers(1, &framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        glGenRenderbuffers(1, &renderbuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, W, H);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
            puts("FAIL no framebuffer");
            return 1;
        }
        glViewport(0, 0, W, H);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, W, 0, H, -1, 1);
        glMatrixMode(GL_MODELVIEW);

        [CATransaction setDisableActions: YES];
        CALayer *root = [CALayer layer];
        [root setFrame: CGRectMake(0, 0, W, H)];
        CALayer *a = box(CGRectMake(10, 10, 20, 20));
        [root addSublayer: a];
        CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
        expect(CGRectIsNull([renderer updateBounds]) && isinf([renderer nextFrameTime]),
               "no region and no next frame without a frame");
        [renderer setLayer: root];
        [renderer setBounds: CGRectMake(0, 0, W, H)];
        [CATransaction flush];

        CFTimeInterval t = CACurrentMediaTime();
        begin(renderer, t);
        expectRegion(renderer, CGRectMake(10, 10, 20, 20), "the first frame updates what is drawn");
        expect(isinf([renderer nextFrameTime]), "nothing animates: no next frame");
        [renderer render];
        expectRegion(renderer, CGRectMake(10, 10, 20, 20), "the region stays until the frame ends");
        [renderer endFrame];
        expect(CGRectIsNull([renderer updateBounds]), "no region after the frame");

        begin(renderer, t + 1);
        expect(CGRectIsNull([renderer updateBounds]), "an unchanged tree has nothing to update");
        draw(renderer);

        begin(renderer, t + 2);
        [renderer addUpdateRect: CGRectMake(0, 0, 50, 40)];
        expectRegion(renderer, CGRectMake(0, 0, 50, 40), "an added rectangle");
        [renderer addUpdateRect: CGRectMake(100, 50, 10, 10)];
        expectRegion(renderer, CGRectMake(0, 0, 110, 60), "the union of added rectangles");
        draw(renderer);

        [renderer addUpdateRect: CGRectMake(1, 2, 3, 4)];
        begin(renderer, t + 3);
        expect(CGRectIsNull([renderer updateBounds]), "a rectangle added outside a frame, and the last frame's, are gone");
        [renderer addUpdateRect: CGRectNull];
        [renderer addUpdateRect: CGRectZero];
        expect(CGRectIsNull([renderer updateBounds]), "empty rectangles add nothing");
        [renderer addUpdateRect: CGRectMake(10.5, 10.25, 3.2, 3.1)];
        expectRegion(renderer, CGRectMake(10, 10, 4, 4), "the region is in whole units");
        [renderer addUpdateRect: CGRectMake(300, 300, 5, 5)];
        expectRegion(renderer, CGRectMake(10, 10, 295, 295), "not clipped to the renderer's bounds");
        draw(renderer);

        [a setFrame: CGRectMake(60, 10, 20, 20)];
        [CATransaction flush];
        begin(renderer, t + 4);
        expectRegion(renderer, CGRectMake(10, 10, 70, 20), "a moved layer: where it was and where it is");
        draw(renderer);

        CGColorRef green = CGColorCreateGenericRGB(0, 1, 0, 1);
        [a setBackgroundColor: green];
        CGColorRelease(green);
        [CATransaction flush];
        begin(renderer, t + 5);
        expectRegion(renderer, CGRectMake(60, 10, 20, 20), "a changed colour");
        draw(renderer);

        [a setHidden: YES];
        [CATransaction flush];
        begin(renderer, t + 6);
        expectRegion(renderer, CGRectMake(60, 10, 20, 20), "a hidden layer leaves its place");
        draw(renderer);
        [a setHidden: NO];
        [CATransaction flush];
        begin(renderer, t + 7);
        draw(renderer);
        // that frame was drawn without its region having been asked for: it is up to date all the same
        begin(renderer, t + 8);
        expect(CGRectIsNull([renderer updateBounds]), "a frame drawn without being asked about leaves nothing");
        draw(renderer);

        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath: @"opacity"];
        [fade setFromValue: [NSNumber numberWithFloat: 0]];
        [fade setToValue: [NSNumber numberWithFloat: 1]];
        [fade setDuration: 2];
        [a addAnimation: fade forKey: @"fade"];
        [CATransaction flush];
        CFTimeInterval s = CACurrentMediaTime();
        begin(renderer, s);
        expect([renderer nextFrameTime] == s, "while animating the next frame is due at once");
        expectRegion(renderer, CGRectMake(60, 10, 20, 20), "the animating layer");
        draw(renderer);
        expect(isinf([renderer nextFrameTime]), "no next frame after the frame has ended");
        begin(renderer, s + 1);
        expectRegion(renderer, CGRectMake(60, 10, 20, 20), "still animating");
        draw(renderer);
        begin(renderer, s + 5);
        expect(isinf([renderer nextFrameTime]), "no next frame once the animation is over");
        expectRegion(renderer, CGRectMake(60, 10, 20, 20), "its last change");
        draw(renderer);
        begin(renderer, s + 6);
        expect(CGRectIsNull([renderer updateBounds]), "then nothing");
        draw(renderer);

        [a removeAllAnimations];
        CFTimeInterval later = CACurrentMediaTime() + 100;
        [fade setBeginTime: later];
        [a addAnimation: fade forKey: @"later"];
        [CATransaction flush];
        s = CACurrentMediaTime();
        begin(renderer, s);
        expect(fabs([renderer nextFrameTime] - later) < 1e-6, "a pending animation: the next frame is its begin");
        [renderer updateBounds];
        draw(renderer);
        begin(renderer, s + 1);
        expect(CGRectIsNull([renderer updateBounds]), "nothing changes before it begins");
        draw(renderer);
        [a removeAllAnimations];
        [CATransaction flush];

        begin(renderer, s + 2);
        [renderer updateBounds];
        draw(renderer);
        [renderer setLayer: box(CGRectMake(20, 20, 30, 30))];
        [CATransaction flush];
        begin(renderer, s + 3);
        expectRegion(renderer, CGRectMake(20, 10, 60, 40), "a replaced layer: the old content and the new");
        draw(renderer);

        CALayer *shadowed = [renderer layer];
        [shadowed setShadowOpacity: 1];
        [shadowed setShadowRadius: 2];
        [shadowed setShadowOffset: CGSizeMake(10, 0)];
        [CATransaction flush];
        begin(renderer, s + 4);
        CGRect region = [renderer updateBounds];
        expect(CGRectContainsRect(region, CGRectMake(20, 20, 40, 30)), "the region includes a shadow");
        draw(renderer);
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
