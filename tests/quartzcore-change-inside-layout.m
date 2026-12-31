// A change of the sublayers or the bounds asks for a layout, but not inside the layer's own layout, where only
// -setNeedsLayout does. The same results on macOS 26.7.3.
// Copyright (C) 2026 Lubos Dolezel
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures, passes, change;

static void check(BOOL good, const char *what) {
    if (!good) {
        failures++;
        printf("FAIL: %s\n", what);
    }
}

static void apply(CALayer *layer) {
    CALayer *first = [[layer sublayers] objectAtIndex: 0];
    switch (change) {
    case 1:
        [layer insertSublayer: first atIndex: 2];
        break;
    case 2:
        [layer insertSublayer: first above: [[layer sublayers] lastObject]];
        break;
    case 3:
        [layer addSublayer: [CALayer layer]];
        break;
    case 4:
        [first removeFromSuperlayer];
        break;
    case 5:
        [layer setBounds: CGRectMake(0, 0, [layer bounds].size.width + 1, 9)];
        break;
    }
}

@interface CountingLayer : CALayer
@end
@implementation CountingLayer
- (void) layoutSublayers {
    passes++;
    apply(self);
}
@end

int main(void) {
    @autoreleasepool {
        static const char *names[] = {"none", "insertSublayer:atIndex:", "insertSublayer:above:", "addSublayer:",
                                      "removeFromSuperlayer", "setBounds:"};
        for (int i = 1; i <= 5; i++) {
            CountingLayer *layer = [CountingLayer layer];
            [layer setFrame: CGRectMake(0, 0, 9, 9)];
            for (int n = 0; n < 4; n++)
                [layer addSublayer: [CALayer layer]];
            change = 0;
            [layer layoutIfNeeded];
            check(![layer needsLayout], "the layer is laid out");

            passes = 0;
            change = i;
            apply(layer);
            check([layer needsLayout], names[i]);
            [layer layoutIfNeeded];
            check(![layer needsLayout], names[i]);
            [layer layoutIfNeeded];
            check(passes == 1, names[i]);

            // Outside its layout the layer asks again.
            change = 0;
            [layer layoutIfNeeded];
            [layer addSublayer: [CALayer layer]];
            check([layer needsLayout], "after the layout");
        }
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
