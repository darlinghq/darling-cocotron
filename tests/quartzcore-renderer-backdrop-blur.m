/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#define GL_GLEXT_PROTOTYPES 1
#define GL_SILENCE_DEPRECATION 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

@interface CAFilter : NSObject
+ (instancetype) filterWithType: (NSString *) type;
- (void) setEnabled: (BOOL) enabled;
@end

enum {
    Width = 240,
    Height = 120
};

static uint8_t pixels[Width * Height * 4];

static void expect(BOOL passed, const char *reason) {
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", reason);
        exit(1);
    }
}

static CALayer *colorLayer(CGRect frame, CGFloat red, CGFloat green, CGFloat blue) {
    CALayer *layer = [CALayer layer];
    layer.frame = frame;
    CGColorRef color = CGColorCreateGenericRGB(red, green, blue, 1);
    layer.backgroundColor = color;
    CGColorRelease(color);
    return layer;
}

static const uint8_t *pixel(int x, int y) {
    return &pixels[4 * (y * Width + x)];
}

static void render(CARenderer *renderer) {
    [CATransaction flush];
    glViewport(0, 0, Width, Height);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, Width, 0, Height, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer render];
    [renderer endFrame];
    glFinish();
    glReadPixels(0, 0, Width, Height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

int main(void) {
    @autoreleasepool {
        CGLPixelFormatAttribute attributes[] = {0};
        CGLPixelFormatObj format = NULL;
        CGLContextObj context = NULL;
        GLint screenCount = 0;
        expect(CGLChoosePixelFormat(attributes, &format, &screenCount) == kCGLNoError &&
               format != NULL, "OpenGL pixel format");
        expect(CGLCreateContext(format, NULL, &context) == kCGLNoError && context != NULL,
               "OpenGL context");
        CGLReleasePixelFormat(format);
        expect(CGLSetCurrentContext(context) == kCGLNoError, "make OpenGL context current");

        GLuint framebuffer, colorBuffer;
        glGenFramebuffers(1, &framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        glGenRenderbuffers(1, &colorBuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, colorBuffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, Width, Height);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, colorBuffer);
        expect(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "color buffer");

        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(0, 0, Width, Height);
        [root addSublayer: colorLayer(CGRectMake(0, 0, Width / 2, Height), 1, 0, 0)];
        [root addSublayer: colorLayer(CGRectMake(Width / 2, 0, Width / 2, Height), 0, 0, 1)];

        Class backdropClass = NSClassFromString(@"CABackdropLayer");
        Class filterClass = NSClassFromString(@"CAFilter");
        expect(backdropClass != Nil && filterClass != Nil, "backdrop and filter classes");
        CALayer *backdrop = [backdropClass layer];
        backdrop.frame = CGRectMake(30, 20, 180, 80);
        CAFilter *blur = [filterClass filterWithType: @"gaussianBlur"];
        [blur setValue: @8 forKey: @"inputRadius"];
        backdrop.backgroundFilters = @[blur];
        [backdrop addSublayer: colorLayer(CGRectMake(70, 40, 40, 14), 0, 1, 0)];
        [root addSublayer: backdrop];

        CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
        renderer.bounds = root.bounds;
        renderer.layer = root;

        [blur setEnabled: NO];
        render(renderer);
        expect(pixel(119, 40)[0] > 245 && pixel(119, 40)[2] < 10 &&
               pixel(120, 40)[0] < 10 && pixel(120, 40)[2] > 245, "disabled filter is sharp");

        [blur setEnabled: YES];
        render(renderer);
        const uint8_t *edge = pixel(120, 40);
        printf("Backdrop edge RGBA %u %u %u %u\n", edge[0], edge[1], edge[2], edge[3]);
        expect(edge[0] > 70 && edge[0] < 185 && edge[1] < 15 &&
               edge[2] > 70 && edge[2] < 185 && edge[3] > 245, "backdrop mixes the edge colors");
        expect(pixel(119, 10)[0] > 245 && pixel(120, 10)[2] > 245 &&
               pixel(119, 10)[2] < 10 && pixel(120, 10)[0] < 10, "pixels outside the backdrop stay sharp");
        expect(pixel(99, 65)[1] < 20 && pixel(100, 65)[1] > 245,
               "foreground stays sharp over the blur");

        renderer.layer = nil;
        glDeleteFramebuffers(1, &framebuffer);
        glDeleteRenderbuffers(1, &colorBuffer);
        CGLSetCurrentContext(NULL);
        CGLReleaseContext(context);
        puts("PASS: rectangular backdrop blur preserves its bounds and sharp foreground");
    }
    return 0;
}
