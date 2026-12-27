// Copyright (C) 2026 Darling contributors
//
// The shadow of a CALayer, drawn by a CARenderer into an offscreen framebuffer; no window. The layers are
// white on white, so that only shadows are dark. The numbers are what macOS 26.7.3 draws, where this test
// passes as well.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

enum { SIZE = 160 };
static uint8_t pixels[SIZE * SIZE * 4];
static CGLContextObj context;
static CARenderer *renderer;
static int failures;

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

static void render(CALayer *root, CGFloat zoom) {
    renderer.layer = root;
    renderer.bounds = CGRectMake(0, 0, SIZE, SIZE);
    [CATransaction flush];
    [CATransaction setDisableActions: YES];
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE / zoom, 0, SIZE / zoom, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([renderer respondsToSelector: @selector(addUpdateRect:)]) // Darling always draws everything
        [renderer addUpdateRect: renderer.bounds];
    [renderer render];
    [renderer endFrame];
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static int darkness(int x, int y) {
    return 255 - pixels[4 * (y * SIZE + x)];
}

static void expect(BOOL ok, const char *name) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    failures += !ok;
}

// The blur of macOS is a few levels lighter in its tails than a Gaussian.
static void checkRow(const char *name, int y, int x, const int *expected, int count) {
    BOOL ok = YES;
    for (int i = 0; i < count; i++)
        ok = ok && abs(darkness(x + i, y) - expected[i]) <= 6;
    expect(ok, name);
    if (!ok) {
        printf("       got");
        for (int i = 0; i < count; i++)
            printf(" %d", darkness(x + i, y));
        puts("");
    }
}

// The shadow shows in exactly this rectangle, as dark as given at its centre; an empty one means nowhere.
static void checkRect(const char *name, int x, int y, int width, int height, int dark) {
    int minX = SIZE, maxX = -1, minY = SIZE, maxY = -1;
    for (int j = 0; j < SIZE; j++)
        for (int i = 0; i < SIZE; i++)
            if (darkness(i, j) > 8) {
                minX = MIN(minX, i), maxX = MAX(maxX, i);
                minY = MIN(minY, j), maxY = MAX(maxY, j);
            }
    BOOL ok = width == 0 ? maxX < 0
                         : minX == x && minY == y && maxX == x + width - 1 && maxY == y + height - 1 &&
                                   abs(darkness(x + width / 2, y + height / 2) - dark) <= 4;
    expect(ok, name);
    if (!ok)
        printf("       got x %d..%d y %d..%d\n", minX, maxX, minY, maxY);
}

static CALayer *shadowed(CALayer *root, CGRect frame, CGFloat alpha, CGFloat dx, CGFloat dy, CGFloat radius) {
    CALayer *layer = layerWithColor(frame, 1, alpha);
    layer.shadowOpacity = 1;
    layer.shadowOffset = CGSizeMake(dx, dy);
    layer.shadowRadius = radius;
    [root addSublayer: layer];
    return layer;
}

static CALayer *newRoot(void) {
    return layerWithColor(CGRectMake(0, 0, SIZE, SIZE), 1, 1);
}

static void testProperties(void) {
    CALayer *layer = [CALayer layer];
    const CGFloat *color = CGColorGetComponents(layer.shadowColor);
    expect(layer.shadowOpacity == 0 && layer.shadowRadius == 3 && layer.shadowPath == NULL &&
                  CGSizeEqualToSize(layer.shadowOffset, CGSizeMake(0, -3)),
          "defaults");
    expect(CGColorGetNumberOfComponents(layer.shadowColor) == 4 && color[0] == 0 && color[1] == 0 &&
                  color[2] == 0 && color[3] == 1,
          "default colour is opaque black");

    CALayer *root = newRoot();
    layer = layerWithColor(CGRectMake(50, 50, 60, 60), 1, 1);
    [root addSublayer: layer];
    render(root, 1);
    checkRect("no shadow by default", 0, 0, 0, 0, 0);
}

static void testBlur(void) {
    CALayer *root = newRoot();
    CALayer *layer = shadowed(root, CGRectMake(50, 50, 60, 60), 1, 0, 0, 5);
    const int five[] = {1, 2, 3, 6, 10, 15, 22, 31, 44, 59, 76, 96, 117, 0};
    render(root, 1);
    checkRow("the radius is the standard deviation of the blur", 80, 37, five, 14);

    const int ten[] = {3, 4, 5, 6, 8, 10, 12, 15, 19, 22, 26, 31, 37, 43, 49, 56, 65, 74, 83, 92, 102, 113, 123, 0};
    layer.shadowRadius = 10;
    render(root, 1);
    checkRow("radius 10", 80, 27, ten, 24);

    const int half[] = {0, 128, 128, 127, 126, 124, 119, 112, 102, 89, 73, 55, 39, 26, 16, 9, 4, 2, 1, 0};
    layer.shadowRadius = 3;
    layer.shadowOffset = CGSizeMake(10, 6);
    layer.shadowOpacity = 0.5;
    render(root, 1);
    checkRow("opacity 0.5", 80, 109, half, 20);

    const int quarter[] = {0, 64, 64, 64, 63, 62, 60, 56, 51, 44, 36, 28, 20, 13, 8, 4, 2, 1, 0};
    layer.shadowColor = layerWithColor(CGRectZero, 0, 0.5).backgroundColor;
    render(root, 1);
    checkRow("opacity 0.5, colour alpha 0.5", 80, 109, quarter, 19);

    layer.shadowColor = NULL;
    render(root, 1);
    checkRow("black without a colour", 80, 109, half, 20);

    const int zoomed[] = {0, 246, 246, 235, 235, 215, 215, 186, 186, 148, 148, 107, 107, 69, 69, 40, 40, 20, 20, 9, 9, 3, 3};
    root = newRoot();
    shadowed(root, CGRectMake(25, 25, 30, 30), 1, 5, 0, 2.5);
    render(root, 2);
    BOOL ok = YES; // macOS makes this one at half the resolution: compare pairs of pixels
    for (int i = 1; i + 1 < 23; i += 2)
        ok = ok && abs((darkness(109 + i, 80) + darkness(110 + i, 80)) / 2 - zoomed[i]) <= 6;
    expect(ok, "radius and offset are in the units of the layer, not in pixels");
}

static void testGeometry(void) {
    CALayer *root = newRoot();
    CALayer *layer = shadowed(root, CGRectMake(50, 50, 60, 60), 1, 20, 0, 0);
    render(root, 1);
    checkRect("offset", 110, 50, 20, 60, 255);
    layer.transform = CATransform3DMakeRotation(M_PI_2, 0, 0, 1);
    render(root, 1);
    checkRect("the offset turns with the layer", 50, 110, 60, 20, 255);
    layer.transform = CATransform3DMakeScale(0.5, 0.5, 1);
    render(root, 1);
    checkRect("the offset scales with the layer", 95, 65, 10, 30, 255);
    layer.transform = CATransform3DIdentity;

    layer.shadowOffset = CGSizeMake(0, 20);
    layer.geometryFlipped = YES;
    render(root, 1);
    checkRect("geometryFlipped", 50, 30, 60, 20, 255);
    layer.geometryFlipped = NO;
    root.geometryFlipped = YES;
    render(root, 1);
    checkRect("geometryFlipped of the superlayer", 50, 30, 60, 20, 255);
    root.geometryFlipped = NO;

    const int stretched[] = {1, 2, 3, 4, 7, 12, 18, 27, 38, 51, 68, 87, 107};
    layer.shadowOffset = CGSizeZero;
    layer.shadowRadius = 4;
    layer.transform = CATransform3DMakeScale(1.25, 0.5, 1);
    render(root, 1);
    checkRow("the blur scales along each axis: x", 80, 29, stretched, 13);
    BOOL ok = YES;
    const int squeezed[] = {1, 3, 10, 26, 57, 102, 0};
    for (int i = 0; i < 7; i++)
        ok = ok && abs(darkness(80, 59 + i) - squeezed[i]) <= 4;
    expect(ok, "the blur scales along each axis: y");
}

static void testContent(void) {
    CALayer *root = newRoot();
    CALayer *layer = shadowed(root, CGRectMake(50, 50, 40, 40), 0, 0, -20, 0);
    CALayer *child = layerWithColor(CGRectMake(20, 20, 40, 40), 1, 1);
    render(root, 1);
    checkRect("a layer that draws nothing has no shadow", 0, 0, 0, 0, 0);
    [layer addSublayer: child];
    render(root, 1);
    checkRect("sublayers cast it, outside the bounds too", 70, 50, 40, 20, 255);
    layer.masksToBounds = YES;
    render(root, 1);
    checkRect("masksToBounds cuts the sublayers", 70, 50, 20, 20, 255);
    layer.shadowOffset = CGSizeMake(0, 10);
    render(root, 1);
    checkRect("masksToBounds cuts the shadow", 0, 0, 0, 0, 0);
    layer.masksToBounds = NO;
    child.shadowOpacity = 1;
    child.shadowRadius = 0;
    child.shadowOffset = CGSizeMake(30, 0);
    layer.shadowOffset = CGSizeMake(0, -40);
    render(root, 1);
    checkRect("the shadow of a sublayer casts one", 70, 30, 70, 80, 0);

    root = newRoot();
    layer = shadowed(root, CGRectMake(50, 50, 40, 40), 0.5, 20, 0, 0);
    const int translucent[] = {0, 0, 64, 64, 64};
    render(root, 1);
    checkRow("it follows the alpha and shows through the layer", 70, 68, translucent, 5);
    const int beside[] = {64, 64, 128, 128};
    checkRow("it follows the alpha beside the layer", 70, 88, beside, 4);

    layer.backgroundColor = NULL;
    layer.borderColor = root.backgroundColor;
    layer.borderWidth = 4;
    const int border[] = {0, 0, 255, 255, 255, 255, 0, 0};
    render(root, 1);
    checkRow("border only, inside", 70, 68, border, 8);
    checkRow("border only, outside", 70, 104, border, 8);

    layer.backgroundColor = root.backgroundColor;
    layer.cornerRadius = 20;
    render(root, 1);
    expect(darkness(108, 70) > 250 && darkness(107, 52) < 5 && darkness(107, 87) < 5, "corner radius");

    // The left half of the image is opaque and the right half transparent.
    uint32_t image[2] = {0xffffffff, 0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(image, 2, 1, 8, 8, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGImageRef contents = CGBitmapContextCreateImage(bitmap);
    root = newRoot();
    layer = shadowed(root, CGRectMake(50, 50, 40, 40), 0, 0, -20, 0);
    layer.magnificationFilter = kCAFilterNearest;
    layer.contents = (id) contents;
    render(root, 1);
    checkRect("contents", 50, 30, 20, 20, 255);
    CGImageRelease(contents);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);

    // Measured like the rest: a mask cuts the shadow of its layer too.
    CALayer *mask = layerWithColor(CGRectMake(0, 0, 20, 40), 1, 1);
    root = newRoot();
    layer = shadowed(root, CGRectMake(50, 50, 40, 40), 1, 0, -20, 0);
    layer.mask = mask;
    render(root, 1);
    checkRect("a mask cuts the shadow of its layer", 0, 0, 0, 0, 0);
    mask.frame = CGRectMake(0, -40, 20, 80);
    render(root, 1);
    checkRect("a mask that reaches the shadow", 50, 30, 20, 20, 255);
    layer.mask = nil;
    layer.backgroundColor = NULL;
    child = layerWithColor(CGRectMake(0, 0, 40, 40), 1, 1);
    mask.frame = CGRectMake(20, 0, 20, 40);
    child.mask = mask;
    [layer addSublayer: child];
    render(root, 1);
    checkRect("the shadow of a masked sublayer", 70, 30, 20, 20, 255);

    CATransformLayer *transform = [CATransformLayer layer];
    transform.frame = CGRectMake(50, 50, 40, 40);
    transform.shadowOpacity = 1;
    transform.shadowRadius = 0;
    transform.shadowOffset = CGSizeMake(30, 0);
    [transform addSublayer: layerWithColor(CGRectMake(0, 0, 40, 40), 1, 1)];
    root = newRoot();
    [root addSublayer: transform];
    render(root, 1);
    checkRect("CATransformLayer has none", 0, 0, 0, 0, 0);
}

static void testPath(void) {
    CALayer *root = newRoot();
    CALayer *layer = shadowed(root, CGRectMake(50, 50, 40, 40), 0, 0, 0, 0);
    CGPathRef path = CGPathCreateWithRect(CGRectMake(-10, 5, 30, 10), NULL);
    layer.shadowPath = path;
    render(root, 1);
    checkRect("shadowPath, in a layer that draws nothing", 40, 55, 30, 10, 255);
    layer.bounds = CGRectMake(5, 5, 40, 40);
    render(root, 1);
    checkRect("shadowPath is in the coordinates of the bounds", 35, 50, 30, 10, 255);
    layer.bounds = CGRectMake(0, 0, 40, 40);
    layer.shadowOffset = CGSizeMake(3, 4);
    render(root, 1);
    checkRect("shadowPath and offset", 43, 59, 30, 10, 255);
    layer.masksToBounds = YES;
    render(root, 1);
    checkRect("shadowPath and masksToBounds", 50, 59, 23, 10, 255);
    layer.masksToBounds = NO;

    CGMutablePathRef twice = CGPathCreateMutable();
    CGPathAddRect(twice, NULL, CGRectMake(0, 0, 40, 40));
    CGPathAddRect(twice, NULL, CGRectMake(10, 10, 20, 20));
    layer.shadowPath = twice;
    layer.shadowOffset = CGSizeZero;
    render(root, 1);
    checkRect("shadowPath is filled by the nonzero winding rule", 50, 50, 40, 40, 255);
    layer.hidden = YES;
    render(root, 1);
    checkRect("hidden", 0, 0, 0, 0, 0);
    CGPathRelease(path);
    CGPathRelease(twice);
}

static void testOrder(void) {
    CALayer *root = newRoot();
    CALayer *layer = shadowed(root, CGRectMake(20, 50, 40, 40), 1, 30, 0, 0);
    CALayer *sibling = layerWithColor(CGRectMake(70, 50, 40, 20), 1, 1);
    [root insertSublayer: sibling below: layer];
    render(root, 1);
    checkRect("over an earlier sibling", 60, 50, 30, 40, 255);
    [root addSublayer: sibling];
    render(root, 1);
    expect(darkness(80, 60) == 0 && darkness(65, 60) == 255 && darkness(80, 80) == 255, "below a later sibling");

    const int cut[] = {0, 0, 1, 2, 5, 10, 17, 28, 43, 63, 87, 113, 142, 168, 192, 212, 227, 238, 245};
    root = newRoot();
    CALayer *clip = layerWithColor(CGRectMake(40, 40, 60, 60), 1, 0);
    clip.masksToBounds = YES;
    [root addSublayer: clip];
    shadowed(clip, CGRectMake(50, 0, 40, 40), 1, -30, 0, 4);
    render(root, 1);
    checkRow("content outside the superlayer's clip casts a shadow into it", 60, 48, cut, 19);
}

static CALayer *animate(CALayer *root, NSString *key, id from, id to) {
    CALayer *layer = shadowed(root, CGRectMake(50, 50, 40, 40), 1, 20, 0, 0);
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: key];
    animation.fromValue = from;
    animation.toValue = to;
    animation.timingFunction = [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionLinear];
    animation.duration = 1000000;
    animation.timeOffset = 500000; // half way
    [layer addAnimation: animation forKey: @"test"];
    render(root, 1);
    return layer;
}

static void testAnimation(void) {
    CALayer *layer = animate(newRoot(), @"shadowOpacity", @0, @0.5);
    checkRect("shadowOpacity is animated", 90, 50, 20, 40, 64);
    expect(fabs([(CALayer *) layer.presentationLayer shadowOpacity] - 0.25) < 0.01, "in the presentation layer too");

    CGSize to = CGSizeMake(60, 20), zero = CGSizeZero;
    animate(newRoot(), @"shadowOffset", [NSValue valueWithBytes: &zero objCType: @encode(CGSize)],
            [NSValue valueWithBytes: &to objCType: @encode(CGSize)]);
    checkRect("shadowOffset is animated", 80, 60, 40, 40, 255);

    CGPathRef small = CGPathCreateWithRect(CGRectMake(0, 0, 20, 20), NULL);
    CGPathRef large = CGPathCreateWithRect(CGRectMake(0, 0, 60, 60), NULL);
    animate(newRoot(), @"shadowPath", (id) small, (id) large);
    checkRect("shadowPath is animated", 90, 50, 20, 40, 255);
    CGPathRelease(small);
    CGPathRelease(large);
}

int main(void) {
    @autoreleasepool {
        [CATransaction setDisableActions: YES];
        makeFramebuffer();
        renderer = [[CARenderer rendererWithCGLContext: context options: nil] retain];
        testProperties();
        testBlur();
        testGeometry();
        testContent();
        testPath();
        testOrder();
        testAnimation();
        printf("%s\n", failures ? "FAILED" : "PASSED");
    }
    return failures != 0;
}
