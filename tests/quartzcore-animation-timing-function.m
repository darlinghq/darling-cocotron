// Copyright (C) 2026 Darling contributors
//
// CAAnimation.timingFunction: an animation without one is paced linearly, one
// with a function follows it, and implicit animations ease by the default curve
// or by the timing function of the transaction. Documented for CAAnimation,
// CAAnimationGroup and CATransaction.
// The values are read from the presentation layers of a tree that belongs to a
// CARenderer, so no window is needed.
// clang -framework Foundation -framework QuartzCore -framework CoreGraphics -framework OpenGL
// Exit status: the number of failed checks.
#import <OpenGL/OpenGL.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;
static CALayer *host;

static CAMediaTimingFunction *named(NSString *name) {
    return [CAMediaTimingFunction functionWithName: name];
}

// A layer whose time stands still at 1.
static CALayer *pausedLayer(void) {
    CALayer *layer = [CALayer layer];
    layer.speed = 0;
    layer.timeOffset = 1;
    layer.opacity = 0;
    [host addSublayer: layer];
    [CATransaction flush];
    return layer;
}

// The opacity 1, 2 and 3 seconds into an animation of 4 seconds that begins at 1.
static void expectPacing(const char *what, CALayer *layer, const double expected[3]) {
    double seen[3];
    BOOL ok = YES;
    for (int i = 0; i < 3; i++) {
        layer.timeOffset = 2 + i;
        [CATransaction flush];
        seen[i] = [(CALayer *) [layer presentationLayer] opacity];
        ok = ok && fabs(seen[i] - expected[i]) < 0.002;
    }
    printf("%s %s: %.4f %.4f %.4f, expected %.4f %.4f %.4f\n", ok ? "ok  " : "FAIL",
           what, seen[0], seen[1], seen[2], expected[0], expected[1], expected[2]);
    if (!ok)
        failures++;
    [layer removeFromSuperlayer];
}

static void expectAnimation(const char *what, CAAnimation *animation, const double expected[3]) {
    CALayer *layer = pausedLayer();
    animation.beginTime = 1;
    animation.duration = 4;
    [layer addAnimation: animation forKey: @"test"];
    [CATransaction flush];
    expectPacing(what, layer, expected);
}

static CABasicAnimation *fade(NSString *function) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
    animation.fromValue = @0;
    animation.toValue = @1;
    if (function != nil)
        animation.timingFunction = named(function);
    return animation;
}

static CAAnimationGroup *group(NSString *function, CAAnimation *member) {
    CAAnimationGroup *animation = [CAAnimationGroup animation];
    member.duration = 4;
    animation.animations = @[member];
    if (function != nil)
        animation.timingFunction = named(function);
    return animation;
}

static void expectImplicit(const char *what, NSString *function, const double expected[3]) {
    CALayer *layer = pausedLayer();
    [CATransaction begin];
    [CATransaction setAnimationDuration: 4];
    if (function != nil)
        [CATransaction setAnimationTimingFunction: named(function)];
    layer.opacity = 1;
    [CATransaction commit];
    [CATransaction flush];
    expectPacing(what, layer, expected);
}

int main(void) {
    @autoreleasepool {
        // Measured on macOS 26.7.3: the cubic Bezier curves of the named functions.
        const double linear[3] = {0.25, 0.5, 0.75};
        const double standard[3] = {0.4085, 0.8024, 0.9605};
        const double easeIn[3] = {0.0935, 0.3154, 0.6219};

        CGLPixelFormatAttribute attributes[] = {kCGLPFAAccelerated, 0};
        CGLPixelFormatObj format = NULL;
        CGLContextObj context = NULL;
        GLint count = 0;
        CGLChoosePixelFormat(attributes, &format, &count);
        if (format == NULL || CGLCreateContext(format, NULL, &context) != kCGLNoError) {
            printf("no OpenGL context, nothing was checked\n");
            return 100;
        }
        CGLSetCurrentContext(context);
        host = [CALayer layer];
        CARenderer *renderer = [CARenderer rendererWithCGLContext: context options: nil];
        renderer.layer = host;
        [CATransaction flush];

        if ([CABasicAnimation animation].timingFunction != nil) {
            printf("FAIL a new animation has a timing function\n");
            failures++;
        }
        expectAnimation("basic, no function", fade(nil), linear);
        expectAnimation("basic, linear", fade(kCAMediaTimingFunctionLinear), linear);
        expectAnimation("basic, default", fade(kCAMediaTimingFunctionDefault), standard);
        expectAnimation("basic, ease in", fade(kCAMediaTimingFunctionEaseIn), easeIn);

        CAKeyframeAnimation *frames = [CAKeyframeAnimation animationWithKeyPath: @"opacity"];
        frames.values = @[@0, @1];
        expectAnimation("keyframes, no function", frames, linear);

        expectAnimation("group and member without function",
                        group(nil, fade(nil)), linear);
        expectAnimation("default group, member without function",
                        group(kCAMediaTimingFunctionDefault, fade(nil)), standard);
        expectAnimation("group without function, default member",
                        group(nil, fade(kCAMediaTimingFunctionDefault)), standard);

        CALayer *layer = pausedLayer();
        if ([layer actionForKey: @"opacity"] != nil) {
            expectImplicit("implicit", nil, standard);
            expectImplicit("implicit, linear transaction",
                           kCAMediaTimingFunctionLinear, linear);
            expectImplicit("implicit, ease in transaction",
                           kCAMediaTimingFunctionEaseIn, easeIn);
        } else {
            printf("no implicit actions without a window: see quartzcore-implicit-actions\n");
        }
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures;
}
