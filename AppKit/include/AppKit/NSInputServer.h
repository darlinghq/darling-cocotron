#import <Foundation/NSObject.h>

@protocol NSInputServiceProvider

// TODO

@end

@protocol NSInputServerMouseTracker

// TODO

@end

@class NSString;

@interface NSInputServer : NSObject
- (nullable instancetype) initWithDelegate: (id) delegate name: (NSString *) name;
@end
