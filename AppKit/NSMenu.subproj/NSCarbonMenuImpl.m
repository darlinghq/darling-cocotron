#import <Foundation/NSObject.h>

// DUMMY

// The Carbon event types that appear in the method below (opaque, as in Carbon's Events.h).
typedef struct OpaqueEventRef *NSCarbonMenuEventRef;
typedef struct OpaqueEventHandlerCallRef *NSCarbonMenuEventHandlerCallRef;

@interface NSCarbonMenuImpl : NSObject
@end

@implementation NSCarbonMenuImpl

// QUIRK: AppKit's private Carbon menu implementation class answers -_carbonTargetItemEvent:handlerCallRef:.
// Not documented. Evidence (tier 5, inference): an application that replaces this method's implementation
// at start-up looks the method up on this class and aborts when the lookup finds nothing, while it runs
// on macOS, where the lookup finds it (the lookup was observed at run time on Darling with an
// interposed class_getInstanceMethod). Menus here are not backed by Carbon, so no event is ever handled:
// the method returns eventNotHandledErr (-9874), the documented Carbon result for "not handled".
// Needs maintainer approval (private method). Test: appkit-carbon-menu-impl-target-item-event
- (int) _carbonTargetItemEvent: (NSCarbonMenuEventRef) event handlerCallRef: (NSCarbonMenuEventHandlerCallRef) handlerCallRef {
    return -9874;
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@",
          NSStringFromSelector([anInvocation selector]), [self class]);
}
@end
