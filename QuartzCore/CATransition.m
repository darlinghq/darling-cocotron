#import <QuartzCore/CATransition.h>

@implementation CATransition

- (void) dealloc {
    if (NS_EXTRA_ALLOCATED(CATransition, self)) {
        [NS_EXTRA(CATransition, self)->_type release];
        [NS_EXTRA(CATransition, self)->_subtype release];
    }
    [super dealloc];
}

- (NSString *) type {
    return NS_EXTRA(CATransition, self)->_type;
}

- (void) setType: (NSString *) value {
    value = [value copy];
    [NS_EXTRA(CATransition, self)->_type release];
    NS_EXTRA(CATransition, self)->_type = value;
}

- (NSString *) subtype {
    return NS_EXTRA(CATransition, self)->_subtype;
}

- (void) setSubtype: (NSString *) value {
    value = [value copy];
    [NS_EXTRA(CATransition, self)->_subtype release];
    NS_EXTRA(CATransition, self)->_subtype = value;
}

- (float) startProgress {
    return NS_EXTRA(CATransition, self)->_startProgress;
}

- (void) setStartProgress: (float) value {
    NS_EXTRA(CATransition, self)->_startProgress = value;
}

- (float) endProgress {
    return NS_EXTRA(CATransition, self)->_endProgress;
}

- (void) setEndProgress: (float) value {
    NS_EXTRA(CATransition, self)->_endProgress = value;
}

- copyWithZone: (NSZone *) zone {
    CATransition *copy = [super copyWithZone: zone];

    [copy setType: [self type]];
    [copy setSubtype: [self subtype]];
    [copy setStartProgress: [self startProgress]];
    [copy setEndProgress: [self endProgress]];
    return copy;
}

@end
