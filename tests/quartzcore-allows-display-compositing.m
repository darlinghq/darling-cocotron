// CALayer private allowsDisplayCompositing SPI: default YES, setter/getter, KVC,
// defaultValueForKey:, initWithLayer: default reset, and keyed archiving.
// Build: clang -fno-objc-arc -framework QuartzCore -framework Foundation quartzcore-allows-display-compositing.m
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>

@interface CALayer (AllowsDisplayCompositingSPI)
@property BOOL allowsDisplayCompositing;
@end

@interface TestRenderBoxSubLayer : CALayer
@end

@implementation TestRenderBoxSubLayer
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
    TestRenderBoxSubLayer *sublayer = [TestRenderBoxSubLayer layer];

    CHECK([layer respondsToSelector: @selector(allowsDisplayCompositing)]);
    CHECK([layer respondsToSelector: @selector(setAllowsDisplayCompositing:)]);
    CHECK([sublayer respondsToSelector: @selector(allowsDisplayCompositing)]);
    CHECK([sublayer respondsToSelector: @selector(setAllowsDisplayCompositing:)]);

    CHECK([[CALayer defaultValueForKey: @"allowsDisplayCompositing"] isEqual: @YES]);
    CHECK([[TestRenderBoxSubLayer defaultValueForKey: @"allowsDisplayCompositing"] isEqual: @YES]);

    CHECK([layer allowsDisplayCompositing] == YES);
    CHECK([sublayer allowsDisplayCompositing] == YES);

    [layer setAllowsDisplayCompositing: NO];
    CHECK([layer allowsDisplayCompositing] == NO);
    CHECK([[layer valueForKey: @"allowsDisplayCompositing"] isEqual: @NO]);

    [layer setAllowsDisplayCompositing: YES];
    CHECK([layer allowsDisplayCompositing] == YES);

    [layer setAllowsDisplayCompositing: (BOOL)2];
    CHECK([layer allowsDisplayCompositing] == YES);

    [layer setValue: @NO forKey: @"allowsDisplayCompositing"];
    CHECK([layer allowsDisplayCompositing] == NO);
    [layer setValue: @YES forKey: @"allowsDisplayCompositing"];
    CHECK([layer allowsDisplayCompositing] == YES);

    [sublayer setAllowsDisplayCompositing: NO];
    CHECK([sublayer allowsDisplayCompositing] == NO);
    CALayer *initCopy = [[[CALayer alloc] initWithLayer: sublayer] autorelease];
    CHECK([initCopy allowsDisplayCompositing] == YES);

    [layer setAllowsDisplayCompositing: NO];
    NSError *error = nil;
    NSData *dataNO = [NSKeyedArchiver archivedDataWithRootObject: layer
                                           requiringSecureCoding: YES
                                                           error: &error];
    CHECK(dataNO != nil && error == nil);
    CALayer *decodedNO = dataNO != nil
            ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataNO error: &error]
            : nil;
    CHECK(decodedNO != nil && error == nil && [decodedNO allowsDisplayCompositing] == NO);

    CALayer *fresh = [CALayer layer];
    NSData *dataYES = [NSKeyedArchiver archivedDataWithRootObject: fresh
                                            requiringSecureCoding: YES
                                                            error: &error];
    CHECK(dataYES != nil && error == nil);
    CALayer *decodedYES = dataYES != nil
            ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataYES error: &error]
            : nil;
    CHECK(decodedYES != nil && error == nil && [decodedYES allowsDisplayCompositing] == YES);

    [pool release];
    if (failures != 0) {
        fprintf(stderr, "FAILED %d checks\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
