// NSSegmentedControl has the public property segmentDistribution (macOS 10.13): it reads back the value set, starts
// at NSSegmentDistributionFill (the public header comment says "Defaults to NSSegmentDistributionFill on 10.13"; a
// new control answers 1 on macOS 26.7.3 and 10.14.4 as well), a control with segments accepts every
// NSSegmentDistribution value, and the value survives changing the segment count.
// The property is reached through the runtime (selectors checked, objc_msgSend) so that this file also builds and
// reports FAIL, not a compile error, against an AppKit without it.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

typedef NSInteger (*GetFn)(id, SEL);
typedef void (*SetFn)(id, SEL, NSInteger);

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        SEL getter = sel_registerName("segmentDistribution"), setter = sel_registerName("setSegmentDistribution:");

        CHECK([control respondsToSelector: getter]);
        CHECK([control respondsToSelector: setter]);
        if (![control respondsToSelector: getter] || ![control respondsToSelector: setter]) {
            fprintf(stderr, "FAIL: segmentDistribution is missing\n");
            return 1;
        }
        CHECK(((GetFn) objc_msgSend)(control, getter) == NSSegmentDistributionFill);
        for (NSInteger value = 3; value >= 0; value--) {
            ((SetFn) objc_msgSend)(control, setter, value);
            CHECK(((GetFn) objc_msgSend)(control, getter) == value);
        }
        [control setSegmentCount: 3];
        ((SetFn) objc_msgSend)(control, setter, NSSegmentDistributionFillEqually);
        [control setSegmentCount: 5];
        CHECK(((GetFn) objc_msgSend)(control, getter) == NSSegmentDistributionFillEqually);
        // key-value coding reaches the same property
        [control setValue: [NSNumber numberWithInteger: NSSegmentDistributionFill] forKey: @"segmentDistribution"];
        CHECK([[control valueForKey: @"segmentDistribution"] integerValue] == NSSegmentDistributionFill);
        // the distribution and the border shape are stored separately
        ((SetFn) objc_msgSend)(control, setter, NSSegmentDistributionFillEqually);
        [control setBorderShape: NSControlBorderShapeCapsule];
        CHECK(((GetFn) objc_msgSend)(control, getter) == NSSegmentDistributionFillEqually);
        CHECK([control borderShape] == NSControlBorderShapeCapsule);
        ((SetFn) objc_msgSend)(control, setter, NSSegmentDistributionFit);
        CHECK([control borderShape] == NSControlBorderShapeCapsule);
        // another control keeps its own value
        NSSegmentedControl *other = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
        CHECK(((GetFn) objc_msgSend)(other, getter) == NSSegmentDistributionFill);
        [other setSegmentCount: 2];
        CHECK(((GetFn) objc_msgSend)(other, getter) == NSSegmentDistributionFill);
    }
    if (failures == 0) {
        printf("PASS\n");
        return 0;
    }
    return 1;
}
