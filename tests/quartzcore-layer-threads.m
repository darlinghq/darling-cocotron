// Copyright (C) 2026 Lubos Dolezel
//
// Core Animation lets a thread change layers inside a transaction while another one draws them. A second thread here
// replaces, again and again, the objects that a frame reads (sublayers, mask, colours, contents, shadow and shape paths,
// gradient colours, text, animations) while CARenderer draws the tree. The test passes if nothing crashes and the tree
// is drawn right afterwards.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>

enum { SIZE = 256, FRAMES = 600 };

static CALayer *root;
static volatile int stop;
static unsigned changes;

static CGColorRef makeColor(CGFloat red, CGFloat green) {
    return CGColorCreateGenericRGB(red, green, 0, 1);
}

static void change(unsigned step) {
    CALayer *branch = [CALayer layer];
    [branch setFrame: CGRectMake(step % 64, step % 32, 128, 128)];
    CGColorRef color = makeColor((step % 5) / 4.0, 0.5);
    [branch setBackgroundColor: color];
    [branch setBorderColor: color];
    [branch setBorderWidth: 2];
    [branch setShadowColor: color];
    [branch setShadowOpacity: 0.5];

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(0, 0, 64 + step % 32, 64));
    [branch setShadowPath: path];

    CAShapeLayer *shape = [CAShapeLayer layer];
    [shape setFrame: CGRectMake(0, 0, 64, 64)];
    [shape setPath: path];
    [shape setStrokeColor: color];
    [shape setLineDashPattern: [NSArray arrayWithObjects: [NSNumber numberWithInt: 2], [NSNumber numberWithInt: 3], nil]];
    CGPathRelease(path);

    CAGradientLayer *gradient = [CAGradientLayer layer];
    [gradient setFrame: CGRectMake(32, 32, 64, 64)];
    [gradient setColors: [NSArray arrayWithObjects: (id) color, (id) color, nil]];
    [gradient setLocations: [NSArray arrayWithObjects: [NSNumber numberWithInt: 0], [NSNumber numberWithInt: 1], nil]];
    CGColorRelease(color);

    CATextLayer *text = [CATextLayer layer];
    [text setFrame: CGRectMake(0, 64, 128, 32)];
    [text setString: [NSString stringWithFormat: @"step %u", step]];

    CALayer *mask = [CALayer layer];
    [mask setFrame: CGRectMake(0, 0, 128, 128)];
    CGColorRef white = makeColor(1, 1);
    [mask setBackgroundColor: white];
    CGColorRelease(white);

    [branch setSublayers: [NSArray arrayWithObjects: shape, gradient, text, nil]];
    [branch setMask: mask];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath: @"opacity"];
    [fade setFromValue: [NSNumber numberWithFloat: 0.5]];
    [fade setDuration: 1];
    [branch addAnimation: fade forKey: @"fade"];

    // Change what is already on screen as well, then drop it.
    CALayer *old = [[root sublayers] objectAtIndex: 0];
    for (CALayer *child in [old sublayers]) {
        if ([child isKindOfClass: [CAShapeLayer class]])
            [(CAShapeLayer *) child setPath: NULL];
        if ([child isKindOfClass: [CAGradientLayer class]])
            [(CAGradientLayer *) child setColors: nil];
        if ([child isKindOfClass: [CATextLayer class]])
            [(CATextLayer *) child setString: @"gone"];
    }
    [old setMask: nil];
    [old setShadowPath: NULL];
    [old setBackgroundColor: NULL];
    [old removeAllAnimations];
    [root replaceSublayer: old with: branch];
}

static void *changeLayers(void *argument) {
    while (!stop) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        [CATransaction begin];
        change(changes++);
        [CATransaction commit];
        [pool drain];
    }
    return NULL;
}

static void draw(CARenderer *renderer) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer render];
    [renderer endFrame];
    glFinish();
    [pool drain];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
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
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIZE, SIZE);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);

    [CATransaction begin];
    root = [[CALayer alloc] init];
    [root setFrame: CGRectMake(0, 0, SIZE, SIZE)];
    [root addSublayer: [CALayer layer]];
    [CATransaction commit];

    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    [renderer setLayer: root];
    [renderer setBounds: CGRectMake(0, 0, SIZE, SIZE)];
    draw(renderer);

    pthread_t thread;
    pthread_create(&thread, NULL, changeLayers, NULL);
    for (int frame = 0; frame < FRAMES; frame++)
        draw(renderer);
    stop = 1;
    pthread_join(thread, NULL);

    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    CALayer *last = [CALayer layer];
    [last setFrame: CGRectMake(0, 0, SIZE, SIZE)];
    CGColorRef green = makeColor(0, 1);
    [last setBackgroundColor: green];
    CGColorRelease(green);
    [root setSublayers: [NSArray arrayWithObject: last]];
    [CATransaction commit];
    draw(renderer);

    uint8_t pixel[4] = {0};
    glReadPixels(SIZE / 2, SIZE / 2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    int ok = pixel[0] < 40 && pixel[1] > 200 && pixel[2] < 40;
    printf("%u changes during %d frames\n", changes, (int) FRAMES);
    printf("%s the tree draws right afterwards (%d %d %d)\n", ok ? "PASS" : "FAIL", pixel[0], pixel[1], pixel[2]);
    [pool drain];
    return !ok;
}
