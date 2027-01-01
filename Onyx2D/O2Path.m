/* Copyright (c) 2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2MutablePath.h>
#import <Onyx2D/O2Path.h>
#import <Onyx2D/O2Defines_FreeType.h>
#include <math.h>
#include <limits.h>
#include <stdint.h>
#ifdef FREETYPE_PRESENT
#include <elfcalls.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_STROKER_H
#include FT_OUTLINE_H
#endif

@implementation O2Path

- initWithOperators: (unsigned char *) elements
        numberOfElements: (size_t) numberOfElements
                  points: (O2Point *) points
          numberOfPoints: (size_t) numberOfPoints
{
    return O2PathInitWithOperators(self, elements, numberOfElements, points,
                                   numberOfPoints);
}

id O2PathInitWithOperators(O2Path *self, unsigned char *elements,
                           size_t numberOfElements, O2Point *points,
                           size_t numberOfPoints)
{
    size_t i;

    self->_numberOfElements = numberOfElements;
    self->_elements = NSZoneMalloc(
            NULL, (self->_numberOfElements == 0) ? 1 : self->_numberOfElements);
    for (i = 0; i < self->_numberOfElements; i++)
        self->_elements[i] = elements[i];

    self->_numberOfPoints = numberOfPoints;
    self->_points = NSZoneMalloc(
            NULL, (self->_numberOfPoints == 0 ? 1 : self->_numberOfPoints) *
                          sizeof(O2Point));
    for (i = 0; i < self->_numberOfPoints; i++)
        self->_points[i] = points[i];

    return self;
}

- init {
    return [self initWithOperators: NULL
                  numberOfElements: 0
                            points: NULL
                    numberOfPoints: 0];
}

- (void) dealloc {
    if (_elements != NULL)
        NSZoneFree(NULL, _elements);
    if (_points != NULL)
        NSZoneFree(NULL, _points);
    [super dealloc];
}

void O2PathRelease(O2PathRef self) {
    if (self != NULL)
        CFRelease(self);
}

O2PathRef O2PathRetain(O2PathRef self) {
    return (self != NULL) ? (O2PathRef) CFRetain(self) : NULL;
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

O2PathRef O2PathCreateCopy(O2PathRef self) {
    return [self copyWithZone: NULL];
}

O2MutablePathRef O2PathCreateMutableCopy(O2PathRef self) {
    return [[O2MutablePath allocWithZone: NULL]
            initWithOperators: self->_elements
             numberOfElements: self->_numberOfElements
                       points: self->_points
               numberOfPoints: self->_numberOfPoints];
}

size_t O2PathNumberOfElements(O2PathRef self) {
    return self->_numberOfElements;
}

const unsigned char *O2PathElements(O2PathRef self) {
    return self->_elements;
}

size_t O2PathNumberOfPoints(O2PathRef self) {
    return self->_numberOfPoints;
}

const O2Point *O2PathPoints(O2PathRef self) {
    return self->_points;
}

O2Point O2PathGetCurrentPoint(O2PathRef self) {
    if (self->_numberOfPoints == 0)
        return O2PointZero;
    if (self->_elements[self->_numberOfElements - 1] != kO2PathElementCloseSubpath)
        return self->_points[self->_numberOfPoints - 1];

    // a closed subpath ends where it started
    static const size_t pointCounts[] = {1, 1, 2, 3, 0};
    size_t start = 0, next = 0;
    for (size_t i = 0; i < self->_numberOfElements; i++) {
        if (self->_elements[i] == kO2PathElementMoveToPoint)
            start = next;
        next += pointCounts[self->_elements[i]];
    }
    return self->_points[start];
}

BOOL O2PathEqualToPath(O2PathRef self, O2PathRef other) {
    size_t otherNumberOfOperators = O2PathNumberOfElements(other);

    if (self->_numberOfElements == otherNumberOfOperators) {
        size_t otherNumberOfPoints = O2PathNumberOfPoints(other);

        if (self->_numberOfPoints == otherNumberOfPoints) {
            const unsigned char *otherOperators = O2PathElements(other);
            const O2Point *otherPoints;
            size_t i;

            for (i = 0; i < self->_numberOfElements; i++)
                if (self->_elements[i] != otherOperators[i])
                    return NO;

            otherPoints = O2PathPoints(other);
            for (i = 0; i < self->_numberOfPoints; i++)
                if (!O2PointEqualToPoint(self->_points[i], otherPoints[i]))
                    return NO;

            return YES;
        }
    }
    return NO;
}

BOOL O2PathIsEmpty(O2PathRef self) {
    return self->_numberOfElements == 0;
}

BOOL O2PathIsRect(O2PathRef self, O2Rect *rect) {
    if (self->_numberOfElements != 5)
        return NO;
    if (self->_elements[0] != kO2PathElementMoveToPoint)
        return NO;
    if (self->_elements[1] != kO2PathElementAddLineToPoint)
        return NO;
    if (self->_elements[2] != kO2PathElementAddLineToPoint)
        return NO;
    if (self->_elements[3] != kO2PathElementAddLineToPoint)
        return NO;
    if (self->_elements[4] != kO2PathElementCloseSubpath)
        return NO;

    if (self->_points[0].y != self->_points[1].y)
        return NO;
    if (self->_points[1].x != self->_points[2].x)
        return NO;
    if (self->_points[2].y != self->_points[3].y)
        return NO;
    if (self->_points[3].x != self->_points[0].x)
        return NO;

    // FIXME: this is probably wrong, coordinate order
    rect->origin = self->_points[0];
    rect->size = O2SizeMake(self->_points[2].x - self->_points[0].x,
                            self->_points[2].y - self->_points[0].y);

    return YES;
}

NSUInteger O2PathGetRectangles(O2PathRef self, O2Rect *rects, NSUInteger capacity, BOOL *sameDirection) {
    NSUInteger count = self->_numberOfElements / 5, i, j;
    BOOL positive = NO, firstSeen = NO;

    *sameDirection = YES;
    if (count == 0 || count > capacity || self->_numberOfElements != count * 5)
        return 0;
    for (i = 0; i < count; i++) {
        const unsigned char *e = self->_elements + i * 5;
        const O2Point *p = self->_points + i * 4;

        if (e[0] != kO2PathElementMoveToPoint)
            return 0;
        for (j = 1; j < 4; j++)
            if (e[j] != kO2PathElementAddLineToPoint)
                return 0;
        if (e[4] != kO2PathElementCloseSubpath)
            return 0;
        if (p[0].y != p[1].y || p[1].x != p[2].x || p[2].y != p[3].y || p[3].x != p[0].x)
            return 0;

        O2Float width = p[2].x - p[0].x, height = p[2].y - p[0].y;
        BOOL thisPositive = (p[1].x - p[0].x) * (p[2].y - p[1].y) > 0;

        if (firstSeen && thisPositive != positive)
            *sameDirection = NO;
        positive = thisPositive;
        firstSeen = YES;
        rects[i] = O2RectMake(width < 0 ? p[2].x : p[0].x, height < 0 ? p[2].y : p[0].y, fabs(width), fabs(height));
    }
    return count;
}

// _positionOfPointToLine(): tests if a point is Left|On|Right of an infinite
// line.
//    Input:  three points lineStart, lineEnd, and the point to test
//    Return: >0 for point left of the line
//            =0 for point on the line
//            <0 for point right of the line
//    See: the January 2001 Algorithm "Area of 2D and 3D Triangles and Polygons"

static O2Float _positionOfPointToLine(O2Point point, O2Point lineStart,
                                      O2Point lineEnd)
{
    O2Float position = ((lineEnd.x - lineStart.x) * (point.y - lineStart.y) -
                        (point.x - lineStart.x) * (lineEnd.y - lineStart.y));

    return position;
}

static BOOL _curveIsFlat(O2Float desiredFlatness, O2Point start, O2Point cp1,
                         O2Point cp2, O2Point end)
{
    // Roughly compute the furthest distance of the curved path from the line
    // connecting start to end
    double ux = 3.0 * cp1.x - 2.0 * start.x - end.x;
    ux *= ux;
    double uy = 3.0 * cp1.y - 2.0 * start.y - end.y;
    uy *= uy;
    double vx = 3.0 * cp2.x - 2.0 * end.x - start.x;
    vx *= vx;
    double vy = 3.0 * cp2.y - 2.0 * end.y - start.y;
    vy *= vy;
    if (ux < vx)
        ux = vx;
    if (uy < vy)
        uy = vy;
    return (ux + uy <= desiredFlatness);
}

int _countEvenOddCrossingOfPointAndLine(O2Point point, O2Point lineStart,
                                        O2Point lineEnd)
{
    if (((lineStart.y <= point.y) &&
         (lineEnd.y > point.y)) || // an upward crossing
        ((lineStart.y > point.y) &&
         (lineEnd.y <= point.y))) { // a downward crossing

        // compute the actual edge-ray intersect x-coordinate
        O2Float vt =
                (O2Float)(point.y - lineStart.y) / (lineEnd.y - lineStart.y);

        if (point.x < lineStart.x + vt * (lineEnd.x -
                                          lineStart.x)) { // point.x < intersect
            return 1; // a valid crossing of y=point.y right of point.x
        }
    }
    return 0;
}

int _countWindingAroundPointByLine(O2Point point, O2Point lineStart,
                                   O2Point lineEnd)
{
    if (lineStart.y <= point.y) {
        if (lineEnd.y > point.y) { // an upward crossing
            if (_positionOfPointToLine(point, lineStart, lineEnd) >
                0) {      // point is left of edge
                return 1; // so we have a valid "up" intersect
            }
        }
    } else { // lineStart.y > point.y (no test needed)

        if (lineEnd.y <= point.y) { // a downward crossing

            if (_positionOfPointToLine(point, lineStart, lineEnd) <
                0) {       // point is right of edge
                return -1; // so we have a valid "down" intersect
            }
        }
    }
    return 0;
}

// How often a curve is cut in half at most, or a huge one is cut almost without end, and one with a point that is not
// finite for ever. macOS 26.7.3 stops at the same number of pieces (black box, -bezierPathByFlatteningPath).
// Test: tests/appkit-path-huge-curves.m
#define MAX_CURVE_CUTS 17

// Count the crossings on the Y axis from the point to a bezier curve
static int _countYCrossingFromPointToCurve(O2Point point, O2Point curveFromPoint,
                                           O2Point curveToPoint, O2Point tan1,
                                           O2Point tan2, BOOL evenOdd, int cuts)
{
    int count = 0;

    // such a curve encloses nothing (observed on macOS 26.7.3)
    if (!isfinite(tan1.x) || !isfinite(tan1.y) || !isfinite(tan2.x) || !isfinite(tan2.y))
        return 0;

    // No need to test if there no chance of any crossing
    O2Float minY =
            MIN(MIN(curveFromPoint.y, curveToPoint.y), MIN(tan1.y, tan2.y));
    O2Float maxY =
            MAX(MAX(curveFromPoint.y, curveToPoint.y), MAX(tan1.y, tan2.y));
    if (minY > point.y || maxY < point.y) {
        return 0;
    }

    if (cuts == MAX_CURVE_CUTS || _curveIsFlat(0.6, curveFromPoint, tan1, tan2, curveToPoint)) {
        if (evenOdd) {
            // Flat enough curve : handle it like a segment
            count += _countEvenOddCrossingOfPointAndLine(point, curveFromPoint,
                                                         curveToPoint);
        } else {
            count += _countWindingAroundPointByLine(point, curveFromPoint,
                                                    curveToPoint);
        }
    } else {
        // Subdivide the bezier path and test both subpaths - adapted from the
        // flatten path code
        O2Point sub1_start = curveFromPoint;
        O2Point sub1_cp1 = O2PointMake((curveFromPoint.x + tan1.x) / 2,
                                       (curveFromPoint.y + tan1.y) / 2);
        O2Point T = O2PointMake((tan1.x + tan2.x) / 2, (tan1.y + tan2.y) / 2);
        O2Point sub1_cp2 =
                O2PointMake((sub1_cp1.x + T.x) / 2, (sub1_cp1.y + T.y) / 2);
        O2Point sub2_end = curveToPoint;
        O2Point sub2_cp2 = O2PointMake((tan2.x + curveToPoint.x) / 2,
                                       (tan2.y + curveToPoint.y) / 2);
        O2Point sub2_cp1 =
                O2PointMake((T.x + sub2_cp2.x) / 2, (T.y + sub2_cp2.y) / 2);
        O2Point sub2_start = O2PointMake((sub1_cp2.x + sub2_cp1.x) / 2,
                                         (sub1_cp2.y + sub2_cp1.y) / 2);
        O2Point sub1_end = sub2_start;

        count += _countYCrossingFromPointToCurve(point, sub1_start, sub1_end,
                                                 sub1_cp1, sub1_cp2, evenOdd, cuts + 1);
        count += _countYCrossingFromPointToCurve(point, sub2_start, sub2_end,
                                                 sub2_cp1, sub2_cp2, evenOdd, cuts + 1);
    }
    return count;
}

BOOL O2PathContainsPoint(O2PathRef self, const O2AffineTransform *xform,
                         O2Point point, BOOL evenOdd)
{
    if (O2PathIsEmpty(self)) {
        return NO;
    }

    // the transform takes the point to the space of the path
    if (xform != NULL)
        point = O2PointApplyAffineTransform(point, *xform);

    // Some quick test first
    if (O2RectContainsPoint(O2PathGetBoundingBox(self), point) == NO) {
        return NO;
    }

    // Adapted from the implementation in NSBezierPath which is in turn taken
    // from http://softsurfer.com/Archive/algorithm_0103/algorithm_0103.htm

    int cn = 0; // the crossing number counter

    size_t count = O2PathNumberOfElements(self);
    size_t i = 0;
    O2Point startPoint = O2PointZero, currentPoint = O2PointZero,
            toPoint = O2PointZero;
    O2Point *points = self->_points;
    uint8_t *element = self->_elements;
    for (i = 0; i < count; ++i) {
        switch (*element++) {
        case kO2PathElementMoveToPoint:
            startPoint = currentPoint = points[0];
            points++;
            break;
        case kO2PathElementAddLineToPoint:
            toPoint = points[0];
            if (evenOdd) {
                cn += _countEvenOddCrossingOfPointAndLine(point, currentPoint,
                                                          toPoint);
            } else {
                cn += _countWindingAroundPointByLine(point, currentPoint,
                                                     toPoint);
            }
            currentPoint = toPoint;
            points++;
            break;

        case kO2PathElementAddQuadCurveToPoint: {
            toPoint = points[1];
            CGPoint control = points[0];

            // Calc the equivalent Cubic curve control points
            CGPoint control1;
            control1.x = currentPoint.x / 3.f + 2.f * control.x / 3.f;
            control1.y = currentPoint.y / 3.f + 2.f * control.y / 3.f;
            CGPoint control2;
            control2.x = toPoint.x / 3.f + 2.f * control.x / 3.f;
            control2.y = toPoint.y / 3.f + 2.f * control.y / 3.f;

            // And carry on
            cn += _countYCrossingFromPointToCurve(point, currentPoint, toPoint,
                                                  control1, control2, evenOdd, 0);
            currentPoint = toPoint;
            points += 2;
        } break;

        case kO2PathElementAddCurveToPoint:
            toPoint = points[2];
            cn += _countYCrossingFromPointToCurve(point, currentPoint, toPoint,
                                                  points[0], points[1],
                                                  evenOdd, 0);
            currentPoint = toPoint;
            points += 3;
            break;

        case kO2PathElementCloseSubpath:
            toPoint = startPoint;
            if (evenOdd) {
                cn += _countEvenOddCrossingOfPointAndLine(point, currentPoint,
                                                          toPoint);
            } else {
                cn += _countWindingAroundPointByLine(point, currentPoint,
                                                     toPoint);
            }
            currentPoint = startPoint;
            break;
        }
    }
    if (evenOdd) {
        return (cn & 1); // 0 if even (out), and 1 if odd (in)
    } else {
        return cn != 0; // non-zero means we're inside
    }
}

O2Rect O2PathGetBoundingBox(O2PathRef self) {
    O2Rect result;
    size_t i;

    if (self->_numberOfPoints == 0)
        return O2RectZero;

    result.origin = self->_points[0];
    result.size = O2SizeMake(0, 0);
    for (i = 1; i < self->_numberOfPoints; i++) {
        O2Point point = self->_points[i];

        if (point.x > O2RectGetMaxX(result))
            result.size.width = point.x - O2RectGetMinX(result);
        else if (point.x < result.origin.x) {
            result.size.width = O2RectGetMaxX(result) - point.x;
            result.origin.x = point.x;
        }

        if (point.y > O2RectGetMaxY(result))
            result.size.height = point.y - O2RectGetMinY(result);
        else if (point.y < result.origin.y) {
            result.size.height = O2RectGetMaxY(result) - point.y;
            result.origin.y = point.y;
        }
    }

    return result;
}

static double between(double a, double b, double t) {
    return a + t * (b - a);
}

// Where the derivative a*t*t + b*t + c of a curve is zero, the curve may reach further than its ends. Division by zero
// gives a value that the range test refuses.
static void addExtremes(double a, double b, double c, double p0, double p1, double p2, double p3, double *low, double *high) {
    double root = b * b - 4 * a * c;
    if (!(root >= 0))
        return;
    double q = -(b + copysign(sqrt(root), b)) / 2;
    double at[2] = {q / a, c / q};
    for (int i = 0; i < 2; i++) {
        double t = at[i];
        if (!(t > 0 && t < 1))
            continue;
        double a01 = between(p0, p1, t), a12 = between(p1, p2, t), a23 = between(p2, p3, t);
        double v = between(between(a01, a12, t), between(a12, a23, t), t);
        *low = fmin(*low, v);
        *high = fmax(*high, v);
    }
}

static void addCurve(double p0, double p1, double p2, double p3, double *low, double *high) {
    addExtremes(p3 - p0 + 3 * (p1 - p2), 2 * (p0 - 2 * p1 + p2), p1 - p0, p0, p1, p2, p3, low, high);
}

O2Rect O2PathGetPathBoundingBox(O2PathRef self) {
    if (self == NULL || self->_numberOfPoints == 0)
        return O2RectMake(INFINITY, INFINITY, 0, 0); // the null rectangle

    const O2Point *p = self->_points;
    O2Point start = p[0], from = p[0];
    double x0 = from.x, x1 = from.x, y0 = from.y, y1 = from.y;

    for (size_t i = 0; i < self->_numberOfElements; i++) {
        switch (self->_elements[i]) {
        case kO2PathElementMoveToPoint:
            start = from = *p++;
            break;
        case kO2PathElementAddLineToPoint:
            from = *p++;
            break;
        case kO2PathElementAddQuadCurveToPoint: {
            // the same curve with two control points
            O2Point c = p[0], to = p[1];
            addCurve(from.x, (from.x + 2.0 * c.x) / 3, (to.x + 2.0 * c.x) / 3, to.x, &x0, &x1);
            addCurve(from.y, (from.y + 2.0 * c.y) / 3, (to.y + 2.0 * c.y) / 3, to.y, &y0, &y1);
            from = to;
            p += 2;
            break;
        }
        case kO2PathElementAddCurveToPoint:
            addCurve(from.x, p[0].x, p[1].x, p[2].x, &x0, &x1);
            addCurve(from.y, p[0].y, p[1].y, p[2].y, &y0, &y1);
            from = p[2];
            p += 3;
            break;
        case kO2PathElementCloseSubpath:
            from = start;
            break;
        }
        x0 = fmin(x0, from.x);
        x1 = fmax(x1, from.x);
        y0 = fmin(y0, from.y);
        y1 = fmax(y1, from.y);
    }
    // the points of a null rectangle are at infinity
    return O2RectMake(x0, y0, x0 == x1 ? 0 : x1 - x0, y0 == y1 ? 0 : y1 - y0);
}

void O2PathApply(O2PathRef self, void *info, O2PathApplierFunction function) {
    size_t i, pointIndex = 0;
    O2PathElement element;

    for (i = 0; i < self->_numberOfElements; i++) {
        element.type = self->_elements[i];
        element.points = self->_points + pointIndex;

        switch (element.type) {

        case kO2PathElementMoveToPoint:
            pointIndex += 1;
            break;

        case kO2PathElementAddLineToPoint:
            pointIndex += 1;
            break;

        case kO2PathElementAddCurveToPoint:
            pointIndex += 3;
            break;

        case kO2PathElementAddQuadCurveToPoint:
            pointIndex += 2;
            break;

        case kO2PathElementCloseSubpath:
            pointIndex += 0;
            break;
        }
        if (function != NULL) // O2 will ignore function if NULL
            function(info, &element);
    }
}

O2PathRef O2PathCreateWithEllipseInRect(O2Rect rect,
                                        const O2AffineTransform *transform)
{
    O2MutablePathRef path = O2PathCreateMutable();
    O2PathAddEllipseInRect(path, transform, rect);
    return path;
}

O2PathRef O2PathCreateWithRect(O2Rect rect, const O2AffineTransform *transform)
{
    O2MutablePathRef path = O2PathCreateMutable();
    O2PathAddRect(path, transform, rect);
    return path;
}

#ifdef FREETYPE_PRESENT
typedef struct {
    O2MutablePathRef path;
    O2Point origin;
    O2Float scale;
    const O2AffineTransform *transform;
    BOOL contour;
} O2StrokeOutput;

static BOOL O2StrokePoint(O2StrokeOutput *output, const FT_Vector *vector,
                          O2Point *point) {
    *point = O2PointMake(output->origin.x + vector->x / output->scale,
                        output->origin.y + vector->y / output->scale);
    if (output->transform != NULL)
        *point = O2PointApplyAffineTransform(*point, *output->transform);
    return isfinite(point->x) && isfinite(point->y);
}

static int O2StrokeMove(const FT_Vector *to, void *info) {
    O2StrokeOutput *output = info;
    O2Point point;
    if (!O2StrokePoint(output, to, &point))
        return 1;
    if (output->contour)
        O2PathCloseSubpath(output->path);
    O2PathMoveToPoint(output->path, NULL, point.x, point.y);
    output->contour = YES;
    return 0;
}

static int O2StrokeLine(const FT_Vector *to, void *info) {
    O2StrokeOutput *output = info;
    O2Point point;
    if (!O2StrokePoint(output, to, &point))
        return 1;
    O2PathAddLineToPoint(output->path, NULL, point.x, point.y);
    return 0;
}

static int O2StrokeQuad(const FT_Vector *control, const FT_Vector *to, void *info) {
    O2StrokeOutput *output = info;
    O2Point c, point;
    if (!O2StrokePoint(output, control, &c) || !O2StrokePoint(output, to, &point))
        return 1;
    O2PathAddQuadCurveToPoint(output->path, NULL, c.x, c.y, point.x, point.y);
    return 0;
}

static int O2StrokeCubic(const FT_Vector *c1, const FT_Vector *c2,
                        const FT_Vector *to, void *info) {
    O2StrokeOutput *output = info;
    O2Point a, b, point;
    if (!O2StrokePoint(output, c1, &a) || !O2StrokePoint(output, c2, &b) ||
        !O2StrokePoint(output, to, &point))
        return 1;
    O2PathAddCurveToPoint(output->path, NULL, a.x, a.y, b.x, b.y, point.x, point.y);
    return 0;
}
#endif

O2PathRef O2PathCreateCopyByStrokingPath(O2PathRef self,
    const O2AffineTransform *transform, O2Float width, int cap, int join,
    O2Float miterLimit)
{
#ifdef FREETYPE_PRESENT
    if (self == nil || !isfinite(width) || width <= 0 ||
        !isfinite(miterLimit) || miterLimit < 1 || miterLimit >= 32768 ||
        cap < 0 || cap > 2 || join < 0 || join > 2)
        return nil;
    if (transform != NULL &&
        (!isfinite(transform->a) || !isfinite(transform->b) ||
         !isfinite(transform->c) || !isfinite(transform->d) ||
         !isfinite(transform->tx) || !isfinite(transform->ty)))
        return nil;
    const O2Point *points = O2PathPoints(self);
    const unsigned char *elements = O2PathElements(self);
    size_t pointCount = O2PathNumberOfPoints(self);
    size_t elementCount = O2PathNumberOfElements(self);
    O2Point origin = pointCount ? points[0] : O2PointMake(0, 0);
    O2Float extent = 0, scale = 65536, radius = width / 2;
    for (size_t i = 0; i < pointCount; i++) {
        O2Float x = points[i].x - origin.x, y = points[i].y - origin.y;
        if (!isfinite(x) || !isfinite(y))
            return nil;
        extent = fmax(extent, fmax(fabs(x), fabs(y)));
    }
    extent += radius * miterLimit;
    if (!isfinite(extent))
        return nil;
    // FreeType arithmetic assumes signed32 bits, even when FT_Long is wider.
    while (scale > 64 && extent * scale > 0x4000000)
        scale /= 2;
    if (extent * scale > 0x4000000 || radius * scale < 1)
        return nil;
    long long miter = llround(miterLimit * 65536);
    if (miter > INT32_MAX)
        return nil;
    FT_Library library = NULL;
    FT_Stroker stroker = NULL;
    FT_Outline outline = {0};
    BOOL allocated = NO, skipped = NO;
    O2MutablePathRef path = nil;
    O2PathRef result = nil;
    @try {
        if (FT_Init_FreeType(&library) || FT_Stroker_New(library, &stroker))
            return nil;
        FT_Stroker_LineJoin joins[] = {FT_STROKER_LINEJOIN_MITER_FIXED,
            FT_STROKER_LINEJOIN_ROUND, FT_STROKER_LINEJOIN_BEVEL};
        FT_Stroker_Set(stroker, llround(radius * scale),
            (FT_Stroker_LineCap)cap, joins[join], (FT_Fixed)miter);
        path = O2PathCreateMutable();
        size_t index = 0, pointIndex = 0;
        O2Point current = origin;
        BOOL hasCurrent = NO, closedPreviously = NO;
        const size_t sizes[] = {1, 1, 2, 3, 0};
        while (index < elementCount) {
            if (elements[index] == kO2PathElementMoveToPoint) {
                current = points[pointIndex++];
                index++;
                hasCurrent = YES;
                closedPreviously = NO;
            }
            if (closedPreviously && elements[index] == kO2PathElementCloseSubpath) {
                index++;
                continue;
            }
            if (!hasCurrent)
                return nil;
            size_t end = index, endPoint = pointIndex;
            BOOL degenerate = YES;
            while (end < elementCount && elements[end] != kO2PathElementMoveToPoint &&
                   elements[end] != kO2PathElementCloseSubpath) {
                if (elements[end] > kO2PathElementCloseSubpath)
                    return nil;
                size_t count = sizes[elements[end++]];
                for (size_t i = 0; i < count; i++) {
                    if (points[endPoint].x != current.x || points[endPoint].y != current.y)
                        degenerate = NO;
                    endPoint++;
                }
            }
            BOOL closed = end < elementCount && elements[end] == kO2PathElementCloseSubpath;
            FT_Vector start = {llround((current.x - origin.x) * scale),
                               llround((current.y - origin.y) * scale)};
            // Too short for the stroker to have a direction. A dash pattern can leave such a piece at the end of a line.
            BOOL collapsed = !degenerate;
            for (size_t i = pointIndex; i < endPoint; i++)
                if (llround((points[i].x - origin.x) * scale) != start.x ||
                    llround((points[i].y - origin.y) * scale) != start.y)
                    collapsed = NO;
            if (degenerate || collapsed) {
                // Match FreeType outer-contour winding for nonzero fills: a
                // circle mirrored at its center runs the other way round.
                if (cap == 1 && (closed || endPoint > pointIndex)) {
                    O2AffineTransform mirror = O2AffineTransformMake(1, 0, 0, -1, 0, 2 * current.y);
                    if (transform != NULL)
                        mirror = O2AffineTransformConcat(mirror, *transform);
                    O2PathAddEllipseInRect(path, &mirror,
                        O2RectMake(current.x - radius, current.y - radius, width, width));
                }
                if (cap == 2 && collapsed) {
                    size_t i = pointIndex;
                    while (points[i].x == current.x && points[i].y == current.y)
                        i++;
                    O2Float x = points[i].x - current.x, y = points[i].y - current.y, length = hypot(x, y);
                    x *= radius / length;
                    y *= radius / length;
                    O2PathMoveToPoint(path, transform, current.x - x + y, current.y - y - x);
                    O2PathAddLineToPoint(path, transform, current.x - x - y, current.y - y + x);
                    O2PathAddLineToPoint(path, transform, current.x + x - y, current.y + y + x);
                    O2PathAddLineToPoint(path, transform, current.x + x + y, current.y + y - x);
                    O2PathCloseSubpath(path);
                }
                skipped |= collapsed;
                if (!closed && endPoint > pointIndex)
                    current = points[endPoint - 1];
                pointIndex = endPoint;
            } else {
                if (FT_Stroker_BeginSubPath(stroker, &start, !closed))
                    return nil;
                for (size_t i = index; i < end; i++) {
                    FT_Vector vectors[3];
                    size_t count = sizes[elements[i]];
                    for (size_t j = 0; j < count; j++) {
                        O2Point point = points[pointIndex++];
                        vectors[j].x = llround((point.x - origin.x) * scale);
                        vectors[j].y = llround((point.y - origin.y) * scale);
                    }
                    FT_Error error;
                    if (elements[i] == kO2PathElementAddLineToPoint)
                        error = FT_Stroker_LineTo(stroker, vectors);
                    else if (elements[i] == kO2PathElementAddQuadCurveToPoint)
                        error = FT_Stroker_ConicTo(stroker, vectors, vectors + 1);
                    else
                        error = FT_Stroker_CubicTo(stroker, vectors, vectors + 1, vectors + 2);
                    if (error)
                        return nil;
                }
                if (FT_Stroker_EndSubPath(stroker))
                    return nil;
                // One subpath at a time: an FT_Outline holds at most SHRT_MAX points.
                FT_UInt count, contours;
                if (FT_Stroker_GetCounts(stroker, &count, &contours) ||
                    count > SHRT_MAX || contours > SHRT_MAX)
                    return nil;
                if (count != 0) {
                    if (FT_Outline_New(library, count, contours, &outline))
                        return nil;
                    allocated = YES;
                    outline.n_points = outline.n_contours = 0;
                    FT_Stroker_Export(stroker, &outline);
                    O2StrokeOutput output = {path, origin, scale, transform, NO};
                    FT_Outline_Funcs functions = {ELFCALLS_STRIP(O2StrokeMove), ELFCALLS_STRIP(O2StrokeLine),
                        ELFCALLS_STRIP(O2StrokeQuad), ELFCALLS_STRIP(O2StrokeCubic), 0, 0};
                    if (FT_Outline_Decompose(&outline, &functions, &output))
                        return nil;
                    if (output.contour)
                        O2PathCloseSubpath(path);
                    FT_Outline_Done(library, &outline);
                    allocated = NO;
                }
                FT_Stroker_Rewind(stroker);
                if (!closed)
                    current = points[endPoint - 1];
            }
            index = end + (closed ? 1 : 0);
            closedPreviously = closed;
        }
        if (skipped && O2PathIsEmpty(path))
            return nil;
        const O2Point *outputPoints = O2PathPoints(path);
        for (size_t i = 0; i < O2PathNumberOfPoints(path); i++)
            if (!isfinite(outputPoints[i].x) || !isfinite(outputPoints[i].y))
                return nil;
        result = O2PathCreateCopy(path);
    } @finally {
        O2PathRelease(path);
        if (library != NULL) {
            if (allocated)
                FT_Outline_Done(library, &outline);
            FT_Stroker_Done(stroker);
            FT_Done_FreeType(library);
        }
    }
    return result;
#else
    return nil;
#endif
}

@end
