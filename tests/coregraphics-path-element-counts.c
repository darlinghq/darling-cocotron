// Copyright (C) 2026 Darling Developers
//
// CGPathGetNumberOfElements, CGPathGetNumberOfPoints and CGPathApplyWithBlock2, which are not in the public
// documentation; the expected answers are what the element walk of CGPathApply reports.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 20; } } while (0)

int main(void) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 0, 0);                      // 1 element, 1 point
    CGPathAddLineToPoint(path, NULL, 10, 0);                  // 1 element, 1 point
    CGPathAddQuadCurveToPoint(path, NULL, 12, 5, 10, 10);     // 1 element, 2 points
    CGPathAddCurveToPoint(path, NULL, 8, 12, 2, 12, 0, 10);   // 1 element, 3 points
    CGPathCloseSubpath(path);                                 // 1 element, 0 points

    CHECK(CGPathGetNumberOfElements(path) == 5);
    CHECK(CGPathGetNumberOfPoints(path) == 7);

    __block int seen = 0;
    CGPathApplyWithBlock2(path, ^(const CGPathElement *element, bool *stop) {
        (void)element;
        seen++;
    });
    CHECK(seen == 5);

    seen = 0;
    CGPathApplyWithBlock2(path, ^(const CGPathElement *element, bool *stop) {
        seen++;
        if (element->type == kCGPathElementAddLineToPoint)
            *stop = true;
    });
    CHECK(seen == 2);   // the move to and the line to; the walk ends where the block asked

    CGPathRef empty = CGPathCreateMutable();
    CHECK(CGPathGetNumberOfElements(empty) == 0);
    CHECK(CGPathGetNumberOfPoints(empty) == 0);
    CHECK(CGPathGetNumberOfElements(NULL) == 0);
    CHECK(CGPathGetNumberOfPoints(NULL) == 0);
    CGPathApplyWithBlock2(NULL, ^(const CGPathElement *element, bool *stop) { seen = -1; });
    CHECK(seen == 2);

    CGPathRelease(empty);
    CGPathRelease(path);
    puts("CGPath element counts passed");
    return 0;
}
