// CFLAGS: -DDARLING=1 -framework QuartzCore -framework CoreGraphics
// CATransform3DIsAffine: true exactly when the transform is one that CATransform3DMakeAffineTransform
// can make. A Mac build leaves out DARLING; the checks under it are about what Darling chooses to do.
//   clang -DDARLING=1 -framework QuartzCore -framework CoreGraphics tests/catransform3d-is-affine.m
// Exits non-zero on failure.
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stddef.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void) {
    CHECK(CATransform3DIsAffine(CATransform3DIdentity));
    CHECK(CATransform3DIsAffine(CATransform3DMakeTranslation(2, 3, 0)));
    CHECK(CATransform3DIsAffine(CATransform3DMakeScale(2, 3, 1)));
    CHECK(CATransform3DIsAffine(CATransform3DMakeRotation(0.5, 0, 0, 1)));
    // A turn about z is affine at every angle; at 90.06 degrees cos + (1 - cos) is not 1.
    CHECK(CATransform3DIsAffine(CATransform3DMakeRotation(90.06 * M_PI / 180, 0, 0, 1)));
    // A turn by angle 0 is the identity, also about a tilted axis.
    CHECK(CATransform3DIsIdentity(CATransform3DMakeRotation(0, 1, 1, 0)));
    CHECK(CATransform3DIsAffine(CATransform3DMakeRotation(0, 1, 1, 0)));
    CHECK(CATransform3DIsIdentity(CATransform3DMakeRotation(0, 1, 1, 1)));
    CHECK(CATransform3DIsAffine(CATransform3DMakeRotation(0, 1, 1, 1)));
    CHECK(CATransform3DIsAffine(CATransform3DMakeAffineTransform(CGAffineTransformMake(2, 3, 4, 5, 6, 7))));

    CHECK(!CATransform3DIsAffine(CATransform3DMakeTranslation(0, 0, 1)));
    CHECK(!CATransform3DIsAffine(CATransform3DMakeScale(1, 1, 2)));
    CHECK(!CATransform3DIsAffine(CATransform3DMakeRotation(0.5, 1, 0, 0)));
    CHECK(!CATransform3DIsAffine(CATransform3DMakeRotation(0.5, 0, 1, 0)));

    // Each element that an affine transform fixes, changed on its own.
    static const size_t fixed[] = {
        offsetof(CATransform3D, m13), offsetof(CATransform3D, m14), offsetof(CATransform3D, m23),
        offsetof(CATransform3D, m24), offsetof(CATransform3D, m31), offsetof(CATransform3D, m32),
        offsetof(CATransform3D, m33), offsetof(CATransform3D, m34), offsetof(CATransform3D, m43),
        offsetof(CATransform3D, m44),
    };
    for (size_t i = 0; i < sizeof fixed / sizeof fixed[0]; i++) {
        CATransform3D t = CATransform3DIdentity;
        *(CGFloat *)((char *)&t + fixed[i]) += 0.5;
        if (CATransform3DIsAffine(t)) {
            printf("FAIL: affine with fixed element %zu changed\n", i);
            failures++;
        }
    }

#ifdef DARLING
    CATransform3D t = CATransform3DIdentity;
    t.m13 = -0.0;
    CHECK(CATransform3DIsAffine(t));
    t.m13 = NAN;
    CHECK(!CATransform3DIsAffine(t));
    t = CATransform3DIdentity;
    t.m11 = NAN;
    CHECK(CATransform3DIsAffine(t));
#endif

    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
