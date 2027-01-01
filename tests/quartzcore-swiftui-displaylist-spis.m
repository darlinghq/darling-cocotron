// CALayer private SwiftUI display-list SPIs: disableUpdateMask, allowsHitTesting,
// shadowPathIsBounds, and hasBeenCommitted (defaults, KVC, normalization, initWithLayer:,
// and NSSecureCoding round-trip).
// Build: clang -fno-objc-arc -framework QuartzCore -framework Foundation quartzcore-swiftui-displaylist-spis.m
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

@interface CALayer (SwiftUIDisplayListSPI)
@property uint32_t disableUpdateMask;
@property BOOL allowsHitTesting;
@property BOOL shadowPathIsBounds;
@property(readonly) BOOL hasBeenCommitted;
@end

@interface TestDisplayListSubLayer : CALayer
@end

@implementation TestDisplayListSubLayer
@end

@interface DummyLayerContext : NSObject
- (void) deleteTextureId: (id) textureId;
@end

@implementation DummyLayerContext
- (void) deleteTextureId: (id) textureId { (void) textureId; }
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
    TestDisplayListSubLayer *sublayer = [TestDisplayListSubLayer layer];

    CHECK([layer respondsToSelector: @selector(disableUpdateMask)]);
    CHECK([layer respondsToSelector: @selector(setDisableUpdateMask:)]);
    CHECK([layer respondsToSelector: @selector(allowsHitTesting)]);
    CHECK([layer respondsToSelector: @selector(setAllowsHitTesting:)]);
    CHECK([layer respondsToSelector: @selector(shadowPathIsBounds)]);
    CHECK([layer respondsToSelector: @selector(setShadowPathIsBounds:)]);
    CHECK([layer respondsToSelector: @selector(hasBeenCommitted)]);
    CHECK(![layer respondsToSelector: @selector(setHasBeenCommitted:)]);

    CHECK([sublayer respondsToSelector: @selector(disableUpdateMask)]);
    CHECK([sublayer respondsToSelector: @selector(setDisableUpdateMask:)]);
    CHECK([sublayer respondsToSelector: @selector(allowsHitTesting)]);
    CHECK([sublayer respondsToSelector: @selector(setAllowsHitTesting:)]);
    CHECK([sublayer respondsToSelector: @selector(shadowPathIsBounds)]);
    CHECK([sublayer respondsToSelector: @selector(setShadowPathIsBounds:)]);
    CHECK([sublayer respondsToSelector: @selector(hasBeenCommitted)]);
    CHECK(![sublayer respondsToSelector: @selector(setHasBeenCommitted:)]);

    CHECK([[CALayer defaultValueForKey: @"allowsHitTesting"] isEqual: @YES]);
    CHECK([[TestDisplayListSubLayer defaultValueForKey: @"allowsHitTesting"] isEqual: @YES]);
    CHECK([[CALayer defaultValueForKey: @"shadowPathIsBounds"] isEqual: @NO]);
    CHECK([[TestDisplayListSubLayer defaultValueForKey: @"shadowPathIsBounds"] isEqual: @NO]);

    CHECK([layer disableUpdateMask] == 0);
    CHECK([layer allowsHitTesting] == YES);
    CHECK([layer shadowPathIsBounds] == NO);
    CHECK([layer hasBeenCommitted] == NO);

    CHECK([sublayer disableUpdateMask] == 0);
    CHECK([sublayer allowsHitTesting] == YES);
    CHECK([sublayer shadowPathIsBounds] == NO);
    CHECK([sublayer hasBeenCommitted] == NO);

    [layer setDisableUpdateMask: 0x12u];
    CHECK([layer disableUpdateMask] == 0x12u);
    CHECK([[layer valueForKey: @"disableUpdateMask"] isEqual: @(0x12u)]);
    [layer setDisableUpdateMask: 0x80000012u];
    CHECK([layer disableUpdateMask] == 0x80000012u);

    [layer setAllowsHitTesting: NO];
    CHECK([layer allowsHitTesting] == NO);
    CHECK([[layer valueForKey: @"allowsHitTesting"] isEqual: @NO]);
    [layer setAllowsHitTesting: (BOOL)2];
    CHECK([layer allowsHitTesting] == YES);

    [layer setShadowPathIsBounds: (BOOL)2];
    CHECK([layer shadowPathIsBounds] == YES);
    CHECK([[layer valueForKey: @"shadowPathIsBounds"] isEqual: @YES]);
    [layer setShadowPathIsBounds: NO];
    CHECK([layer shadowPathIsBounds] == NO);

    [layer setValue: @(0x80000012u) forKey: @"disableUpdateMask"];
    CHECK([layer disableUpdateMask] == 0x80000012u);
    CHECK([[layer valueForKey: @"disableUpdateMask"] isEqual: @(0x80000012u)]);
    [layer setValue: @NO forKey: @"allowsHitTesting"];
    [layer setValue: @YES forKey: @"shadowPathIsBounds"];
    CHECK([layer allowsHitTesting] == NO);
    CHECK([layer shadowPathIsBounds] == YES);

    [sublayer setDisableUpdateMask: 0x12u];
    [sublayer setAllowsHitTesting: NO];
    [sublayer setShadowPathIsBounds: YES];
    CALayer *initCopy = [[[CALayer alloc] initWithLayer: sublayer] autorelease];
    CHECK([initCopy disableUpdateMask] == 0);
    CHECK([initCopy allowsHitTesting] == YES);
    CHECK([initCopy shadowPathIsBounds] == NO);
    CHECK([initCopy hasBeenCommitted] == NO);

    NSError *error = nil;
    NSData *dataNonDef = [NSKeyedArchiver archivedDataWithRootObject: layer
                                              requiringSecureCoding: YES
                                                              error: &error];
    CHECK(dataNonDef != nil && error == nil);
    CALayer *decNonDef = dataNonDef != nil
            ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataNonDef error: &error]
            : nil;
    CHECK(decNonDef != nil && error == nil &&
          [decNonDef disableUpdateMask] == 0x80000012u &&
          [decNonDef allowsHitTesting] == NO &&
          [decNonDef shadowPathIsBounds] == YES);

    CALayer *fresh = [CALayer layer];
    NSData *dataDef = [NSKeyedArchiver archivedDataWithRootObject: fresh
                                           requiringSecureCoding: YES
                                                           error: &error];
    CHECK(dataDef != nil && error == nil);
    CALayer *decDef = dataDef != nil
            ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataDef error: &error]
            : nil;
    CHECK(decDef != nil && error == nil &&
          [decDef disableUpdateMask] == 0 &&
          [decDef allowsHitTesting] == YES &&
          [decDef shadowPathIsBounds] == NO &&
          [decDef hasBeenCommitted] == NO);

    CALayer *committed = [CALayer layer];
    if ([committed respondsToSelector: NSSelectorFromString(@"_setContext:")] &&
        NSClassFromString(@"CALayerContext") != Nil) {
        CALayer *child = [CALayer layer];
        CALayer *mask = [CALayer layer];
        [committed addSublayer: child];
        [committed setMask: mask];
        CHECK([committed hasBeenCommitted] == NO);
        CHECK([[committed valueForKey: @"hasBeenCommitted"] isEqual: @NO]);
        DummyLayerContext *dummyCtx = [[DummyLayerContext new] autorelease];
        [committed performSelector: NSSelectorFromString(@"_setContext:") withObject: dummyCtx];
        CHECK([committed hasBeenCommitted] == YES);
        CHECK([child hasBeenCommitted] == YES);
        CHECK([mask hasBeenCommitted] == YES);
        CHECK([[committed valueForKey: @"hasBeenCommitted"] isEqual: @YES]);
        [committed performSelector: NSSelectorFromString(@"_setContext:") withObject: nil];
        [child removeFromSuperlayer];
        CHECK([committed hasBeenCommitted] == YES);
        CHECK([child hasBeenCommitted] == YES);
        CHECK([mask hasBeenCommitted] == YES);
        CALayer *copyFromCommitted = [[[CALayer alloc] initWithLayer: committed] autorelease];
        CHECK([copyFromCommitted hasBeenCommitted] == NO);
        NSData *dataCommitted = [NSKeyedArchiver archivedDataWithRootObject: committed
                                                      requiringSecureCoding: YES
                                                                      error: &error];
        CHECK(dataCommitted != nil && error == nil);
        CALayer *decCommitted = dataCommitted != nil
                ? [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class] fromData: dataCommitted error: &error]
                : nil;
        CHECK(decCommitted != nil && error == nil && [decCommitted hasBeenCommitted] == NO);
    }

    [pool release];
    if (failures != 0) {
        fprintf(stderr, "FAILED %d checks\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
