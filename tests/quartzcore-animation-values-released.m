// Copyright (C) 2026 Darling contributors
//
// An animation owns the values that it was given: it keeps them while it lives, also when another value takes their place, and
// lets go of them when it is deallocated. No window. Everything here holds on macOS 26.7.3 too.
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures, alive;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

// Stands for a value of any kind; a string, so that it can also be the type of a transition.
@interface Value : NSString
@end
@implementation Value
- (id) init {
    self = [super init];
    alive++;
    return self;
}
- (NSUInteger) length { return 1; }
- (unichar) characterAtIndex: (NSUInteger) index { return 'x'; }
- (id) copyWithZone: (NSZone *) zone { return [self retain]; }
- (void) dealloc {
    alive--;
    [super dealloc];
}
@end

// Sets each key to a value, then to another one, then releases the animation.
static void checkClass(Class class, NSString *keys, BOOL inArray) {
    CAAnimation *animation = [[class alloc] init];
    int count = 0;
    for (int round = 0; round < 2; round++) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        count = 0;
        for (NSString *key in [keys componentsSeparatedByString: @" "]) {
            Value *value = [[Value new] autorelease];
            [animation setValue: inArray ? (id) [NSArray arrayWithObject: value] : value forKey: key];
            count++;
        }
        [pool release];
        CHECK(alive == count, "%s: %d of %d values alive%s", class_getName(class), alive, count, round ? " after the first were replaced" : "");
    }
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [animation release];
    [pool release];
    CHECK(alive == 0, "%s: %d values alive after its release", class_getName(class), alive);
    alive = 0;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    checkClass([CABasicAnimation class], @"fromValue toValue byValue", NO);
    checkClass([CASpringAnimation class], @"fromValue toValue byValue", NO);
    checkClass([CAKeyframeAnimation class], @"values", YES);
    checkClass([CAAnimationGroup class], @"animations", YES);
    checkClass([CATransition class], @"type subtype", NO);
    printf(failures ? "RESULT %d failure(s)\n" : "PASS: quartzcore-animation-values-released\n", failures);
    [pool release];
    return failures != 0;
}
