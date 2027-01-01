// CALayer private SPI punchoutShadow (defaults, KVC, normalization, initWithLayer:,
// subclass inheritance, and NSSecureCoding round-trip).
// Build: clang -fno-objc-arc -framework QuartzCore -framework Foundation quartzcore-punchout-shadow.m
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

@interface CALayer (PunchoutShadowSPI)
@property BOOL punchoutShadow;
@end

@interface TestPunchoutShadowSubLayer : CALayer
@end

@implementation TestPunchoutShadowSubLayer
@end

static int failures;
#define CHECK(c) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); \
        failures++; \
    } \
} while (0)

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    CALayer *layer = [CALayer layer];
    CAShapeLayer *shape = [CAShapeLayer layer];
    TestPunchoutShadowSubLayer *sublayer = [TestPunchoutShadowSubLayer layer];

    CHECK([layer respondsToSelector: @selector(punchoutShadow)]);
    CHECK([layer respondsToSelector: @selector(setPunchoutShadow:)]);
    CHECK([shape respondsToSelector: @selector(punchoutShadow)]);
    CHECK([shape respondsToSelector: @selector(setPunchoutShadow:)]);
    CHECK([sublayer respondsToSelector: @selector(punchoutShadow)]);
    CHECK([sublayer respondsToSelector: @selector(setPunchoutShadow:)]);

    CHECK([[CALayer defaultValueForKey: @"punchoutShadow"] isEqual: @NO]);
    CHECK([[CAShapeLayer defaultValueForKey: @"punchoutShadow"] isEqual: @NO]);
    CHECK([[TestPunchoutShadowSubLayer defaultValueForKey: @"punchoutShadow"] isEqual: @NO]);

    CHECK([layer punchoutShadow] == NO);
    CHECK([shape punchoutShadow] == NO);
    CHECK([sublayer punchoutShadow] == NO);

    [layer setPunchoutShadow: YES];
    CHECK([layer punchoutShadow] == YES);
    CHECK([[layer valueForKey: @"punchoutShadow"] isEqual: @YES]);

    [layer setPunchoutShadow: (BOOL)2];
    CHECK([layer punchoutShadow] == 1);
    CHECK([[layer valueForKey: @"punchoutShadow"] isEqual: @YES]);

    [layer setPunchoutShadow: NO];
    CHECK([layer punchoutShadow] == NO);
    CHECK([[layer valueForKey: @"punchoutShadow"] isEqual: @NO]);

    [layer setValue: @YES forKey: @"punchoutShadow"];
    CHECK([layer punchoutShadow] == YES);
    [shape setValue: @YES forKey: @"punchoutShadow"];
    CHECK([shape punchoutShadow] == YES);
    [sublayer setValue: @YES forKey: @"punchoutShadow"];
    CHECK([sublayer punchoutShadow] == YES);

    [shape setValue: @NO forKey: @"punchoutShadow"];
    CHECK([shape punchoutShadow] == NO);

    CALayer *initCopy = [[[CALayer alloc] initWithLayer: layer] autorelease];
    CHECK([initCopy punchoutShadow] == NO);

    NSError *error = nil;
    NSData *dataYes = [NSKeyedArchiver archivedDataWithRootObject: layer
                                            requiringSecureCoding: YES
                                                            error: &error];
    CHECK(dataYes != nil && error == nil);
    CALayer *decYes = dataYes != nil
            ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataYes error: &error]
            : nil;
    CHECK(decYes != nil && error == nil && [decYes punchoutShadow] == YES);

    CALayer *fresh = [CALayer layer];
    NSData *dataNo = [NSKeyedArchiver archivedDataWithRootObject: fresh
                                           requiringSecureCoding: YES
                                                           error: &error];
    CHECK(dataNo != nil && error == nil);
    CALayer *decNo = dataNo != nil
            ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataNo error: &error]
            : nil;
    CHECK(decNo != nil && error == nil && [decNo punchoutShadow] == NO);

    [pool release];
    if (failures != 0) {
        fprintf(stderr, "FAILED %d checks\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
