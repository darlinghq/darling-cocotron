// SPDX-License-Identifier: MIT
// Copyright (C) 2026 The Anyon contributors
// CFLAGS: -framework AppKit
// Test indeterminate NSProgressIndicator animation timing:
// - default animationDelay matches the documented 5.0 / 60.0 s
//   (https://developer.apple.com/documentation/appkit/nsprogressindicator/animationdelay)
// - setAnimationDelay: while stopped updates the delay without starting animation
// - manual animate: steps advance independently of view width (including width 0),
//   visit all 8 spinner spokes in order, and wrap cleanly for both spinners and bars
// - live NSRunLoop timers advance at the same width-independent rate and honor
//   setAnimationDelay: both before and after startAnimation:
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(c) do { \
    if (!(c)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); \
        failures++; \
    } \
} while (0)

// the private interface of AppKit that the control asks for its look
@interface NSObject (GraphicsStyle)
- (NSInteger) spinningProgressPhaseForAnimation: (double) value;
- (double) progressAnimationAfter: (double) value width: (CGFloat) width spinning: (BOOL) spinning;
@end
@interface NSProgressIndicator (GraphicsStyle)
- (id) graphicsStyle;
@end

@interface TimingIndicator : NSProgressIndicator {
@public
    double barPhase;
    NSInteger spoke;
    int ticks;
}
@end

@implementation TimingIndicator
- (void) animate: (id) sender {
    ticks++;
    [super animate: sender];
}
- (id) graphicsStyle {
    return self;
}
- (NSInteger) spinningProgressPhaseForAnimation: (double) value {
    return [[super graphicsStyle] spinningProgressPhaseForAnimation: value];
}
- (double) progressAnimationAfter: (double) value width: (CGFloat) width spinning: (BOOL) spinning {
    return [[super graphicsStyle] progressAnimationAfter: value width: width spinning: spinning];
}
- (void) drawSpinningProgressIndicatorInRect: (NSRect) r phase: (NSInteger) p {
    spoke = p;
}
- (void) drawProgressIndicatorIndeterminate: (NSRect) r
                                   clipRect: (NSRect) c
                                    bezeled: (BOOL) b
                                  animation: (double) p
{
    barPhase = p;
}
@end

static TimingIndicator *makeIndicator(NSProgressIndicatorStyle style,
                                      NSControlSize size,
                                      CGFloat width,
                                      CGFloat height) {
    TimingIndicator *p = [[TimingIndicator alloc] initWithFrame: NSMakeRect(0, 0, width, height)];
    [p setStyle: style];
    [p setControlSize: size];
    // -setStyle: and -setControlSize: call -sizeToFit.
    [p setFrameSize: NSMakeSize(width, height)];
    [p setIndeterminate: YES];
    [p setDisplayedWhenStopped: YES];
    [p setUsesThreadedAnimation: NO];
    p->barPhase = -1.0;
    p->spoke = -1;
    p->ticks = 0;
    return p;
}

static void stepAndDraw(TimingIndicator *p) {
    [p animate: nil];
    [p drawRect: [p bounds]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Documented default animationDelay (5/60 s).
        TimingIndicator *defBar = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 200, 20);
        TimingIndicator *defSpin = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 32, 32);
        CHECK(fabs([defBar animationDelay] - (5.0 / 60.0)) < 1e-9);
        CHECK(fabs([defSpin animationDelay] - (5.0 / 60.0)) < 1e-9);

        // 2. setAnimationDelay: on a stopped indicator does not start animation.
        [defBar setAnimationDelay: 0.02];
        [defSpin setAnimationDelay: 0.02];
        CHECK(fabs([defBar animationDelay] - 0.02) < 1e-9);
        CHECK(fabs([defSpin animationDelay] - 0.02) < 1e-9);
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.15]];
        CHECK(defBar->ticks == 0);
        CHECK(defSpin->ticks == 0);

        // 3. Manual animate: ticks on spinners of different widths (including 0).
        TimingIndicator *s32 = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 32, 32);
        TimingIndicator *s320 = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 320, 32);
        TimingIndicator *s16 = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeSmall, 16, 16);
        TimingIndicator *s0 = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 0, 32);
        TimingIndicator *spinners[] = { s32, s320, s16, s0 };

        for (int k = 0; k < 4; k++) {
            [spinners[k] drawRect: [spinners[k] bounds]];
            CHECK(spinners[k]->spoke == 0);
        }
        for (int i = 1; i <= 7; i++) {
            for (int k = 0; k < 4; k++) {
                stepAndDraw(spinners[k]);
                CHECK(spinners[k]->spoke == i);
            }
        }
        for (int k = 0; k < 4; k++) {
            stepAndDraw(spinners[k]); // tick 8 wraps to 0
            CHECK(spinners[k]->spoke == 0);
        }
        for (int k = 0; k < 4; k++) {
            stepAndDraw(spinners[k]); // tick 9 advances to 1
            CHECK(spinners[k]->spoke == 1);
        }

        // 4. Manual animate: ticks on indeterminate bars of different widths (including 0).
        TimingIndicator *b200 = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 200, 20);
        TimingIndicator *b400 = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 400, 20);
        TimingIndicator *b0 = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 0, 20);
        TimingIndicator *bars[] = { b200, b400, b0 };

        for (int k = 0; k < 3; k++) {
            [bars[k] drawRect: [bars[k] bounds]];
            CHECK(isfinite(bars[k]->barPhase) && fabs(bars[k]->barPhase) < 1e-6);
        }
        double prev = 0.0;
        double firstStep = -1.0;
        for (int i = 1; i <= 17; i++) {
            for (int k = 0; k < 3; k++) {
                stepAndDraw(bars[k]);
                CHECK(isfinite(bars[k]->barPhase));
                CHECK(bars[k]->barPhase > prev + 1e-6);
                CHECK(bars[k]->barPhase < 1.0);
                CHECK(fabs(bars[k]->barPhase - bars[0]->barPhase) < 1e-6);
            }
            if (i == 1)
                firstStep = bars[0]->barPhase;
            prev = bars[0]->barPhase;
        }
        for (int k = 0; k < 3; k++) {
            stepAndDraw(bars[k]); // tick 18 wraps to 0
            CHECK(isfinite(bars[k]->barPhase) && fabs(bars[k]->barPhase) < 1e-6);
        }
        for (int k = 0; k < 3; k++) {
            stepAndDraw(bars[k]); // tick 19 advances to firstStep
            CHECK(isfinite(bars[k]->barPhase) && bars[k]->barPhase > 0.0 &&
                  fabs(bars[k]->barPhase - firstStep) < 1e-6);
        }

        // 5. Live NSRunLoop timer: width-independent rate and setAnimationDelay: honored.
        TimingIndicator *ls32 = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 32, 32);
        TimingIndicator *ls320 = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 320, 32);
        TimingIndicator *lb200 = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 200, 20);
        TimingIndicator *lb400 = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 400, 20);
        TimingIndicator *slowSpin = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 32, 32);
        TimingIndicator *slowBar = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 200, 20);
        TimingIndicator *dynSpin = makeIndicator(NSProgressIndicatorStyleSpinning, NSControlSizeRegular, 32, 32);
        TimingIndicator *dynBar = makeIndicator(NSProgressIndicatorStyleBar, NSControlSizeRegular, 200, 20);

        [slowSpin setAnimationDelay: 0.25];
        [slowBar setAnimationDelay: 0.25];

        NSArray *live = @[ ls32, ls320, lb200, lb400, slowSpin, slowBar, dynSpin, dynBar ];
        for (TimingIndicator *p in live)
            [p startAnimation: nil];
        // Changing delay while already animating must take effect on the live timer.
        [dynSpin setAnimationDelay: 0.25];
        [dynBar setAnimationDelay: 0.25];

        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.65]];

        for (TimingIndicator *p in live) {
            [p stopAnimation: nil];
            [p drawRect: [p bounds]];
        }

        printf("live spinners: w32=%d(spoke=%ld) w320=%d(spoke=%ld) slow=%d dyn=%d\n",
               ls32->ticks, (long)ls32->spoke, ls320->ticks, (long)ls320->spoke,
               slowSpin->ticks, dynSpin->ticks);
        printf("live bars:     w200=%d(phase=%.5f) w400=%d(phase=%.5f) slow=%d dyn=%d\n",
               lb200->ticks, lb200->barPhase, lb400->ticks, lb400->barPhase,
               slowBar->ticks, dynBar->ticks);

        CHECK(ls32->ticks >= 4 && ls320->ticks >= 4);
        CHECK(lb200->ticks >= 4 && lb400->ticks >= 4);
        CHECK(abs(ls32->ticks - ls320->ticks) <= 1);
        CHECK(abs(lb200->ticks - lb400->ticks) <= 1);
        CHECK(ls32->spoke == ls32->ticks % 8);
        CHECK(ls320->spoke == ls320->ticks % 8);
        CHECK(fabs(lb200->barPhase - fmod(lb200->ticks / 18.0, 1.0)) < 1e-5);
        CHECK(fabs(lb400->barPhase - fmod(lb400->ticks / 18.0, 1.0)) < 1e-5);
        if (ls32->ticks == ls320->ticks)
            CHECK(ls32->spoke == ls320->spoke);
        if (lb200->ticks == lb400->ticks)
            CHECK(fabs(lb200->barPhase - lb400->barPhase) < 1e-6);

        CHECK(slowSpin->ticks >= 1 && slowSpin->ticks < ls32->ticks);
        CHECK(slowBar->ticks >= 1 && slowBar->ticks < lb200->ticks);
        CHECK(dynSpin->ticks >= 1 && dynSpin->ticks < ls32->ticks);
        CHECK(dynBar->ticks >= 1 && dynBar->ticks < lb200->ticks);
    }

    if (failures) {
        fprintf(stderr, "FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
