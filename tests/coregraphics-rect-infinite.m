// Copyright (C) 2026 Lubos Dolezel
//
// CGRectInfinite and the functions that take it. The values and results were observed on macOS 10.14.4 and 27.
// Prints OK, or the failures with a non-zero exit status.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

int main(void) {
    CGRect inf = CGRectInfinite, r = CGRectMake(1, 2, 3, 4);
    CHECK(inf.origin.x == -CGFLOAT_MAX / 2 && inf.origin.y == -CGFLOAT_MAX / 2);
    CHECK(inf.size.width == CGFLOAT_MAX && inf.size.height == CGFLOAT_MAX);
    CHECK(CGRectIsInfinite(inf) && !CGRectIsNull(inf) && !CGRectIsEmpty(inf));
    CHECK(!CGRectIsInfinite(CGRectMake(0, 0, INFINITY, INFINITY)));
    CHECK(!CGRectIsInfinite(r));

    CHECK(CGRectEqualToRect(CGRectIntersection(inf, r), r));
    CHECK(CGRectEqualToRect(CGRectIntersection(r, inf), r));
    CHECK(CGRectIsInfinite(CGRectUnion(inf, r)));
    CHECK(CGRectContainsRect(inf, r));
    CHECK(CGRectContainsPoint(inf, CGPointMake(-1e9, 1e9)));
    CHECK(CGRectIsInfinite(CGRectIntegral(inf)));
    CHECK(CGRectIsInfinite(CGRectStandardize(inf)));
    CHECK(CGRectIsInfinite(CGRectOffset(inf, 1, 2)));
    CHECK(CGRectIsInfinite(CGRectInset(inf, 1, 1)));
    CHECK(CGRectIsInfinite(CGRectApplyAffineTransform(inf, CGAffineTransformMakeScale(2, 2))));
    CHECK(CGRectIsInfinite(CGRectApplyAffineTransform(inf, CGAffineTransformMakeRotation(0.5))));

    // Clipping to the infinite rectangle leaves a context as it was.
    unsigned char pixels[4 * 4 * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(pixels, 4, 4, 8, 16, space, kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(c, 1, 1);
    CHECK(CGRectIsInfinite(CGContextConvertRectToDeviceSpace(c, inf)));
    CGContextClipToRect(c, inf);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextFillRect(c, CGRectMake(-1, -1, 4, 4));
    CHECK(pixels[0] == 255 && pixels[3] == 255 && pixels[sizeof pixels - 1] == 255);
    CGContextRelease(c);
    CGColorSpaceRelease(space);

    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
