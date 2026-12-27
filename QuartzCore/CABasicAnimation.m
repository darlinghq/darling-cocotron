#import <QuartzCore/CAAnimation.h>

@implementation CABasicAnimation

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(CABasicAnimation, self)) {
        [NS_EXTRA(CABasicAnimation, self)->_fromValue release];
        [NS_EXTRA(CABasicAnimation, self)->_toValue release];
        [NS_EXTRA(CABasicAnimation, self)->_byValue release];
    }
    [super dealloc];
}

- fromValue {
    return NS_EXTRA(CABasicAnimation, self)->_fromValue;
}

- (void) setFromValue: value {
    value = [value retain];
    [NS_EXTRA(CABasicAnimation, self)->_fromValue release];
    NS_EXTRA(CABasicAnimation, self)->_fromValue = value;
}

- toValue {
    return NS_EXTRA(CABasicAnimation, self)->_toValue;
}

- (void) setToValue: value {
    value = [value retain];
    [NS_EXTRA(CABasicAnimation, self)->_toValue release];
    NS_EXTRA(CABasicAnimation, self)->_toValue = value;
}

- byValue {
    return NS_EXTRA(CABasicAnimation, self)->_byValue;
}

- (void) setByValue: value {
    value = [value retain];
    [NS_EXTRA(CABasicAnimation, self)->_byValue release];
    NS_EXTRA(CABasicAnimation, self)->_byValue = value;
}

- copyWithZone: (NSZone *) zone {
    CABasicAnimation *copy = [super copyWithZone: zone];

    [copy setFromValue: [self fromValue]];
    [copy setToValue: [self toValue]];
    [copy setByValue: [self byValue]];
    return copy;
}

@end
