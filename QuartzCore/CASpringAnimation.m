/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <QuartzCore/CASpringAnimation.h>
#include <float.h>
#include <math.h>

// Displacements below this fraction of the fromValue-to-toValue distance
// count as at rest for settlingDuration.
static const double kRestThreshold = 0.001;
static const double kSettlingStep = 0.1;

static const CGFloat kDefaultMass = 1;
static const CGFloat kDefaultStiffness = 100;
static const CGFloat kDefaultDamping = 10;

@interface CAPropertyAnimation (Private)
- initWithKeyPath: (NSString *) keyPath;
@end

@implementation CASpringAnimation

- (void) _setSpringDefaults {
    NS_EXTRA(CASpringAnimation, self)->_mass = kDefaultMass;
    NS_EXTRA(CASpringAnimation, self)->_stiffness = kDefaultStiffness;
    NS_EXTRA(CASpringAnimation, self)->_damping = kDefaultDamping;
    NS_EXTRA(CASpringAnimation, self)->_initialVelocity = 0;
}

- init {
    self = [super init];
    if (self != nil)
        [self _setSpringDefaults];
    return self;
}

- initWithKeyPath: (NSString *) keyPath {
    self = [super initWithKeyPath: keyPath];
    if (self != nil)
        [self _setSpringDefaults];
    return self;
}

- (instancetype) initWithPerceptualDuration: (CFTimeInterval) perceptualDuration bounce: (CGFloat) bounce {
    self = [self init];
    if (self != nil) {
        double w0 = 2 * M_PI / perceptualDuration;
        // The damping ratio that the bounce getter turns back into bounce.
        double zeta = bounce < 0 ? 1 / (1 + bounce) : 1 - bounce;

        [self setStiffness: w0 * w0];
        [self setDamping: 2 * zeta * w0];
        [self setDuration: [self settlingDuration]];
    }
    return self;
}

- (CFTimeInterval) perceptualDuration {
    return 2 * M_PI * sqrt(NS_EXTRA(CASpringAnimation, self)->_mass / NS_EXTRA(CASpringAnimation, self)->_stiffness);
}

- (CGFloat) bounce {
    double zeta = NS_EXTRA(CASpringAnimation, self)->_damping /
        (2 * sqrt(NS_EXTRA(CASpringAnimation, self)->_mass * NS_EXTRA(CASpringAnimation, self)->_stiffness));
    return zeta > 1 ? 1 / zeta - 1 : 1 - zeta;
}

- (CGFloat) mass {
    return NS_EXTRA(CASpringAnimation, self)->_mass;
}

// QUIRK: assigning a mass that is not positive, a stiffness that is not
// positive or a negative damping does not raise; the property returns to its
// default (1, 100 and 10). A damping of 0 is accepted. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2), vd-upstream
// mac-probes/v315-caspring-validation.m.
// Test: tests/quartzcore-spring-animation.m (quirk_invalid_values_reset_to_defaults)
- (void) setMass: (CGFloat) value {
    NS_EXTRA(CASpringAnimation, self)->_mass = value > 0 ? value : kDefaultMass;
}

- (CGFloat) stiffness {
    return NS_EXTRA(CASpringAnimation, self)->_stiffness;
}

- (void) setStiffness: (CGFloat) value {
    NS_EXTRA(CASpringAnimation, self)->_stiffness = value > 0 ? value : kDefaultStiffness;
}

- (CGFloat) damping {
    return NS_EXTRA(CASpringAnimation, self)->_damping;
}

- (void) setDamping: (CGFloat) value {
    NS_EXTRA(CASpringAnimation, self)->_damping = value >= 0 ? value : kDefaultDamping;
}

- (CGFloat) initialVelocity {
    return NS_EXTRA(CASpringAnimation, self)->_initialVelocity;
}

- (void) setInitialVelocity: (CGFloat) value {
    NS_EXTRA(CASpringAnimation, self)->_initialVelocity = value;
}

typedef struct {
    double w0, zeta, wd, b;  // underdamped
    double r1, r2, c1, c2;   // overdamped: c1 e^(r1 t) + c2 e^(r2 t), r2 < r1 < 0
} Spring;

// Solution of m x'' + c x' + k x = 0 with x(0) = -1, x'(0) = v0: the
// displacement from toValue as a fraction of the fromValue-to-toValue distance.
static Spring makeSpring(double m, double k, double c, double v0) {
    Spring s = {0};
    s.w0 = sqrt(k / m);
    s.zeta = c / (2 * sqrt(k * m));
    if (s.zeta < 1) {
        s.wd = s.w0 * sqrt(1 - s.zeta * s.zeta);
        s.b = (v0 - s.zeta * s.w0) / s.wd;
    } else if (s.zeta == 1) {
        s.b = v0 - s.w0;
    } else {
        double root = s.w0 * sqrt(s.zeta * s.zeta - 1);
        s.r1 = -s.zeta * s.w0 + root;
        s.r2 = -s.zeta * s.w0 - root;
        s.c2 = (v0 + s.r1) / (s.r2 - s.r1);
        s.c1 = -1 - s.c2;
    }
    return s;
}

static double displacement(const Spring *s, double t) {
    if (s->zeta < 1)
        return exp(-s->zeta * s->w0 * t) * (-cos(s->wd * t) + s->b * sin(s->wd * t));
    if (s->zeta == 1)
        return exp(-s->w0 * t) * (-1 + s->b * t);
    return s->c1 * exp(s->r1 * t) + s->c2 * exp(s->r2 * t);
}

// A time after which |displacement| stays below the rest threshold.
static double restTime(const Spring *s) {
    // From the sum of the amplitudes of the sine and the cosine, or of the two exponentials.
    if (s->zeta < 1)
        return log((1 + fabs(s->b)) / kRestThreshold) / (s->zeta * s->w0);
    if (s->zeta > 1)
        return fmax(0, log((fabs(s->c1) + fabs(s->c2)) / kRestThreshold) / -s->r1);
    // t is where (1 + |b| t) e^(-w0 t), which |displacement| does not exceed, falls to the threshold. Newton's method
    // on the logarithm of that comes down to it from above after the first step.
    double b = fabs(s->b), t = -log(kRestThreshold) / s->w0;
    for (int i = 0; i < 3; i++)
        t -= (s->w0 * t - log((1 + b * t) / kRestThreshold)) / (s->w0 - b / (1 + b * t));
    double steps = fmax(1, ceil(t / kSettlingStep));
    while (steps > 1 && fabs(displacement(s, (steps - 1) * kSettlingStep)) < kRestThreshold)
        steps--;
    return steps * kSettlingStep;
}

// Fraction of the way from fromValue to toValue, t seconds after the start.
- (CGFloat) _springProgressAtTime: (CFTimeInterval) t {
    Spring s = makeSpring(NS_EXTRA(CASpringAnimation, self)->_mass, NS_EXTRA(CASpringAnimation, self)->_stiffness, NS_EXTRA(CASpringAnimation, self)->_damping, NS_EXTRA(CASpringAnimation, self)->_initialVelocity);
    return 1 + displacement(&s, t);
}

// An undamped spring, or one with an infinite mass or stiffness, never comes to rest; it reports the largest float.
// QUIRK: macOS reports FLT_MAX rather than infinity for it. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2), vd-upstream
// mac-probes/v315-caspring-validation.m.
// Test: tests/quartzcore-spring-animation.m (quirk_undamped_settling_duration)
// QUIRK: below critical damping the estimate adds the amplitudes of the motion's sine and cosine, which gives a little
// more than the time the motion needs; at critical damping it is the first multiple of 0.1 s after which the spring
// stays at rest. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2) of 462 springs.
// Test: tests/quartzcore-spring-settling-duration.m
- (CFTimeInterval) settlingDuration {
    if (NS_EXTRA(CASpringAnimation, self)->_damping == 0)
        return FLT_MAX;
    Spring s = makeSpring(NS_EXTRA(CASpringAnimation, self)->_mass, NS_EXTRA(CASpringAnimation, self)->_stiffness, NS_EXTRA(CASpringAnimation, self)->_damping, NS_EXTRA(CASpringAnimation, self)->_initialVelocity);
    return fmin(restTime(&s), FLT_MAX); // also instead of NaN
}

- copyWithZone: (NSZone *) zone {
    CASpringAnimation *copy = [super copyWithZone: zone];

    [copy setMass: [self mass]];
    [copy setStiffness: [self stiffness]];
    [copy setDamping: [self damping]];
    [copy setInitialVelocity: [self initialVelocity]];
    return copy;
}

@end
