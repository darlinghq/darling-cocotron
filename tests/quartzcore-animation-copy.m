// Copyright (C) 2026 Darling contributors
//
// -[CAAnimation copy] gives an animation of the same class with the same values, for the whole class family, and
// -[CALayer addAnimation:forKey:] keeps such a copy. No window. Everything here holds on macOS 26.7.3 too.
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

@interface Subclass : CABasicAnimation { @public int number; }
@end
@implementation Subclass
- (id) init {
    self = [super init];
    number = 7;
    return self;
}
@end

static NSArray *words(NSString *string) { return [string componentsSeparatedByString: @" "]; }
static NSNumber *number(double value) { return [NSNumber numberWithDouble: value]; }

// Sets all keys of the timing and the given values, none of which is a default, and compares them in a copy.
static void checkCopy(CAAnimation *animation, NSDictionary *values) {
    const char *name = object_getClassName(animation);
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary: values];
    NSArray *keys = words(@"beginTime duration repeatCount repeatDuration speed timeOffset");
    for (NSUInteger i = 0; i < [keys count]; i++)
        [all setObject: number(i + 2) forKey: [keys objectAtIndex: i]];
    [all setObject: @"both" forKey: @"fillMode"];
    [all setObject: number(1) forKey: @"autoreverses"];
    [all setObject: number(0) forKey: @"removedOnCompletion"];
    [all setObject: [[NSObject new] autorelease] forKey: @"delegate"];
    [all setObject: [CAMediaTimingFunction functionWithControlPoints: 0.1 : 0.2 : 0.3 : 0.4] forKey: @"timingFunction"];
    [all setObject: [[NSObject new] autorelease] forKey: @"aKeyWithoutProperty"];
    for (NSString *key in all)
        [animation setValue: [all objectForKey: key] forKey: key];

    CAAnimation *copy = [[animation copy] autorelease];
    CHECK(copy != nil && copy != animation && [copy class] == [animation class], "%s: the copy is another %s", name, name);
    if (copy == nil)
        return;
    for (NSString *key in all)
        if (![[copy valueForKey: key] isEqual: [all objectForKey: key]])
            CHECK(NO, "%s: %s is %s", name, [key UTF8String], [[[copy valueForKey: key] description] UTF8String]);

    [copy setDuration: 77];
    [copy setValue: @"changed" forKey: @"aKeyWithoutProperty"];
    CHECK(animation.duration == 3 && [animation valueForKey: @"aKeyWithoutProperty"] == [all objectForKey: @"aKeyWithoutProperty"],
          "%s: a change of the copy leaves the original", name);
}

static NSDictionary *with(NSDictionary *some, NSDictionary *more) {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary: some];
    [all addEntriesFromDictionary: more];
    return all;
}

static void testCopies(void) {
    CABasicAnimation *ranged = [CABasicAnimation animationWithKeyPath: @"opacity"];
    ranged.preferredFrameRateRange = CAFrameRateRangeMake(30, 120, 60);
    CAFrameRateRange range = ((CABasicAnimation *) [[ranged copy] autorelease]).preferredFrameRateRange;
    CHECK(range.minimum == 30 && range.maximum == 120 && range.preferred == 60, "the frame rate range is copied");

    NSDictionary *property = [NSDictionary dictionaryWithObjectsAndKeys: @"opacity", @"keyPath", number(1), @"additive",
            number(1), @"cumulative", [CAValueFunction functionWithName: kCAValueFunctionScale], @"valueFunction", nil];
    NSDictionary *basic = with(property, [NSDictionary dictionaryWithObjectsAndKeys: number(1.5), @"fromValue", number(2.5), @"toValue",
            number(3.5), @"byValue", nil]);
    NSArray *numbers = [NSArray arrayWithObjects: number(0), number(1), nil];
    NSArray *functions = [NSArray arrayWithObject: [CAMediaTimingFunction functionWithName: kCAMediaTimingFunctionEaseIn]];

    checkCopy([CAAnimation animation], [NSDictionary dictionary]);
    checkCopy([CAPropertyAnimation animation], property);
    checkCopy([CABasicAnimation animation], basic);
    checkCopy([CASpringAnimation animation], with(basic, [NSDictionary dictionaryWithObjectsAndKeys: number(2), @"mass", number(50),
            @"stiffness", number(3), @"damping", number(4), @"initialVelocity", nil]));
    checkCopy([CAAnimationGroup animation], [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: [CABasicAnimation animation]]
                                                                        forKey: @"animations"]);
    checkCopy([CATransition animation], [NSDictionary dictionaryWithObjectsAndKeys: @"push", @"type", @"fromTop", @"subtype",
            number(0.25), @"startProgress", number(0.75), @"endProgress", nil]);

    CGPathRef path = CGPathCreateWithRect(CGRectMake(1, 2, 3, 4), NULL);
    CAKeyframeAnimation *keyframes = [CAKeyframeAnimation animation];
    keyframes.path = path;
    checkCopy(keyframes, with(property, [NSDictionary dictionaryWithObjectsAndKeys: numbers, @"values", numbers, @"keyTimes", functions,
            @"timingFunctions", @"cubic", @"calculationMode", numbers, @"tensionValues", numbers, @"continuityValues", numbers,
            @"biasValues", @"auto", @"rotationMode", nil]));
    CAKeyframeAnimation *copy = [[keyframes copy] autorelease];
    CHECK(copy.path != NULL && CGPathEqualToPath(copy.path, path), "CAKeyframeAnimation: the copy has the path");
    CGPathRelease(path);

    Subclass *subclass = [Subclass animation];
    subclass->number = 42;
    subclass.toValue = @"to";
    Subclass *other = [[subclass copy] autorelease];
    CHECK([other isKindOfClass: [Subclass class]] && other->number == 7 && [other.toValue isEqual: @"to"],
          "a subclass: its own instance variable is as -init leaves it");
}

static void testLayer(void) {
    CALayer *layer = [CALayer layer];
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
    animation.duration = 5;
    [animation setValue: @"tag" forKey: @"aKeyWithoutProperty"];
    [layer addAnimation: animation forKey: @"a"];
    CAAnimation *added = [layer animationForKey: @"a"];
    CHECK(added != nil && added != animation, "a layer keeps a copy");
    CHECK([layer animationForKey: @"a"] == added, "and returns the same one every time");
    CHECK([[added valueForKey: @"aKeyWithoutProperty"] isEqual: @"tag"], "with the values of keys without a property");
    animation.duration = 50;
    CHECK([layer animationForKey: @"a"].duration == 5, "a later change of the original does not reach it");

    [animation runActionForKey: @"opacity" object: layer arguments: nil];
    CHECK([layer animationForKey: @"opacity"] != nil && [layer animationForKey: @"opacity"] != animation, "also as an action");

    CATransition *transition = [CATransition animation];
    [layer addAnimation: transition forKey: kCATransition];
    CHECK([layer animationForKey: kCATransition] != nil && [layer animationForKey: kCATransition] != transition, "also a transition");

    // The layer's animation gets a start time when it starts; the original must not, so that it can be added again.
    CARenderer *renderer = [CARenderer rendererWithCGLContext: NULL options: nil];
    renderer.layer = layer;
    [CATransaction flush];
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer endFrame];
    CHECK(animation.beginTime == 0, "starting it leaves the original without a start time");
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    testCopies();
    testLayer();
    printf(failures ? "RESULT %d failure(s)\n" : "PASS: quartzcore-animation-copy\n", failures);
    [pool release];
    return failures != 0;
}
