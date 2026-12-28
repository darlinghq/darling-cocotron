// Copyright (C) 2026 Darling contributors
//
// Layers whose shadows have one shape may share the picture of it. Another thread changes the layers at any moment of
// the frame that makes the pictures, and the change is taken back after it: the next frame must look like one without
// any change. Through public QuartzCore API into an offscreen framebuffer; passes on macOS 26.7.3.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

enum { SIZE = 200, LAYERS = 36, ROUNDS = 300, TOLERANCE = 4 };
enum { CORNER_RADIUS, MASKED_CORNERS, CORNER_CURVE, BACKGROUND, BORDER_WIDTH, BORDER_COLOR, BOUNDS, HIDDEN, OPACITY,
       MASK, SUBLAYER, FILTERS, ANIMATION, PROPERTIES };
static const char *const names[] = {"corner radius", "masked corners", "corner curve", "background colour",
    "border width", "border colour", "size", "hidden", "opacity", "mask", "sublayer", "filters", "animation"};

static unsigned char pixels[SIZE * SIZE * 4], expected[SIZE * SIZE * 4];
static NSArray *layers, *filters;
static int property;
static volatile CFTimeInterval changeTime;

static void setColor(CALayer *layer, SEL setter, CGFloat alpha) {
    CGColorRef color = CGColorCreateGenericRGB(1, 1, 1, alpha);
    [layer performSelector: setter withObject: (id) color];
    CGColorRelease(color);
}

static void change(CALayer *layer, BOOL back) {
    switch (property) {
    case CORNER_RADIUS:
        [layer setCornerRadius: back ? 5 : 0];
        break;
    case MASKED_CORNERS:
        [layer setMaskedCorners: back ? 15 : kCALayerMinXMinYCorner];
        break;
    case CORNER_CURVE:
        [layer setCornerCurve: back ? kCACornerCurveCircular : kCACornerCurveContinuous];
        break;
    case BACKGROUND:
        setColor(layer, @selector(setBackgroundColor:), back ? 0.6 : 0.2);
        break;
    case BORDER_WIDTH:
        [layer setBorderWidth: [layer borderWidth] + (back ? -3 : 3)];
        break;
    case BORDER_COLOR:
        setColor(layer, @selector(setBorderColor:), back ? 1 : 0.2);
        break;
    case BOUNDS:
        [layer setBounds: CGRectMake(0, 0, back ? 14 : 6, back ? 14 : 6)];
        break;
    case HIDDEN:
        [layer setHidden: !back];
        break;
    case OPACITY:
        [layer setOpacity: back];
        break;
    case MASK:
        [layer setMask: back ? nil : [CALayer layer]];
        break;
    case SUBLAYER: {
        CALayer *sublayer = [CALayer layer];
        [sublayer setFrame: CGRectMake(0, 0, 14, 14)];
        setColor(sublayer, @selector(setBackgroundColor:), 1);
        [layer setSublayers: back ? nil : [NSArray arrayWithObject: sublayer]];
        break;
    }
    case FILTERS:
        [layer setFilters: back ? nil : filters];
        break;
    case ANIMATION: {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"cornerRadius"];
        [animation setFromValue: [NSNumber numberWithInt: 0]];
        [animation setToValue: [NSNumber numberWithInt: 0]];
        [animation setDuration: 1000];
        if (back)
            [layer removeAllAnimations];
        else
            [layer addAnimation: animation forKey: @"radius"];
        break;
    }
    }
}

static void changeAll(BOOL back) {
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    for (CALayer *layer in layers)
        change(layer, back);
    [CATransaction commit];
}

static void *changeAtTime(void *argument) {
    @autoreleasepool {
        while (CACurrentMediaTime() < changeTime)
            ;
        changeAll(NO);
    }
    return NULL;
}

static void draw(CARenderer *renderer) {
    [CATransaction flush];
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([renderer respondsToSelector: @selector(addUpdateRect:)]) // macOS draws only what this names
        [renderer addUpdateRect: CGRectMake(0, 0, SIZE, SIZE)];
    [renderer render];
    [renderer endFrame];
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

int main(void) {
    int failures = 0;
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
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIZE, SIZE);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
        glViewport(0, 0, SIZE, SIZE);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, SIZE, 0, SIZE, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glClearColor(0, 0, 0, 0);

        CIFilter *blur = [CIFilter filterWithName: @"CIGaussianBlur"];
        [blur setValue: [NSNumber numberWithInt: 5] forKey: @"inputRadius"];
        filters = [NSArray arrayWithObject: blur];

        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        CALayer *root = [CALayer layer];
        [root setFrame: CGRectMake(0, 0, SIZE, SIZE)];
        for (int i = 0; i < LAYERS; i++) {
            CALayer *layer = [CALayer layer];
            [layer setFrame: CGRectMake(i % 6 * 33, i / 6 * 33, 14, 14)];
            [layer setCornerRadius: 5];
            setColor(layer, @selector(setBackgroundColor:), 0.6);
            setColor(layer, @selector(setBorderColor:), 1);
            setColor(layer, @selector(setShadowColor:), 1);
            [layer setShadowOpacity: 1];
            [layer setShadowRadius: 0];
            [layer setShadowOffset: CGSizeMake(16, 0)];
            [root addSublayer: layer];
        }
        [CATransaction commit];
        layers = [root sublayers];
        CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
        [renderer setLayer: root];
        [renderer setBounds: CGRectMake(0, 0, SIZE, SIZE)];

        int shape = 0;
        for (property = 0; property < PROPERTIES; property++) {
            CFTimeInterval frameTime = 0;
            int wrong = 0, worst = 0;
            for (int round = -5; round < ROUNDS; round++) {
                @autoreleasepool {
                    // Shapes that were not there in the last frames, and look the same.
                    [CATransaction begin];
                    [CATransaction setDisableActions: YES];
                    for (CALayer *layer in layers)
                        [layer setBorderWidth: 2 + shape++ % (16 * LAYERS) / 1048576.0];
                    [CATransaction commit];
                    [CATransaction flush];
                    CFTimeInterval start = CACurrentMediaTime();
                    pthread_t thread;
                    if (round >= 0) {
                        changeTime = start + frameTime * round / ROUNDS;
                        pthread_create(&thread, NULL, changeAtTime, NULL);
                    }
                    draw(renderer);
                    if (round < 0) {
                        frameTime = CACurrentMediaTime() - start;
                        memcpy(expected, pixels, sizeof(expected));
                        continue;
                    }
                    pthread_join(thread, NULL);
                    changeAll(YES);
                    draw(renderer);
                    int difference = 0;
                    for (size_t i = 0; i < sizeof(pixels); i++)
                        difference = MAX(difference, abs(pixels[i] - expected[i]));
                    wrong += difference > TOLERANCE;
                    worst = MAX(worst, difference);
                }
            }
            // The shadow of the first layer is there, or nothing is compared.
            if (expected[(7 * SIZE + 23) * 4] < 100) {
                puts("FAIL there is no shadow");
                failures++;
            }
            if (wrong > 0) {
                printf("FAIL %s: wrong afterwards in %d of %d rounds, by up to %d\n", names[property], wrong, (int) ROUNDS, worst);
                failures++;
            }
        }
    }
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
