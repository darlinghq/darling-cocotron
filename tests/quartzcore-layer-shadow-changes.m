// Copyright (C) 2026 Darling contributors
//
// A renderer may keep the shadow of a layer from one frame to the next, but has to notice whatever changes
// it. After each change the frame of a renderer that drew the ones before is compared with that of a new
// renderer. No window. Passes on macOS 26.7.3.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#import <IOSurface/IOSurface.h>
#include <stdio.h>
#include <stdlib.h>

enum { SIZE = 160 };
static uint8_t pixels[SIZE * SIZE * 4], previous[SIZE * SIZE * 4], fresh[SIZE * SIZE * 4];
static CGLContextObj context;
static CARenderer *renderer;
static CALayer *root;
static int failures, reads;

// Counts how often a frame reads what the layer draws.
@interface CountingLayer : CALayer
@end

@implementation CountingLayer
- (CGColorRef) backgroundColor {
    reads++;
    return [super backgroundColor];
}
@end

static void makeFramebuffer(void) {
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    GLint count = 0;
    GLuint framebuffer, renderbuffer;

    CGLChoosePixelFormat(attributes, &format, &count);
    CGLCreateContext(format, NULL, &context);
    CGLSetCurrentContext(context);
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glGenRenderbuffers(1, &renderbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIZE, SIZE);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        puts("FAIL no framebuffer");
        exit(1);
    }
}

static CALayer *layerWithColor(CGRect frame, CGFloat gray, CGFloat alpha) {
    CALayer *layer = [CALayer layer];
    CGColorRef color = CGColorCreateGenericRGB(gray, gray, gray, alpha);
    layer.frame = frame;
    layer.backgroundColor = color;
    CGColorRelease(color);
    return layer;
}

static void render(CARenderer *with, uint8_t *result) {
    with.layer = root;
    with.bounds = CGRectMake(0, 0, SIZE, SIZE);
    [CATransaction flush];
    [CATransaction setDisableActions: YES];
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [with beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([with respondsToSelector: @selector(addUpdateRect:)]) // Darling always draws everything
        [with addUpdateRect: with.bounds];
    [with render];
    [with endFrame];
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, result);
}

static BOOL same(const uint8_t *a, const uint8_t *b) {
    for (int i = 0; i < SIZE * SIZE * 4; i++)
        if (abs(a[i] - b[i]) > 1)
            return NO;
    return YES;
}

static void expect(BOOL ok, const char *name) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    failures += !ok;
}

static void expectChange(const char *name) {
    memcpy(previous, pixels, sizeof(pixels));
    render(renderer, pixels);
    CARenderer *other = [CARenderer rendererWithCGLContext: context options: nil];
    render(other, fresh);
    other.layer = nil;
    BOOL changed = !same(pixels, previous), current = same(pixels, fresh);
    expect(changed && current, name);
    if (!changed)
        puts("       the frame is the same as before the change");
    if (!current)
        puts("       a new renderer draws something else");
}

static CGImageRef createImage(CGFloat alpha) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(NULL, 8, 8, 8, 32, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextSetRGBFillColor(bitmap, 1, 1, 1, alpha);
    CGContextFillRect(bitmap, CGRectMake(0, 0, 8, 8));
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    return image;
}

static void fillSurface(IOSurfaceRef surface, uint32_t pixel) {
    IOSurfaceLock(surface, 0, NULL);
    uint8_t *base = IOSurfaceGetBaseAddress(surface);
    for (int y = 0; y < 16; y++)
        for (int x = 0; x < 16; x++)
            ((uint32_t *) (base + y * IOSurfaceGetBytesPerRow(surface)))[x] = pixel;
    IOSurfaceUnlock(surface, 0, NULL);
}

int main(void) {
    @autoreleasepool {
        [CATransaction setDisableActions: YES];
        makeFramebuffer();
        renderer = [[CARenderer rendererWithCGLContext: context options: nil] retain];

        root = [layerWithColor(CGRectMake(0, 0, SIZE, SIZE), 1, 1) retain];
        CALayer *layer = [CountingLayer layer];
        layer.frame = CGRectMake(40, 60, 60, 50);
        layer.backgroundColor = root.backgroundColor;
        layer.shadowOpacity = 1;
        layer.shadowRadius = 4;
        layer.shadowOffset = CGSizeMake(8, -10);
        CALayer *child = layerWithColor(CGRectMake(50, 10, 30, 20), 1, 1);
        CALayer *grandchild = layerWithColor(CGRectMake(20, 5, 20, 10), 1, 1);
        [child addSublayer: grandchild];
        [layer addSublayer: child];
        [root addSublayer: layer];
        expectChange("first frame");

        render(renderer, pixels);
        reads = 0;
        render(renderer, pixels);
        expect(reads <= 1, "an unchanged layer is not drawn again for its shadow");
        layer.position = CGPointMake(75, 88);
        [CATransaction flush];
        reads = 0;
        expectChange("moved");
        layer.opacity = 0.75;
        expectChange("opacity");
        layer.opacity = 1;
        render(renderer, pixels);
        reads = 0;
        layer.position = CGPointMake(71, 85);
        render(renderer, pixels);
        expect(reads <= 1, "nor is one that moved");

        child.position = CGPointMake(70, 30);
        expectChange("sublayer moved");
        child.anchorPoint = CGPointMake(0.25, 0.5);
        expectChange("anchor point of a sublayer");
        child.bounds = CGRectMake(0, 0, 30, 28);
        expectChange("sublayer resized");
        child.transform = CATransform3DMakeRotation(0.5, 0, 0, 1);
        expectChange("sublayer transformed");
        grandchild.opacity = 0.5;
        expectChange("opacity of a layer further down");
        grandchild.hidden = YES;
        expectChange("hidden");
        grandchild.hidden = NO;
        expectChange("shown");
        child.position = CGPointMake(71, 30);
        expectChange("sublayer moved again");
        grandchild.hidden = YES;
        expectChange("hidden before the last change");
        grandchild.hidden = NO;
        expectChange("shown again");
        layer.sublayerTransform = CATransform3DMakeRotation(0.3, 0, 0, 1);
        expectChange("sublayer transform");
        layer.anchorPoint = CGPointMake(0.25, 0.75);
        expectChange("anchor point, about which it applies");
        layer.anchorPoint = CGPointMake(0.5, 0.5);
        layer.sublayerTransform = CATransform3DMakeTranslation(0, 6, 0);
        expectChange("other sublayer transform");
        grandchild.backgroundColor = layerWithColor(CGRectZero, 1, 0.25).backgroundColor;
        expectChange("colour");
        child.masksToBounds = YES;
        expectChange("masksToBounds of a sublayer");
        child.cornerRadius = 10;
        expectChange("corner radius");
        [child removeFromSuperlayer];
        expectChange("sublayer removed");
        [layer addSublayer: child];
        expectChange("sublayer added");
        layer.sublayers = [NSArray arrayWithObject: layerWithColor(CGRectMake(-20, 0, 30, 30), 1, 1)];
        expectChange("sublayers replaced");

        CALayer *shown = [layer.sublayers objectAtIndex: 0];
        CALayer *mask = layerWithColor(CGRectMake(0, 0, 10, 30), 1, 1);
        shown.mask = mask;
        expectChange("mask of a sublayer");
        mask.position = CGPointMake(12, 15);
        expectChange("mask moved");
        shown.mask = nil;
        expectChange("mask removed");

        // An animation that stays on the layer after its end shows what the time of the superlayers says.
        CABasicAnimation *stays = [CABasicAnimation animationWithKeyPath: @"position.x"];
        stays.fromValue = [NSNumber numberWithDouble: 0];
        stays.toValue = [NSNumber numberWithDouble: 60];
        stays.beginTime = 2;
        stays.duration = 2;
        stays.fillMode = kCAFillModeForwards;
        stays.removedOnCompletion = NO;
        root.speed = 0;
        root.timeOffset = 5;
        [shown addAnimation: stays forKey: @"stays"];
        expectChange("animation past its end");
        root.timeOffset = 3;
        expectChange("back to its middle");
        root.timeOffset = 5;
        expectChange("past its end again");
        root.timeOffset = 1;
        expectChange("before its start");
        [shown removeAnimationForKey: @"stays"];
        root.speed = 1;
        root.timeOffset = 0;

        CALayer *picture = [CALayer layer];
        CGImageRef opaque = createImage(1), faint = createImage(0.25);
        picture.frame = CGRectMake(45, 40, 30, 30);
        picture.contents = (id) opaque;
        [layer addSublayer: picture];
        expectChange("contents");
        picture.contents = (id) faint;
        expectChange("other contents");
        picture.contentsGravity = kCAGravityBottomLeft;
        expectChange("contents gravity");

        NSDictionary *properties = @{(id) kIOSurfaceWidth: @16, (id) kIOSurfaceHeight: @16,
                                     (id) kIOSurfaceBytesPerElement: @4, (id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA')};
        IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef) properties);
        fillSurface(surface, 0xffffffff);
        picture.contentsGravity = kCAGravityResize;
        picture.contents = (id) surface;
        expectChange("surface");
        fillSurface(surface, 0x40404040);
        // macOS looks at a surface again when it is set again; other renderers may look before.
        picture.contents = nil;
        picture.contents = (id) surface;
        expectChange("other pixels in the surface");

        CAShapeLayer *shape = [CAShapeLayer layer];
        CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, 20, 10), NULL);
        CGPathRef longer = CGPathCreateWithRect(CGRectMake(0, 0, 40, 10), NULL);
        shape.frame = CGRectMake(50, 5, 40, 10);
        shape.fillColor = root.backgroundColor;
        shape.path = path;
        [layer addSublayer: shape];
        expectChange("shape layer");
        shape.path = longer;
        expectChange("path of the shape layer");

        layer.bounds = CGRectMake(5, 0, 50, 50);
        expectChange("bounds");
        layer.shadowRadius = 7;
        expectChange("shadow radius");
        layer.shadowOffset = CGSizeMake(-12, -12);
        expectChange("shadow offset");
        layer.shadowOpacity = 0.5;
        expectChange("shadow opacity");
        layer.shadowColor = layerWithColor(CGRectZero, 0.5, 1).backgroundColor;
        expectChange("shadow colour");
        layer.transform = CATransform3DMakeScale(1.2, 0.9, 1);
        expectChange("scaled");
        layer.geometryFlipped = YES;
        expectChange("flipped");
        root.geometryFlipped = YES;
        expectChange("superlayer flipped");
        layer.shadowPath = longer;
        expectChange("shadow path");
        layer.shadowPath = path;
        expectChange("other shadow path");
        layer.bounds = CGRectMake(0, 5, 50, 50);
        expectChange("shadow path and other bounds");
        layer.shadowPath = NULL;
        expectChange("no shadow path");
        layer.shadowOpacity = 0;
        expectChange("no shadow");
        layer.shadowOpacity = 1;
        expectChange("shadow again");

        // A new layer can get the address of a released one.
        BOOL ok = YES;
        for (int i = 0; i < 40; i++) {
            @autoreleasepool {
                root.sublayers = nil;
                CALayer *next = [[CALayer alloc] init];
                next.frame = CGRectMake(40, 40, i % 2 ? 60 : 30, 40);
                next.backgroundColor = root.backgroundColor;
                next.shadowOpacity = 1;
                [root addSublayer: next];
                [next release];
                render(renderer, pixels);
                CARenderer *other = [CARenderer rendererWithCGLContext: context options: nil];
                render(other, fresh);
                other.layer = nil;
                ok = ok && same(pixels, fresh);
            }
        }
        expect(ok, "new layers");
        printf("%s\n", failures ? "FAILED" : "PASSED");
    }
    return failures != 0;
}
