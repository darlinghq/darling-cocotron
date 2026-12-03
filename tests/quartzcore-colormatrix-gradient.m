// Copyright (C) 2026 Darling Developers
//
// NSValue (CAColorMatrixAdditions) and CAGradientLayer colorSpace / interpolations SPIs.
// Build: clang -framework QuartzCore -framework Foundation -framework CoreGraphics quartzcore-colormatrix-gradient.m (no ARC)

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

struct CAColorMatrix {
    float m11, m12, m13, m14, m15;
    float m21, m22, m23, m24, m25;
    float m31, m32, m33, m34, m35;
    float m41, m42, m43, m44, m45;
};
typedef struct CAColorMatrix CAColorMatrix;

@interface NSValue (CAColorMatrixAdditions)
+ (NSValue *) valueWithCAColorMatrix: (CAColorMatrix) m;
- (CAColorMatrix) CAColorMatrixValue;
@end

@interface CAGradientLayer (GradientColorSpaceAndInterpolationsSPI)
@property CGColorSpaceRef colorSpace;
@property(copy) NSArray *interpolations;
@end

@interface CAFilter : NSObject
+ (instancetype) filterWithType: (NSString *) type;
@end

extern NSString *const kCAFilterColorMatrix;
extern NSString *const kCAFilterInputColorMatrix;

@interface NullTypeValue : NSValue
@end

@implementation NullTypeValue
- (const char *) objCType {
    return NULL;
}
- (void) getValue: (void *) value {
    (void) value;
}
@end

static int g_failures;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond);            \
            g_failures++;                                                      \
        }                                                                      \
    } while (0)

static BOOL matrixEqual(CAColorMatrix a, CAColorMatrix b) {
    return memcmp(&a, &b, sizeof(CAColorMatrix)) == 0;
}

static void testColorMatrixValue(void) {
    CAColorMatrix expected = {
        0.1f, 0.2f, 0.3f, 0.4f, 0.5f,
        1.1f, 1.2f, 1.3f, 1.4f, 1.5f,
        2.1f, 2.2f, 2.3f, 2.4f, 2.5f,
        3.1f, 3.2f, 3.3f, 3.4f, 3.5f,
    };

    NSValue *value = [NSValue valueWithCAColorMatrix: expected];
    CHECK(value != nil);
    CHECK(strcmp([value objCType], @encode(CAColorMatrix)) == 0);
    CHECK(matrixEqual([value CAColorMatrixValue], expected));

    NSValue *same = [NSValue valueWithCAColorMatrix: expected];
    CAColorMatrix different = expected;
    different.m45 = 9.9f;
    NSValue *other = [NSValue valueWithCAColorMatrix: different];
    CHECK([value isEqual: same]);
    CHECK(![value isEqual: other]);

    CAFilter *filter = [CAFilter filterWithType: kCAFilterColorMatrix];
    [filter setValue: value forKey: kCAFilterInputColorMatrix];
    NSValue *stored = [filter valueForKey: kCAFilterInputColorMatrix];
    CHECK([stored isEqual: value] && matrixEqual([stored CAColorMatrixValue], expected));
}

// QUIRK test: non-matrix NSValue / NSNumber / NULL-objCType inputs read back
// as the identity color matrix without raising (see QUIRK in CATransform3D.m).
static void testQuirkNonMatrixValueReturnsIdentity(void) {
    CAColorMatrix identity = {
        1, 0, 0, 0, 0,
        0, 1, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
    };

    NSValue *point = [NSValue valueWithPoint: NSMakePoint(4, 5)];
    CHECK(matrixEqual([point CAColorMatrixValue], identity));

    NSValue *transform = [NSValue valueWithCATransform3D: CATransform3DMakeTranslation(1, 2, 3)];
    CHECK(matrixEqual([transform CAColorMatrixValue], identity));

    NSValue *number = (NSValue *) [NSNumber numberWithInt: 42];
    CHECK(matrixEqual([number CAColorMatrixValue], identity));

    NSValue *boolean = (NSValue *) @YES;
    CHECK(matrixEqual([boolean CAColorMatrixValue], identity));

    NullTypeValue *nullType = [[[NullTypeValue alloc] init] autorelease];
    CHECK(matrixEqual([nullType CAColorMatrixValue], identity));
}

static void testGradientLayerProperties(void) {
    CAGradientLayer *layer = [CAGradientLayer layer];
    CHECK([layer colorSpace] == NULL);
    CHECK([layer interpolations] == nil);

    // colorSpace: retain, same-space replace, replace, nil, survive caller release, and release on dealloc.
    // Inner autorelease pools drain atomic getter autoreleases before reading CFGetRetainCount.
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CFIndex baseCount = CFGetRetainCount(rgb);
    [layer setColorSpace: rgb];
    @autoreleasepool {
        CHECK([layer colorSpace] == rgb);
    }
    CHECK(CFGetRetainCount(rgb) == baseCount + 1);

    [layer setColorSpace: rgb];
    @autoreleasepool {
        CHECK([layer colorSpace] == rgb);
    }
    CHECK(CFGetRetainCount(rgb) == baseCount + 1);

    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CFIndex grayBaseCount = CFGetRetainCount(gray);
    [layer setColorSpace: gray];
    @autoreleasepool {
        CHECK([layer colorSpace] == gray);
    }
    CHECK(CFGetRetainCount(rgb) == baseCount);
    CHECK(CFGetRetainCount(gray) == grayBaseCount + 1);

    CGColorSpaceRelease(rgb);

    [layer setColorSpace: NULL];
    @autoreleasepool {
        CHECK([layer colorSpace] == NULL);
    }
    CHECK(CFGetRetainCount(gray) == grayBaseCount);

    // Layer holds its own retain across caller release and frees it in dealloc.
    CGColorSpaceRef p3 = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    if (p3 == NULL)
        p3 = CGColorSpaceCreateDeviceRGB();
    @autoreleasepool {
        CAGradientLayer *ephemeral = [[CAGradientLayer alloc] init];
        [ephemeral setColorSpace: p3];
        CFIndex heldCount = CFGetRetainCount(p3);
        @autoreleasepool {
            CHECK([ephemeral colorSpace] == p3);
        }
        CHECK(heldCount >= 2);
        [ephemeral release];
        CHECK(CFGetRetainCount(p3) == heldCount - 1);
    }
    CGColorSpaceRelease(p3);

    // interpolations: copy semantics, atomic getter survival across setter nil, replace, nil.
    NSMutableArray *mutableInterpolations = [NSMutableArray arrayWithObjects: @"linear", @"easeIn", nil];
    [layer setInterpolations: mutableInterpolations];
    [mutableInterpolations addObject: @"mutated"];
    NSArray *fetched = [layer interpolations];
    CHECK([fetched isEqualToArray: (@[ @"linear", @"easeIn" ])]);

    [layer setInterpolations: nil];
    CHECK([layer interpolations] == nil);
    CHECK([fetched count] == 2 && [[fetched objectAtIndex: 0] isEqualToString: @"linear"]);

    NSArray *replacement = @[ @"easeOut" ];
    [layer setInterpolations: replacement];
    CHECK([[layer interpolations] isEqualToArray: replacement]);

    // KVC round-trip for colorSpace and interpolations, plus needsDisplay invalidation.
    [layer displayIfNeeded];
    CHECK(![layer needsDisplay]);
    [layer setValue: (id) gray forKey: @"colorSpace"];
    @autoreleasepool {
        CHECK((CGColorSpaceRef) [layer valueForKey: @"colorSpace"] == gray);
        CHECK([layer colorSpace] == gray);
    }
    CHECK([layer needsDisplay]);

    [layer displayIfNeeded];
    CHECK(![layer needsDisplay]);
    [layer setValue: @[ @"cubic" ] forKey: @"interpolations"];
    CHECK([[layer valueForKey: @"interpolations"] isEqualToArray: (@[ @"cubic" ])]);
    CHECK([layer needsDisplay]);

    [layer setValue: nil forKey: @"colorSpace"];
    @autoreleasepool {
        CHECK([layer valueForKey: @"colorSpace"] == nil);
        CHECK([layer colorSpace] == NULL);
    }

    // initWithLayer: copies both colorSpace and interpolations independently.
    [layer setColorSpace: gray];
    [layer setInterpolations: @[ @"smooth", @"step" ]];
    CAGradientLayer *copied = [[[CAGradientLayer alloc] initWithLayer: layer] autorelease];
    @autoreleasepool {
        CHECK([copied colorSpace] == gray);
    }
    CHECK(CFGetRetainCount(gray) == grayBaseCount + 2);
    CHECK([[copied interpolations] isEqualToArray: (@[ @"smooth", @"step" ])]);

    [layer setColorSpace: NULL];
    [layer setInterpolations: nil];
    @autoreleasepool {
        CHECK([copied colorSpace] == gray);
    }
    CHECK([[copied interpolations] isEqualToArray: (@[ @"smooth", @"step" ])]);

    // initWithLayer: with a plain CALayer keeps defaults.
    CAGradientLayer *fromPlain = [[[CAGradientLayer alloc] initWithLayer: [CALayer layer]] autorelease];
    @autoreleasepool {
        CHECK([fromPlain colorSpace] == NULL);
    }
    CHECK([fromPlain interpolations] == nil);

    CGColorSpaceRelease(gray);
}

int main(void) {
    @autoreleasepool {
        testColorMatrixValue();
        testQuirkNonMatrixValueReturnsIdentity();
        testGradientLayerProperties();
    }
    if (g_failures == 0)
        printf("PASS quartzcore-colormatrix-gradient\n");
    return g_failures != 0;
}
