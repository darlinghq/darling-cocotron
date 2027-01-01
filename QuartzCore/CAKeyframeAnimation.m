#import <QuartzCore/CAAnimation.h>
#import "CAAnimationInternal.h"
#include <math.h>

// Implemented by CAPropertyAnimation.m, not part of the public header.
@interface CAPropertyAnimation (CAKeyframeAnimationInit)
- initWithKeyPath: (NSString *) keyPath;
@end

// A property animated through a series of values. The properties are the
// documented ones: https://developer.apple.com/documentation/quartzcore/cakeyframeanimation
#define EXTRA(field) NS_EXTRA(CAKeyframeAnimation, self)->field

// CAPropertyAnimation's initializer does not go through -init, so both set
// the documented default mode.
static void setDefaultCalculationMode(CAKeyframeAnimation *self) {
    [self setCalculationMode: kCAAnimationLinear];
}

@implementation CAKeyframeAnimation

- init {
    self = [super init];
    if (self != nil)
        setDefaultCalculationMode(self);
    return self;
}

- initWithKeyPath: (NSString *) keyPath {
    self = [super initWithKeyPath: keyPath];
    if (self != nil)
        setDefaultCalculationMode(self);
    return self;
}

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(CAKeyframeAnimation, self)) {
        [EXTRA(_values) release];
        CGPathRelease(EXTRA(_path));
        [EXTRA(_keyTimes) release];
        [EXTRA(_timingFunctions) release];
        [EXTRA(_calculationMode) release];
        [EXTRA(_tensionValues) release];
        [EXTRA(_continuityValues) release];
        [EXTRA(_biasValues) release];
        [EXTRA(_rotationMode) release];
    }
    [super dealloc];
}

NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, values, _values, NSArray *, values, setValues:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, keyTimes, _keyTimes, NSArray *, keyTimes, setKeyTimes:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, timingFunctions, _timingFunctions, NSArray *, timingFunctions, setTimingFunctions:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, calculationMode, _calculationMode, NSString *, calculationMode, setCalculationMode:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, tensionValues, _tensionValues, NSArray *, tensionValues, setTensionValues:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, continuityValues, _continuityValues, NSArray *, continuityValues, setContinuityValues:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, biasValues, _biasValues, NSArray *, biasValues, setBiasValues:)
NS_EXTRA_SYNTHESIZE_COPY(CAKeyframeAnimation, rotationMode, _rotationMode, NSString *, rotationMode, setRotationMode:)

// The path is kept as a copy, like CAShapeLayer's.
- (CGPathRef) path {
    @synchronized(self) {
        return EXTRA(_path);
    }
}

- (void) setPath: (CGPathRef) path {
    CGPathRef copy = path ? CGPathCreateCopy(path) : NULL;
    CGPathRef old;

    @synchronized(self) {
        old = EXTRA(_path);
        EXTRA(_path) = copy;
    }
    CGPathRelease(old);
}

- copyWithZone: (NSZone *) zone {
    CAKeyframeAnimation *copy = [super copyWithZone: zone];

    [copy setValues: [self values]];
    [copy setPath: [self path]];
    [copy setKeyTimes: [self keyTimes]];
    [copy setTimingFunctions: [self timingFunctions]];
    [copy setCalculationMode: [self calculationMode]];
    [copy setTensionValues: [self tensionValues]];
    [copy setContinuityValues: [self continuityValues]];
    [copy setBiasValues: [self biasValues]];
    [copy setRotationMode: [self rotationMode]];
    return copy;
}

- (CFTimeInterval) _nextStepFrom: (CFTimeInterval) time {
    NSArray *keyTimes = [self keyTimes];
    NSUInteger count = [[self values] count], knots = [keyTimes count];
    CFTimeInterval begin = [self beginTime], duration = [self duration];
    double speed = [self speed];

    if (![[self calculationMode] isEqualToString: kCAAnimationDiscrete] || [self path] != NULL || count == 0 ||
        begin == 0 || time < begin || !(speed > 0) || !(duration > 0) || !isfinite(duration) || [self autoreverses] ||
        [self timingFunction] != nil || (knots != 0 && knots != count + 1))
        return time;

    CFTimeInterval local = [self timeOffset] + (time - begin) * speed;
    if (!(local >= 0))
        return time;
    CFTimeInterval total = [self repeatDuration];
    if (!(total > 0))
        total = duration * ([self repeatCount] > 0 ? [self repeatCount] : 1);
    if (local >= total)
        return time;

    CFTimeInterval cycle = floor(local / duration) * duration, next = cycle + duration;
    double last = 0;
    for (NSUInteger i = 0; i <= count; i++) {
        double knot = knots != 0 ? [[keyTimes objectAtIndex: i] doubleValue] : (double) i / count;
        if (!(knot >= last && knot <= 1))
            return time;
        last = knot;
        if (cycle + knot * duration > local)
            next = fmin(next, cycle + knot * duration);
    }
    return time + (fmin(next, total) - local) / speed;
}

#undef EXTRA

@end
