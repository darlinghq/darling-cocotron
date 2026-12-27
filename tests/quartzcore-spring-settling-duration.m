// Copyright (C) 2026 Darling contributors
//
// -[CASpringAnimation settlingDuration] of springs up to critical damping. The expected values were read on macOS
// 26.7.3. With "bench", the program prints the time a call takes instead.
//
// No ARC, no window.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <float.h>
#include <math.h>
#include <stdio.h>

static const struct {
    double mass, stiffness, damping, initialVelocity, settlingDuration;
} springs[] = {
    {1, 1, 0.02, 0, 691.77061},
    {1, 1, 0.6, 0, 23.9373353},
    {1, 1, 1.4, 0, 10.8442159},
    {1, 1, 1.98, 0, 9.08023718},
    {1, 1, 2, 0, 9.3},
    {2, 200, 0.4, 0, 69.177061},
    {2, 200, 12, 0, 2.39373353},
    {2, 200, 28, 0, 1.08442159},
    {2, 200, 39.6, 0, 0.908023718},
    {2, 200, 40, 0, 1},
    {1, 400, 0.4, 0, 34.5885305},
    {1, 400, 12, 0, 1.19686676},
    {1, 400, 28, 0, 0.542210796},
    {1, 400, 39.6, 0, 0.454011859},
    {1, 400, 40, 0, 0.5},
    {1, 1, 0.02, 3, 829.158398},
    {1, 1, 0.6, 3, 27.5023881},
    {1, 1, 1.4, 3, 11.9253472},
    {1, 1, 1.98, 3, 9.72953254},
    {1, 1, 2, 3, 9.9},
    {2, 200, 0.4, 3, 71.6240874},
    {2, 200, 12, 3, 2.30258509},
    {2, 200, 28, 3, 1.05035899},
    {2, 200, 39.6, 3, 0.87689178},
    {2, 200, 40, 3, 0.9},
    {1, 400, 0.4, 3, 35.1939484},
    {1, 400, 12, 3, 1.17563258},
    {1, 400, 28, 3, 0.534201561},
    {1, 400, 39.6, 3, 0.446826207},
    {1, 400, 40, 3, 0.5},
    {1, 1, 0.02, -5, 870.122171},
    {1, 1, 0.6, -5, 29.2937405},
    {1, 1, 1.4, -5, 13.0041899},
    {1, 1, 1.98, -5, 10.7875171},
    {1, 1, 2, -5, 11.2},
    {2, 200, 0.4, -5, 73.1988182},
    {2, 200, 12, -5, 2.50559162},
    {2, 200, 28, -5, 1.12767107},
    {2, 200, 39.6, -5, 0.945000775},
    {2, 200, 40, -5, 1},
    {1, 400, 0.4, -5, 35.6943866},
    {1, 400, 12, -5, 1.2271664},
    {1, 400, 28, -5, 0.55383841},
    {1, 400, 39.6, -5, 0.46409746},
    {1, 400, 40, -5, 0.5},
    {1, INFINITY, 10, 0, FLT_MAX},
    {INFINITY, 100, 10, 0, FLT_MAX},
    {1, 100, 1e-300, 0, FLT_MAX},
};

static CASpringAnimation *makeSpring(double mass, double stiffness, double damping, double initialVelocity) {
    CASpringAnimation *spring = [CASpringAnimation animation];
    spring.mass = mass;
    spring.stiffness = stiffness;
    spring.damping = damping;
    spring.initialVelocity = initialVelocity;
    return spring;
}

static void bench(void) {
    const double ratios[] = {0.01, 0.1, 0.5, 0.9, 1, 1.5, 5};
    for (unsigned i = 0; i < sizeof(ratios) / sizeof(ratios[0]); i++) {
        CASpringAnimation *spring = makeSpring(1, 100, 20 * ratios[i], 0);
        double best = INFINITY, sum = 0;
        for (int run = 0; run < 20; run++) {
            CFTimeInterval start = CACurrentMediaTime();
            for (int n = 0; n < 200; n++)
                sum += spring.settlingDuration;
            best = fmin(best, (CACurrentMediaTime() - start) / 200);
        }
        printf("damping ratio %g: %.4g s, %.3g us a call\n", ratios[i], sum / 4000, best * 1e6);
    }
}

int main(int argc, char **argv) {
    unsigned failures = 0, count = sizeof(springs) / sizeof(springs[0]);
    @autoreleasepool {
        if (argc > 1) {
            bench();
            return 0;
        }
        for (unsigned i = 0; i < count; i++) {
            CFTimeInterval settling = makeSpring(springs[i].mass, springs[i].stiffness, springs[i].damping,
                                                 springs[i].initialVelocity).settlingDuration;
            if (fabs(settling - springs[i].settlingDuration) <= 1e-5 * springs[i].settlingDuration)
                continue;
            printf("FAIL mass %g stiffness %g damping %g velocity %g: %.9g, not %.9g\n", springs[i].mass, springs[i].stiffness,
                   springs[i].damping, springs[i].initialVelocity, settling, springs[i].settlingDuration);
            failures++;
        }
    }
    printf("%s: %u of %u springs differ\n", failures ? "FAIL" : "PASS", failures, count);
    return failures ? 1 : 0;
}
