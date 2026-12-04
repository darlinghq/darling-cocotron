#import <AppKit/NSGridView.h>

const CGFloat NSGridViewSizeForContent = 0;

@implementation NSGridView

- (instancetype) initWithCoder: (NSCoder *) coder {
    return [super initWithCoder: coder];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSGridCell

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSGridColumn

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end

@implementation NSGridRow

- (instancetype) initWithCoder: (NSCoder *) coder {
    (void) coder;
    return [super init];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    (void) coder;
}

- (NSMethodSignature *) methodSignatureForSelector: (SEL) aSelector {
    return [NSMethodSignature signatureWithObjCTypes: "v@:"];
}

- (void) forwardInvocation: (NSInvocation *) anInvocation {
    NSLog(@"Stub called: %@ in %@", NSStringFromSelector([anInvocation selector]), [self class]);
}

@end
