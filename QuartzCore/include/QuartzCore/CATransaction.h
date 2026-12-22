#import <Foundation/NSObject.h>
#import <QuartzCore/CABase.h>

@class CAMediaTimingFunction;

CA_EXPORT NSString *const kCATransactionAnimationDuration;
CA_EXPORT NSString *const kCATransactionDisableActions;
CA_EXPORT NSString *const kCATransactionAnimationTimingFunction;
CA_EXPORT NSString *const kCATransactionCompletionBlock;

@interface CATransaction : NSObject

+ (BOOL) disableActions;
+ (CFTimeInterval) animationDuration;
+ (CAMediaTimingFunction *) animationTimingFunction;
#if __BLOCKS__
+ (void (^)(void)) completionBlock;
#endif /* __BLOCKS__ */
+ valueForKey: (NSString *) key;

+ (void) setAnimationDuration: (CFTimeInterval) value;
+ (void) setAnimationTimingFunction: (CAMediaTimingFunction *) value;
#if __BLOCKS__
+ (void) setCompletionBlock: (void (^)(void)) value;
#endif /* __BLOCKS__ */
+ (void) setDisableActions: (BOOL) value;
+ (void) setValue: value forKey: (NSString *) key;

+ (void) begin;
+ (void) commit;
+ (void) flush;

+ (void) lock;
+ (void) unlock;

@end
