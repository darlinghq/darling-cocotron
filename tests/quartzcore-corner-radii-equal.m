// CFLAGS: -framework Foundation -framework QuartzCore
// Copyright (C) 2026 Darling Developers
// CACornerRadiiEqualToRadii, which Journal imports. The test also passes on macOS 26.7.3.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

typedef struct {
    CGFloat sizes[8];
} Radii;
BOOL CACornerRadiiEqualToRadii(Radii a, Radii b);

int main(void) {
    int failures = 0;
    const Radii radii = {{1, 2, 3, 4, 5, 6, 7, 8}};
    if (!CACornerRadiiEqualToRadii(radii, radii)) {
        printf("FAIL the same radii differ\n");
        failures++;
    }
    for (int i = 0; i < 8; i++) {
        Radii other = radii, none = radii;
        other.sizes[i] += 1.0 / 1024;
        none.sizes[i] = NAN;
        if (CACornerRadiiEqualToRadii(radii, other) || CACornerRadiiEqualToRadii(none, none)) {
            printf("FAIL number %d is not compared\n", i);
            failures++;
        }
    }
    Radii zero = radii, negativeZero = radii;
    zero.sizes[0] = 0;
    negativeZero.sizes[0] = -0.0;
    if (!CACornerRadiiEqualToRadii(zero, negativeZero)) {
        printf("FAIL 0 and -0 differ\n");
        failures++;
    }
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
