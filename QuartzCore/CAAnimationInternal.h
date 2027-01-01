#import <CoreFoundation/CFBase.h>
#import <Foundation/NSArray.h>
#import <QuartzCore/CAAnimation.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CATransaction.h>

@interface CALayer (CAAnimationInternal)
- (BOOL) _hasActiveAnimations;
// When the layer's animations change it next, in its own time: time itself while one runs, the
// earliest begin of those that wait, or infinity.
- (CFTimeInterval) _nextAnimationTimeFrom: (CFTimeInterval) time;
// The same, but an animation that jumps from value to value counts with its next jump.
- (CFTimeInterval) _nextAnimationStepFrom: (CFTimeInterval) time;
- (void) _stepAnimationForKey: (NSString *) key
                  currentTime: (CFTimeInterval) currentTime
            effectiveDuration: (CFTimeInterval) effectiveDuration;
@end

@interface CAAnimation (CAAnimationInternal)
// When the running animation shows its next value, in the time of its layer; time itself when the value
// changes all the time or that isn't known.
- (CFTimeInterval) _nextStepFrom: (CFTimeInterval) time;
@end

@interface CATransaction (CAAnimationInternal)
+ (NSArray *) _holdsForAnimation;
+ (void) _invalidateAnimationHolds: (NSArray *) holds;
@end
