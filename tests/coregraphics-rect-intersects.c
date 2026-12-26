// Copyright (C) 2026 Lubos Dolezel
//
// CGRectIntersectsRect: rectangles that touch, empty ones, ones with a negative size, and the null and infinite rectangles.
// The values were observed on macOS 26.7.3. Prints OK, or the failures with a non-zero exit status.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;

// Both orders give the same answer.
#define CHECK(a, b, expected) do { bool ab = CGRectIntersectsRect(a, b), ba = CGRectIntersectsRect(b, a); \
    if (ab != (expected) || ba != (expected)) { printf("FAIL line %d: %d %d, expected %d\n", __LINE__, ab, ba, expected); failures++; } } while (0)

int main(void) {
    CGRect r = CGRectMake(0, 0, 100, 100);
    CHECK(r, r, true);
    CHECK(r, CGRectMake(50, 50, 100, 100), true);
    CHECK(r, CGRectMake(10, 20, 30, 40), true);
    CHECK(r, CGRectMake(0, 101, 5, 5), false);

    // touching
    CHECK(r, CGRectMake(0, 100, 100, 50), false);
    CHECK(r, CGRectMake(100, 0, 50, 100), false);
    CHECK(r, CGRectMake(100, 100, 5, 5), false);

    // empty
    CHECK(r, CGRectMake(50, 50, 0, 0), true);
    CHECK(r, CGRectMake(0, 50, 100, 0), true);
    CHECK(r, CGRectMake(0, 0, 100, 0), true);
    CHECK(r, CGRectMake(0, 100, 100, 0), false);
    CHECK(r, CGRectMake(100, 100, 0, 0), false);
    CHECK(CGRectMake(5, 5, 0, 0), CGRectMake(5, 5, 0, 0), true);
    CHECK(CGRectZero, CGRectZero, true);

    // negative size
    CHECK(r, CGRectMake(120, 120, -50, -50), true);
    CHECK(r, CGRectMake(150, 0, -50, 100), false);
    CHECK(CGRectMake(100, 100, -100, -100), CGRectMake(10, 10, 5, 5), true);

    // infinite sizes, and values that are not numbers
    CHECK(r, CGRectMake(50, 50, INFINITY, INFINITY), true);
    CHECK(r, CGRectMake(150, 0, INFINITY, INFINITY), false);
    CHECK(r, CGRectMake(-INFINITY, -INFINITY, INFINITY, INFINITY), true);
    CHECK(r, CGRectMake(NAN, 0, 5, 5), true);
    CHECK(r, CGRectMake(10, 10, NAN, 5), true);

    CHECK(r, CGRectNull, false);
    CHECK(CGRectNull, CGRectNull, false);
    CHECK(CGRectInfinite, CGRectNull, false);
    CHECK(CGRectInfinite, r, true);

    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
