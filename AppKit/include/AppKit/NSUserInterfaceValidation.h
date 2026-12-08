#import <Foundation/NSObject.h>

NS_ASSUME_NONNULL_BEGIN

@protocol NSValidatedUserInterfaceItem
- (NSInteger) tag;
- (nullable SEL) action;
@end

@protocol NSUserInterfaceValidations

- (BOOL) validateUserInterfaceItem: (id<NSValidatedUserInterfaceItem>) item;

@end

NS_ASSUME_NONNULL_END
