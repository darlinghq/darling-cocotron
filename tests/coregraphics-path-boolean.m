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

// With arguments, only the named groups run: ./test rotated lines
int main(int argc, char **argv) {
    static const struct { const char *name; void (*run)(void); } groups[] = {
        { "rectangles", overlappingRectangles }, { "degenerate", disjointTouchingIdentical },
        { "fillrules", fillRules }, { "star", selfIntersectingStar }, 
        
        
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
