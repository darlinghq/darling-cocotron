// CFLAGS: -framework Foundation -framework AppKit
//
// The scrollers a scroll view makes have its scroller style and knob style,
// whether those are set before or after the scrollers are turned on.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

enum { STYLE, KNOB, VERTICAL, HORIZONTAL, STEPS };

static void test_order(const int order[STEPS], NSScrollerStyle style, NSScrollerKnobStyle knob) {
    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    for (int i = 0; i < STEPS; i++) {
        switch (order[i]) {
        case STYLE:
            [sv setScrollerStyle: style];
            break;
        case KNOB:
            [sv setScrollerKnobStyle: knob];
            break;
        case VERTICAL:
            [sv setHasVerticalScroller: YES];
            break;
        case HORIZONTAL:
            [sv setHasHorizontalScroller: YES];
            break;
        }
    }
    if ([sv scrollerStyle] != style || [sv scrollerKnobStyle] != knob) {
        fprintf(stderr, "FAIL order %d%d%d%d, scroll view: style %ld knob %ld, requested %ld %ld\n", order[0], order[1],
                order[2], order[3], (long) [sv scrollerStyle], (long) [sv scrollerKnobStyle], (long) style, (long) knob);
        failures++;
    }
    NSScroller *scrollers[] = { [sv verticalScroller], [sv horizontalScroller] };
    for (int i = 0; i < 2; i++) {
        if ([scrollers[i] scrollerStyle] != style || [scrollers[i] knobStyle] != knob) {
            fprintf(stderr, "FAIL order %d%d%d%d, %s scroller: style %ld knob %ld, requested %ld %ld\n", order[0],
                    order[1], order[2], order[3], i ? "horizontal" : "vertical",
                    (long) [scrollers[i] scrollerStyle], (long) [scrollers[i] knobStyle], (long) style, (long) knob);
            failures++;
        }
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        // every order of the four calls: each base-4 number with four different digits
        for (int n = 0; n < 256; n++) {
            int order[STEPS] = { n >> 6, (n >> 4) & 3, (n >> 2) & 3, n & 3 };
            if (((1 << order[0]) | (1 << order[1]) | (1 << order[2]) | (1 << order[3])) != 15)
                continue;
            test_order(order, NSScrollerStyleOverlay, NSScrollerKnobStyleLight);
            test_order(order, NSScrollerStyleLegacy, NSScrollerKnobStyleDark);
        }
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
