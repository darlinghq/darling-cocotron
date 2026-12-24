// -presentationLayer follows the layer's own time (speed, timeOffset), the
// members of a CAAnimationGroup on the group's clock, and the cubic keyframe
// mode (a Catmull-Rom spline when no tension, continuity or bias is given).
// Documented behaviour of CAMediaTiming, CAAnimationGroup and
// CAKeyframeAnimation; no drawing, so no window is needed.
// Exit status: the number of failed checks.
#import <QuartzCore/QuartzCore.h>
#include <float.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK_NEAR(value, expected) do { double v = (value), e = (expected); \
    if (fabs(v - e) > 0.01) { failures++; fprintf(stderr, "FAIL line %d: %g, expected %g\n", __LINE__, v, e); } } while (0)

// A layer paused at its local time `at`, with the animation started at local time 0.
static CALayer *pausedLayer(CAAnimation *animation, CFTimeInterval at) {
    CALayer *layer = [CALayer layer];
    layer.opacity = 0.8;
    layer.speed = 0;
    layer.timeOffset = at;
    animation.beginTime = DBL_MIN;
    animation.removedOnCompletion = NO;
    [layer addAnimation: animation forKey: @"test"];
    return layer;
}

static CABasicAnimation *linear(NSString *keyPath, id from, id to, double duration) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: keyPath];
    animation.fromValue = from;
    animation.toValue = to;
    animation.duration = duration;
    animation.timingFunction = [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionLinear];
    return animation;
}

static CAAnimationGroup *group(void) {
    CABasicAnimation *move = linear(@"position", [NSValue valueWithPoint: NSMakePoint(0, 0)],
                                    [NSValue valueWithPoint: NSMakePoint(100, 0)], 2);
    CABasicAnimation *fade = linear(@"opacity", @0, @1, 1);
    fade.beginTime = 1;
    CAAnimationGroup *both = [CAAnimationGroup animation];
    both.animations = @[move, fade];
    both.duration = 2;
    return both;
}

int main(void) {
    @autoreleasepool {
        CALayer *early = [pausedLayer(group(), 0.5) presentationLayer];
        CHECK_NEAR(early.position.x, 25);
        CHECK_NEAR(early.opacity, 0.8); // the second member has not begun

        CALayer *late = [pausedLayer(group(), 1.5) presentationLayer];
        CHECK_NEAR(late.position.x, 75);
        CHECK_NEAR(late.opacity, 0.5);

        CAKeyframeAnimation *frames = [CAKeyframeAnimation animationWithKeyPath: @"position"];
        frames.values = @[[NSValue valueWithPoint: NSMakePoint(0, 0)],
                          [NSValue valueWithPoint: NSMakePoint(10, 0)],
                          [NSValue valueWithPoint: NSMakePoint(30, 0)],
                          [NSValue valueWithPoint: NSMakePoint(60, 0)]];
        frames.calculationMode = kCAAnimationCubic;
        frames.duration = 3;
        frames.timingFunction = [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionLinear];
        CALayer *spline = [pausedLayer(frames, 1.5) presentationLayer];
        CHECK_NEAR(spline.position.x, 18.75);

        // A layer running at half speed is half way through at twice the time.
        CALayer *slow = [CALayer layer];
        slow.speed = 0.5;
        CHECK_NEAR([slow convertTime: 10 fromLayer: nil], 5);
    }
    if (!failures)
        printf("PASS\n");
    return failures;
}
