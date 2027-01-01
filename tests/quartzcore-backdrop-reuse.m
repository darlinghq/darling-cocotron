/* Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#import "../QuartzCore/CABackdropLayer.h"
#import "../QuartzCore/CAFilter.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { Width = 240, Height = 180 };
static uint8_t actual[Width * Height * 4], fresh[sizeof(actual)];
static CGLContextObj context;
static GLuint query;

static void expect(BOOL passed, const char *reason) {
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", reason);
        exit(1);
    }
}

static CALayer *colorLayer(CGRect rect, CGFloat r, CGFloat g, CGFloat b) {
    CALayer *layer = [CALayer layer];
    layer.frame = rect;
    CGColorRef color = CGColorCreateGenericRGB(r, g, b, 1);
    layer.backgroundColor = color;
    CGColorRelease(color);
    return layer;
}

static CARenderer *rendererFor(CALayer *root) {
    CARenderer *renderer = [[CARenderer rendererWithCGLContext: context options: nil] retain];
    renderer.bounds = root.bounds;
    renderer.layer = root;
    return renderer;
}

static GLuint draw(CARenderer *renderer, CGRect scissor, uint8_t *target) {
    glViewport(0, 0, Width, Height);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, Width, 0, Height, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    if (!CGRectIsNull(scissor)) {
        glEnable(GL_SCISSOR_TEST);
        glScissor(scissor.origin.x, scissor.origin.y, scissor.size.width, scissor.size.height);
    }
    [CATransaction flush];
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    (void) [renderer updateBounds];
    glBeginQuery(GL_SAMPLES_PASSED, query);
    [renderer render];
    glEndQuery(GL_SAMPLES_PASSED);
    [renderer endFrame];
    glDisable(GL_SCISSOR_TEST);
    GLuint samples = 0;
    glGetQueryObjectuiv(query, GL_QUERY_RESULT, &samples);
    glReadPixels(0, 0, Width, Height, GL_RGBA, GL_UNSIGNED_BYTE, target);
    return samples;
}

static GLuint compareWithFresh(CARenderer *renderer, CALayer *root, CGRect rect) {
    GLuint samples = draw(renderer, rect, actual);
    CARenderer *reference = rendererFor(root);
    (void) draw(reference, CGRectNull, fresh);
    [reference setLayer: nil];
    [reference release];
    if (CGRectIsNull(rect))
        rect = CGRectMake(0, 0, Width, Height);
    for (int y = CGRectGetMinY(rect); y < CGRectGetMaxY(rect); y++) {
        size_t start = 4 * (y * Width + (int) rect.origin.x);
        expect(memcmp(actual + start, fresh + start, 4 * (size_t) rect.size.width) == 0,
               "cached and fresh renderers agree in the output region");
    }
    return samples;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    GLint screens = 0;
    expect(CGLChoosePixelFormat(attributes, &format, &screens) == kCGLNoError && format != NULL, "pixel format");
    expect(CGLCreateContext(format, NULL, &context) == kCGLNoError &&
           CGLSetCurrentContext(context) == kCGLNoError, "OpenGL context");
    CGLReleasePixelFormat(format);

    GLuint framebuffer, buffer;
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glGenRenderbuffers(1, &buffer);
    glBindRenderbuffer(GL_RENDERBUFFER, buffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, Width, Height);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, buffer);
    expect(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "drawable");
    glGenQueries(1, &query);

    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    CALayer *root = colorLayer(CGRectMake(0, 0, Width, Height), 0, 0, 0);
    CALayer *behind = colorLayer(CGRectMake(85, 20, 52, 140), .9, .9, .9);
    [root addSublayer: behind];
    CALayer *distant = colorLayer(CGRectMake(0, 25, 4, 20), 0, 0, 1);
    [root addSublayer: distant];
    CABackdropLayer *glass = [CABackdropLayer layer];
    glass.frame = CGRectMake(60, 40, 120, 95);
    CAFilter *filter = [CAFilter filterWithType: kCAFilterGaussianBlur];
    [filter setValue: [NSNumber numberWithInt: 14] forKey: kCAFilterInputRadius];
    glass.backgroundFilters = [NSArray arrayWithObject: filter];
    [root addSublayer: glass];
    CALayer *front = colorLayer(CGRectMake(97, 60, 45, 28), 1, 0, 0);
    [root addSublayer: front];

    CARenderer *renderer = rendererFor(root);
    GLuint first = compareWithFresh(renderer, root, CGRectNull);
    GLuint cached = compareWithFresh(renderer, root, CGRectNull);
    expect(first > cached, "stable backdrop skips the filtering passes");
    distant.frame = CGRectOffset(distant.frame, 1, 0);
    expect(compareWithFresh(renderer, root, CGRectNull) == cached, "bounded movement outside the capture reuses the blur");
    front.frame = CGRectOffset(front.frame, 12, 0);
    expect(compareWithFresh(renderer, root, CGRectNull) == cached, "front layer movement keeps the cached blur");
    behind.frame = CGRectOffset(behind.frame, -10, 0);
    expect(compareWithFresh(renderer, root, CGRectNull) > cached, "movement behind triggers capture");
    glass.frame = CGRectOffset(glass.frame, 4, 0);
    expect(compareWithFresh(renderer, root, CGRectNull) > cached, "moving backdrop triggers capture");

    behind.frame = CGRectOffset(behind.frame, 30, 0);
    (void) compareWithFresh(renderer, root, CGRectMake(82, 45, 20, 29));
    expect(actual[4 * (65 * Width + 110)] == 255, "pixels outside the scissor keep the previous red foreground");
    [glass removeFromSuperlayer];
    (void) compareWithFresh(renderer, root, CGRectNull);
    [CATransaction commit];

    [renderer setLayer: nil];
    [renderer release];
    glDeleteQueries(1, &query);
    [pool drain];
    glDeleteRenderbuffers(1, &buffer);
    glDeleteFramebuffers(1, &framebuffer);
    CGLSetCurrentContext(NULL);
    CGLReleaseContext(context);
    puts("PASS");
    return 0;
}
