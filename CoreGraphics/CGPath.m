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

#import "CGConversions.h"
#import "CGPathClipper.h"
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreGraphics/CGPath.h>
#import <Onyx2D/O2MutablePath.h>
#import <Onyx2D/O2Path.h>

#import <CoreGraphics/CGGeometry.h>
#include <stdint.h>
#include <stdio.h>

void CGPathRelease(CGPathRef self) {
    O2PathRelease((O2PathRef)self);
}

CFTypeID CGPathGetTypeID(void) {
    static CFTypeID tid = 0;
    if (tid == 0) {
        CGMutablePathRef p = CGPathCreateMutable();
        if (p) {
            tid = CFGetTypeID(p);
            CGPathRelease(p);
        }
    }
    return tid;
}

CGPathRef CGPathRetain(CGPathRef self) {
    return (CGPathRef) O2PathRetain((O2PathRef)self);
}

bool CGPathEqualToPath(CGPathRef self, CGPathRef other) {
    return O2PathEqualToPath((O2PathRef)self, (O2PathRef)other);
}

CGRect CGPathGetBoundingBox(CGPathRef self) {
    if (self == NULL || CGPathIsEmpty(self))
        return CGRectNull;
    return O2PathGetBoundingBox((O2PathRef)self);
}

CGPoint CGPathGetCurrentPoint(CGPathRef self) {
    return O2PathGetCurrentPoint((O2PathRef)self);
}

// Whether the path is one a renderer may draw by a shape fast path. Darling's
// paths keep no such shape record, so every path takes the general path; a
// false answer is always safe for a caller.
bool CGPathIsPrimitive(CGPathRef self) {
    (void) self;
    return false;
}

bool CGPathIsEmpty(CGPathRef self) {
    return O2PathIsEmpty((O2PathRef)self);
}

// A closed rectangle in either direction, from any corner; the last side may be drawn before it is closed.
// Observed on macOS 26.7.3 (black box). Test: tests/coregraphics-path-is-rect.c
// O2PathIsRect() stays narrower: Onyx2D clips what it accepts to whole pixels.
bool CGPathIsRect(CGPathRef self, CGRect *rect) {
    if (self == NULL)
        return false;
    O2PathRef path = (O2PathRef)self;
    NSUInteger count = O2PathNumberOfElements(path);
    const unsigned char *elements = O2PathElements(path);
    const O2Point *p = O2PathPoints(path);

    if ((count != 5 && count != 6) || elements[0] != kO2PathElementMoveToPoint ||
        elements[count - 1] != kO2PathElementCloseSubpath)
        return false;
    for (NSUInteger i = 1; i < count - 1; i++)
        if (elements[i] != kO2PathElementAddLineToPoint)
            return false;
    if (count == 6 && !CGPointEqualToPoint(p[4], p[0]))
        return false;

    bool horizontalFirst = p[0].y == p[1].y && p[1].x == p[2].x && p[2].y == p[3].y && p[3].x == p[0].x;
    bool verticalFirst = p[0].x == p[1].x && p[1].y == p[2].y && p[2].x == p[3].x && p[3].y == p[0].y;
    if (!horizontalFirst && !verticalFirst)
        return false;
    if (rect != NULL) {
        // equal edges can be infinite (CGRectNull), and their difference is not a number
        CGFloat width = p[0].x == p[2].x ? 0 : fabs(p[2].x - p[0].x);
        CGFloat height = p[0].y == p[2].y ? 0 : fabs(p[2].y - p[0].y);
        *rect = CGRectMake(MIN(p[0].x, p[2].x), MIN(p[0].y, p[2].y), width, height);
    }
    return true;
}

void CGPathApply(CGPathRef self, void *info, CGPathApplierFunction function) {
    if (self == NULL || function == NULL)
        return;
    O2PathApply((O2PathRef)self, info, O2PathApplierFunctionFromCG(function));
}

#if __has_feature(blocks)
static void CGPathApplyBlockTrampoline(void *info, const CGPathElement *element) {
    ((__bridge CGPathApplyBlock)info)(element);
}

void CGPathApplyWithBlock(CGPathRef self, CGPathApplyBlock block) {
    CGPathApply(self, (__bridge void *)block, CGPathApplyBlockTrampoline);
}

// Private, not in the public documentation. Observed on macOS 26.7.3 (black box, tier 2): CGPathApplyWithBlock2 is
// CGPathApplyWithBlock with a second block parameter, a bool the block sets to end the walk early (it is false at each
// call); once the block has set it, it is not called again. A NULL path calls nothing.
// Test: tests/coregraphics-path-element-counts.c
typedef struct {
    CGPathApplyStoppableBlock block;
    bool stop;
} CGPathApplyStoppableState;

static void CGPathApplyStoppableTrampoline(void *info, const CGPathElement *element) {
    CGPathApplyStoppableState *state = info;
    if (!state->stop)
        state->block(element, &state->stop);
}

void CGPathApplyWithBlock2(CGPathRef self, CGPathApplyStoppableBlock block) {
    if (self == NULL || block == NULL)
        return;
    CGPathApplyStoppableState state = { block, false };
    CGPathApply(self, &state, CGPathApplyStoppableTrampoline);
}
#endif

// Private, not in the public documentation. Observed on macOS 26.7.3 (black box, tier 2): the number of elements
// CGPathApply visits, and the number of points they carry (move 1, line 1, quad curve 2, curve 3, close 0); a NULL
// path gives 0.
// Test: tests/coregraphics-path-element-counts.c
static void CGPathCountElementsFunction(void *info, const CGPathElement *element) {
    (void)element;
    (*(size_t *)info)++;
}

static void CGPathCountPointsFunction(void *info, const CGPathElement *element) {
    switch (element->type) {
    case kCGPathElementMoveToPoint:
    case kCGPathElementAddLineToPoint: *(size_t *)info += 1; break;
    case kCGPathElementAddQuadCurveToPoint: *(size_t *)info += 2; break;
    case kCGPathElementAddCurveToPoint: *(size_t *)info += 3; break;
    case kCGPathElementCloseSubpath: break;
    }
}

size_t CGPathGetNumberOfElements(CGPathRef self) {
    size_t count = 0;
    CGPathApply(self, &count, CGPathCountElementsFunction);
    return count;
}

size_t CGPathGetNumberOfPoints(CGPathRef self) {
    size_t count = 0;
    CGPathApply(self, &count, CGPathCountPointsFunction);
    return count;
}

CGMutablePathRef CGPathCreateMutableCopy(CGPathRef self) {
    return (CGMutablePathRef)O2PathCreateMutableCopy((O2PathRef)self);
}

CGPathRef CGPathCreateCopy(CGPathRef self) {
    return (CGPathRef) O2PathCreateCopy((O2PathRef)self);
}

bool CGPathContainsPoint(CGPathRef self, const CGAffineTransform *xform,
                         CGPoint point, bool evenOdd)
{
    return O2PathContainsPoint((O2PathRef)self, O2AffineTransformPtrFromCG(xform), point,
                               evenOdd);
}

CGMutablePathRef CGPathCreateMutable(void) {
    return (CGMutablePathRef)O2PathCreateMutable();
}

void CGPathMoveToPoint(CGMutablePathRef self, const CGAffineTransform *xform,
                       CGFloat x, CGFloat y)
{
    O2PathMoveToPoint((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), x, y);
}

void CGPathAddLineToPoint(CGMutablePathRef self, const CGAffineTransform *xform,
                          CGFloat x, CGFloat y)
{
    O2PathAddLineToPoint((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), x, y);
}

void CGPathAddCurveToPoint(CGMutablePathRef self,
                           const CGAffineTransform *xform, CGFloat cp1x,
                           CGFloat cp1y, CGFloat cp2x, CGFloat cp2y, CGFloat x,
                           CGFloat y)
{
    O2PathAddCurveToPoint((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), cp1x, cp1y,
                          cp2x, cp2y, x, y);
}

void CGPathAddQuadCurveToPoint(CGMutablePathRef self,
                               const CGAffineTransform *xform, CGFloat cpx,
                               CGFloat cpy, CGFloat x, CGFloat y)
{
    O2PathAddQuadCurveToPoint((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), cpx, cpy,
                              x, y);
}

void CGPathCloseSubpath(CGMutablePathRef self) {
    O2PathCloseSubpath((O2MutablePathRef)self);
}

void CGPathAddLines(CGMutablePathRef self, const CGAffineTransform *xform,
                    const CGPoint *points, size_t count)
{
    O2PathAddLines((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), points, count);
}

void CGPathAddRect(CGMutablePathRef self, const CGAffineTransform *xform,
                   CGRect rect)
{
    O2PathAddRect((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), rect);
}

void CGPathAddRoundedRect(CGMutablePathRef path,
                          const CGAffineTransform *transform, CGRect rect,
                          CGFloat cornerWidth, CGFloat cornerHeight)
{
    if (!(cornerWidth > 0 && cornerHeight > 0) || CGRectIsEmpty(rect)) {
        CGPathAddRect(path, transform, rect);
        return;
    }

    CGFloat x0 = CGRectGetMinX(rect), x1 = CGRectGetMaxX(rect);
    CGFloat y0 = CGRectGetMinY(rect), y1 = CGRectGetMaxY(rect);
    CGFloat rx = MIN(cornerWidth, (x1 - x0) / 2);
    CGFloat ry = MIN(cornerHeight, (y1 - y0) / 2);
    // Control point distance for a quarter-circle, scaled independently on
    // each axis to make a quarter-ellipse.
    const CGFloat k = 0.5522847498307936;

    // The subpath starts at the middle of the right edge and runs towards
    // increasing y, along the top edge, the left edge and the bottom edge (the
    // order macOS emits), with a close at the end.
    CGPathMoveToPoint(path, transform, x1, (y0 + y1) / 2);
    CGPathAddLineToPoint(path, transform, x1, y1 - ry);
    CGPathAddCurveToPoint(path, transform,
                          x1, y1 - ry + k * ry, x1 - rx + k * rx, y1,
                          x1 - rx, y1);
    CGPathAddLineToPoint(path, transform, x0 + rx, y1);
    CGPathAddCurveToPoint(path, transform,
                          x0 + rx - k * rx, y1, x0, y1 - ry + k * ry,
                          x0, y1 - ry);
    CGPathAddLineToPoint(path, transform, x0, y0 + ry);
    CGPathAddCurveToPoint(path, transform,
                          x0, y0 + ry - k * ry, x0 + rx - k * rx, y0,
                          x0 + rx, y0);
    CGPathAddLineToPoint(path, transform, x1 - rx, y0);
    CGPathAddCurveToPoint(path, transform,
                          x1 - rx + k * rx, y0, x1, y0 + ry - k * ry,
                          x1, y0 + ry);
    CGPathCloseSubpath(path);
}

static CGSize cornerRadii(CGSize corner) {
    // a corner that is round in one direction only is square
    if (!(corner.width > 0) || !(corner.height > 0))
        return CGSizeZero;
    return corner;
}

static CGFloat fitRadii(CGFloat side, CGFloat first, CGFloat second) {
    CGFloat sum = first + second;
    return sum > side ? side / sum : 1;
}

// The subpath starts on the right edge where the (maxX, minY) corner ends,
// runs counterclockwise towards increasing y, and closes. Each corner is a quarter
// ellipse of its own radii; a corner with no radius is square. When the radii
// of two corners on one side add up to more than that side, all radii are
// scaled down by one factor until they fit.
void CGPathAddUnevenCornersRoundedRect(CGMutablePathRef path,
                                       const CGAffineTransform *transform,
                                       CGRect rect, const CGSize corners[4])
{
    if (path == NULL || CGRectIsNull(rect))
        return;
    rect = CGRectStandardize(rect);
    if (corners == NULL || CGRectIsEmpty(rect)) {
        CGPathAddRect(path, transform, rect);
        return;
    }

    CGFloat x0 = CGRectGetMinX(rect), x1 = CGRectGetMaxX(rect);
    CGFloat y0 = CGRectGetMinY(rect), y1 = CGRectGetMaxY(rect);
    CGFloat w = x1 - x0, h = y1 - y0;
    // Inferred order, from how WebKit's PathCG (BSD) fills the array: the
    // corners at (minX, maxY), (maxX, maxY), (maxX, minY), (minX, minY).
    CGSize minXMaxY = cornerRadii(corners[0]);
    CGSize maxXMaxY = cornerRadii(corners[1]);
    CGSize maxXMinY = cornerRadii(corners[2]);
    CGSize minXMinY = cornerRadii(corners[3]);

    CGFloat scale = 1;
    scale = MIN(scale, fitRadii(w, minXMaxY.width, maxXMaxY.width));
    scale = MIN(scale, fitRadii(w, minXMinY.width, maxXMinY.width));
    scale = MIN(scale, fitRadii(h, minXMinY.height, minXMaxY.height));
    scale = MIN(scale, fitRadii(h, maxXMinY.height, maxXMaxY.height));
    if (scale < 1) {
        CGSize *all[4] = {&minXMaxY, &maxXMaxY, &maxXMinY, &minXMinY};
        for (int i = 0; i < 4; i++) {
            all[i]->width *= scale;
            all[i]->height *= scale;
        }
    }
    const CGFloat k = 0.5522847498307936;

    CGPathMoveToPoint(path, transform, x1, y0 + maxXMinY.height);
    CGPathAddLineToPoint(path, transform, x1, y1 - maxXMaxY.height);
    CGPathAddCurveToPoint(path, transform,
                          x1, y1 - maxXMaxY.height + k * maxXMaxY.height,
                          x1 - maxXMaxY.width + k * maxXMaxY.width, y1,
                          x1 - maxXMaxY.width, y1);
    CGPathAddLineToPoint(path, transform, x0 + minXMaxY.width, y1);
    CGPathAddCurveToPoint(path, transform,
                          x0 + minXMaxY.width - k * minXMaxY.width, y1,
                          x0, y1 - minXMaxY.height + k * minXMaxY.height,
                          x0, y1 - minXMaxY.height);
    CGPathAddLineToPoint(path, transform, x0, y0 + minXMinY.height);
    CGPathAddCurveToPoint(path, transform,
                          x0, y0 + minXMinY.height - k * minXMinY.height,
                          x0 + minXMinY.width - k * minXMinY.width, y0,
                          x0 + minXMinY.width, y0);
    CGPathAddLineToPoint(path, transform, x1 - maxXMinY.width, y0);
    CGPathAddCurveToPoint(path, transform,
                          x1 - maxXMinY.width + k * maxXMinY.width, y0,
                          x1, y0 + maxXMinY.height - k * maxXMinY.height,
                          x1, y0 + maxXMinY.height);
    CGPathCloseSubpath(path);
}

void CGPathAddRects(CGMutablePathRef self, const CGAffineTransform *xform,
                    const CGRect *rects, size_t count)
{
    O2PathAddRects((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), rects, count);
}

void CGPathAddArc(CGMutablePathRef self, const CGAffineTransform *xform,
                  CGFloat x, CGFloat y, CGFloat radius, CGFloat startRadian,
                  CGFloat endRadian, bool clockwise)
{
    O2PathAddArc((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), x, y, radius,
                 startRadian, endRadian, clockwise);
}

void CGPathAddRelativeArc(CGMutablePathRef self, const CGAffineTransform *xform,
                          CGFloat x, CGFloat y, CGFloat radius, CGFloat startAngle,
                          CGFloat delta)
{
    O2PathAddRelativeArc((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), x, y, radius, startAngle, delta);
}

void CGPathAddArcToPoint(CGMutablePathRef self, const CGAffineTransform *xform,
                         CGFloat tx1, CGFloat ty1, CGFloat tx2, CGFloat ty2,
                         CGFloat radius)
{
    O2PathAddArcToPoint((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), tx1, ty1, tx2,
                        ty2, radius);
}

void CGPathAddEllipseInRect(CGMutablePathRef self,
                            const CGAffineTransform *xform, CGRect rect)
{
    O2PathAddEllipseInRect((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), rect);
}

void CGPathAddPath(CGMutablePathRef self, const CGAffineTransform *xform,
                   CGPathRef other)
{
    O2PathAddPath((O2MutablePathRef)self, O2AffineTransformPtrFromCG(xform), (O2PathRef)other);
}

CGPathRef CGPathCreateWithEllipseInRect(CGRect rect,
                                        const CGAffineTransform *transform)
{
    return (CGPathRef) O2PathCreateWithEllipseInRect(
            rect, (O2AffineTransform *) transform);
}

CGPathRef CGPathCreateWithRect(CGRect rect, const CGAffineTransform *transform)
{
    return (CGPathRef) O2PathCreateWithRect(rect,
                                            (O2AffineTransform *) transform);
}

CGPathRef CGPathCreateWithRoundedRect(CGRect rect, CGFloat cornerWidth,
                                      CGFloat cornerHeight,
                                      const CGAffineTransform *transform)
{
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRoundedRect(path, transform, rect, cornerWidth, cornerHeight);
    return path;
}

CGRect CGPathGetPathBoundingBox(CGPathRef path) {
    return O2PathGetPathBoundingBox((O2PathRef)path);
}

CGPathRef CGPathCreateCopyByTransformingPath(CGPathRef path,
                                             const CGAffineTransform *transform)
{
    if (path == NULL)
        return NULL;
    // QUIRK: no copy is made with a transform that has a component that is
    // infinite or not a number: NULL. Not documented (the result is nullable).
    // Evidence: black-box observation on macOS 26.7.3 and 10.14.4, tier 2.
    // Test: tests/onyx2d-quirk-path-non-finite-point.c
    if (transform != NULL &&
        !(isfinite(transform->a) && isfinite(transform->b) &&
          isfinite(transform->c) && isfinite(transform->d) &&
          isfinite(transform->tx) && isfinite(transform->ty)))
        return NULL;
    O2MutablePathRef copy = O2PathCreateMutableCopy((O2PathRef)path);
    if (transform != NULL)
        O2PathApplyTransform(copy, *(O2AffineTransform *) transform);
    return (CGPathRef)copy;
}

// Onyx2D has one path class and its copies are mutable, so the "immutable" and the mutable transformed copy are one
// implementation.
CGMutablePathRef CGPathCreateMutableCopyByTransformingPath(CGPathRef path,
                                                           const CGAffineTransform *transform)
{
    return (CGMutablePathRef)CGPathCreateCopyByTransformingPath(path, transform);
}

// GUESS (not in the public documentation): the private continuous ("squircle") rounded rectangle is answered with the
// ordinary rounded rectangle of CGPathCreateWithRoundedRect, which is also what WebKit draws where the continuous
// form is unavailable (PathCG.cpp, "Continuous rounded rects are unavailable. Paint a normal rounded rect instead.").
// The argument order (rect, cornerWidth, cornerHeight, transform) is copied from CGPathCreateWithRoundedRect and is a
// GUESS too. The corners are visibly rounder than the real continuous curve at large radii; the first call says so
// on stderr.
CGPathRef CGPathCreateWithContinuousRoundedRect(CGRect rect, CGFloat cornerWidth, CGFloat cornerHeight,
                                                const CGAffineTransform *transform)
{
    static int reported;
    if (!__atomic_exchange_n(&reported, 1, __ATOMIC_RELAXED))
        fprintf(stderr, "CoreGraphics: CGPathCreateWithContinuousRoundedRect draws an ordinary rounded rectangle "
                        "(GUESS: not in the public documentation)\n");
    return CGPathCreateWithRoundedRect(rect, cornerWidth, cornerHeight, transform);
}

CGPathRef CGPathCreateCopyByDashingPath(CGPathRef path, const CGAffineTransform *transform, CGFloat phase,
    const CGFloat *lengths, size_t count)
{
    return (CGPathRef)O2PathCreateCopyByDashingPath((O2PathRef)path, O2AffineTransformPtrFromCG(transform), phase,
        lengths, count);
}

CGPathRef CGPathCreateCopyByStrokingPath(CGPathRef path,
    const CGAffineTransform *transform, CGFloat width, CGLineCap cap,
    CGLineJoin join, CGFloat miterLimit)
{
    return (CGPathRef)O2PathCreateCopyByStrokingPath((O2PathRef)path,
        O2AffineTransformPtrFromCG(transform), width, cap, join, miterLimit);
}

// Boolean operations, flattening and the intersection test work on polylines: every curve is replaced by line
// segments first, so unlike macOS the results contain no curves where the inputs had them. The segments stay
// within kFlatness of the curve (0.01 user space units), or within a thousandth of the size of the larger input if
// that is smaller, and a curve is cut into at most kMaxCurveSegments segments (a curve that needs more is
// flattened more coarsely). The geometry is in CGPathClipper.c.
static const double kFlatness = 0.01;
static const double kRelativeFlatness = 1e-3;
static const int kMaxCurveSegments = 4096;

typedef struct {
    CGClipShape shape;
    size_t lineCapacity, pointCapacity; // of `shape.lines` and of the points of its last line
    CGPoint start, current;
    bool inLine, hasCurrentPoint, failed;
    double tolerance;
} Flattener;

static void flattenerAddPoint(Flattener *f, CGPoint p) {
    // coordinates beyond 1e30 would overflow the clipper's products
    if (f->failed || !(fabs(p.x) < 1e30) || !(fabs(p.y) < 1e30)) {
        f->failed = true;
        return;
    }
    CGClipPolyline *line = &f->shape.lines[f->shape.count - 1];
    if (line->count == f->pointCapacity) {
        size_t capacity = f->pointCapacity ? f->pointCapacity * 2 : 16;
        CGClipPoint *grown = realloc(line->points, capacity * sizeof(CGClipPoint));
        if (grown == NULL) {
            f->failed = true;
            return;
        }
        line->points = grown;
        f->pointCapacity = capacity;
    }
    line->points[line->count++] = (CGClipPoint){ p.x, p.y };
    f->current = p;
}

static void flattenerBeginLine(Flattener *f, CGPoint p) {
    if (f->shape.count == f->lineCapacity) {
        size_t capacity = f->lineCapacity ? f->lineCapacity * 2 : 8;
        CGClipPolyline *grown = realloc(f->shape.lines, capacity * sizeof(CGClipPolyline));
        if (grown == NULL) {
            f->failed = true;
            return;
        }
        f->shape.lines = grown;
        f->lineCapacity = capacity;
    }
    f->shape.lines[f->shape.count++] = (CGClipPolyline){ NULL, 0, false };
    f->pointCapacity = 0;
    f->start = p;
    f->inLine = f->hasCurrentPoint = true;
    flattenerAddPoint(f, p);
}

// Cubic Bezier curve in n equal steps of the parameter: the distance from the curve is at most 1/8 n^2 times the
// largest second derivative, which is 6 times the larger second difference of the control points.
static void flattenerAddCubic(Flattener *f, CGPoint p0, CGPoint p1, CGPoint p2, CGPoint p3) {
    double d1 = hypot(p0.x - 2 * p1.x + p2.x, p0.y - 2 * p1.y + p2.y);
    double d2 = hypot(p1.x - 2 * p2.x + p3.x, p1.y - 2 * p2.y + p3.y);
    double wanted = ceil(sqrt(0.75 * fmax(d1, d2) / f->tolerance));
    int n = isfinite(wanted) ? (int)fmin(fmax(wanted, 1), kMaxCurveSegments) : kMaxCurveSegments;
    for (int i = 1; i < n; i++) {
        double t = (double)i / n, u = 1 - t;
        double a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
        flattenerAddPoint(f, CGPointMake(a * p0.x + b * p1.x + c * p2.x + d * p3.x,
                                         a * p0.y + b * p1.y + c * p2.y + d * p3.y));
    }
    flattenerAddPoint(f, p3);
}

static void flattenerApply(void *info, const CGPathElement *element) {
    Flattener *f = info;
    const CGPoint *p = element->points;
    if (element->type == kCGPathElementMoveToPoint) {
        flattenerBeginLine(f, p[0]);
        return;
    }
    if (element->type == kCGPathElementCloseSubpath) {
        if (f->inLine)
            f->shape.lines[f->shape.count - 1].closed = true;
        f->inLine = false;
        f->current = f->start;
        return;
    }
    if (!f->inLine && !f->hasCurrentPoint) { // drawing with no current point starts at the end point
        flattenerBeginLine(f, p[element->type == kCGPathElementAddCurveToPoint ? 2 :
                                element->type == kCGPathElementAddQuadCurveToPoint ? 1 : 0]);
        return;
    }
    if (!f->inLine) // drawing on after a close continues from the start of the closed subpath
        flattenerBeginLine(f, f->current);
    if (f->failed)
        return;
    CGPoint from = f->current;
    switch (element->type) {
    case kCGPathElementAddLineToPoint:
        flattenerAddPoint(f, p[0]);
        break;
    case kCGPathElementAddQuadCurveToPoint:
        flattenerAddCubic(f, from, CGPointMake(from.x + 2 * (p[0].x - from.x) / 3, from.y + 2 * (p[0].y - from.y) / 3),
                          CGPointMake(p[1].x + 2 * (p[0].x - p[1].x) / 3, p[1].y + 2 * (p[0].y - p[1].y) / 3), p[1]);
        break;
    case kCGPathElementAddCurveToPoint:
        flattenerAddCubic(f, from, p[0], p[1], p[2]);
        break;
    default:
        break;
    }
}

// false when a coordinate is not finite or memory runs out; `shape` is then empty
static bool flattenPath(CGPathRef path, double tolerance, CGClipShape *shape) {
    Flattener f = { .tolerance = tolerance };
    CGPathApply(path, &f, flattenerApply);
    if (f.failed) {
        CGClipShapeFree(&f.shape);
        return false;
    }
    *shape = f.shape;
    return true;
}

static CGPathRef pathFromShape(const CGClipShape *shape) {
    CGMutablePathRef path = CGPathCreateMutable();
    for (size_t i = 0; i < shape->count; i++) {
        const CGClipPolyline *line = &shape->lines[i];
        for (size_t j = 0; j < line->count; j++) {
            if (j == 0)
                CGPathMoveToPoint(path, NULL, line->points[j].x, line->points[j].y);
            else
                CGPathAddLineToPoint(path, NULL, line->points[j].x, line->points[j].y);
        }
        if (line->closed)
            CGPathCloseSubpath(path);
    }
    return path;
}

static double flatnessFor(CGPathRef path, CGPathRef other) {
    CGRect box = CGPathGetBoundingBox(path), otherBox = other ? CGPathGetBoundingBox(other) : CGRectZero;
    double extent = fmax(fmax(box.size.width, box.size.height), fmax(otherBox.size.width, otherBox.size.height));
    return extent > 0 ? fmin(kFlatness, extent * kRelativeFlatness) : kFlatness;
}

// `other` may be NULL, an empty region. NULL for a NULL `path` or an input that cannot be flattened.
static CGPathRef filledPathByOperation(CGPathRef path, CGPathRef other, CGClipOperation op, bool evenOdd) {
    if (path == NULL)
        return NULL;
    double tolerance = flatnessFor(path, other);
    CGClipShape a = { NULL, 0 }, b = { NULL, 0 }, result = { NULL, 0 };
    CGPathRef out = NULL;
    if (flattenPath(path, tolerance, &a) && (other == NULL || flattenPath(other, tolerance, &b)) &&
        CGClipFill(&a, other ? &b : NULL, op, evenOdd, &result))
        out = pathFromShape(&result);
    CGClipShapeFree(&a);
    CGClipShapeFree(&b);
    CGClipShapeFree(&result);
    return out;
}

CGPathRef CGPathCreateCopyByUnioningPath(CGPathRef path, CGPathRef maskPath, bool evenOddFillRule) {
    return maskPath ? filledPathByOperation(path, maskPath, kCGClipUnion, evenOddFillRule) : NULL;
}

CGPathRef CGPathCreateCopyByIntersectingPath(CGPathRef path, CGPathRef maskPath, bool evenOddFillRule) {
    return maskPath ? filledPathByOperation(path, maskPath, kCGClipIntersection, evenOddFillRule) : NULL;
}

CGPathRef CGPathCreateCopyBySubtractingPath(CGPathRef path, CGPathRef maskPath, bool evenOddFillRule) {
    return maskPath ? filledPathByOperation(path, maskPath, kCGClipDifference, evenOddFillRule) : NULL;
}

CGPathRef CGPathCreateCopyBySymmetricDifferenceOfPath(CGPathRef path, CGPathRef maskPath, bool evenOddFillRule) {
    return maskPath ? filledPathByOperation(path, maskPath, kCGClipSymmetricDifference, evenOddFillRule) : NULL;
}

CGPathRef CGPathCreateCopyByNormalizing(CGPathRef path, bool evenOddFillRule) {
    return filledPathByOperation(path, NULL, kCGClipUnion, evenOddFillRule);
}

static CGPathRef lineByClipping(CGPathRef path, CGPathRef maskPath, bool evenOdd, bool keepInside) {
    if (path == NULL || maskPath == NULL)
        return NULL;
    double tolerance = flatnessFor(path, maskPath);
    CGClipShape lines = { NULL, 0 }, mask = { NULL, 0 }, result = { NULL, 0 };
    CGPathRef out = NULL;
    if (flattenPath(path, tolerance, &lines) && flattenPath(maskPath, tolerance, &mask) &&
        CGClipLines(&lines, &mask, evenOdd, keepInside, &result))
        out = pathFromShape(&result);
    CGClipShapeFree(&lines);
    CGClipShapeFree(&mask);
    CGClipShapeFree(&result);
    return out;
}

CGPathRef CGPathCreateCopyOfLineBySubtractingPath(CGPathRef path, CGPathRef maskPath, bool evenOddFillRule) {
    return lineByClipping(path, maskPath, evenOddFillRule, false);
}

CGPathRef CGPathCreateCopyOfLineByIntersectingPath(CGPathRef path, CGPathRef maskPath, bool evenOddFillRule) {
    return lineByClipping(path, maskPath, evenOddFillRule, true);
}

CGPathRef CGPathCreateCopyByFlattening(CGPathRef path, CGFloat flatteningThreshold) {
    CGClipShape shape = { NULL, 0 };
    CGPathRef out = NULL;
    // QUIRK: every threshold gives a path. A negative one counts as its magnitude, 0 gives the most segments a curve can
    // have, and an infinite one or NaN a single segment per curve. Not documented. Evidence: black-box observation on
    // macOS 26.7.3 (tier 2). Test: flattening() in tests/coregraphics-path-boolean.m
    double tolerance = isnan(flatteningThreshold) ? INFINITY : fabs(flatteningThreshold);
    if (path != NULL && flattenPath(path, tolerance, &shape))
        out = pathFromShape(&shape);
    CGClipShapeFree(&shape);
    return out;
}

// Touching is not intersecting: two filled regions that share only a point or an edge have an intersection
// without area, which is empty. (macOS's answer for that case is not documented.)
// A path the clipper cannot process (out of memory) does not intersect anything here.
bool CGPathIntersectsPath(CGPathRef path1, CGPathRef path2, bool evenOddFillRule) {
    if (path1 == NULL || path2 == NULL || CGPathIsEmpty(path1) || CGPathIsEmpty(path2))
        return false;
    CGRect box1 = CGPathGetBoundingBox(path1), box2 = CGPathGetBoundingBox(path2);
    if (box1.origin.x > CGRectGetMaxX(box2) || box2.origin.x > CGRectGetMaxX(box1) ||
        box1.origin.y > CGRectGetMaxY(box2) || box2.origin.y > CGRectGetMaxY(box1))
        return false;
    CGPathRef both = filledPathByOperation(path1, path2, kCGClipIntersection, evenOddFillRule);
    bool intersects = both != NULL && !CGPathIsEmpty(both);
    CGPathRelease(both);
    return intersects;
}

static double ringArea(const CGClipPolyline *ring) {
    double area = 0;
    for (size_t i = 0; i < ring->count; i++) {
        CGClipPoint a = ring->points[i], b = ring->points[(i + 1) % ring->count];
        area += (a.x * b.y - b.x * a.y) / 2;
    }
    return area;
}

// The normalized path splits into counterclockwise outer rings and clockwise holes. A hole belongs to the smallest
// outer ring that contains it. (What macOS counts as a component when regions touch at a point is not documented;
// here every outer ring is one.)
CFArrayRef CGPathCreateSeparateComponents(CGPathRef path, bool evenOddFillRule) {
    CGPathRef normalized = CGPathCreateCopyByNormalizing(path, evenOddFillRule);
    if (normalized == NULL)
        return NULL;
    CGClipShape rings = { NULL, 0 };
    CGMutablePathRef *components = NULL;
    CGPathRef *outlines = NULL;
    double *areas = NULL;
    CFMutableArrayRef result = NULL;
    if (flattenPath(normalized, kFlatness, &rings)) {
        components = calloc(rings.count + 1, sizeof(*components));
        outlines = calloc(rings.count + 1, sizeof(*outlines));
        areas = calloc(rings.count + 1, sizeof(*areas));
    }
    if (components != NULL && outlines != NULL && areas != NULL) {
        for (size_t i = 0; i < rings.count; i++) {
            areas[i] = ringArea(&rings.lines[i]);
            if (areas[i] > 0) {
                CGClipShape one = { &rings.lines[i], 1 };
                components[i] = (CGMutablePathRef)pathFromShape(&one);
                outlines[i] = components[i];
            }
        }
        for (size_t h = 0; h < rings.count; h++) {
            if (areas[h] > 0)
                continue;
            CGClipPoint a = rings.lines[h].points[0], b = rings.lines[h].points[1];
            CGPoint inside = CGPointMake((a.x + b.x) / 2, (a.y + b.y) / 2);
            size_t parent = SIZE_MAX;
            for (size_t o = 0; o < rings.count; o++)
                if (outlines[o] != NULL && (parent == SIZE_MAX || areas[o] < areas[parent]) &&
                    CGPathContainsPoint(outlines[o], NULL, inside, false))
                    parent = o;
            if (parent != SIZE_MAX) {
                CGClipShape hole = { &rings.lines[h], 1 };
                CGPathRef holePath = pathFromShape(&hole);
                CGPathAddPath(components[parent], NULL, holePath);
                CGPathRelease(holePath);
            }
        }
        result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        for (size_t i = 0; result != NULL && i < rings.count; i++)
            if (components[i] != NULL)
                CFArrayAppendValue(result, components[i]);
    }
    for (size_t i = 0; components != NULL && i < rings.count; i++)
        CGPathRelease(components[i]);
    free(components);
    free(outlines);
    free(areas);
    CGClipShapeFree(&rings);
    CGPathRelease(normalized);
    return result;
}
