#import <Foundation/NSObject.h>

@class NSCoder, NSError, NSString, NSWindow;

@protocol NSWindowRestoration <NSObject>
#if __BLOCKS__
+ (void) restoreWindowWithIdentifier: (NSString *) identifier
                               state: (NSCoder *) state
                   completionHandler: (void (^)(NSWindow *window, NSError *error)) completionHandler;
#endif /* __BLOCKS__ */
@end
