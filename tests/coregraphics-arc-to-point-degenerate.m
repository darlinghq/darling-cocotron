// Copyright (C) 2026 Lubos Dolezel
//
// CGPathAddArcToPoint with arguments that cannot form an arc: a zero or negative radius, a first tangent point equal to the
// current point or to the second one, and three points on a line. macOS 26.7.3 and 10.14.4 answer a straight line to the first
// tangent point in all of them (the QUIRK in O2PathAddArcToPoint); a proper arc is checked for its extent and its end point.
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { failures++; fprintf(stderr, "assertion at line %d: %s\n", __LINE__, #condition); } } while (0)

static BOOL near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.01; }

static CGRect boxAfter(CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, CGFloat radius, CGPoint *current)
{
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 0, 0);
    CGPathAddArcToPoint(path, NULL, x1, y1, x2, y2, radius);
    CGRect box = CGPathGetBoundingBox(path);
    if (current) *current = CGPathGetCurrentPoint(path);
    CGPathRelease(path);
    return box;
}

int main(void)
{
    CGPoint current;
    CGRect box = boxAfter(10, 0, 10, 0, 0, &current);
    CHECK(near(box.size.width, 10) && near(box.size.height, 0) && near(current.x, 10) && near(current.y, 0));

    box = boxAfter(10, 0, 10, 0, 5, &current);   // the two tangent points are the same
    CHECK(near(box.size.width, 10) && near(box.size.height, 0) && near(current.x, 10));

    box = boxAfter(10, 0, 20, 0, 5, &current);   // three points on a line
    CHECK(near(box.size.width, 10) && near(box.size.height, 0) && near(current.x, 10));

    box = boxAfter(10, 0, 10, 10, 0, &current);  // radius 0: a sharp corner is a line to the first tangent point
    CHECK(near(box.size.width, 10) && near(box.size.height, 0) && near(current.x, 10) && near(current.y, 0));

    box = boxAfter(10, 0, 10, 10, -3, &current); // a negative radius
    CHECK(near(box.size.width, 10) && near(box.size.height, 0));

    box = boxAfter(0, 0, 10, 0, 5, &current);    // the first tangent point is the current point
    CHECK(near(box.size.width, 0) && near(box.size.height, 0));

    // A real corner still produces an arc: from (0,0) towards (10,0) and (10,10) with radius 4 the path ends at (10, 4).
    box = boxAfter(10, 0, 10, 10, 4, &current);
    CHECK(near(current.x, 10) && near(current.y, 4));
    CHECK(near(box.origin.x, 0) && near(box.size.width, 10) && near(box.size.height, 4));

    if (failures) return 1;
    printf("PASS: CGPathAddArcToPoint degenerate arguments\n");
    return 0;
}
