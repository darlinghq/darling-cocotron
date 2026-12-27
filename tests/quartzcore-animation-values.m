// CFLAGS: -fno-objc-arc -framework AppKit -framework QuartzCore
//
// The values a presentation layer shows for the documented options of property animations:
// fromValue, toValue and byValue in every combination, additive and cumulative, several
// animations of a property, key paths of a component, and time outside the active duration.
// The expected values were observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;
static CALayer *layer;

static void expect(int line, const char *what, const CGFloat *got, const double *want, int count) {
    BOOL same = got != NULL;

    for (int i = 0; same && i < count; i++)
        same = fabs(got[i] - want[i]) < 0.002;
    if (same)
        return;
    failures++;
    printf("FAIL line %d: %s:", line, what);
    for (int i = 0; i < count; i++)
        printf(" %.4f (want %.4f)", got != NULL ? got[i] : NAN, want[i]);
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

#define RADIUS(want, ...) do { CGFloat got = [shown(@[__VA_ARGS__]) cornerRadius]; \
    expect(__LINE__, #__VA_ARGS__, &got, (double[]){want}, 1); } while (0)
#define POSITION(wantX, wantY, ...) do { CGPoint got = [shown(@[__VA_ARGS__]) position]; \
    expect(__LINE__, #__VA_ARGS__, &got.x, (double[]){wantX, wantY}, 2); } while (0)
#define BOUNDS(wantX, wantY, wantW, wantH, ...) do { CGRect got = [shown(@[__VA_ARGS__]) bounds]; \
    expect(__LINE__, #__VA_ARGS__, &got.origin.x, (double[]){wantX, wantY, wantW, wantH}, 4); } while (0)
#define COLOR(r, g, b, a, ...) do { CGColorRef got = [shown(@[__VA_ARGS__]) backgroundColor]; \
    expect(__LINE__, #__VA_ARGS__, got != NULL ? CGColorGetComponents(got) : NULL, (double[]){r, g, b, a}, 4); } while (0)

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

static id reversing(CAPropertyAnimation *animation) {
    animation.autoreverses = YES;
    return animation;
}

// Began `ago` seconds ago and runs
static id running(CAPropertyAnimation *animation, double ago, NSString *fillMode) {
    animation.speed = 1;
    animation.timeOffset = 0;
    animation.beginTime = CACurrentMediaTime() - ago;
    animation.fillMode = fillMode;
    return animation;
}

static id lasting(CAPropertyAnimation *animation, double duration, float repeatCount) {
    animation.duration = duration;
    animation.repeatCount = repeatCount;
    return animation;
}

// A group of one that lasts as long as its member and began `ago` seconds ago
static id grouped(CAPropertyAnimation *member, double duration, double ago) {
    CAAnimationGroup *group = [CAAnimationGroup animation];

    member.speed = 1;
    member.timeOffset = 0;
    member.duration = duration;
    group.animations = @[member];
    group.duration = duration;
    group.beginTime = CACurrentMediaTime() - ago;
    group.fillMode = kCAFillModeForwards;
    group.removedOnCompletion = NO;
    return group;
}

#define P(x, y) [NSValue valueWithPoint: NSMakePoint(x, y)]
#define R(x, y, w, h) [NSValue valueWithRect: NSMakeRect(x, y, w, h)]

static id color(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGColorRef made = CGColorCreate(space, (CGFloat[]){red, green, blue, alpha});

    CGColorSpaceRelease(space);
    return [(id) made autorelease];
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
        layer.cornerRadius = 10;
        layer.backgroundColor = (CGColorRef) color(.2, .4, .6, .5);
        [[[window contentView] layer] addSublayer: layer];
        [CATransaction commit];
        [CATransaction flush];

        NSString *radius = @"cornerRadius", *fill = @"backgroundColor";

        // What is missing of from, to and by comes from the layer
        RADIUS(10, basic(radius, nil, nil, nil));
        RADIUS(4, basic(radius, @2, nil, nil));
        RADIUS(15, basic(radius, nil, @30, nil));
        RADIUS(12, basic(radius, nil, nil, @8));
        RADIUS(9, basic(radius, @2, @30, nil));
        RADIUS(4, basic(radius, @2, nil, @8));
        RADIUS(24, basic(radius, nil, @30, @8));
        RADIUS(9, basic(radius, @2, @30, @8));

        // additive: the same, added to the layer's value
        RADIUS(10, additive(basic(radius, nil, nil, nil)));
        RADIUS(14, additive(basic(radius, @2, nil, nil)));
        RADIUS(25, additive(basic(radius, nil, @30, nil)));
        RADIUS(22, additive(basic(radius, nil, nil, @8)));
        RADIUS(19, additive(basic(radius, @2, @30, nil)));
        RADIUS(19, additive(frames(radius, @[@2, @30])));

        // Several: in the order they were added
        RADIUS(6, basic(radius, @4, @4, nil), basic(radius, @6, @6, nil));
        RADIUS(10, basic(radius, @4, @4, nil), additive(basic(radius, @6, @6, nil)));
        RADIUS(4, additive(basic(radius, @6, @6, nil)), basic(radius, @4, @4, nil));
        RADIUS(20, additive(basic(radius, @6, @6, nil)), additive(basic(radius, @4, @4, nil)));
        RADIUS(10.5, basic(radius, @4, @4, nil), basic(radius, nil, @30, nil));

        // One added again for its key goes to the end
        [layer removeAllAnimations];
        [layer addAnimation: basic(radius, @4, @4, nil) forKey: @"a"];
        [layer addAnimation: basic(radius, @6, @6, nil) forKey: @"b"];
        [layer addAnimation: basic(radius, @8, @8, nil) forKey: @"a"];
        [CATransaction flush];
        CGFloat again = [[layer presentationLayer] cornerRadius];
        expect(__LINE__, "a key used again", &again, (double[]){8}, 1);
        if (![[layer animationKeys] isEqual: (@[@"b", @"a"])]) {
            failures++;
            printf("FAIL line %d: order of the animation keys\n", __LINE__);
        }

        // cumulative: adds what a cycle ended with
        RADIUS(3, cumulative(basic(radius, @2, @6, nil), 0.25));
        RADIUS(9, cumulative(basic(radius, @2, @6, nil), 1.25));
        RADIUS(15, cumulative(basic(radius, @2, @6, nil), 2.25));
        RADIUS(9.5, cumulative(frames(radius, @[@2, @5, @6]), 1.25));
        RADIUS(19, additive(cumulative(basic(radius, @2, @6, nil), 1.25)));
        RADIUS(5, reversing(cumulative(basic(radius, @2, @6, nil), 1.25)));
        RADIUS(5, reversing(cumulative(basic(radius, @2, @6, nil), 2.25)));
        POSITION(5, 10, cumulative(basic(@"position", P(0, 0), P(4, 8), nil), 1.25));

        // Points and rectangles, whole and by component
        POSITION(60, 65, basic(@"position", nil, P(90, 80), nil));
        POSITION(52, 61, basic(@"position", nil, nil, P(8, 4)));
        POSITION(54, 68, additive(basic(@"position", P(4, 8), P(4, 8), nil)));
        POSITION(60, 60, basic(@"position.x", nil, @90, nil));
        POSITION(55, 60, additive(basic(@"position.x", @4, @8, nil)));
        POSITION(50, 64, additive(frames(@"position.y", @[@0, @8, @0])));
        POSITION(7, 2, basic(@"position", P(1, 2), P(1, 2), nil), basic(@"position.x", @7, @7, nil));
        POSITION(1, 2, basic(@"position.x", @7, @7, nil), basic(@"position", P(1, 2), P(1, 2), nil));
        BOUNDS(1, 1, 25, 35, basic(@"bounds", nil, R(4, 4, 40, 50), nil));
        BOUNDS(0, 0, 25, 35, basic(@"bounds.size", nil, [NSValue valueWithSize: NSMakeSize(40, 50)], nil));
        BOUNDS(0, 0, 25, 30, basic(@"bounds.size.width", nil, @40, nil));
        BOUNDS(0, 2, 20, 30, basic(@"bounds.origin.y", nil, @8, nil));
        BOUNDS(2, 1, 20, 30, basic(@"bounds.origin", nil, P(8, 4), nil));

        CGPoint anchor = [shown(@[basic(@"anchorPoint.x", nil, @1, nil)]) anchorPoint];
        expect(__LINE__, "anchorPoint.x", &anchor.x, (double[]){.625, .5}, 2);
        CGRect part = [shown(@[basic(@"contentsRect.origin.x", nil, @1, nil)]) contentsRect];
        expect(__LINE__, "contentsRect.origin.x", &part.origin.x, (double[]){.25, 0, 1, 1}, 4);

        // Colours
        COLOR(.4, .55, .7, .625, basic(fill, nil, color(1, 1, 1, 1), nil));
        COLOR(.8, .85, .9, .875, basic(fill, color(1, 1, 1, 1), nil, nil));
        COLOR(.3, .5, .7, .6, basic(fill, nil, nil, color(.4, .4, .4, .4)));
        COLOR(.25, .25, .25, .25, basic(fill, color(0, 0, 0, 0), color(1, 1, 1, 1), nil));
        COLOR(.3, .5, .7, .6, additive(basic(fill, color(.1, .1, .1, .1), color(.1, .1, .1, .1), nil)));

        // A layer without a colour has none to animate from
        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        layer.backgroundColor = NULL;
        [CATransaction commit];
        COLOR(.75, .375, 0, 1, basic(fill, color(1, .5, 0, 1), color(0, 0, 0, 1), nil));
        if ([shown(@[basic(fill, nil, color(1, .5, 0, 1), nil)]) backgroundColor] != NULL ||
            [shown(@[basic(fill, color(1, .5, 0, 1), nil, nil)]) backgroundColor] != NULL ||
            [shown(@[additive(basic(fill, color(1, .5, 0, 1), color(1, .5, 0, 1), nil))]) backgroundColor] != NULL) {
            failures++;
            printf("FAIL line %d: a colour from none\n", __LINE__);
        }

        // so a change from or to no colour is not animated either
        [layer removeAllAnimations];
        [CATransaction begin];
        [CATransaction setAnimationDuration: 1000];
        layer.backgroundColor = (CGColorRef) color(1, .5, 0, 1);
        [CATransaction commit];
        [CATransaction flush];
        CGColorRef changed = [[layer presentationLayer] backgroundColor];
        expect(__LINE__, "from no colour", changed != NULL ? CGColorGetComponents(changed) : NULL, (double[]){1, .5, 0, 1}, 4);
        [layer removeAllAnimations];
        [CATransaction begin];
        [CATransaction setAnimationDuration: 1000];
        layer.backgroundColor = NULL;
        [CATransaction commit];
        [CATransaction flush];
        if ([[layer presentationLayer] backgroundColor] != NULL) {
            failures++;
            printf("FAIL line %d: a colour to none\n", __LINE__);
        }

        // Before it begins and after it has ended an animation shows only if its fill mode says so
        RADIUS(10, running(basic(radius, @2, @6, nil), -100, kCAFillModeRemoved));
        RADIUS(10, running(basic(radius, @2, @6, nil), -100, kCAFillModeForwards));
        RADIUS(2, running(basic(radius, @2, @6, nil), -100, kCAFillModeBackwards));
        RADIUS(10, running(basic(radius, @2, @6, nil), 100, kCAFillModeRemoved));
        RADIUS(10, running(basic(radius, @2, @6, nil), 100, kCAFillModeBackwards));
        RADIUS(6, running(basic(radius, @2, @6, nil), 100, kCAFillModeForwards));
        RADIUS(18, running(cumulative(basic(radius, @2, @6, nil), 0), 100, kCAFillModeForwards));
        RADIUS(6, running(reversing(cumulative(basic(radius, @2, @6, nil), 0)), 100, kCAFillModeForwards));
        // Durations that are no binary fractions
        for (int tenths = 1; tenths <= 12; tenths++) {
            double duration = tenths / 10.0;

            for (int repeat = 1; repeat <= 7; repeat++) {
                RADIUS(6, running(lasting(basic(radius, @2, @6, nil), duration, repeat), 100, kCAFillModeForwards));
                RADIUS(6 * repeat, running(lasting(cumulative(basic(radius, @2, @6, nil), 0), duration, repeat), 100, kCAFillModeForwards));
            }
            RADIUS(6, grouped(basic(radius, @2, @6, nil), duration, 100));
        }
        RADIUS(3, grouped(basic(radius, @2, @6, nil), 1000, 250));
        [layer removeAllAnimations];
        [window release];
    }
    puts(failures == 0 ? "PASSED" : "FAILED");
    return failures != 0;
}
