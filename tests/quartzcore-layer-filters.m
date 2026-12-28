// Copyright (C) 2026 Lubos Dolezel
//
// CALayer.filters with Core Image's CIGaussianBlur, drawn by CARenderer into an offscreen framebuffer. The
// expected pixels are what macOS 26.7.3 draws. Needs an OpenGL context, but no window.
#define GL_GLEXT_PROTOTYPES 1
#define GL_SILENCE_DEPRECATION 1
#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SIZE = 200, TOLERANCE = 4 };

static int failures;
static CGLContextObj context;
static uint8_t pixels[SIZE * SIZE * 4];

static void makeFramebuffer(void) {
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    GLint count = 0;
    GLuint framebuffer, renderbuffer;

    CGLChoosePixelFormat(attributes, &format, &count);
    CGLCreateContext(format, NULL, &context);
    CGLSetCurrentContext(context);
    glGenFramebuffersEXT(1, &framebuffer);
    glBindFramebufferEXT(GL_FRAMEBUFFER_EXT, framebuffer);
    glGenRenderbuffersEXT(1, &renderbuffer);
    glBindRenderbufferEXT(GL_RENDERBUFFER_EXT, renderbuffer);
    glRenderbufferStorageEXT(GL_RENDERBUFFER_EXT, GL_RGBA8, SIZE, SIZE);
    glFramebufferRenderbufferEXT(GL_FRAMEBUFFER_EXT, GL_COLOR_ATTACHMENT0_EXT, GL_RENDERBUFFER_EXT, renderbuffer);
    if (glCheckFramebufferStatusEXT(GL_FRAMEBUFFER_EXT) != GL_FRAMEBUFFER_COMPLETE_EXT) {
        puts("FAIL no framebuffer");
        exit(1);
    }
}

static void setColor(CALayer *layer, CGFloat r, CGFloat g, CGFloat b) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef color = CGColorCreate(space, (CGFloat[]) {r, g, b, 1});
    layer.backgroundColor = color;
    CGColorRelease(color);
    CGColorSpaceRelease(space);
}

static CALayer *addLayer(CALayer *superlayer, CGRect frame) {
    CALayer *layer = [CALayer layer];
    layer.frame = frame;
    setColor(layer, 1, 1, 1);
    [superlayer addSublayer: layer];
    return layer;
}

static CIFilter *blur(double radius) {
    CIFilter *filter = [CIFilter filterWithName: @"CIGaussianBlur"];
    [filter setValue: @(radius) forKey: @"inputRadius"];
    [filter setName: @"blur"];
    return filter;
}

static CARenderer *newRenderer(CALayer *root) {
    CARenderer *renderer = [[CARenderer rendererWithCGLContext: context options: nil] retain];
    renderer.layer = root;
    renderer.bounds = CGRectMake(0, 0, SIZE, SIZE);
    return renderer;
}

static void drawWith(CARenderer *renderer) {
    [CATransaction flush];
    [CATransaction setDisableActions: YES]; // of the transaction that the next change opens
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([renderer respondsToSelector: @selector(addUpdateRect:)]) // macOS draws only what this names
        [renderer addUpdateRect: renderer.bounds];
    [renderer render];
    [renderer endFrame];
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static void draw(CALayer *root) {
    CARenderer *renderer = newRenderer(root);
    drawWith(renderer);
    renderer.layer = nil;
    [renderer release];
}

// A channel of the pixels at x, x + step, ... of a row, or with y stepping of a column.
static void compare(const char *name, int channel, int x, int y, int stepX, int stepY, const int *expected, int count) {
    BOOL ok = YES;
    for (int i = 0; i < count; i++)
        ok = ok && abs(pixels[((y + i * stepY) * SIZE + x + i * stepX) * 4 + channel] - expected[i]) <= TOLERANCE;
    if (ok)
        return;
    failures++;
    printf("FAIL %s, channel %d\n  is      ", name, channel);
    for (int i = 0; i < count; i++)
        printf(" %d", pixels[((y + i * stepY) * SIZE + x + i * stepX) * 4 + channel]);
    printf("\n  expected");
    for (int i = 0; i < count; i++)
        printf(" %d", expected[i]);
    printf("\n");
}
#define ROW(name, channel, x, y, step, ...) \
    compare(name, channel, x, y, step, 0, (const int[]) {__VA_ARGS__}, sizeof((const int[]) {__VA_ARGS__}) / sizeof(int))
#define COLUMN(name, channel, x, y, step, ...) \
    compare(name, channel, x, y, 0, step, (const int[]) {__VA_ARGS__}, sizeof((const int[]) {__VA_ARGS__}) / sizeof(int))

// The edge at x = 80 of the 40 by 40 points large layer, blurred with a radius of 5 and of 10.
#define EDGE5 0, 0, 0, 1, 2, 7, 17, 34, 61, 97, 138, 177, 208, 231, 244, 251, 254, 255, 255, 255, 255
#define EDGE10 6, 9, 14, 21, 30, 41, 55, 70, 88, 107, 127, 146, 165, 181, 196, 208, 218, 225, 230, 233, 233
#define SHARP 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255

static void animate(CALayer *layer, NSString *keyPath, id value) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: keyPath];
    animation.fromValue = value;
    animation.toValue = value;
    animation.duration = 1000;
    [layer addAnimation: animation forKey: nil];
}

// Sets the filters in a transaction of its own, on any thread.
static void setFilters(CALayer *layer, NSArray *filters) {
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    layer.filters = filters;
    [CATransaction commit];
}

static volatile BOOL stop;
static unsigned changes;

static void *changeFilters(void *argument) {
    for (unsigned step = 0; !stop; step++) {
        @autoreleasepool {
            for (CALayer *layer in (NSArray *) argument) {
                setFilters(layer, step % 3 == 2 ? nil : @[blur(1.5 + step % 4), blur(2.5)]);
                changes++;
            }
        }
    }
    return NULL;
}

// A second thread replaces and removes the filters of layers while frames are drawn.
static void testChangesDuringFrames(void) {
    CALayer *root = [CALayer layer];
    root.frame = CGRectMake(0, 0, SIZE, SIZE);
    for (int i = 0; i < 16; i++)
        addLayer(root, CGRectMake(i % 4 * 50 + 5, i / 4 * 50 + 5, 40, 40));
    CARenderer *renderer = newRenderer(root);
    drawWith(renderer);

    pthread_t thread;
    pthread_create(&thread, NULL, changeFilters, root.sublayers);
    for (int frame = 0; frame < 1000; frame++) {
        @autoreleasepool {
            drawWith(renderer);
        }
    }
    stop = YES;
    pthread_join(thread, NULL);
    printf("%u changes during 1000 frames\n", changes);
    for (CALayer *layer in root.sublayers)
        layer.filters = nil;
    drawWith(renderer);
    ROW("after changes on another thread", 0, 0, 25, 5, 0, 255, 255, 255, 255, 255, 255, 255, 255, 0, 0, 255);
    [renderer release];
}

static NSArray *filteredLate;
static volatile CFTimeInterval filterTime;

static void *setFilterAtTime(void *argument) {
    @autoreleasepool {
        NSArray *filters = @[blur(5)];
        while (CACurrentMediaTime() < filterTime)
            ;
        for (CALayer *layer in filteredLate)
            setFilters(layer, filters);
    }
    return NULL;
}

// A shadow for which a second thread set a filter while it was made is not the shadow without the filter.
static void testShadowDuringFrames(void) {
    enum { ROUNDS = 300 };
    CALayer *root = [CALayer layer];
    root.frame = CGRectMake(0, 0, SIZE, SIZE);
    CALayer *caster = [CALayer layer];
    caster.frame = CGRectMake(0, 100, 100, 100);
    caster.shadowOpacity = 1;
    caster.shadowRadius = 0;
    caster.shadowOffset = CGSizeMake(100, -100);
    CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
    caster.shadowColor = white;
    CGColorRelease(white);
    [root addSublayer: caster];
    for (int i = 0; i < 400; i++)
        addLayer(caster, CGRectMake(i % 20 * 2, i / 20 * 2, 1, 1));
    CALayer *late = addLayer(caster, CGRectMake(60, 60, 20, 20));
    filteredLate = @[late];
    CARenderer *renderer = newRenderer(root);
    CFTimeInterval frameTime = 0;
    int stale = 0;
    for (int round = -5; round < ROUNDS; round++) {
        @autoreleasepool {
            // A new shadow is made in the next frame.
            addLayer(caster, CGRectMake(50, 0, 1 + (round & 1), 1));
            [[caster.sublayers objectAtIndex: 0] removeFromSuperlayer];
            [CATransaction flush];
            CFTimeInterval start = CACurrentMediaTime();
            pthread_t thread;
            if (round >= 0) {
                filterTime = start + frameTime * round / ROUNDS;
                pthread_create(&thread, NULL, setFilterAtTime, NULL);
            }
            drawWith(renderer);
            if (round < 0) {
                frameTime = CACurrentMediaTime() - start;
                continue;
            }
            pthread_join(thread, NULL);
            late.filters = nil;
            drawWith(renderer);
            static const int expected[] = {0, 0, 255, 255, 255, 255, 0, 0};
            for (int i = 0; i < 8; i++) {
                if (abs(pixels[(70 * SIZE + 152 + 5 * i) * 4] - expected[i]) > TOLERANCE) {
                    stale++;
                    break;
                }
            }
        }
    }
    if (stale > 0) {
        failures++;
        printf("FAIL the shadow is still blurred without the filter in %d of %d rounds\n", stale, (int) ROUNDS);
    }
    [renderer release];
}

// Layers of one shape can share the picture of their shadow. A filter that a second thread sets while it is made
// is not in it.
static void testSharedShadowDuringFrames(void) {
    enum { ROUNDS = 300, LAYERS = 36 };
    CALayer *root = [CALayer layer];
    root.frame = CGRectMake(0, 0, SIZE, SIZE);
    CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
    for (int i = 0; i < LAYERS; i++) {
        CALayer *layer = addLayer(root, CGRectMake(i % 6 * 32, i / 6 * 32, 14, 14));
        layer.shadowOpacity = 1;
        layer.shadowRadius = 0;
        layer.shadowOffset = CGSizeMake(16, 0);
        layer.shadowColor = white;
        layer.borderColor = white;
    }
    CGColorRelease(white);
    filteredLate = root.sublayers;
    CARenderer *renderer = newRenderer(root);
    CFTimeInterval frameTime = 0;
    int stale = 0, shape = 0;
    for (int round = -5; round < ROUNDS; round++) {
        @autoreleasepool {
            // A shape that was not there before, and looks the same.
            for (CALayer *layer in filteredLate)
                layer.borderWidth = 1 + shape++ / 16384.0;
            [CATransaction flush];
            CFTimeInterval start = CACurrentMediaTime();
            pthread_t thread;
            if (round >= 0) {
                filterTime = start + frameTime * round / ROUNDS;
                pthread_create(&thread, NULL, setFilterAtTime, NULL);
            }
            drawWith(renderer);
            if (round < 0) {
                frameTime = CACurrentMediaTime() - start;
                continue;
            }
            pthread_join(thread, NULL);
            for (CALayer *layer in filteredLate)
                layer.filters = nil;
            drawWith(renderer);
            BOOL sharp = YES;
            for (int i = 0; i < LAYERS; i++)
                sharp = sharp && pixels[((i / 6 * 32 + 7) * SIZE + i % 6 * 32 + 23) * 4 + 1] >= 255 - TOLERANCE;
            stale += !sharp;
        }
    }
    if (stale > 0) {
        failures++;
        printf("FAIL a shared shadow is still blurred without the filter in %d of %d rounds\n", stale, (int) ROUNDS);
    }
    [renderer release];
}

int main(void) {
    @autoreleasepool {
        [CATransaction setDisableActions: YES];
        makeFramebuffer();
        if (blur(1) == nil) {
            puts("FAIL there is no CIGaussianBlur");
            return 1;
        }

        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(0, 0, SIZE, SIZE);
        CALayer *layer = addLayer(root, CGRectMake(80, 80, 40, 40));
        draw(root);
        ROW("no filter", 0, 60, 100, 2, SHARP);

        layer.filters = @[blur(5)];
        draw(root);
        ROW("radius 5", 0, 60, 100, 2, EDGE5);
        COLUMN("radius 5, upwards", 0, 100, 60, 2, EDGE5);
        ROW("radius 5, along the edge", 0, 60, 80, 2, 0, 0, 0, 0, 1, 4, 9, 18, 33, 52, 74, 95, 112, 125, 132, 135, 137);
        layer.filters = @[blur(0)];
        draw(root);
        ROW("radius 0", 0, 60, 100, 2, SHARP);
        layer.filters = @[blur(3), blur(4)];
        draw(root);
        ROW("two filters", 0, 60, 100, 2, EDGE5);
        layer.filters = @[blur(5), @"no filter"];
        draw(root);
        ROW("another object among the filters", 0, 60, 100, 2, EDGE5);
        CIFilter *disabled = blur(5);
        [disabled setEnabled: NO];
        layer.filters = @[disabled];
        draw(root);
        ROW("not enabled", 0, 60, 100, 2, SHARP);
        animate(layer, @"filters.blur.enabled", @YES);
        draw(root);
        ROW("enabled by an animation", 0, 60, 100, 2, EDGE5);
        [layer removeAllAnimations];
        layer.filters = @[blur(5)];
        draw(root);
        animate(layer, @"filters.blur.inputRadius", @10);
        draw(root);
        ROW("animated radius", 0, 60, 100, 2, EDGE10);
        [layer removeAllAnimations];
        root.filters = layer.filters;
        layer.filters = nil;
        draw(root);
        ROW("filter of the superlayer", 0, 60, 100, 2, EDGE5);
        root.filters = nil;
        layer.filters = @[blur(5)];

        // What is applied to the blurred layer
        layer.opacity = 0.5;
        draw(root);
        ROW("opacity", 0, 60, 100, 2, 0, 0, 0, 1, 1, 4, 9, 17, 31, 49, 69, 89, 104, 116, 122, 126, 127, 128, 128, 128, 128);
        layer.opacity = 1;
        layer.masksToBounds = YES;
        draw(root);
        ROW("clip", 0, 60, 100, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 138, 177, 208, 231, 244, 251, 254, 255, 255, 255, 255);
        layer.masksToBounds = NO;
        CALayer *mask = addLayer(nil, CGRectMake(0, 0, 20, 40));
        layer.mask = mask;
        draw(root);
        ROW("mask", 0, 60, 100, 5, 0, 0, 0, 0, 138, 221, 251, 255, 0, 0, 0, 0);
        layer.mask = nil;

        // The radius is a length in the layer's coordinates
        layer.transform = CATransform3DMakeScale(2, 2, 1);
        draw(root);
        ROW("twice the size", 0, 40, 100, 3, 6, 12, 22, 37, 58, 83, 112, 143, 172, 197, 218, 233, 242, 249, 252, 254);
        layer.transform = CATransform3DMakeScale(3, 1, 1);
        draw(root);
        ROW("wider", 0, 10, 100, 6, 6, 15, 31, 56, 91, 131, 170, 203, 227, 242, 250, 253, 254, 255);
        COLUMN("wider, upwards", 0, 100, 60, 2, EDGE5);
        layer.transform = CATransform3DMakeRotation(M_PI_4, 0, 0, 1);
        draw(root);
        ROW("rotated", 0, 50, 100, 3, 0, 0, 0, 0, 2, 9, 27, 60, 108, 159, 202, 230, 245, 252, 254, 255, 255);
        layer.transform = CATransform3DIdentity;

        // What it is made from: sublayers and the border too, also where the drawable or a clip ends
        CALayer *sublayer = addLayer(layer, CGRectMake(-20, 10, 80, 20));
        setColor(sublayer, 0, 0, 1);
        layer.masksToBounds = YES;
        draw(root);
        ROW("clipped sublayer", 2, 70, 100, 10, 0, 249, 255, 255, 255, 0, 0);
        [sublayer removeFromSuperlayer];
        layer.masksToBounds = NO;
        sublayer = addLayer(layer, CGRectMake(0, 0, 20, 40));
        setColor(sublayer, 0, 0, 0);
        draw(root);
        ROW("light is mixed", 0, 80, 100, 2, 0, 0, 2, 9, 25, 46, 72, 102, 135, 166, 194, 217, 233, 243, 248, 246, 238, 220, 193, 158, 117);
        [sublayer removeFromSuperlayer];
        layer.position = CGPointMake(10, 100);
        draw(root);
        ROW("beyond the drawable", 0, 0, 100, 4, 251, 255, 255, 255, 254, 248, 221, 158, 78, 24, 4, 0, 0);
        layer.position = CGPointMake(100, 100);

        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        layer.borderWidth = 4;
        layer.borderColor = red;
        draw(root);
        ROW("border", 0, 60, 100, 2, EDGE5);
        layer.borderWidth = 0;
        CGColorRelease(red);

        // The shadow is that of the blurred layer, and behind it
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGColorRef green = CGColorCreate(space, (CGFloat[]) {0, 1, 0, 1});
        setColor(layer, 1, 0, 0);
        layer.shadowOpacity = 1;
        layer.shadowRadius = 0;
        layer.shadowColor = green;
        layer.shadowOffset = CGSizeMake(0, -10);
        draw(root);
        ROW("shadow", 0, 60, 100, 2, EDGE5);
        ROW("shadow", 1, 60, 100, 2, 0, 0, 0, 1, 2, 7, 15, 29, 46, 58, 61, 53, 37, 21, 10, 4, 1, 0, 0, 0, 0);
        CGColorRelease(green);
        CGColorSpaceRelease(space);
        layer.shadowOpacity = 0;
        setColor(layer, 1, 1, 1);

        // Its alpha
        setColor(layer, 1, 0, 0);
        CALayer *below = [CALayer layer];
        below.frame = root.bounds;
        setColor(below, 0, 0, 1);
        [root insertSublayer: below atIndex: 0];
        draw(root);
        ROW("over a layer", 0, 60, 100, 2, EDGE5);
        ROW("over a layer", 2, 60, 100, 2, 255, 255, 255, 254, 253, 248, 238, 221, 194, 158, 117, 78, 47, 24, 11, 4, 1, 0, 0, 0, 0);
        [below removeFromSuperlayer];
        setColor(layer, 1, 1, 1);

        // A strong blur
        layer.filters = @[blur(20)];
        draw(root);
        ROW("radius 20", 0, 20, 100, 8, 0, 1, 2, 6, 14, 28, 48, 73, 97, 114, 120);

        // A transform layer has no content that could be filtered
        [layer removeFromSuperlayer];
        CATransformLayer *transformLayer = [CATransformLayer layer];
        transformLayer.frame = CGRectMake(80, 80, 40, 40);
        transformLayer.filters = @[blur(5)];
        [root addSublayer: transformLayer];
        addLayer(transformLayer, CGRectMake(0, 0, 40, 40));
        draw(root);
        ROW("transform layer", 0, 60, 100, 2, SHARP);

        testChangesDuringFrames();
        testShadowDuringFrames();
        testSharedShadowDuringFrames();
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
