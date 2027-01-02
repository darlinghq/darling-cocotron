// What CoreAutoLayout needs beyond GNUstep's Foundation.
#include <stdint.h>
#include <math.h>
#define NS_TYPED_EXTENSIBLE_ENUM
#define NS_SWIFT_NAME(name)
#import <Foundation/Foundation.h>
#ifndef API_AVAILABLE
#define API_AVAILABLE(...)
#endif

@protocol NSAnimatablePropertyContainer
@end
#ifdef __cplusplus
extern "C" {
#endif
typedef uintptr_t objc_AssociationPolicy;
enum { OBJC_ASSOCIATION_RETAIN_NONATOMIC = 1 };
id objc_getAssociatedObject(id object, const void *key);
void objc_setAssociatedObject(id object, const void *key, id value, objc_AssociationPolicy policy);
#ifdef __cplusplus
}
#endif
