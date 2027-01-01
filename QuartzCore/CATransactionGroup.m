#import "CATransactionGroup.h"
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNumber.h>
#import <QuartzCore/CATransaction.h>

@implementation CATransactionGroup

- (void) dealloc {
    [_values release];
    [super dealloc];
}

- init {
    return [self initImplicit: NO];
}

- initImplicit: (BOOL) implicit {
    _implicit = implicit;
    _values = [[NSMutableDictionary alloc] init];
    [_values setObject: [NSNumber numberWithFloat: 0.25]
                forKey: kCATransactionAnimationDuration];
    [_values setObject: [NSNumber numberWithBool: NO]
                forKey: kCATransactionDisableActions];
    // kCATransactionAnimationTimingFunction default is nil
    // kCATransactionCompletionBlock default is nil
    return self;
}

- initInside: (CATransactionGroup *) outer {
    if (outer == nil)
        return [self initImplicit: NO];
    _values = [outer->_values mutableCopy];
    _inheritsCompletionBlock = YES;
    return self;
}

- (BOOL) isImplicit {
    return _implicit;
}

- (BOOL) commitWhenUnnested {
    return _commitWhenUnnested;
}

- (void) setCommitWhenUnnested: (BOOL) value {
    _commitWhenUnnested = value;
}

- valueForKey: (NSString *) key {
    return [_values objectForKey: key];
}

- (void) setValue: value forKey: (NSString *) key {
    if ([key isEqualToString: kCATransactionCompletionBlock])
        _inheritsCompletionBlock = NO;
    if (value == nil)
        [_values removeObjectForKey: key];
    else
        [_values setObject: value forKey: key];
}

- ownCompletionBlock {
    return _inheritsCompletionBlock
            ? nil
            : [_values objectForKey: kCATransactionCompletionBlock];
}

@end
