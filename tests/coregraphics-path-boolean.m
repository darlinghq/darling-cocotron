// Copyright (C) 2026 Darling Developers
//
// The CGPath boolean operations (union, intersection, subtraction, symmetric difference, normalizing, the
// operations on lines, separate components, flattening and CGPathIntersectsPath), checked by sampling points on a
// grid. The expected answer comes either from an analytic description of the shapes (the "shape" predicates
// below) or, for paths whose fill is the point of the test (self-intersecting, nested), from CGPathContainsPoint()
// of the inputs with the same fill rule. A result is a set of non-overlapping regions, so the nonzero and the
// even-odd rule must agree on it; both are checked.
//
// Not covered, because the documentation does not say: what is returned for regions that only touch, and the
// exact segments of a result (the curves of a result are line segments here, where macOS keeps curves).
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(condition) do { if (!(condition)) { failures++; \
    fprintf(stderr, "assertion at line %d: %s\n", __LINE__, #condition); } } while (0)

typedef bool (*Shape)(double x, double y);

typedef struct {
    int subpaths, lines, closes, curves;
    CGPoint points[512];
    int pointCount;
} Elements;

static void addPoint(Elements *e, CGPoint p) {
    if (e->pointCount < 512)
        e->points[e->pointCount++] = p;
}

static void collect(void *info, const CGPathElement *element) {
    Elements *e = info;
    switch (element->type) {
    case kCGPathElementMoveToPoint: e->subpaths++; addPoint(e, element->points[0]); break;
    case kCGPathElementAddLineToPoint: e->lines++; addPoint(e, element->points[0]); break;
    case kCGPathElementCloseSubpath: e->closes++; break;
    default: e->curves++; break;
    }
}

static Elements elementsOf(CGPathRef path) {
    Elements e = { 0 };
    CGPathApply(path, &e, collect);
    return e;
}

static bool inside(CGPathRef path, double x, double y, bool evenOdd) {
    return CGPathContainsPoint(path, NULL, CGPointMake(x, y), evenOdd);
}

// Compares the path with the shape on a grid of points half a unit apart that never fall on a whole number,
// where all the borders of the shapes of this test lie. `margin` leaves out the points that are closer than that
// to a border of a curved shape (flattened curves are only within a tolerance of it).
static void sameAsShape(const char *name, CGPathRef path, Shape shape, double x0, double y0, double x1, double y1,
                        double step, double (*borderDistance)(double, double), double margin) {
    int wrong = 0, compared = 0;
    CHECK(path != NULL);
    for (double x = x0 + 0.131; x < x1; x += step) {
        for (double y = y0 + 0.173; y < y1; y += step) {
            if (borderDistance != NULL && borderDistance(x, y) < margin)
                continue;
            compared++;
            bool expected = shape(x, y);
            if (path == NULL || inside(path, x, y, false) != expected || inside(path, x, y, true) != expected) {
                if (wrong++ < 3)
                    fprintf(stderr, "%s: at %g,%g expected %d\n", name, x, y, expected);
            }
        }
    }
    if (wrong) {
        failures++;
        fprintf(stderr, "%s: %d of %d points are wrong\n", name, wrong, compared);
    }
}

static CGPathRef rectPath(double x, double y, double w, double h) {
    return CGPathCreateWithRect(CGRectMake(x, y, w, h), NULL);
}

static bool inRect(double x, double y, double x0, double y0, double x1, double y1) {
    return x > x0 && x < x1 && y > y0 && y < y1;
}

// Two overlapping squares: A is (0,0)-(20,20), B is (10,10)-(30,30).
static bool inA(double x, double y) { return inRect(x, y, 0, 0, 20, 20); }
static bool inB(double x, double y) { return inRect(x, y, 10, 10, 30, 30); }
static bool shapeUnion(double x, double y) { return inA(x, y) || inB(x, y); }
static bool shapeIntersection(double x, double y) { return inA(x, y) && inB(x, y); }
static bool shapeAMinusB(double x, double y) { return inA(x, y) && !inB(x, y); }
static bool shapeBMinusA(double x, double y) { return inB(x, y) && !inA(x, y); }
static bool shapeXor(double x, double y) { return inA(x, y) != inB(x, y); }

static void overlappingRectangles(void) {
    CGPathRef a = rectPath(0, 0, 20, 20), b = rectPath(10, 10, 20, 20);
    CGPathRef snapshotA = CGPathCreateCopy(a), snapshotB = CGPathCreateCopy(b);
    for (int evenOdd = 0; evenOdd < 2; evenOdd++) {
        CGPathRef r;
        r = CGPathCreateCopyByUnioningPath(a, b, evenOdd);
        sameAsShape("union", r, shapeUnion, -5, -5, 35, 35, 0.5, NULL, 0);
        CHECK(CGRectEqualToRect(CGPathGetBoundingBox(r), CGRectMake(0, 0, 30, 30)));
        CGPathRelease(r);
        r = CGPathCreateCopyByIntersectingPath(a, b, evenOdd);
        sameAsShape("intersection", r, shapeIntersection, -5, -5, 35, 35, 0.5, NULL, 0);
        CHECK(CGRectEqualToRect(CGPathGetBoundingBox(r), CGRectMake(10, 10, 10, 10)));
        CGPathRelease(r);
        r = CGPathCreateCopyBySubtractingPath(a, b, evenOdd);
        sameAsShape("subtract", r, shapeAMinusB, -5, -5, 35, 35, 0.5, NULL, 0);
        CGPathRelease(r);
        r = CGPathCreateCopyBySubtractingPath(b, a, evenOdd);
        sameAsShape("subtract the other way", r, shapeBMinusA, -5, -5, 35, 35, 0.5, NULL, 0);
        CGPathRelease(r);
        r = CGPathCreateCopyBySymmetricDifferenceOfPath(a, b, evenOdd);
        sameAsShape("xor", r, shapeXor, -5, -5, 35, 35, 0.5, NULL, 0);
        CGPathRelease(r);
    }
    CHECK(CGPathEqualToPath(a, snapshotA) && CGPathEqualToPath(b, snapshotB)); // the inputs are not changed
    CGPathRelease(a); CGPathRelease(b); CGPathRelease(snapshotA); CGPathRelease(snapshotB);
}

static bool inSmall(double x, double y) { return inRect(x, y, 0, 0, 1, 1) || inRect(x, y, 5, 5, 6, 6); }
static bool inFirstSmall(double x, double y) { return inRect(x, y, 0, 0, 1, 1); }
static bool inNothing(double x, double y) { return false; }
static bool inWide(double x, double y) { return inRect(x, y, 0, 0, 20, 10); }
static bool inOneSquare(double x, double y) { return inRect(x, y, 0, 0, 10, 10); }

static void disjointTouchingIdentical(void) {
    CGPathRef small1 = rectPath(0, 0, 1, 1), small2 = rectPath(5, 5, 1, 1), r;
    r = CGPathCreateCopyByUnioningPath(small1, small2, false);
    sameAsShape("disjoint union", r, inSmall, -2, -2, 8, 8, 0.5, NULL, 0);
    CGPathRelease(r);
    r = CGPathCreateCopyByIntersectingPath(small1, small2, false);
    sameAsShape("disjoint intersection", r, inNothing, -2, -2, 8, 8, 0.5, NULL, 0);
    CHECK(CGPathIsEmpty(r));
    CGPathRelease(r);
    r = CGPathCreateCopyBySubtractingPath(small1, small2, false);
    sameAsShape("disjoint subtract", r, inFirstSmall, -2, -2, 8, 8, 0.5, NULL, 0);
    CGPathRelease(r);
    r = CGPathCreateCopyBySymmetricDifferenceOfPath(small1, small2, false);
    sameAsShape("disjoint xor", r, inSmall, -2, -2, 8, 8, 0.5, NULL, 0);
    CGPathRelease(r);
    // two squares that share an edge make one rectangle; what their intersection is (an empty region, or the
    // shared edge) is not documented, so only that no area is left is checked
    CGPathRef left = rectPath(0, 0, 10, 10), right = rectPath(10, 0, 10, 10);
    r = CGPathCreateCopyByUnioningPath(left, right, false);
    sameAsShape("touching union", r, inWide, -2, -2, 22, 12, 0.5, NULL, 0);
    CHECK(CGRectEqualToRect(CGPathGetBoundingBox(r), CGRectMake(0, 0, 20, 10)));
    Elements joined = elementsOf(r); // one rectangle: no vertex is left on the shared edge
    CHECK(joined.subpaths == 1 && joined.lines == 3 && joined.closes == 1);
    CGPathRelease(r);
    r = CGPathCreateCopyByIntersectingPath(left, right, false);
    sameAsShape("touching intersection", r, inNothing, -2, -2, 22, 12, 0.5, NULL, 0);
    CGPathRelease(r);
    r = CGPathCreateCopyBySubtractingPath(left, right, false);
    sameAsShape("touching subtract", r, inOneSquare, -2, -2, 22, 12, 0.5, NULL, 0);
    CGPathRelease(r);
    CGPathRelease(small1); CGPathRelease(small2); CGPathRelease(left); CGPathRelease(right);
    // the same square twice
    CGPathRef one = rectPath(0, 0, 10, 10), same = rectPath(0, 0, 10, 10);
    r = CGPathCreateCopyByUnioningPath(one, same, false);
    sameAsShape("identical union", r, inOneSquare, -2, -2, 12, 12, 0.5, NULL, 0);
    CGPathRelease(r);
    r = CGPathCreateCopyByIntersectingPath(one, same, false);
    sameAsShape("identical intersection", r, inOneSquare, -2, -2, 12, 12, 0.5, NULL, 0);
    CGPathRelease(r);
    r = CGPathCreateCopyBySubtractingPath(one, same, false);
    sameAsShape("identical subtract", r, inNothing, -2, -2, 12, 12, 0.5, NULL, 0);
    CHECK(CGPathIsEmpty(r));
    CGPathRelease(r);
    r = CGPathCreateCopyBySymmetricDifferenceOfPath(one, same, false);
    sameAsShape("identical xor", r, inNothing, -2, -2, 12, 12, 0.5, NULL, 0);
    CHECK(CGPathIsEmpty(r));
    CGPathRelease(r);
    CGPathRelease(one); CGPathRelease(same);
}

// A square with a square inside it, both counterclockwise: a hole with the even-odd rule, no hole with nonzero.
// The same with the inner one clockwise: a hole with both rules.
static CGPathRef nestedSquares(bool innerClockwise) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(0, 0, 30, 30));
    if (innerClockwise) {
        CGPathMoveToPoint(path, NULL, 10, 10);
        CGPathAddLineToPoint(path, NULL, 10, 20);
        CGPathAddLineToPoint(path, NULL, 20, 20);
        CGPathAddLineToPoint(path, NULL, 20, 10);
        CGPathCloseSubpath(path);
    } else {
        CGPathAddRect(path, NULL, CGRectMake(10, 10, 10, 10));
    }
    return path;
}

static bool inOuter(double x, double y) { return inRect(x, y, 0, 0, 30, 30); }
static bool inRing(double x, double y) { return inOuter(x, y) && !inRect(x, y, 10, 10, 20, 20); }
static bool inCore(double x, double y) { return inRect(x, y, 10, 10, 20, 20); }
static bool inMiddle(double x, double y) { return inRect(x, y, 5, 5, 25, 25); }
static bool inMiddleRing(double x, double y) { return inMiddle(x, y) && !inCore(x, y); }

static void sameAsInputFill(const char *name, CGPathRef result, CGPathRef input, bool evenOdd) {
    int wrong = 0;
    for (double x = -3 + 0.131; x < 33; x += 0.5)
        for (double y = -3 + 0.173; y < 33; y += 0.5)
            if (inside(result, x, y, false) != inside(input, x, y, evenOdd) ||
                inside(result, x, y, true) != inside(input, x, y, evenOdd))
                wrong++;
    if (wrong) {
        failures++;
        fprintf(stderr, "%s: %d points differ from the input's fill\n", name, wrong);
    }
}

static void fillRules(void) {
    for (int clockwise = 0; clockwise < 2; clockwise++) {
        CGPathRef nested = nestedSquares(clockwise);
        for (int evenOdd = 0; evenOdd < 2; evenOdd++) {
            CGPathRef normalized = CGPathCreateCopyByNormalizing(nested, evenOdd);
            bool hole = evenOdd || clockwise;
            sameAsShape("normalized nested", normalized, hole ? inRing : inOuter, -3, -3, 33, 33, 0.5, NULL, 0);
            sameAsInputFill("normalized nested", normalized, nested, evenOdd);
            CGPathRelease(normalized);
        }
        // subtract the nested squares from a square that lies in the outer one: what is left is the core if
        // the nested squares have a hole, and nothing if they do not
        CGPathRef middle = rectPath(5, 5, 20, 20);
        for (int evenOdd = 0; evenOdd < 2; evenOdd++) {
            CGPathRef r = CGPathCreateCopyBySubtractingPath(middle, nested, evenOdd);
            bool hole = evenOdd || clockwise;
            sameAsShape("subtract nested", r, hole ? inCore : inNothing, -3, -3, 33, 33, 0.5, NULL, 0);
            if (!hole)
                CHECK(CGPathIsEmpty(r));
            CGPathRelease(r);
            r = CGPathCreateCopyByIntersectingPath(nested, middle, evenOdd);
            sameAsShape("intersect nested", r, hole ? inMiddleRing : inMiddle, -3, -3, 33, 33, 0.5, NULL, 0);
            CGPathRelease(r);
        }
        CGPathRelease(middle);
        CGPathRelease(nested);
    }
}

static const double starRadius = 20;
static CGPathRef starPath(void) {
    CGMutablePathRef path = CGPathCreateMutable();
    for (int i = 0; i < 5; i++) {
        double angle = M_PI / 2 + i * 4 * M_PI / 5;
        double x = starRadius * cos(angle), y = starRadius * sin(angle);
        if (i == 0) CGPathMoveToPoint(path, NULL, x, y); else CGPathAddLineToPoint(path, NULL, x, y);
    }
    CGPathCloseSubpath(path);
    return path;
}

static void selfIntersectingStar(void) {
    CGPathRef star = starPath();
    // the centre pentagon of a pentagram is wound twice: inside with nonzero, outside with even-odd
    CHECK(inside(star, 0, 0.5, false) && !inside(star, 0, 0.5, true));
    for (int evenOdd = 0; evenOdd < 2; evenOdd++) {
        CGPathRef normalized = CGPathCreateCopyByNormalizing(star, evenOdd);
        sameAsInputFill(evenOdd ? "even-odd star" : "nonzero star", normalized, star, evenOdd);
        CHECK(inside(normalized, 0, 0.5, false) == !evenOdd);
        CHECK(inside(normalized, 0, 0.5, true) == !evenOdd);
        CHECK(inside(normalized, 0, 0.9 * starRadius, false) && inside(normalized, 0, 0.9 * starRadius, true));
        CGPathRelease(normalized);
        // a star combined with a square over its centre, whichever rule applies to both
        CGPathRef square = rectPath(-3, -3, 6, 6), r;
        r = CGPathCreateCopyByUnioningPath(star, square, evenOdd);
        int wrong = 0;
        for (double x = -25 + 0.131; x < 25; x += 0.5)
            for (double y = -25 + 0.173; y < 25; y += 0.5)
                if (inside(r, x, y, false) != (inside(star, x, y, evenOdd) || inRect(x, y, -3, -3, 3, 3)))
                    wrong++;
        CHECK(wrong == 0);
        CGPathRelease(r);
        r = CGPathCreateCopyBySubtractingPath(square, star, evenOdd);
        // with even-odd the centre pentagon of the star is not covered, so the square keeps what is inside it
        CHECK(inside(r, 0, 0.5, false) == (bool)evenOdd);
        CGPathRelease(r);
        CGPathRelease(square);
    }
    CGPathRelease(star);
}

// Circles: curves are flattened, so the borders are only within a tolerance (0.01) of the circles; the points
// closer than 0.1 to a circle are left out and the areas are compared with the exact ones.
static const double circleRadius = 10;
static bool inC1(double x, double y) { return x * x + y * y < circleRadius * circleRadius; }
static bool inC2(double x, double y) { return (x - 10) * (x - 10) + y * y < circleRadius * circleRadius; }
static double circleBorder(double x, double y) {
    return fmin(fabs(hypot(x, y) - circleRadius), fabs(hypot(x - 10, y) - circleRadius));
}
static bool circleUnion(double x, double y) { return inC1(x, y) || inC2(x, y); }
static bool circleIntersection(double x, double y) { return inC1(x, y) && inC2(x, y); }
static bool circleSubtraction(double x, double y) { return inC1(x, y) && !inC2(x, y); }
static bool circleXor(double x, double y) { return inC1(x, y) != inC2(x, y); }

static double area(CGPathRef path) {
    double step = 0.1, count = 0;
    CGRect box = CGPathGetBoundingBox(path);
    for (double x = box.origin.x + step / 3; x < CGRectGetMaxX(box); x += step)
        for (double y = box.origin.y + step / 3; y < CGRectGetMaxY(box); y += step)
            if (inside(path, x, y, false))
                count++;
    return count * step * step;
}

static void circles(void) {
    CGPathRef c1 = CGPathCreateWithEllipseInRect(CGRectMake(-10, -10, 20, 20), NULL);
    CGPathRef c2 = CGPathCreateWithEllipseInRect(CGRectMake(0, -10, 20, 20), NULL);
    CGPathRef r;
    double lens = 2 * 100 * acos(0.5) - 5 * sqrt(300), disc = M_PI * 100;
    r = CGPathCreateCopyByUnioningPath(c1, c2, false);
    sameAsShape("circle union", r, circleUnion, -15, -15, 25, 15, 0.25, circleBorder, 0.1);
    CHECK(fabs(area(r) - (2 * disc - lens)) < 0.01 * disc);
    CGPathRelease(r);
    r = CGPathCreateCopyByIntersectingPath(c1, c2, false);
    sameAsShape("circle intersection", r, circleIntersection, -15, -15, 25, 15, 0.25, circleBorder, 0.1);
    CHECK(fabs(area(r) - lens) < 0.01 * lens);
    CGPathRelease(r);
    r = CGPathCreateCopyBySubtractingPath(c1, c2, false);
    sameAsShape("circle subtract", r, circleSubtraction, -15, -15, 25, 15, 0.25, circleBorder, 0.1);
    CHECK(fabs(area(r) - (disc - lens)) < 0.01 * disc);
    CGPathRelease(r);
    r = CGPathCreateCopyBySymmetricDifferenceOfPath(c1, c2, true);
    sameAsShape("circle xor", r, circleXor, -15, -15, 25, 15, 0.25, circleBorder, 0.1);
    CGPathRelease(r);
    // a rounded rectangle and a circle through its corner
    CGPathRef rounded = CGPathCreateWithRoundedRect(CGRectMake(-8, -8, 16, 16), 4, 4, NULL);
    r = CGPathCreateCopyByIntersectingPath(c1, rounded, false);
    CHECK(inside(r, 0, 0, false) && !inside(r, 7.9, 7.9, false) && !inside(r, 9.5, 0, false));
    CGPathRelease(r);
    CGPathRelease(rounded); CGPathRelease(c1); CGPathRelease(c2);
}

// The same overlapping rectangles turned by 0.7 radians: edges that coincide in theory do not coincide to the last
// bit, which the clipper has to survive.
static void rotated(void) {
    CGAffineTransform turn = CGAffineTransformMakeRotation(0.7);
    CGPathRef left = CGPathCreateWithRect(CGRectMake(0, 0, 10, 10), &turn);
    CGPathRef right = CGPathCreateWithRect(CGRectMake(5, 0, 10, 10), &turn);
    CGPathRef r;
    for (int op = 0; op < 4; op++) {
        r = op == 0 ? CGPathCreateCopyByUnioningPath(left, right, false) :
            op == 1 ? CGPathCreateCopyByIntersectingPath(left, right, false) :
            op == 2 ? CGPathCreateCopyBySubtractingPath(left, right, false) :
                      CGPathCreateCopyBySymmetricDifferenceOfPath(left, right, false);
        CHECK(r != NULL);
        int wrong = 0;
        for (double x = -12 + 0.131; r != NULL && x < 20; x += 0.25)
            for (double y = -5 + 0.173; y < 22; y += 0.25) {
                bool l = inside(left, x, y, false), rr = inside(right, x, y, false);
                bool expected = op == 0 ? (l || rr) : op == 1 ? (l && rr) : op == 2 ? (l && !rr) : (l != rr);
                // points on a border are not checked: the borders may move by rounding error
                CGAffineTransform back = CGAffineTransformInvert(turn);
                CGPoint p = CGPointApplyAffineTransform(CGPointMake(x, y), back);
                if (fabs(p.x - round(p.x / 5) * 5) < 1e-3 || fabs(p.y - round(p.y / 10) * 10) < 1e-3)
                    continue;
                if (inside(r, x, y, false) != expected)
                    wrong++;
            }
        CHECK(wrong == 0);
        CGPathRelease(r);
    }
    CGPathRelease(left); CGPathRelease(right);
}

static void lines(void) {
    CGMutablePathRef line = CGPathCreateMutable();
    CGPathMoveToPoint(line, NULL, -10, 5);
    CGPathAddLineToPoint(line, NULL, 30, 5);
    CGPathRef mask = rectPath(0, 0, 20, 10), r;
    r = CGPathCreateCopyOfLineByIntersectingPath(line, mask, false);
    Elements e = elementsOf(r);
    CHECK(e.subpaths == 1 && e.lines == 1 && e.closes == 0 && e.curves == 0);
    CHECK(e.points[0].x == 0 && e.points[0].y == 5 && e.points[1].x == 20 && e.points[1].y == 5);
    CGPathRelease(r);
    r = CGPathCreateCopyOfLineBySubtractingPath(line, mask, false);
    e = elementsOf(r);
    CHECK(e.subpaths == 2 && e.lines == 2 && e.closes == 0);
    CHECK(e.points[0].x == -10 && e.points[1].x == 0 && e.points[2].x == 20 && e.points[3].x == 30);
    CGPathRelease(r);
    // a bent line: only the corner is inside, and the pieces are joined up
    CGMutablePathRef bent = CGPathCreateMutable();
    CGPathMoveToPoint(bent, NULL, 10, -5);
    CGPathAddLineToPoint(bent, NULL, 10, 5);
    CGPathAddLineToPoint(bent, NULL, 30, 5);
    r = CGPathCreateCopyOfLineByIntersectingPath(bent, mask, false);
    e = elementsOf(r);
    CHECK(e.subpaths == 1 && e.lines == 2 && e.points[0].y == 0 && e.points[1].x == 10 && e.points[1].y == 5 &&
          e.points[2].x == 20);
    CGPathRelease(r);
    // a closed square outside the mask is kept whole, with its close
    CGPathRef outside = rectPath(40, 40, 5, 5);
    r = CGPathCreateCopyOfLineBySubtractingPath(outside, mask, false);
    e = elementsOf(r);
    CHECK(e.subpaths == 1 && e.lines == 3 && e.closes == 1);
    CGPathRelease(r);
    r = CGPathCreateCopyOfLineByIntersectingPath(outside, mask, false);
    CHECK(CGPathIsEmpty(r));
    CGPathRelease(r);
    CGPathRelease(outside); CGPathRelease(bent); CGPathRelease(mask); CGPathRelease(line);
}

static void intersects(void) {
    CGPathRef a = rectPath(0, 0, 20, 20), b = rectPath(10, 10, 20, 20), far = rectPath(40, 40, 5, 5);
    CGPathRef small = rectPath(5, 5, 2, 2);
    CHECK(CGPathIntersectsPath(a, b, false) && CGPathIntersectsPath(a, b, true));
    CHECK(!CGPathIntersectsPath(a, far, false) && !CGPathIntersectsPath(far, a, true));
    CHECK(CGPathIntersectsPath(a, small, false) && CGPathIntersectsPath(small, a, true)); // one inside the other
    // bounding boxes that overlap, shapes that do not: two triangles
    CGMutablePathRef t1 = CGPathCreateMutable(), t2 = CGPathCreateMutable();
    CGPathMoveToPoint(t1, NULL, 0, 0); CGPathAddLineToPoint(t1, NULL, 10, 0); CGPathAddLineToPoint(t1, NULL, 0, 10);
    CGPathCloseSubpath(t1);
    CGPathMoveToPoint(t2, NULL, 9, 9); CGPathAddLineToPoint(t2, NULL, 14, 9); CGPathAddLineToPoint(t2, NULL, 9, 14);
    CGPathCloseSubpath(t2);
    CHECK(CGRectIntersectsRect(CGPathGetBoundingBox(t1), CGPathGetBoundingBox(t2)));
    CHECK(!CGPathIntersectsPath(t1, t2, false));
    // a square in the hole of a ring: with even-odd it does not meet the ring, with nonzero (same winding) it does
    CGPathRef ring = nestedSquares(false), inHole = rectPath(13, 13, 4, 4);
    CHECK(!CGPathIntersectsPath(ring, inHole, true));
    CHECK(CGPathIntersectsPath(ring, inHole, false));
    CHECK(!CGPathIntersectsPath(NULL, a, false) && !CGPathIntersectsPath(a, NULL, false));
    CGPathRelease(ring); CGPathRelease(inHole); CGPathRelease(t1); CGPathRelease(t2);
    CGPathRelease(a); CGPathRelease(b); CGPathRelease(far); CGPathRelease(small);
}

static void components(void) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(0, 0, 30, 30));
    CGPathAddRect(path, NULL, CGRectMake(10, 10, 10, 10)); // a hole with even-odd
    CGPathAddRect(path, NULL, CGRectMake(50, 0, 10, 10));
    CFArrayRef parts = CGPathCreateSeparateComponents(path, true);
    CHECK(parts != NULL && CFArrayGetCount(parts) == 2);
    int withHole = 0, plain = 0;
    for (CFIndex i = 0; parts != NULL && i < CFArrayGetCount(parts); i++) {
        CGPathRef part = (CGPathRef)CFArrayGetValueAtIndex(parts, i);
        Elements e = elementsOf(part);
        if (e.subpaths == 2 && !inside(part, 15, 15, true) && inside(part, 5, 5, true))
            withHole++;
        if (e.subpaths == 1 && inside(part, 55, 5, true))
            plain++;
    }
    CHECK(withHole == 1 && plain == 1);
    if (parts) CFRelease(parts);
    CGPathRef empty = CGPathCreateMutable();
    parts = CGPathCreateSeparateComponents(empty, false);
    CHECK(parts != NULL && CFArrayGetCount(parts) == 0);
    if (parts) CFRelease(parts);
    CHECK(CGPathCreateSeparateComponents(NULL, false) == NULL);
    CGPathRelease(empty); CGPathRelease(path);
}

static void flattening(void) {
    CGPathRef circle = CGPathCreateWithEllipseInRect(CGRectMake(-10, -10, 20, 20), NULL);
    CGPathRef flat = CGPathCreateCopyByFlattening(circle, 0.05);
    Elements e = elementsOf(flat);
    CHECK(e.curves == 0 && e.lines > 8 && e.closes == 1);
    // every vertex is on the circle, and the middle of a segment is inside it by at most the threshold
    CHECK(e.pointCount == e.lines + 1);
    for (int i = 0; i < e.pointCount; i++) {
        CHECK(fabs(hypot(e.points[i].x, e.points[i].y) - 10) < 0.01);
        CGPoint next = e.points[(i + 1) % e.pointCount];
        double middle = hypot((e.points[i].x + next.x) / 2, (e.points[i].y + next.y) / 2);
        CHECK(middle > 10 - 0.05 - 0.01 && middle < 10.01);
    }
    CHECK(fabs(area(flat) - M_PI * 100) < 0.01 * M_PI * 100);
    CGPathRelease(flat);
    // an open curve stays open
    CGMutablePathRef open = CGPathCreateMutable();
    CGPathMoveToPoint(open, NULL, 0, 0);
    CGPathAddQuadCurveToPoint(open, NULL, 10, 20, 20, 0);
    flat = CGPathCreateCopyByFlattening(open, 0.1);
    e = elementsOf(flat);
    CHECK(e.curves == 0 && e.closes == 0 && e.subpaths == 1 && e.lines > 3);
    CHECK(e.points[e.pointCount - 1].x == 20 && e.points[e.pointCount - 1].y == 0);
    CGPathRelease(flat);
    // the region under a parabola: two thirds of base times height
    CGPathCloseSubpath(open);
    flat = CGPathCreateCopyByNormalizing(open, false);
    CHECK(fabs(area(flat) - 2.0 / 3 * 20 * 10) < 0.01 * 2.0 / 3 * 20 * 10);
    CGPathRelease(flat); CGPathRelease(open);
    // Thresholds that are no distance (observed on macOS 26.7.3): the sign does not matter, 0 is as fine as possible, and
    // an infinite one or NaN leaves one segment per curve.
    const CGFloat thresholds[] = { 0.05, -0.05, INFINITY, -INFINITY, NAN };
    int lines[5];
    for (int i = 0; i < 5; i++) {
        flat = CGPathCreateCopyByFlattening(circle, thresholds[i]);
        CHECK(flat != NULL);
        lines[i] = elementsOf(flat).lines;
        CGPathRelease(flat);
    }
    CHECK(lines[0] > 8 && lines[1] == lines[0]);
    CHECK(lines[2] == 4 && lines[3] == 4 && lines[4] == 4);
    flat = CGPathCreateCopyByFlattening(circle, 0);
    CHECK(flat != NULL && elementsOf(flat).lines > 4 * 1000);
    CGPathRelease(flat);
    CHECK(CGPathCreateCopyByFlattening(NULL, 1) == NULL);
    CGPathRelease(circle);
}

static void arguments(void) {
    CGPathRef a = rectPath(0, 0, 1, 1);
    CHECK(CGPathCreateCopyByUnioningPath(NULL, a, false) == NULL && CGPathCreateCopyByUnioningPath(a, NULL, false) == NULL);
    CHECK(CGPathCreateCopyByIntersectingPath(NULL, NULL, false) == NULL);
    CHECK(CGPathCreateCopyByNormalizing(NULL, false) == NULL);
    CGMutablePathRef nan = CGPathCreateMutable();
    CGPathMoveToPoint(nan, NULL, NAN, 0);
    CGPathAddLineToPoint(nan, NULL, 1, 1);
    CGPathAddLineToPoint(nan, NULL, 2, 0);
    // The move to a point that is not finite adds nothing, and the lines after it nothing either: the path is
    // empty and nothing is subtracted. macOS 26.7.3 gives a path for it, not NULL.
    CGPathRef notNull = CGPathCreateCopyBySubtractingPath(a, nan, false);
    CHECK(notNull != NULL && !CGPathIsEmpty(notNull));
    CGPathRelease(notNull);
    CGPathRef empty = CGPathCreateMutable(), r = CGPathCreateCopyByUnioningPath(empty, empty, false);
    CHECK(r != NULL && CGPathIsEmpty(r));
    CGPathRelease(r);
    r = CGPathCreateCopyByUnioningPath(a, empty, false);
    sameAsShape("union with an empty path", r, inFirstSmall, -1, -1, 2, 2, 0.5, NULL, 0);
    CGPathRelease(r); CGPathRelease(empty); CGPathRelease(nan); CGPathRelease(a);
}

// With arguments, only the named groups run: ./test rotated lines
int main(int argc, char **argv) {
    static const struct { const char *name; void (*run)(void); } groups[] = {
        { "rectangles", overlappingRectangles }, { "degenerate", disjointTouchingIdentical },
        { "fillrules", fillRules }, { "star", selfIntersectingStar }, { "circles", circles },
        { "rotated", rotated }, { "lines", lines }, { "intersects", intersects },
        { "components", components }, { "flattening", flattening }, { "arguments", arguments },
    };
    for (size_t i = 0; i < sizeof(groups) / sizeof(groups[0]); i++) {
        bool selected = argc < 2;
        for (int a = 1; a < argc; a++)
            selected |= strcmp(argv[a], groups[i].name) == 0;
        if (selected) {
            int before = failures;
            groups[i].run();
            printf("%s: %s\n", groups[i].name, failures == before ? "ok" : "FAILED");
            fflush(stdout);
        }
    }
    if (failures) {
        fprintf(stderr, "%d failures\n", failures);
        return 20;
    }
    puts("CGPath boolean operations passed");
    return 0;
}
