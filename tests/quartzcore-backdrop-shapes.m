/* Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#define GL_GLEXT_PROTOTYPES 1
#import <CoreImage/CIFilter.h>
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

enum { Width = 240, Height = 180 };
static uint8_t pixels[Width * Height * 4], full[sizeof(pixels)];
static CGLContextObj context;
static GLuint framebuffer, buffer;

static void expect(BOOL passed, const char *reason) {
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", reason);
        exit(1);
    }
}

static const uint8_t *pixel(int x, int y) {
    return pixels + 4 * (y * Width + x);
}

static CALayer *colorLayer(CGRect frame, CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    CALayer *layer = [CALayer layer];
    layer.frame = frame;
    CGColorRef color = CGColorCreateGenericRGB(red, green, blue, alpha);
    layer.backgroundColor = color;
    CGColorRelease(color);
    return layer;
}

static CABackdropLayer *backdrop(CGRect rect) {
    CABackdropLayer *layer = [CABackdropLayer layer];
    layer.frame = rect;
    CAFilter *blur = [CAFilter filterWithType: kCAFilterGaussianBlur];
    [blur setValue: [NSNumber numberWithInt: 14] forKey: kCAFilterInputRadius];
    layer.backgroundFilters = [NSArray arrayWithObject: blur];
    return layer;
}

static CALayer *scene(void) {
    CALayer *root = colorLayer(CGRectMake(0, 0, Width, Height), 0, 0, 0, 1);
    [root addSublayer: colorLayer(CGRectMake(120, 0, 120, Height), 1, 1, 1, 1)];
    return root;
}

static CARenderer *rendererFor(CALayer *root) {
    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    renderer.bounds = root.bounds;
    renderer.layer = root;
    return renderer;
}

static void render(CARenderer *renderer, BOOL readable) {
    glViewport(0, 0, Width, Height);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, Width, 0, Height, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glReadBuffer(readable ? GL_COLOR_ATTACHMENT0 : GL_NONE);
    [CATransaction flush];
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer render];
    [renderer endFrame];
    glReadBuffer(GL_COLOR_ATTACHMENT0);
    glReadPixels(0, 0, Width, Height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static void rounded(void) {
    CALayer *root = scene();
    CABackdropLayer *glass = backdrop(CGRectMake(70, 40, 100, 100));
    [root addSublayer: glass];
    glass.cornerRadius = 30;
    CGColorRef tint = CGColorCreateGenericRGB(.6, .6, .6, .4);
    glass.backgroundColor = tint;
    CGColorRelease(tint);
    CARenderer *renderer = rendererFor(root);
    render(renderer, YES);
    expect(pixel(70, 40)[0] == 0, "rounded corner leaves the scene alone");
    expect(pixel(78, 48)[0] > 0 && pixel(78, 48)[0] < pixel(100, 45)[0], "corner is antialiased");
    expect(pixel(119, 90)[0] > 100 && pixel(119, 90)[0] < 180, "blur and tint share the rounded surface");
    glass.maskedCorners = kCALayerMinXMinYCorner;
    render(renderer, YES);
    expect(pixel(70, 40)[0] == 0 && pixel(70, 139)[0] >= 60, "maskedCorners");
}

static void saturated(void) {
    CALayer *root = colorLayer(CGRectMake(0, 0, Width, Height), .6, .4, .4, 1);
    CABackdropLayer *glass = backdrop(CGRectMake(70, 40, 100, 100));
    [root addSublayer: glass];
    CAFilter *saturate = [CAFilter filterWithType: kCAFilterColorSaturate];
    [saturate setValue: [NSNumber numberWithDouble: 1.8] forKey: kCAFilterInputAmount];
    glass.backgroundFilters = [glass.backgroundFilters arrayByAddingObject: saturate];
    CARenderer *renderer = rendererFor(root);
    render(renderer, YES);
    // The gray of the color is 0.4425; the distances from it grow by 1.8.
    const uint8_t *inside = pixel(120, 90), *outside = pixel(20, 90);
    expect(abs(outside[0] - 153) <= 1 && abs(outside[1] - 102) <= 1, "the scene keeps its color");
    expect(abs(inside[0] - 185) <= 2 && abs(inside[1] - 93) <= 2 && abs(inside[2] - 93) <= 2, "saturated backdrop");
    [saturate setValue: [NSNumber numberWithInt: 0] forKey: kCAFilterInputAmount];
    glass.backgroundFilters = [[glass.backgroundFilters copy] autorelease];
    render(renderer, YES);
    inside = pixel(120, 90);
    expect(abs(inside[0] - 113) <= 2 && abs(inside[1] - 113) <= 2, "no saturation leaves gray");

    // A backdrop that fills its superlayer takes the shape of that layer.
    CALayer *surface = colorLayer(CGRectMake(70, 40, 100, 100), 0, 0, 0, 0);
    surface.cornerRadius = 20;
    glass.darlingFillsSuperlayerBounds = YES;
    glass.frame = surface.bounds;
    [saturate setValue: [NSNumber numberWithDouble: 1.8] forKey: kCAFilterInputAmount];
    [root addSublayer: surface];
    [surface addSublayer: glass];
    render(renderer, YES);
    inside = pixel(120, 90);
    expect(abs(inside[0] - 185) <= 2 && abs(inside[1] - 93) <= 2, "saturated backdrop that fills its superlayer");
    expect(abs(pixel(71, 41)[0] - 153) <= 1, "corner of the superlayer");
}

static void masked(void) {
    CALayer *root = scene();
    CABackdropLayer *glass = backdrop(CGRectMake(40, 20, 160, 140));
    [root addSublayer: glass];
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = glass.bounds;
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 20, 20);
    CGPathAddLineToPoint(path, NULL, 140, 20);
    CGPathAddLineToPoint(path, NULL, 140, 100);
    CGPathAddLineToPoint(path, NULL, 100, 100);
    CGPathAddLineToPoint(path, NULL, 80, 130);
    CGPathAddLineToPoint(path, NULL, 60, 100);
    CGPathAddLineToPoint(path, NULL, 20, 100);
    CGPathCloseSubpath(path);
    mask.path = path;
    CGPathRelease(path);
    glass.mask = mask;
    CGColorRef tint = CGColorCreateGenericRGB(.5, 0, 0, .3);
    glass.backgroundColor = tint;
    CGColorRelease(tint);
    [glass addSublayer: colorLayer(CGRectMake(5, 30, 150, 10), 0, 1, 0, 1)];
    CARenderer *renderer = rendererFor(root);
    render(renderer, YES);
    expect(pixel(119, 141)[0] > 70 && pixel(119, 141)[0] < 200, "shape mask includes the arrow");
    expect(pixel(100, 141)[0] == 0 && pixel(59, 47)[0] == 0, "shape mask excludes blur and tint outside");
    expect(pixel(85, 55)[1] > 245 && pixel(56, 55)[1] == 0, "shape mask cuts sublayers");

    CGColorRef fallback = CGColorCreateGenericRGB(.2, .4, .6, 1);
    glass.darlingFallbackColor = fallback;
    CGColorRelease(fallback);
    render(renderer, NO);
    expect(abs(pixel(119, 141)[0] - 51) <= 1 && abs(pixel(119, 141)[2] - 153) <= 1 &&
           pixel(100, 141)[2] == 0, "unreadable framebuffer draws the masked fallback");
}

static void transformedAndClipped(void) {
    CALayer *root = scene();
    CALayer *parent = [CALayer layer];
    parent.frame = CGRectMake(50, 40, 140, 90);
    [root addSublayer: parent];
    CABackdropLayer *glass = backdrop(CGRectMake(-30, -30, 200, 150));
    CGColorRef tint = CGColorCreateGenericRGB(1, 0, 0, .4);
    glass.backgroundColor = tint;
    CGColorRelease(tint);
    [parent addSublayer: glass];
    parent.masksToBounds = YES;
    CARenderer *renderer = rendererFor(root);
    render(renderer, YES);
    expect(pixel(55, 45)[0] >= 100 && pixel(55, 39)[0] == 0, "rectangular superlayer clip");
    parent.cornerRadius = 25;
    render(renderer, YES);
    expect(pixel(50, 40)[0] == 0 && pixel(75, 43)[0] >= 100, "rounded superlayer clip");

    parent.cornerRadius = 0;
    parent.affineTransform = CGAffineTransformMakeRotation(.45);
    glass.affineTransform = CGAffineTransformMakeScale(.9, .8);
    render(renderer, YES);
    expect(pixel(75, 40)[0] >= 100 && pixel(63, 24)[0] == 0, "clip planes cut a transformed backdrop");
    expect(abs(pixel(119, 65)[1] - pixel(119, 95)[1]) <= 2 &&
           pixel(119, 95)[1] > 55 && pixel(119, 95)[1] < 95, "texture stays aligned to the window");
}

static void opacityGroup(void) {
    CALayer *root = scene();
    CALayer *group = [CALayer layer];
    group.frame = CGRectMake(50, 20, 140, 140);
    [root addSublayer: group];
    [group addSublayer: colorLayer(CGRectMake(30, 20, 40, 100), .8, 0, 0, .5)];
    [group addSublayer: backdrop(CGRectMake(10, 10, 120, 120))];
    CARenderer *renderer = rendererFor(root);
    render(renderer, YES);
    for (size_t i = 0; i < sizeof(pixels); i++)
        full[i] = pixels[i];
    group.opacity = .999;
    render(renderer, YES);
    for (size_t i = 0; i < sizeof(pixels); i++)
        expect(abs(pixels[i] - full[i]) <= 3, "group opacity is continuous at one");
    group.opacity = .5;
    render(renderer, YES);
    expect(pixel(100, 80)[0] >= 43 && pixel(100, 80)[0] <= 65, "group drawing contributes to the blur");
    expect(pixel(121, 80)[2] > 165 && pixel(121, 80)[2] < 212, "window drawing contributes at half opacity");

    CALayer *mask = colorLayer(CGRectMake(10, 0, 120, 140), 0, 0, 0, 1);
    group.mask = mask;
    render(renderer, YES);
    expect(pixel(121, 80)[2] > 165 && pixel(121, 80)[2] < 212, "nested opacity and mask sample the window");

    CIFilter *filter = [CIFilter filterWithName: @"CIGaussianBlur"];
    [filter setValue: [NSNumber numberWithInt: 2] forKey: @"inputRadius"];
    group.filters = [NSArray arrayWithObject: filter];
    render(renderer, YES);
    expect(pixel(121, 80)[2] > 165 && pixel(121, 80)[2] < 212, "filtered group keeps the backdrop");

}

static void damageHalo(void) {
    CALayer *root = scene();
    CALayer *behind = colorLayer(CGRectMake(90, 30, 18, 30), 1, 0, 0, 1);
    [root addSublayer: behind];
    [root addSublayer: backdrop(CGRectMake(65, 65, 120, 80))];
    CARenderer *renderer = rendererFor(root);
    [renderer beginFrameAtTime: 1 timeStamp: NULL];
    (void) [renderer updateBounds];
    [renderer endFrame];
    render(renderer, YES);
    unsigned old = pixel(100, 67)[0];
    behind.frame = CGRectOffset(behind.frame, 0, -26);
    [renderer beginFrameAtTime: 2 timeStamp: NULL];
    CGRect damage = [renderer updateBounds];
    [renderer endFrame];
    expect(CGRectContainsPoint(damage, CGPointMake(100, 67)), "damage reaches the backdrop outside the changed layer");
    render(renderer, YES);
    expect(pixel(100, 67)[0] < old, "pixels in the halo change the blur");
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    GLint screenCount = 0;
    expect(CGLChoosePixelFormat(attributes, &format, &screenCount) == kCGLNoError && format != NULL,
           "OpenGL pixel format");
    expect(CGLCreateContext(format, NULL, &context) == kCGLNoError &&
           CGLSetCurrentContext(context) == kCGLNoError, "OpenGL context");
    CGLReleasePixelFormat(format);
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glGenRenderbuffers(1, &buffer);
    glBindRenderbuffer(GL_RENDERBUFFER, buffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, Width, Height);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, buffer);
    expect(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "drawable");

    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    rounded();
    saturated();
    masked();
    transformedAndClipped();
    opacityGroup();
    damageHalo();
    [CATransaction commit];

    [pool drain];
    glDeleteRenderbuffers(1, &buffer);
    glDeleteFramebuffers(1, &framebuffer);
    CGLSetCurrentContext(NULL);
    CGLReleaseContext(context);
    puts("PASS");
    return 0;
}
