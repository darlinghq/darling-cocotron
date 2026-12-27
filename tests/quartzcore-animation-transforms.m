// CFLAGS: -fno-objc-arc -framework AppKit -framework QuartzCore
//
// Animations of a transform, of its parts, by a value function and along a path, and the parts
// of a transform that key paths name. The expected values were observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;
static CALayer *layer;

static void expect(int line, const char *what, const CGFloat *got, const double *want, int count) {
    BOOL same = YES;

    for (int i = 0; i < count; i++)
        same = same && fabs(got[i] - want[i]) < 0.005;
    if (same)
        return;
    failures++;
    printf("FAIL line %d: %s:", line, what);
    for (int i = 0; i < count; i++)
        printf(" %.4f (want %.4f)", got[i], want[i]);
    printf("\n");
}

// Adds the animations in order and returns the presentation layer.
static CALayer *shown(NSArray *animations) {
    int i = 0;

    [layer removeAllAnimations];
    for (CAAnimation *animation in animations)
        [layer addAnimation: animation forKey: [NSString stringWithFormat: @"key%d", i++]];
    [CATransaction flush];
    return [layer presentationLayer];
}

#define TRANSFORM(want, ...) do { CATransform3D got = [shown(@[__VA_ARGS__]) transform], wanted = (want); \
    double numbers[16]; for (int n = 0; n < 16; n++) numbers[n] = (&wanted.m11)[n]; \
    expect(__LINE__, #__VA_ARGS__, &got.m11, numbers, 16); } while (0)
#define POSITION(wantX, wantY, ...) do { CGPoint got = [shown(@[__VA_ARGS__]) position]; \
    expect(__LINE__, #__VA_ARGS__, &got.x, (double[]){wantX, wantY}, 2); } while (0)

// Stopped `time` seconds after it began; it lasts one second.
static id stopped(CAPropertyAnimation *animation, double time) {
    animation.duration = 1;
    animation.speed = 0;
    animation.timeOffset = time;
    animation.timingFunction = [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionLinear];
    animation.removedOnCompletion = NO;
    return animation;
}

static id basic(NSString *keyPath, id from, id to, id by) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: keyPath];

    animation.fromValue = from;
    animation.toValue = to;
    animation.byValue = by;
    return stopped(animation, 0.25);
}

static id frames(NSString *keyPath, NSArray *values) {
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath: keyPath];

    animation.values = values;
    return stopped(animation, 0.25);
}

static id additive(CAPropertyAnimation *animation) {
    animation.additive = YES;
    return animation;
}

static id cumulative(CAPropertyAnimation *animation, double time) {
    animation.cumulative = YES;
    animation.repeatCount = 3;
    animation.timeOffset = time;
    return animation;
}

static id function(NSString *name, CAPropertyAnimation *animation) {
    animation.valueFunction = [CAValueFunction functionWithName: name];
    return animation;
}

static id along(CGPathRef path, NSString *mode, double time) {
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath: @"position"];

    animation.path = path;
    animation.calculationMode = mode;
    return stopped(animation, time);
}

static id turning(CAKeyframeAnimation *animation, NSString *mode) {
    animation.rotationMode = mode;
    return animation;
}

#define T(transform) [NSValue valueWithCATransform3D: transform]
#define IDENTITY CATransform3DIdentity
#define MOVE(x, y, z) CATransform3DMakeTranslation(x, y, z)
#define SCALE(x, y, z) CATransform3DMakeScale(x, y, z)
#define TURN(angle) CATransform3DMakeRotation(angle, 0, 0, 1)
#define TURNX(angle) CATransform3DMakeRotation(angle, 1, 0, 0)
#define TURNY(angle) CATransform3DMakeRotation(angle, 0, 1, 0)
#define THEN(a, b) CATransform3DConcat(a, b)

static void setModel(CATransform3D transform) {
    [layer removeAllAnimations];
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    layer.transform = transform;
    [CATransaction commit];
    [CATransaction flush];
}

// Reads the parts of a transform: scale x, y, z and rotation x, y, z
static void parts(int line, CATransform3D transform, double sx, double sy, double sz, double rx, double ry, double rz) {
    NSString *names[] = {@"scale.x", @"scale.y", @"scale.z", @"rotation.x", @"rotation.y", @"rotation.z", @"rotation", @"scale"};
    CGFloat got[8];

    setModel(transform);
    for (int i = 0; i < 8; i++)
        got[i] = [[layer valueForKeyPath: [@"transform." stringByAppendingString: names[i]]] doubleValue];
    // A half turn one way is one the other way
    for (int i = 3; i < 7; i++)
        got[i] = fabs(got[i] + M_PI) < 1e-6 ? M_PI : got[i];
    expect(line, "parts of a transform", got, (double[]){sx, sy, sz, rx, ry, rz, rz, (sx + sy + sz) / 3}, 8);
}
#define PARTS(...) parts(__LINE__, __VA_ARGS__)

// Sets a part of a transform to 0.7
static void set(int line, CATransform3D transform, NSString *part, CATransform3D want) {
    double numbers[16];

    setModel(transform);
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    [layer setValue: @0.7 forKeyPath: [@"transform." stringByAppendingString: part]];
    [CATransaction commit];
    CATransform3D got = layer.transform;
    for (int i = 0; i < 16; i++)
        numbers[i] = (&want.m11)[i];
    expect(line, [part UTF8String], &got.m11, numbers, 16);
}
#define SET(...) set(__LINE__, __VA_ARGS__)

static void testParts(void) {
    CATransform3D scale = SCALE(2, 3, 4), all = THEN(THEN(THEN(scale, TURNX(.4)), TURNY(.3)), TURN(.5));
    CATransform3D far = IDENTITY;

    far.m34 = -.01;
    PARTS(scale, 2, 3, 4, 0, 0, 0);
    PARTS(THEN(all, MOVE(4, 8, 12)), 2, 3, 4, .4, .3, .5);
    PARTS(THEN(TURN(.5), scale), 2.2692, 2.6441, 4, 0, 0, .6865);
    PARTS(TURNX(3), 1, 1, 1, 3, 0, 0);
    PARTS(TURNY(3), 1, 1, 1, 0, 3, 0);
    PARTS(TURN(3), 1, 1, 1, 0, 0, 3);
    // Several large angles: the one about y is brought below a quarter turn
    PARTS(THEN(TURNX(2.5), TURNY(2.5)), 1, 1, 1, -.6416, .6416, M_PI);
    PARTS(THEN(TURNY(2), TURN(1)), 1, 1, 1, M_PI, 1.1416, -2.1416);
    PARTS(THEN(TURNX(1.5), TURNY(1.6)), 1, 1, 1, -1.6416, 1.5416, M_PI);
    PARTS(THEN(TURNX(1.6), TURNY(1.5)), 1, 1, 1, 1.6, 1.5, 0);
    PARTS(THEN(THEN(TURNX(.4), TURNY(M_PI / 2)), TURN(.3)), 1, 1, 1, .1, M_PI / 2, 0);
    PARTS(SCALE(-2, 3, 1), -2, -3, -1, M_PI, 0, 0);
    PARTS(SCALE(2, -3, 1), -2, -3, -1, 0, M_PI, 0);
    PARTS(SCALE(-1, -1, 1), 1, 1, 1, 0, 0, M_PI);
    PARTS(SCALE(0, 1, 1), 0, 1, 1, 0, 0, 0);
    PARTS(far, 1, 1, 1, 0, 0, 0);

    SET(all, @"scale", THEN(THEN(THEN(SCALE(.7, .7, .7), TURNX(.4)), TURNY(.3)), TURN(.5)));
    SET(all, @"scale.y", THEN(THEN(THEN(SCALE(2, .7, 4), TURNX(.4)), TURNY(.3)), TURN(.5)));
    SET(all, @"rotation.x", THEN(THEN(THEN(scale, TURNX(.7)), TURNY(.3)), TURN(.5)));
    SET(all, @"rotation.y", THEN(THEN(THEN(scale, TURNX(.4)), TURNY(.7)), TURN(.5)));
    SET(all, @"rotation", THEN(THEN(THEN(scale, TURNX(.4)), TURNY(.3)), TURN(.7)));
    SET(THEN(all, MOVE(4, 8, 12)), @"translation.y", THEN(all, MOVE(4, .7, 12)));
    SET(THEN(scale, MOVE(4, 8, 12)), @"rotation.z", THEN(THEN(scale, TURN(.7)), MOVE(4, 8, 12)));
    SET(far, @"rotation.y", THEN(TURNY(.7), far));
    SET(THEN(all, far), @"rotation.x", THEN(THEN(THEN(THEN(scale, TURNX(.7)), TURNY(.3)), TURN(.5)), far));
    SET(THEN(all, far), @"rotation.z", THEN(THEN(THEN(THEN(scale, TURNX(.4)), TURNY(.3)), TURN(.7)), far));
    SET(far, @"scale.z", THEN(SCALE(1, 1, .7), far));
    SET(SCALE(0, 1, 1), @"scale.x", SCALE(.7, 1, 1));
    SET(SCALE(0, 1, 1), @"rotation.z", THEN(SCALE(0, 1, 1), TURN(.7)));
    SET(SCALE(-2, 3, 1), @"scale.x", SCALE(.7, 3, 1));
    SET(SCALE(1, -1, 1), @"rotation.z", THEN(SCALE(1, -1, 1), TURN(.7)));
    if (!CATransform3DIsAffine(layer.transform)) {
        failures++;
        printf("FAIL line %d: a flat transform no longer is after a turn\n", __LINE__);
    }
}

// Part of the way from a turn to a move
static CATransform3D blend(CATransform3D turn, CATransform3D move, double fraction) {
    CATransform3D result = TURN(atan2(turn.m12, turn.m11) * (1 - fraction));

    result.m41 = move.m41 * fraction;
    result.m42 = move.m42 * fraction;
    return result;
}

static void testTransforms(void) {
    NSString *key = @"transform", *turn = @"transform.rotation.z";
    CATransform3D scale = SCALE(2, 3, 1);
    NSValue *turned = T(TURN(1)), *moved = T(MOVE(4, 8, 0));

    // Value functions make a transform of numbers
    setModel(scale);
    TRANSFORM(TURN(.5), function(kCAValueFunctionRotateZ, basic(key, @0, @2, nil)));
    TRANSFORM(TURN(2), function(kCAValueFunctionRotateZ, basic(key, @0, @8, nil)));
    TRANSFORM(TURN(1.5), function(kCAValueFunctionRotateZ, basic(key, @1, nil, @2)));
    TRANSFORM(TURN(-.5), function(kCAValueFunctionRotateZ, basic(key, nil, @1, @2)));
    TRANSFORM(TURN(1), function(kCAValueFunctionRotateZ, frames(key, @[@0, @2, @4])));
    TRANSFORM(TURN(2.5), cumulative(function(kCAValueFunctionRotateZ, basic(key, @0, @2, nil)), 1.25));
    TRANSFORM(THEN(TURN(1), scale), additive(function(kCAValueFunctionRotateZ, basic(key, @1, @1, nil))));
    TRANSFORM(TURNX(.5), function(kCAValueFunctionRotateX, basic(key, @0, @2, nil)));
    TRANSFORM(TURNY(.5), function(kCAValueFunctionRotateY, basic(key, @0, @2, nil)));
    TRANSFORM(SCALE(1.5, 1, 1), function(kCAValueFunctionScaleX, basic(key, @1, @3, nil)));
    TRANSFORM(SCALE(1.5, 2, 3), function(kCAValueFunctionScale, basic(key, @[@1, @1, @1], @[@3, @5, @9], nil)));
    TRANSFORM(MOVE(0, 2, 0), function(kCAValueFunctionTranslateY, basic(key, @0, @8, nil)));
    TRANSFORM(MOVE(1, 2, 3), function(kCAValueFunctionTranslate, basic(key, @[@0, @0, @0], @[@4, @8, @12], nil)));

    // Transforms: additive ones, and byValue, go before the value they change
    TRANSFORM(THEN(MOVE(4, 8, 0), scale), additive(basic(key, moved, moved, nil)));
    TRANSFORM(THEN(MOVE(1, 2, 0), scale), basic(key, nil, nil, moved));
    TRANSFORM(THEN(MOVE(-3, -6, 0), TURN(1)), basic(key, nil, turned, moved));
    TRANSFORM(THEN(MOVE(4, 8, 0), TURN(1)), basic(key, turned, turned, nil), additive(basic(key, moved, moved, nil)));
    TRANSFORM(THEN(TURN(1), THEN(MOVE(4, 8, 0), scale)),
              additive(basic(key, moved, moved, nil)), additive(basic(key, turned, turned, nil)));
    TRANSFORM(TURN(1.25), cumulative(basic(key, T(IDENTITY), turned, nil), 1.25));
    TRANSFORM(THEN(TURN(1), MOVE(4, 8, 0)), cumulative(basic(key, moved, turned, nil), 1));
    TRANSFORM(THEN(TURN(2), MOVE(4, 8, 0)), cumulative(basic(key, moved, turned, nil), 2));
    TRANSFORM(THEN(MOVE(8, 16, 0), TURN(1)), cumulative(basic(key, turned, moved, nil), 2));
    CABasicAnimation *back = cumulative(basic(key, turned, moved, nil), 2.25);
    back.autoreverses = YES;
    TRANSFORM(THEN(TURN(1), blend(TURN(1), MOVE(4, 8, 0), .25)), back);
    TRANSFORM(MOVE(5, 0, 0), frames(key, @[T(IDENTITY), T(MOVE(10, 0, 0)), T(MOVE(40, 0, 0))]));

    // Parts, which leave the others alone, in order with whole transforms
    TRANSFORM(THEN(scale, TURN(.25)), basic(turn, nil, @1, nil));
    TRANSFORM(THEN(scale, TURN(.25)), basic(turn, nil, nil, @1));
    TRANSFORM(THEN(scale, TURN(1.25)), cumulative(basic(turn, @0, @1, nil), 1.25));
    TRANSFORM(SCALE(2.5, 3, 1), basic(@"transform.scale.x", nil, @4, nil));
    TRANSFORM(SCALE(2.5, 2.5, 2.5), additive(basic(@"transform.scale", @.5, @.5, nil)));
    TRANSFORM(THEN(scale, MOVE(2, 0, 0)), basic(@"transform.translation.x", nil, @8, nil));
    TRANSFORM(THEN(scale, MOVE(8, 0, 0)), additive(basic(@"transform.translation.x", @8, @8, nil)));
    TRANSFORM(THEN(scale, MOVE(2, 1, 0)), basic(@"transform.translation", nil, [NSValue valueWithSize: NSMakeSize(8, 4)], nil));
    TRANSFORM(MOVE(4, 8, 0), basic(turn, @1, @1, nil), basic(key, moved, moved, nil));
    TRANSFORM(THEN(TURN(1), MOVE(4, 8, 0)), basic(key, moved, moved, nil), basic(turn, @1, @1, nil));
}

static void testPaths(void) {
    NSString *linear = kCAAnimationLinear, *paced = kCAAnimationPaced, *discrete = kCAAnimationDiscrete;
    NSString *forward = kCAAnimationRotateAuto, *backward = kCAAnimationRotateAutoReverse;
    CGMutablePathRef lines = CGPathCreateMutable(), curves = CGPathCreateMutable(), two = CGPathCreateMutable();
    CGMutablePathRef one = CGPathCreateMutable(), cusp = CGPathCreateMutable();
    CGPathRef ellipse = CGPathCreateWithEllipseInRect(CGRectMake(0, 0, 40, 20), NULL);

    CGPathMoveToPoint(lines, NULL, 0, 0);
    CGPathAddLineToPoint(lines, NULL, 10, 0);
    CGPathAddLineToPoint(lines, NULL, 10, 30);
    CGPathMoveToPoint(curves, NULL, 0, 0);
    CGPathAddCurveToPoint(curves, NULL, 0, 40, 40, 40, 40, 0);
    CGPathAddQuadCurveToPoint(curves, NULL, 60, 0, 80, 0);
    CGPathCloseSubpath(curves);
    CGPathMoveToPoint(two, NULL, 0, 0);
    CGPathAddLineToPoint(two, NULL, 10, 0);
    CGPathMoveToPoint(two, NULL, 50, 50);
    CGPathAddLineToPoint(two, NULL, 50, 90);
    CGPathMoveToPoint(one, NULL, 5, 6);
    CGPathMoveToPoint(cusp, NULL, 0, 0);
    CGPathAddCurveToPoint(cusp, NULL, 0, 0, 0, 40, 40, 40);

    setModel(IDENTITY);
    // Every segment takes as long as the others
    POSITION(2.5, 0, along(lines, linear, .125));
    POSITION(10, 7.5, along(lines, linear, .625));
    POSITION(12.6566, 28.1252, along(curves, linear, .125));
    POSITION(45, 0, along(curves, linear, .375));
    POSITION(30, 0, along(curves, linear, .875));
    POSITION(50, 60, along(two, linear, .625));
    POSITION(5.8579, 2.9289, along(ellipse, linear, .5));
    POSITION(40, 10, along(ellipse, linear, .9));
    // or as long as it is long
    POSITION(5, 0, along(lines, paced, .125));
    POSITION(10, 15, along(lines, paced, .625));
    // (macOS measures a curve roughly: it shows 7.0542, 23.5117 here, the exact place is 7.0272, 23.4796)
    CGPoint place = [shown(@[along(curves, paced, .125)]) position];
    if (hypot(place.x - 7.0272, place.y - 23.4796) > .05) {
        failures++;
        printf("FAIL line %d: paced along a curve: %.4f %.4f\n", __LINE__, place.x, place.y);
    }
    POSITION(50, 58.75, along(two, paced, .375));
    POSITION(34.1162, 17.084, along(ellipse, paced, .1));
    // or stays at its start
    POSITION(0, 0, along(lines, discrete, .375));
    POSITION(10, 0, along(lines, discrete, .625));
    POSITION(80, 0, along(curves, discrete, .875));
    // Key times and timing functions are those of the segments
    CAKeyframeAnimation *timed = along(lines, linear, .25);
    timed.keyTimes = @[@0, @.75, @1];
    POSITION(3.3333, 0, timed);
    timed = along(lines, linear, .25);
    timed.timingFunctions = @[[CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionEaseIn],
                              [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionLinear]];
    POSITION(3.1536, 0, timed);
    timed = along(lines, linear, .25);
    timed.values = @[[NSValue valueWithPoint: NSMakePoint(7, 7)], [NSValue valueWithPoint: NSMakePoint(7, 7)]];
    POSITION(5, 0, timed);
    POSITION(55, 60, additive(along(lines, linear, .25)));
    POSITION(15, 30, cumulative(along(lines, linear, 0), 1.25));
    POSITION(50, 60, along(one, linear, .25));

    // rotationMode turns the layer along the path
    TRANSFORM(IDENTITY, along(lines, linear, .75));
    TRANSFORM(TURN(M_PI / 2), turning(along(lines, linear, .75), forward));
    TRANSFORM(TURN(-M_PI / 2), turning(along(lines, linear, .75), backward));
    TRANSFORM(TURN(M_PI / 2), turning(along(lines, linear, .5), forward));
    TRANSFORM(TURN(2.678), turning(along(ellipse, linear, .1), forward));
    TRANSFORM(IDENTITY, turning(along(ellipse, linear, .9), forward));
    // A curve that starts with a control point on its start has no direction there
    TRANSFORM(IDENTITY, turning(along(cusp, linear, 0), forward));
    TRANSFORM(TURN(1.5657), turning(along(cusp, linear, .01), forward));
    setModel(SCALE(2, 3, 1));
    TRANSFORM(THEN(TURN(M_PI / 2), SCALE(2, 3, 1)), turning(along(lines, linear, .75), forward));
    TRANSFORM(THEN(TURN(M_PI / 2), MOVE(4, 8, 0)),
              basic(@"transform", T(MOVE(4, 8, 0)), T(MOVE(4, 8, 0)), nil), turning(along(lines, linear, .75), forward));
    TRANSFORM(MOVE(4, 8, 0),
              turning(along(lines, linear, .75), forward), basic(@"transform", T(MOVE(4, 8, 0)), T(MOVE(4, 8, 0)), nil));

    CGPathRelease(lines);
    CGPathRelease(curves);
    CGPathRelease(two);
    CGPathRelease(one);
    CGPathRelease(cusp);
    CGPathRelease(ellipse);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                                       styleMask: NSBorderlessWindowMask
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [[window contentView] setWantsLayer: YES];
        [window orderFront: nil];
        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        layer = [CALayer layer];
        layer.bounds = CGRectMake(0, 0, 20, 30);
        layer.position = CGPointMake(50, 60);
        [[[window contentView] layer] addSublayer: layer];
        [CATransaction commit];
        [CATransaction flush];

        testParts();
        testTransforms();
        testPaths();
        [layer removeAllAnimations];
        [window release];
    }
    puts(failures == 0 ? "PASSED" : "FAILED");
    return failures != 0;
}
