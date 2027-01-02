#import <Foundation/NSObjCRuntime.h>
#import <Foundation/NSObject.h>
#import <AppKit/NSEvent.h>

@class NSHapticFeedbackManager;

typedef NS_ENUM(NSInteger, NSHapticFeedbackPattern) {
    NSHapticFeedbackPatternGeneric = 0,
    NSHapticFeedbackPatternAlignment,
    NSHapticFeedbackPatternLevelChange,
} NS_SWIFT_NAME(NSHapticFeedbackManager.FeedbackPattern);

typedef NS_ENUM(NSInteger, NSHapticFeedbackPerformanceTime) {
    NSHapticFeedbackPerformanceTimeDefault = 0,
    NSHapticFeedbackPerformanceTimeNow,
    NSHapticFeedbackPerformanceTimeDrawCompleted,
} NS_SWIFT_NAME(NSHapticFeedbackManager.PerformanceTime);

@protocol NSHapticFeedbackPerformer <NSObject>
- (void) performFeedbackPattern: (NSHapticFeedbackPattern) pattern
                performanceTime: (NSHapticFeedbackPerformanceTime) performanceTime;
@end

@interface NSHapticFeedbackManager : NSObject

// The performer does nothing: there is no haptic hardware behind Darling. macOS
// behaves the same way on a Mac without a Force Touch trackpad.
@property (class, readonly, strong) id<NSHapticFeedbackPerformer> defaultPerformer;

@end

@class NSPanGestureRecognizer, NSView;
@protocol NSAlignmentFeedbackToken <NSObject>
@end

API_AVAILABLE(macos(10.11))
@interface NSAlignmentFeedbackFilter : NSObject
@property(class, readonly) NSEventMask inputEventMask;
- (void) updateWithEvent: (NSEvent *) event;
- (void) updateWithPanRecognizer: (NSPanGestureRecognizer *) panRecognizer;
- (nullable id<NSAlignmentFeedbackToken>) alignmentFeedbackTokenForMovementInView: (NSView *) view
                    previousPoint: (NSPoint) previous alignedPoint: (NSPoint) aligned defaultPoint: (NSPoint) proposed;
- (nullable id<NSAlignmentFeedbackToken>) alignmentFeedbackTokenForHorizontalMovementInView: (NSView *) view
                    previousX: (CGFloat) previous alignedX: (CGFloat) aligned defaultX: (CGFloat) proposed;
- (nullable id<NSAlignmentFeedbackToken>) alignmentFeedbackTokenForVerticalMovementInView: (NSView *) view
                    previousY: (CGFloat) previous alignedY: (CGFloat) aligned defaultY: (CGFloat) proposed;
- (void) performFeedback: (NSArray<id<NSAlignmentFeedbackToken>> *) tokens
         performanceTime: (NSHapticFeedbackPerformanceTime) performanceTime;
@end
