#import <AppKit/NSViewBackingLayer.h>

@implementation NSViewBackingLayer

- (BOOL) _canCacheRendererShadow
{
    // AppKit redraws this layer by replacing its CGImage contents.
    return [self class] == [NSViewBackingLayer class];
}

// On macOS, -[CALayer context] returns a CAContext, not Darling's internal
// CALayerContext; return nil so callers receive a valid id instead of hitting
// the void forwarding stub.
- (id) context
{
    return nil;
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)aSelector
{
    NSMethodSignature *signature = [super methodSignatureForSelector: aSelector];
    return signature != nil ? signature : [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void)forwardInvocation:(NSInvocation *)anInvocation
{
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
