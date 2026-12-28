// Copyright (C) 2026 Lubos Dolezel
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework QuartzCore -framework OpenGL -framework CoreGraphics -DGL_GLEXT_PROTOTYPES
//
// The frames of CARenderer: -render draws the time the frame began with, -updateBounds is what changed since the
// previous frame, -nextFrameTime when something changes next. Passes on macOS 26. Draws into an offscreen framebuffer,
// so it needs a GL display (Wayland or X11).
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

static CARenderer *renderer;
static double frameTime;

static void beginAt(double time) {
    [CATransaction flush];
    [CATransaction setDisableActions: YES]; // of the transaction that starts here
    frameTime = time;
    [renderer beginFrameAtTime: time timeStamp: NULL];
}

// A whole frame; its update region and the time until the next one.
static CGRect frame(double *wait) {
    beginAt(CACurrentMediaTime());
    CGRect update = [renderer updateBounds];
    if (wait != NULL)
        *wait = [renderer nextFrameTime] - frameTime;
    [renderer render];
    CHECK(CGRectEqualToRect([renderer updateBounds], update));
    [renderer endFrame];
    return update;
}

static BOOL isNow(double wait) {
    return fabs(wait) < 0.01;
}

static BOOL is(CGRect rect, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    BOOL same = CGRectEqualToRect(rect, CGRectMake(x, y, width, height));
    if (!same)
        printf("got %g %g %g %g\n", rect.origin.x, rect.origin.y, rect.size.width, rect.size.height);
    return same;
}

// Covers the rectangle and is at most 2 larger on each side (macOS adds a margin for smoothed edges).
static BOOL about(CGRect rect, CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    CGRect expected = CGRectMake(x, y, width, height);
    return (CGRectContainsRect(rect, expected) && CGRectContainsRect(CGRectInset(expected, -2, -2), rect)) ||
           is(rect, x, y, width, height);
}

static void setColor(CALayer *layer, CGFloat red, CGFloat green, CGFloat blue) {
    CGColorRef color = CGColorCreateGenericRGB(red, green, blue, 1);
    layer.backgroundColor = color;
    CGColorRelease(color);
}

static CALayer *layerWithFrame(CGRect rect) {
    CALayer *layer = [CALayer layer];
    layer.frame = rect;
    setColor(layer, 1, 0, 0);
    return layer;
}

static CABasicAnimation *animation(NSString *key, double from, double to, double duration) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: key];
    animation.fromValue = [NSNumber numberWithDouble: from];
    animation.toValue = [NSNumber numberWithDouble: to];
    animation.duration = duration;
    return animation;
}

static BOOL redAt(int x, int y) {
    GLubyte pixel[4] = {0};
    glFinish();
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    return pixel[0] > 200;
}

static void checkUpdates(CALayer *root, CALayer *a, CALayer *b) {
    // Outside a frame there is nothing to report
    CHECK(CGRectIsNull([renderer updateBounds]) && isinf([renderer nextFrameTime]));
    [renderer addUpdateRect: CGRectMake(1, 2, 3, 4)];
    CHECK(CGRectIsNull([renderer updateBounds]));

    double wait = 0;
    CHECK(CGRectContainsRect(frame(&wait), CGRectMake(10, 20, 140, 130)));
    CHECK(isinf(wait));
    CHECK(CGRectIsNull([renderer updateBounds]));
    CHECK(CGRectIsNull(frame(&wait)) && isinf(wait));

    setColor(a, 1, 1, 0);
    CHECK(is(frame(NULL), 10, 20, 30, 40));
    CHECK(CGRectIsNull(frame(NULL)));
    a.position = CGPointMake(65, 40);
    CHECK(is(frame(NULL), 10, 20, 70, 40)); // where it was and is
    a.position = a.position;
    CHECK(CGRectIsNull(frame(NULL)));
    setColor(a, 0, 1, 0);
    setColor(b, 0, 1, 1);
    CHECK(is(frame(NULL), 50, 20, 100, 130));

    // Not beyond the bounds of the renderer
    a.position = CGPointMake(0, 0);
    CHECK(is(frame(NULL), 0, 0, 80, 60));
    a.position = CGPointMake(-100, -100);
    CHECK(is(frame(NULL), 0, 0, 15, 20));
    setColor(a, 1, 0, 0);
    CHECK(CGRectIsNull(frame(NULL)));
    a.position = CGPointMake(50, 50);
    CHECK(is(frame(NULL), 35, 30, 30, 40));

    // Hidden and shown, gone and back
    a.hidden = YES;
    CHECK(is(frame(NULL), 35, 30, 30, 40));
    setColor(a, 0, 0, 1);
    CHECK(CGRectIsNull(frame(NULL)));
    a.hidden = NO;
    CHECK(is(frame(NULL), 35, 30, 30, 40));
    a.opacity = 0;
    CHECK(is(frame(NULL), 35, 30, 30, 40));
    setColor(a, 1, 0, 1);
    CHECK(CGRectIsNull(frame(NULL)));
    a.opacity = 1;
    frame(NULL);
    [a removeFromSuperlayer];
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(35, 30, 30, 40)));
    [root addSublayer: a];
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(35, 30, 30, 40)));
    CHECK(CGRectIsNull(frame(NULL)));
    a.transform = CATransform3DMakeRotation(M_PI / 4, 0, 0, 1);
    CHECK(about(frame(NULL), 25, 25, 50, 50));
    a.transform = CATransform3DIdentity;
    CHECK(about(frame(NULL), 25, 25, 50, 50));

    // The sublayers change with their superlayer, and show only inside one that masks
    CALayer *child = layerWithFrame(CGRectMake(20, 30, 40, 40));
    [a addSublayer: child];
    frame(NULL);
    setColor(child, 0, 1, 0);
    CHECK(is(frame(NULL), 55, 60, 40, 40));
    a.opacity = 0.5;
    CHECK(is(frame(NULL), 35, 30, 60, 70));
    a.masksToBounds = YES;
    CHECK(is(frame(NULL), 35, 30, 60, 70));
    setColor(child, 1, 1, 0);
    CHECK(is(frame(NULL), 55, 60, 10, 10));
    a.masksToBounds = NO;
    a.opacity = 1;
    [child removeFromSuperlayer];
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));

    // Each way to change the geometry
    a.frame = CGRectMake(40, 30, 30, 40);
    CHECK(is(frame(NULL), 35, 30, 35, 40));
    a.anchorPoint = CGPointMake(0, 0.5);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(40, 30, 45, 40)));
    a.bounds = CGRectMake(0, 0, 40, 40);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(55, 30, 40, 40)));
    a.anchorPoint = CGPointMake(0.5, 0.5);
    a.frame = CGRectMake(35, 30, 30, 40);
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));

    // What changes between the begin of a frame and its drawing: a renderer that draws it (macOS
    // does not) has it in the next region
    beginAt(CACurrentMediaTime());
    a.position = CGPointMake(150, 50);
    [CATransaction flush];
    [CATransaction setDisableActions: YES];
    setColor(a, 1, 0, 0);
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer render];
    [renderer endFrame];
    BOOL drawn = redAt(140, 50);
    a.position = CGPointMake(50, 50);
    CGRect later = frame(NULL);
    CHECK(!drawn || CGRectContainsRect(later, CGRectMake(135, 30, 30, 40)));
    frame(NULL);

    // Contents that reach beyond the layer
    static const uint8_t red[4] = {255, 0, 0, 255};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(NULL, 100, 100, 8, 400, space, kCGImageAlphaPremultipliedLast);
    for (int i = 0; i < 100 * 100; i++)
        memcpy((uint8_t *) CGBitmapContextGetData(bitmap) + 4 * i, red, 4);
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    a.contentsGravity = kCAGravityCenter;
    a.contents = (id) image;
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(0, 0, 100, 100)));
    a.contents = nil;
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(0, 0, 100, 100)));
    a.contentsGravity = kCAGravityResize;
    CGImageRelease(image);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));

    // A transform layer never masks
    CATransformLayer *space3D = [CATransformLayer layer];
    CALayer *inside = layerWithFrame(CGRectMake(20, 150, 10, 10));
    space3D.masksToBounds = YES;
    [space3D addSublayer: inside];
    [root addSublayer: space3D];
    frame(NULL);
    setColor(inside, 0, 1, 0);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(20, 150, 10, 10)));
    [space3D removeFromSuperlayer];
    frame(NULL);

    // What the program adds counts for one frame, as whole units
    beginAt(CACurrentMediaTime());
    [renderer addUpdateRect: CGRectMake(5, 5, 10, 10)];
    CHECK(is([renderer updateBounds], 5, 5, 10, 10));
    [renderer addUpdateRect: CGRectNull];
    [renderer addUpdateRect: CGRectMake(1, 1, 0, 0)];
    [renderer addUpdateRect: CGRectMake(50.3, 5.5, 10, 9)];
    CHECK(is([renderer updateBounds], 5, 5, 56, 10));
    [renderer endFrame];
    CHECK(CGRectIsNull(frame(NULL)));

    renderer.layer = nil;
    frame(NULL);
    renderer.layer = root;
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(35, 30, 115, 120)));

    // Another tree: what the old one showed and the new one shows
    CALayer *other = layerWithFrame(CGRectMake(20, 20, 60, 60));
    renderer.layer = other;
    CHECK(is(frame(NULL), 20, 20, 130, 130));
    renderer.layer = root;
    CHECK(is(frame(NULL), 20, 20, 130, 130));
    CHECK(CGRectIsNull(frame(NULL)));
}

// What a change does to the shadow of a superlayer and to a layer with a mask
static void checkShadowsAndMasks(CALayer *root) {
    CALayer *caster = layerWithFrame(CGRectMake(100, 20, 40, 40));
    CALayer *inside = layerWithFrame(CGRectMake(10, 10, 10, 10));
    caster.backgroundColor = NULL;
    caster.shadowOpacity = 1;
    caster.shadowRadius = 0;
    caster.shadowOffset = CGSizeMake(40, 0);
    [caster addSublayer: inside];
    [root addSublayer: caster];
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(110, 30, 50, 10)));
    CHECK(CGRectIsNull(frame(NULL)));
    inside.position = CGPointMake(15, 30);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(110, 30, 50, 25)));
    CHECK(CGRectIsNull(frame(NULL)));
    [inside removeFromSuperlayer];
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(110, 45, 50, 10)));

    // A masking layer: its shadow shows inside its bounds only
    caster.masksToBounds = YES;
    caster.shadowOffset = CGSizeMake(20, 0);
    inside.position = CGPointMake(10, 10);
    [caster addSublayer: inside];
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));
    inside.position = CGPointMake(10, 30);
    CGRect update = frame(NULL);
    CHECK(CGRectContainsRect(update, CGRectMake(105, 25, 30, 30)));
    CHECK(CGRectContainsRect(CGRectMake(98, 18, 44, 44), update));
    caster.shadowOffset = CGSizeMake(25, 0);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(125, 45, 15, 10)));
    CHECK(CGRectIsNull(frame(NULL)));
    [caster removeFromSuperlayer];
    frame(NULL);

    CALayer *masked = layerWithFrame(CGRectMake(100, 20, 40, 40));
    CALayer *mask = layerWithFrame(CGRectMake(0, 0, 20, 40));
    masked.mask = mask;
    [root addSublayer: masked];
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));
    mask.position = CGPointMake(30, 20);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(100, 20, 40, 40)));
    CHECK(CGRectIsNull(frame(NULL)));
    CALayer *partOfMask = layerWithFrame(CGRectMake(-20, 0, 10, 40));
    [mask addSublayer: partOfMask];
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(100, 20, 10, 40)));
    CHECK(CGRectIsNull(frame(NULL)));
    [partOfMask addAnimation: animation(@"opacity", 0, 1, 100) forKey: @"fade"];
    frame(NULL);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(100, 20, 10, 40)));
    [partOfMask removeAllAnimations];
    [masked removeFromSuperlayer];
    frame(NULL);
}

// A blur carries what changes in a layer as far as it reaches
static void checkFilters(CALayer *root) {
    CALayer *blurred = layerWithFrame(CGRectMake(100, 20, 60, 60));
    CALayer *inside = layerWithFrame(CGRectMake(20, 20, 10, 10));
    CIFilter *blur = [CIFilter filterWithName: @"CIGaussianBlur"];
    [blur setValue: @4 forKey: @"inputRadius"];
    [blur setValue: @"gaussianBlur" forKey: @"name"];
    blurred.backgroundColor = NULL;
    blurred.filters = @[blur];
    [blurred addSublayer: inside];
    [root addSublayer: blurred];
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));
    CGRect reached = CGRectMake(114, 34, 22, 22), most = CGRectMake(100, 20, 50, 50);
    setColor(inside, 0, 0, 1);
    CGRect update = frame(NULL);
    CHECK(CGRectContainsRect(update, reached) && CGRectContainsRect(most, update));
    CHECK(CGRectIsNull(frame(NULL)));
    inside.hidden = YES;
    update = frame(NULL);
    CHECK(CGRectContainsRect(update, reached) && CGRectContainsRect(most, update));
    CHECK(CGRectIsNull(frame(NULL)));
    inside.hidden = NO;
    CHECK(CGRectContainsRect(frame(NULL), reached));

    // Cut off at the bounds, also what lies outside and only its blur shows
    blurred.masksToBounds = YES;
    inside.position = CGPointMake(-7, 25);
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));
    setColor(inside, 1, 0, 0);
    update = frame(NULL);
    CHECK(CGRectContainsRect(update, CGRectMake(100, 40, 3, 10)) &&
          CGRectContainsRect(CGRectMake(98, 18, 64, 64), update));
    // A strong blur of a turned layer, whose sublayers are drawn flat before the blur
    blurred.masksToBounds = NO;
    blurred.frame = CGRectMake(70, 70, 60, 60);
    [blurred setValue: @8 forKeyPath: @"filters.gaussianBlur.inputRadius"];
    blurred.transform = CATransform3DMakeRotation(M_PI / 3, 0, 1, 0);
    inside.position = CGPointMake(30, 30);
    inside.transform = CATransform3DMakeTranslation(0, 0, 60);
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));
    setColor(inside, 0, 0, 1);
    CHECK(CGRectContainsRect(frame(NULL), CGRectMake(92, 80, 16, 40)));
    [blurred removeFromSuperlayer];
    frame(NULL);
}

static void checkNextFrameTime(CALayer *root, CALayer *a, CALayer *b) {
    double wait = 0;

    [a addAnimation: animation(@"opacity", 0.2, 1, 0.3) forKey: @"x"];
    CHECK(is(frame(&wait), 35, 30, 30, 40) && isNow(wait));
    CHECK(is(frame(&wait), 35, 30, 30, 40) && isNow(wait));
    [NSThread sleepForTimeInterval: 0.4];
    CHECK(is(frame(&wait), 35, 30, 30, 40) && isinf(wait)); // the final value
    CHECK(CGRectIsNull(frame(&wait)) && isinf(wait));

    // One that nobody saw run but whose final value stays
    CABasicAnimation *brief = animation(@"opacity", 1, 0.5, 0.05);
    brief.beginTime = CACurrentMediaTime() + 0.1;
    brief.fillMode = kCAFillModeForwards;
    brief.removedOnCompletion = NO;
    [a addAnimation: brief forKey: @"x"];
    frame(NULL);
    [NSThread sleepForTimeInterval: 0.3];
    CHECK(is(frame(&wait), 35, 30, 30, 40) && isinf(wait));
    CHECK(CGRectIsNull(frame(NULL)));
    [a removeAllAnimations];
    CHECK(is(frame(NULL), 35, 30, 30, 40));

    // One that waits: until it begins, the earliest of several
    CABasicAnimation *late = animation(@"opacity", 0, 1, 1), *later = animation(@"opacity", 0, 1, 1);
    double now = CACurrentMediaTime();
    late.beginTime = now + 30;
    later.beginTime = now + 50;
    [a addAnimation: later forKey: @"x"];
    frame(&wait);
    CHECK(fabs(frameTime + wait - (now + 50)) < 0.001);
    CHECK(CGRectIsNull(frame(&wait)));
    [b addAnimation: late forKey: @"x"];
    frame(&wait);
    CHECK(fabs(frameTime + wait - (now + 30)) < 0.001);
    [a removeAllAnimations];
    [b removeAllAnimations];
    frame(&wait);
    CHECK(isinf(wait) && CGRectIsNull(frame(NULL)));

    // A layer whose time stands still
    CABasicAnimation *endless = animation(@"opacity", 0.2, 1, 0.3);
    endless.repeatCount = HUGE_VALF;
    [a addAnimation: endless forKey: @"x"];
    frame(&wait);
    CHECK(isNow(wait));
    a.speed = 0;
    frame(&wait);
    CHECK(isinf(wait));
    CHECK(CGRectIsNull(frame(NULL)));
    a.timeOffset += 0.1; // the program moves the time itself
    CHECK(is(frame(&wait), 35, 30, 30, 40) && isinf(wait));
    a.timeOffset = 0;
    a.speed = 1;
    [a removeAllAnimations];
    frame(NULL);

    // The old state of a transition is larger than the new one
    b.frame = CGRectMake(100, 100, 90, 90);
    setColor(b, 1, 0, 0);
    frame(NULL);
    CATransition *fade = [CATransition animation];
    fade.duration = 0.3;
    [b addAnimation: fade forKey: kCATransition];
    b.frame = CGRectMake(100, 100, 50, 50);
    CHECK(CGRectContainsRect(frame(&wait), CGRectMake(100, 100, 90, 90)) && isNow(wait));
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    CGRect middle = frame(NULL);
    CHECK(CGRectContainsRect(middle, CGRectMake(100, 100, 50, 50)));
    CHECK(!redAt(170, 170) || CGRectContainsRect(middle, CGRectMake(100, 100, 90, 90)));
    [NSThread sleepForTimeInterval: 0.4];
    CHECK(CGRectContainsRect(frame(&wait), CGRectMake(100, 100, 50, 50)) && isinf(wait));
    [b removeAllAnimations];
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));

    // One to nothing
    fade.duration = 60; // a slow frame must not outlast it
    [b addAnimation: fade forKey: kCATransition];
    b.opacity = 0;
    frame(NULL);
    glClear(GL_COLOR_BUFFER_BIT);
    middle = frame(&wait);
    CHECK(isNow(wait));
    CHECK(!redAt(110, 110) || CGRectContainsRect(middle, CGRectMake(100, 100, 50, 50)));
    [b removeAllAnimations];
    b.opacity = 1;
    frame(NULL);
    CHECK(CGRectIsNull(frame(NULL)));
}

// The time of the frame, not the present, is what is drawn.
static void checkFrameTime(CALayer *root, CALayer *a, CALayer *b) {
    a.hidden = YES;
    b.hidden = YES;
    CALayer *moving = layerWithFrame(CGRectMake(0, 0, 20, 20));
    [root addSublayer: moving];
    double start = CACurrentMediaTime();
    CABasicAnimation *move = animation(@"position.x", 10, 110, 100);
    move.beginTime = start;
    move.timingFunction = [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionLinear];
    [moving addAnimation: move forKey: @"x"];

    const int seconds[] = {50, 80, 20};
    for (int i = 0; i < 3; i++) {
        beginAt(start + seconds[i]);
        glClearColor(0, 0, 0, 0); // macOS leaves that to the program
        glClear(GL_COLOR_BUFFER_BIT);
        [renderer render];
        [renderer endFrame];
        CHECK(redAt(10 + seconds[i], 10));
        CHECK(!redAt(10 + seconds[i] - 15, 10) && !redAt(10 + seconds[i] + 15, 10));
    }
    [moving removeFromSuperlayer];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication]; // registers the window system's display with CGL
        CGLPixelFormatAttribute attributes[] = {kCGLPFAColorSize, 24, 0};
        CGLPixelFormatObj format = NULL;
        CGLContextObj context = NULL;
        GLint screens = 0;
        CGLChoosePixelFormat(attributes, &format, &screens);
        if (format == NULL || CGLCreateContext(format, NULL, &context) != kCGLNoError) {
            printf("FAIL: no GL context\n");
            return 1;
        }
        CGLSetCurrentContext(context);
        GLuint framebuffer = 0, colors = 0;
        glGenFramebuffersEXT(1, &framebuffer);
        glBindFramebufferEXT(GL_FRAMEBUFFER_EXT, framebuffer);
        glGenRenderbuffersEXT(1, &colors);
        glBindRenderbufferEXT(GL_RENDERBUFFER_EXT, colors);
        glRenderbufferStorageEXT(GL_RENDERBUFFER_EXT, GL_RGBA8, 200, 200);
        glFramebufferRenderbufferEXT(GL_FRAMEBUFFER_EXT, GL_COLOR_ATTACHMENT0_EXT, GL_RENDERBUFFER_EXT, colors);
        CHECK(glCheckFramebufferStatusEXT(GL_FRAMEBUFFER_EXT) == GL_FRAMEBUFFER_COMPLETE_EXT);
        glViewport(0, 0, 200, 200);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 200, 0, 200, -1, 1);

        [CATransaction setDisableActions: YES];
        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(0, 0, 200, 200);
        CALayer *a = layerWithFrame(CGRectMake(10, 20, 30, 40)), *b = layerWithFrame(CGRectMake(100, 100, 50, 50));
        [root addSublayer: a];
        [root addSublayer: b];
        renderer = [CARenderer rendererWithCGLContext: context options: nil];
        renderer.layer = root;
        renderer.bounds = CGRectMake(0, 0, 200, 200);

        if ([renderer respondsToSelector: @selector(updateBounds)]) {
            checkUpdates(root, a, b);
            checkShadowsAndMasks(root);
            checkFilters(root);
            checkNextFrameTime(root, a, b);
        } else {
            printf("FAIL: no -updateBounds\n");
            failures++;
        }
        checkFrameTime(root, a, b);
    }
    puts(failures == 0 ? "PASSED" : "FAILED");
    return failures != 0;
}
