/* Copyright (C) 2026 Lubos Dolezel */
/* CGRectIsEmpty is true for the null rectangle and for a rectangle whose width or height is 0, as documented; a
 * rectangle with a negative width or height is not empty. CGRectIntegral still rounds a rectangle that has one of the
 * two extents. */
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void)
{
	CHECK(CGRectIsEmpty(CGRectZero));
	CHECK(CGRectIsEmpty(CGRectNull));
	CHECK(CGRectIsEmpty(CGRectMake(0, 0, 100, 0)));
	CHECK(CGRectIsEmpty(CGRectMake(3, 4, 0, 5)));
	CHECK(!CGRectIsEmpty(CGRectMake(1, 1, 1, 1)));
	CHECK(!CGRectIsEmpty(CGRectMake(0, 0, -2, 3)));
	CHECK(CGRectIsEmpty(CGRectIntersection(CGRectMake(0, 0, 100, 50), CGRectMake(0, 50, 100, 50))));

	CGRect line = CGRectIntegral(CGRectMake(0.5, 0.5, 10, 0));
	CHECK(CGRectEqualToRect(line, CGRectMake(0, 0, 11, 1)));

	printf("%s\n", failures ? "FAIL" : "PASS");
	return failures != 0;
}
