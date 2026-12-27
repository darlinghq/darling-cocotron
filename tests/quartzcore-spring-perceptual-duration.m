// Copyright (C) 2026 Darling contributors
//
// -[CASpringAnimation initWithPerceptualDuration:bounce:] and its two properties (macOS 14): the stiffness and damping
// for a duration and a bounce, and the duration and bounce of a spring set up with mass, stiffness and damping. The
// expected numbers were read on macOS 26.7.3.
//
// No ARC, no window. Prints PASS/FAIL lines.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

@interface CASpringAnimation (PerceptualDurationTestDeclaration)
- (instancetype) initWithPerceptualDuration: (CFTimeInterval) duration bounce: (CGFloat) bounce;
- (CFTimeInterval) perceptualDuration;
- (CGFloat) bounce;
@end

static unsigned failures;

static BOOL near(double a, double b) {
    return fabs(a - b) <= 1e-6 * fmax(1, fabs(b));
}

static void expectResult(BOOL pass, const char *name, CASpringAnimation *s) {
    printf("%s %s: mass %.9g stiffness %.9g damping %.9g perceptualDuration %.9g bounce %.9g\n", pass ? "PASS" : "FAIL",
           name, (double) s.mass, (double) s.stiffness, (double) s.damping, [s perceptualDuration], (double) [s bounce]);
    if (!pass)
        ++failures;
}

int main(void) {
    @autoreleasepool {
        if (![CASpringAnimation instancesRespondToSelector: @selector(initWithPerceptualDuration:bounce:)]) {
            printf("FAIL CASpringAnimation has no initWithPerceptualDuration:bounce:\n");
            return 1;
        }
        // duration, bounce, stiffness, damping
        const double made[][4] = {
            {0.5, 0, 157.9136704, 25.13274123},    {0.5, 0.3, 157.9136704, 17.59291886},
            {0.5, 1, 157.9136704, 0},              {0.5, -0.5, 157.9136704, 50.26548246},
            {1, 0.2, 39.4784176, 10.05309649},
        };
        for (unsigned i = 0; i < sizeof(made) / sizeof(made[0]); i++) {
            CASpringAnimation *s = [[[CASpringAnimation alloc] initWithPerceptualDuration: made[i][0]
                                                                                   bounce: made[i][1]] autorelease];
            expectResult(s.mass == 1 && s.initialVelocity == 0 && near(s.stiffness, made[i][2]) &&
                             near(s.damping, made[i][3]) && near([s perceptualDuration], made[i][0]) &&
                             near([s bounce], made[i][1]),
                         "made", s);
            expectResult(s.duration > 0 && s.duration == s.settlingDuration, "duration is settlingDuration", s);
        }

        // mass, stiffness, damping, perceptualDuration, bounce
        const double set[][5] = {
            {1, 100, 10, 0.6283185307, 0.5}, {2, 100, 10, 0.8885765876, 0.6464466094},
            {1, 400, 40, 0.3141592654, 0},   {1, 100, 50, 0.6283185307, -0.6},
            {1, 100, 0, 0.6283185307, 1},
        };
        for (unsigned i = 0; i < sizeof(set) / sizeof(set[0]); i++) {
            CASpringAnimation *s = [CASpringAnimation animation];
            s.mass = set[i][0];
            s.stiffness = set[i][1];
            s.damping = set[i][2];
            expectResult(near([s perceptualDuration], set[i][3]) && near([s bounce], set[i][4]), "set", s);
        }
    }
    printf("RESULT failures=%u\n", failures);
    return failures ? 1 : 0;
}
