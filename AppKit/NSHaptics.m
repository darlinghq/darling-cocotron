#import <AppKit/NSHaptics.h>
#import <AppKit/NSPanGestureRecognizer.h>
#import <Foundation/NSArray.h>
#include <math.h>

@interface NSNullHapticFeedbackPerformer : NSObject <NSHapticFeedbackPerformer>
@end

@implementation NSNullHapticFeedbackPerformer

- (void) performFeedbackPattern: (NSHapticFeedbackPattern) pattern
                performanceTime: (NSHapticFeedbackPerformanceTime) performanceTime
{
}

@end

@implementation NSHapticFeedbackManager

+ (id<NSHapticFeedbackPerformer>) defaultPerformer {
    static NSNullHapticFeedbackPerformer *performer = nil;
    if (performer == nil)
        performer = [[NSNullHapticFeedbackPerformer alloc] init];
    return performer;
}

@end

@interface NSMovementAlignmentFeedbackToken : NSObject <NSAlignmentFeedbackToken>
@end

@implementation NSMovementAlignmentFeedbackToken
@end

@implementation NSAlignmentFeedbackFilter

// QUIRK: the left button, the modifier keys and periodic events. The documentation does not name the events. Evidence:
// black-box observation on macOS 10.14.4, 26.7.3 and 27.3 (tier 2). Test: test_quirk_alignment_filter in
// tests/appkit-controls-properties.m
+ (NSEventMask) inputEventMask {
    return NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp | NSEventMaskFlagsChanged |
           NSEventMaskPeriodic;
}

- (void) updateWithEvent: (NSEvent *) event {
    // There is no device state needed by the forwarder.
}

- (void) updateWithPanRecognizer: (NSPanGestureRecognizer *) panRecognizer {
    // Movement is evaluated with the points supplied by the caller.
}

- (id<NSAlignmentFeedbackToken>) alignmentFeedbackTokenForMovementInView: (NSView *) view
                   previousPoint: (NSPoint) previous alignedPoint: (NSPoint) aligned defaultPoint: (NSPoint) proposed {
    // No device here gives feedback, so which movements deserve it does not matter: every alignment has a token.
    if (!isfinite(aligned.x) || !isfinite(aligned.y))
        return nil;
    return [[[NSMovementAlignmentFeedbackToken alloc] init] autorelease];
}

- (id<NSAlignmentFeedbackToken>) alignmentFeedbackTokenForHorizontalMovementInView: (NSView *) view
                   previousX: (CGFloat) previous alignedX: (CGFloat) aligned defaultX: (CGFloat) proposed {
    return [self alignmentFeedbackTokenForMovementInView: view previousPoint: NSMakePoint(previous, 0)
                                            alignedPoint: NSMakePoint(aligned, 0) defaultPoint: NSMakePoint(proposed, 0)];
}

- (id<NSAlignmentFeedbackToken>) alignmentFeedbackTokenForVerticalMovementInView: (NSView *) view
                   previousY: (CGFloat) previous alignedY: (CGFloat) aligned defaultY: (CGFloat) proposed {
    return [self alignmentFeedbackTokenForMovementInView: view previousPoint: NSMakePoint(0, previous)
                                            alignedPoint: NSMakePoint(0, aligned) defaultPoint: NSMakePoint(0, proposed)];
}

- (void) performFeedback: (NSArray *) tokens performanceTime: (NSHapticFeedbackPerformanceTime) time {
    if ([tokens count] != 0)
        [[NSHapticFeedbackManager defaultPerformer] performFeedbackPattern: NSHapticFeedbackPatternAlignment
                                                          performanceTime: time];
}

@end
