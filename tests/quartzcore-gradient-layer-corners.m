// Copyright (C) 2026 Lubos Dolezel
//
// The cornerRadius of a CAGradientLayer rounds its gradient, also without masksToBounds. Each scene is drawn with
// and without a corner radius by CARenderer into an offscreen framebuffer and by -renderInContext:. Needs an OpenGL
// context, but no window. Passes on macOS 26.7.3.
#define GL_GLEXT_PROTOTYPES 1
#define GL_SILENCE_DEPRECATION 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SIZE = 200, TOLERANCE = 6 };

static int failures;
static CGLContextObj context;
typedef uint8_t Pixels[SIZE * SIZE * 4]; // from the bottom row up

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

static CGColorRef color(CGFloat r, CGFloat g, CGFloat b) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef color = CGColorCreate(space, (CGFloat[]) {r, g, b, 1});
    CGColorSpaceRelease(space);
    return (CGColorRef) [(id) color autorelease];
}

static void drawWithRenderer(CALayer *root, Pixels picture) {
    CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
    renderer.layer = root;
    renderer.bounds = root.bounds;
    [CATransaction flush];
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([renderer respondsToSelector: @selector(addUpdateRect:)])
        [renderer addUpdateRect: renderer.bounds];
    [renderer render];
    [renderer endFrame];
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, picture);
    renderer.layer = nil;
}

static void drawInBitmap(CALayer *root, Pixels picture) {
    static Pixels rows;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(rows, SIZE, SIZE, 8, SIZE * 4, space, kCGImageAlphaPremultipliedLast);
    memset(rows, 0, sizeof(rows));
    [root renderInContext: bitmap];
    for (int y = 0; y < SIZE; y++)
        memcpy(picture + y * SIZE * 4, rows + (SIZE - 1 - y) * SIZE * 4, SIZE * 4);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
}

enum { FLIPPED = 1, SUBLAYER = 2, ANIMATED = 4, HALF_SIZE = 8, IMAGE = 16, RENDERER_ONLY = 32 };

// A layer of 120x80 at (40, 60) that shows a gradient from red to blue upwards, on green.
static CALayer *scene(CGFloat radius, CACornerMask corners, int options) {
    CALayer *root = [CALayer layer];
    root.frame = CGRectMake(0, 0, SIZE, SIZE);
    root.backgroundColor = color(0, 1, 0);
    root.geometryFlipped = (options & FLIPPED) != 0;

    CALayer *layer;
    if (options & IMAGE) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef bitmap = CGBitmapContextCreate(NULL, 4, 4, 8, 16, space, kCGImageAlphaPremultipliedLast);
        CGContextSetFillColorWithColor(bitmap, color(1, 0, 0));
        CGContextFillRect(bitmap, CGRectMake(0, 0, 4, 4));
        CGImageRef image = CGBitmapContextCreateImage(bitmap);
        layer = [CALayer layer];
        layer.contents = (id) image;
        CGImageRelease(image);
        CGContextRelease(bitmap);
        CGColorSpaceRelease(space);
    } else {
        CAGradientLayer *gradient = [CAGradientLayer layer];
        gradient.colors = [NSArray arrayWithObjects: (id) color(1, 0, 0), (id) color(0, 0, 1), nil];
        layer = gradient;
    }
    layer.frame = CGRectMake(40, 60, 120, 80);
    layer.maskedCorners = corners;
    if (options & ANIMATED) {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"cornerRadius"];
        animation.fromValue = animation.toValue = [NSNumber numberWithDouble: radius];
        animation.duration = 1000;
        [layer addAnimation: animation forKey: nil];
    } else {
        layer.cornerRadius = radius;
    }
    if (options & HALF_SIZE)
        layer.transform = CATransform3DMakeScale(.5, .5, 1);
    [root addSublayer: layer];
    if (options & SUBLAYER) {
        CALayer *sublayer = [CALayer layer];
        sublayer.frame = layer.bounds;
        sublayer.backgroundColor = color(1, 1, 0);
        [layer addSublayer: sublayer];
    }
    return root;
}

// Inside the corners the picture is that of the layer without a radius, outside it is green. Pixels on the curve
// are left out.
static void compare(const char *name, const char *how, Pixels square, Pixels rounded, CGFloat radius,
                    CACornerMask corners, int options)
{
    CGFloat scale = options & HALF_SIZE ? .5 : 1, halfWidth = 60 * scale, halfHeight = 40 * scale;
    int wrong = 0, cut = 0, x0 = 0, y0 = 0;

    radius *= scale;
    for (int y = 0; y < SIZE; y++)
        for (int x = 0; x < SIZE; x++) {
            CGFloat dx = x + .5 - 100, dy = y + .5 - 100;
            BOOL top = options & FLIPPED ? dy < 0 : dy > 0;
            CACornerMask corner = dx < 0 ? (top ? kCALayerMinXMaxYCorner : kCALayerMinXMinYCorner)
                                         : (top ? kCALayerMaxXMaxYCorner : kCALayerMaxXMinYCorner);
            CGFloat cx = fabs(dx) - (halfWidth - radius), cy = fabs(dy) - (halfHeight - radius);
            CGFloat beyond = (corners & corner) && cx > 0 && cy > 0 ? hypot(cx, cy) - radius : -100;
            const uint8_t green[4] = {0, 255, 0, 255}, *expected = square + (y * SIZE + x) * 4;
            const uint8_t *actual = rounded + (y * SIZE + x) * 4;

            if (fabs(beyond) < 1.5)
                continue;
            if (beyond > 0) {
                cut += fabs(dx) < halfWidth && fabs(dy) < halfHeight;
                expected = green;
            }
            for (int i = 0; i < 3; i++)
                if (abs(actual[i] - expected[i]) > TOLERANCE) {
                    if (wrong++ == 0) {
                        x0 = x;
                        y0 = y;
                    }
                    break;
                }
        }
    if (wrong != 0 || (radius > 0 && corners != 0 && cut == 0)) {
        printf("FAIL %s, %s: %d pixels differ, the first at (%d, %d)\n", name, how, wrong, x0, y0);
        failures++;
    }
}

static void test(const char *name, CGFloat radius, CACornerMask corners, int options) {
    static Pixels square, rounded;
    // The sublayer and an ordinary image are not cut off.
    CACornerMask cut = options & (SUBLAYER | IMAGE) ? 0 : corners;

    drawWithRenderer(scene(0, corners, options & ~ANIMATED), square);
    drawWithRenderer(scene(radius, corners, options), rounded);
    compare(name, "CARenderer", square, rounded, radius, cut, options);
    if (options & RENDERER_ONLY)
        return;
    drawInBitmap(scene(0, corners, options), square);
    drawInBitmap(scene(radius, corners, options), rounded);
    compare(name, "-renderInContext:", square, rounded, radius, cut, options);
}

int main(void) {
    @autoreleasepool {
        const CACornerMask all = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner |
                                 kCALayerMaxXMaxYCorner;

        makeFramebuffer();
        [CATransaction setDisableActions: YES];
        test("all corners", 30, all, 0);
        test("half circles", 40, all, 0);
        test("flipped geometry", 30, all, FLIPPED);
        test("scaled layer", 30, all, HALF_SIZE);
        test("sublayer", 30, all, SUBLAYER);
        test("image contents", 30, all, IMAGE);
        // -renderInContext: takes neither animations nor, on macOS 26.7.3, maskedCorners into account.
        test("one corner", 30, kCALayerMinXMinYCorner, RENDERER_ONLY);
        test("two corners, flipped", 30, kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner, FLIPPED | RENDERER_ONLY);
        test("no corner", 30, 0, RENDERER_ONLY);
        test("animated radius", 30, all, ANIMATED | RENDERER_ONLY);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
