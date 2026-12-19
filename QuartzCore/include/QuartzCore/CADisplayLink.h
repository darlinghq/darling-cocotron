#import <Foundation/NSObject.h>
#import <QuartzCore/LegacyIvarLayout.h>
#import <Foundation/NSRunLoop.h>
#import <QuartzCore/CABase.h>
#import <QuartzCore/CAFrameRateRange.h>

@class NSMutableArray;

@interface CADisplayLink : NSObject {
@private
    NS_EXTRA_IVARS_BEGIN(CADisplayLink)
        id _target;
        SEL _selector;
        id _display;
        NSMutableArray *_schedules;
        CFTimeInterval _timestamp;
        CFTimeInterval _targetTimestamp;
        CFTimeInterval _duration;
        double _refreshRate;
        CFTimeInterval _refreshRateCheckedAt;
#if __BLOCKS__
        double (^_refreshRateProvider)(void);
#else
        id _refreshRateProvider;
#endif /* __BLOCKS__ */
        NSInteger _preferredFramesPerSecond;
        CAFrameRateRange _preferredFrameRateRange;
        BOOL _paused;
        BOOL _invalidated;
    NS_EXTRA_IVARS_END(CADisplayLink)
}

+ (instancetype)displayLinkWithTarget:(id)target selector:(SEL)selector;

@property (nonatomic, readonly) CFTimeInterval timestamp;
@property (nonatomic, readonly) CFTimeInterval targetTimestamp;
@property (nonatomic, readonly) CFTimeInterval duration;
// 0 (the default) means the display's maximum refresh rate.
@property (nonatomic) NSInteger preferredFramesPerSecond;
@property (nonatomic) NSInteger frameInterval;
// A range with a nonzero maximum overrides preferredFramesPerSecond.
@property (nonatomic) CAFrameRateRange preferredFrameRateRange;
@property (nonatomic, getter=isPaused) BOOL paused;

- (void)addToRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)removeFromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)invalidate;

@end
