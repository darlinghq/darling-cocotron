// Copyright (C) 2026 Darling contributors
//
// -[CAAnimation preferredFrameRateRange] (macOS 12): starts at CAFrameRateRangeDefault, keeps a valid range, also
// for the animation that a layer holds, and is reachable with key-value coding.
//
// quirk_invalid_range_raises: a range that is not in order raises and leaves the value alone (macOS 26.7.3).
//
// No ARC, no window. Prints PASS/FAIL lines.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

@interface CAAnimation (FrameRateRangeTestDeclaration)
- (CAFrameRateRange) preferredFrameRateRange;
- (void) setPreferredFrameRateRange: (CAFrameRateRange) range;
@end

static unsigned failures;

static void expectResult(BOOL pass, const char *name) {
    printf("%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        ++failures;
}

static BOOL has(CAAnimation *animation, float minimum, float maximum, float preferred) {
    CAFrameRateRange r = [animation preferredFrameRateRange];
    return r.minimum == minimum && r.maximum == maximum && r.preferred == preferred;
}

int main(void) {
    @autoreleasepool {
        CAAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
        if (![animation respondsToSelector: @selector(setPreferredFrameRateRange:)] ||
            ![animation respondsToSelector: @selector(preferredFrameRateRange)]) {
            printf("FAIL CAAnimation has no preferredFrameRateRange\n");
            return 1;
        }
        expectResult(has(animation, 0, 0, 0), "starts at CAFrameRateRangeDefault");
        expectResult(has([CAAnimationGroup animation], 0, 0, 0), "also for a group");

        [animation setPreferredFrameRateRange: CAFrameRateRangeMake(30, 120, 60)];
        expectResult(has(animation, 30, 120, 60), "keeps a range");
        CALayer *layer = [CALayer layer];
        [layer addAnimation: animation forKey: @"fade"];
        expectResult(has([layer animationForKey: @"fade"], 30, 120, 60), "the layer's animation has the range");

        NSValue *value = [animation valueForKey: @"preferredFrameRateRange"];
        CAFrameRateRange range = {0, 0, 0};
        if (strcmp([value objCType], @encode(CAFrameRateRange)) == 0)
            [value getValue: &range];
        expectResult(range.minimum == 30 && range.maximum == 120 && range.preferred == 60, "valueForKey: gives the range");

        const CAFrameRateRange valid[] = {{30, 120, 0}, {60, 60, 60}, {0.5, 1, 0.7}, {0, 0, 0}};
        for (unsigned i = 0; i < sizeof(valid) / sizeof(valid[0]); i++) {
            [animation setPreferredFrameRateRange: valid[i]];
            expectResult(has(animation, valid[i].minimum, valid[i].maximum, valid[i].preferred), "a valid range");
        }

        [animation setPreferredFrameRateRange: CAFrameRateRangeMake(10, 20, 15)];
        const CAFrameRateRange invalid[] = {{0, 120, 60}, {30, 0, 0}, {0, 0, 60}, {120, 30, 60},
                                            {30, 60, 120}, {60, 120, 30}, {-1, 60, 30}, {10, 60, -1}};
        for (unsigned i = 0; i < sizeof(invalid) / sizeof(invalid[0]); i++) {
            BOOL raised = NO;
            @try {
                [animation setPreferredFrameRateRange: invalid[i]];
            } @catch (NSException *exception) {
                raised = [[exception name] isEqualToString: NSInvalidArgumentException];
            }
            expectResult(raised && has(animation, 10, 20, 15), "quirk_invalid_range_raises");
        }
    }
    printf("RESULT failures=%u\n", failures);
    return failures ? 1 : 0;
}
