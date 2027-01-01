// Copyright (C) 2026 Lubos Dolezel
//
// The edges and the size of a rectangle with a negative width or height, and the functions that use them. The values were
// observed on macOS 26.7.3. Prints OK, or the failures with a non-zero exit status.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

static bool is(CGRect r, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    if (r.origin.x == x && r.origin.y == y && r.size.width == w && r.size.height == h)
        return true;
    printf("got %g %g %g %g\n", r.origin.x, r.origin.y, r.size.width, r.size.height);
    return false;
}

int main(void) {
    CGRect r = CGRectMake(100, 50, -30, -20), other = CGRectMake(60, 40, 20, 20);
    CHECK(CGRectGetMinX(r) == 70 && CGRectGetMidX(r) == 85 && CGRectGetMaxX(r) == 100);
    CHECK(CGRectGetMinY(r) == 30 && CGRectGetMidY(r) == 40 && CGRectGetMaxY(r) == 50);
    CHECK(CGRectGetWidth(r) == 30 && CGRectGetHeight(r) == 20);

    CHECK(is(CGRectIntegral(CGRectMake(10.5, 10.5, -5.2, -5.2)), 5, 5, 6, 6));
    CHECK(is(CGRectIntegral(CGRectMake(10, 10, -5, -5)), 5, 5, 5, 5));
    CHECK(is(CGRectUnion(r, other), 60, 30, 40, 30));
    CHECK(is(CGRectUnion(other, r), 60, 30, 40, 30));
    CHECK(CGRectContainsRect(CGRectMake(0, 0, 100, 100), r));
    CHECK(CGRectContainsRect(r, CGRectMake(75, 35, 5, 5)));
    CHECK(!CGRectContainsRect(r, CGRectMake(105, 35, 5, 5)));

    CHECK(CGRectGetMidX(CGRectNull) == INFINITY && CGRectGetMidY(CGRectNull) == INFINITY);
    CHECK(CGRectGetMidX(CGRectInfinite) == 0 && CGRectGetMidY(CGRectInfinite) == 0);
    CHECK(CGRectIsNull(CGRectIntegral(CGRectNull)));
    CHECK(CGRectIsInfinite(CGRectIntegral(CGRectInfinite)));

    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
