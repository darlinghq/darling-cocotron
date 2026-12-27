#import <AppKit/NSHaptics.h>
#import "NSStubForwarding-Private.h"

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

@implementation NSAlignmentFeedbackFilter

NS_STUB_FORWARDING

@end
