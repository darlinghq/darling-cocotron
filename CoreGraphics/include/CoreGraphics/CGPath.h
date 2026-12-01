#ifndef CGPATH_H
#define CGPATH_H

/* Copyright(c) 2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files(the "Software"), to deal in the
Software without restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the
Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <CoreGraphics/CGAffineTransform.h>
#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CoreGraphicsExport.h>

typedef CF_ENUM(int32_t, CGLineCap) {
    kCGLineCapButt,
    kCGLineCapRound,
    kCGLineCapSquare,
};

typedef CF_ENUM(int32_t, CGLineJoin) {
    kCGLineJoinMiter,
    kCGLineJoinRound,
    kCGLineJoinBevel,
};

typedef CF_ENUM(int32_t, CGPathElementType) {
    kCGPathElementMoveToPoint,
    kCGPathElementAddLineToPoint,
    kCGPathElementAddQuadCurveToPoint,
    kCGPathElementAddCurveToPoint,
    kCGPathElementCloseSubpath,
};

typedef struct {
    CGPathElementType type;
    CGPoint *points;
} CGPathElement;

typedef void (*CGPathApplierFunction)(void *info, const CGPathElement *element);

// DARLING: SDK consumers get the struct tag macOS's SDK has, which code that
// forward-declares the type relies on; Darling's own build keeps its own.
#ifdef DARLING
typedef struct CF_BRIDGED_TYPE(id) O2MutablePath *CGPathRef;
typedef struct CF_BRIDGED_TYPE(id) O2MutablePath *CGMutablePathRef;
#else
typedef const struct CF_BRIDGED_TYPE(id) CGPath *CGPathRef;
typedef struct CF_BRIDGED_MUTABLE_TYPE(id) CGPath *CGMutablePathRef;
#endif

CF_IMPLICIT_BRIDGING_ENABLED
CF_ASSUME_NONNULL_BEGIN

COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByStrokingPath(CGPathRef path,
    const CGAffineTransform * _Nullable transform, CGFloat width, CGLineCap cap,
    CGLineJoin join, CGFloat miterLimit);

COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByDashingPath(CGPathRef path,
    const CGAffineTransform * _Nullable transform, CGFloat phase,
    const CGFloat * _Nullable lengths, size_t count);

COREGRAPHICS_EXPORT void CGPathRelease(CGPathRef self);
COREGRAPHICS_EXPORT CGPathRef CGPathRetain(CGPathRef self);

COREGRAPHICS_EXPORT bool CGPathEqualToPath(CGPathRef self, CGPathRef other);
COREGRAPHICS_EXPORT CGRect CGPathGetBoundingBox(CGPathRef self);
COREGRAPHICS_EXPORT CGPoint CGPathGetCurrentPoint(CGPathRef self);
COREGRAPHICS_EXPORT bool CGPathIsEmpty(CGPathRef self);
COREGRAPHICS_EXPORT bool CGPathIsRect(CGPathRef _Nullable self, CGRect * _Nullable rect);
COREGRAPHICS_EXPORT void CGPathApply(CGPathRef _Nullable self, void * _Nullable info,
                                     CGPathApplierFunction _Nullable function);
COREGRAPHICS_EXPORT CGMutablePathRef CGPathCreateMutableCopy(CGPathRef self);
COREGRAPHICS_EXPORT CGPathRef CGPathCreateCopy(CGPathRef self);
COREGRAPHICS_EXPORT bool CGPathContainsPoint(CGPathRef self,
                                             const CGAffineTransform * _Nullable xform,
                                             CGPoint point, bool evenOdd);

COREGRAPHICS_EXPORT CGMutablePathRef CGPathCreateMutable(void)
    CF_SWIFT_NAME(CGMutablePath.init());

COREGRAPHICS_EXPORT void CGPathMoveToPoint(CGMutablePathRef self,
                                           const CGAffineTransform * _Nullable xform,
                                           CGFloat x, CGFloat y);
COREGRAPHICS_EXPORT void CGPathAddLineToPoint(CGMutablePathRef self,
                                              const CGAffineTransform * _Nullable xform,
                                              CGFloat x, CGFloat y);
COREGRAPHICS_EXPORT void CGPathAddCurveToPoint(CGMutablePathRef self,
                                               const CGAffineTransform * _Nullable xform,
                                               CGFloat cp1x, CGFloat cp1y,
                                               CGFloat cp2x, CGFloat cp2y,
                                               CGFloat x, CGFloat y);
COREGRAPHICS_EXPORT void
CGPathAddQuadCurveToPoint(CGMutablePathRef self, const CGAffineTransform * _Nullable xform,
                          CGFloat cpx, CGFloat cpy, CGFloat x, CGFloat y);
COREGRAPHICS_EXPORT void CGPathCloseSubpath(CGMutablePathRef self)
    CF_SWIFT_NAME(CGMutablePath.closeSubpath(self:));

COREGRAPHICS_EXPORT void CGPathAddLines(CGMutablePathRef self,
                                        const CGAffineTransform * _Nullable xform,
                                        const CGPoint *points, size_t count);
COREGRAPHICS_EXPORT void CGPathAddRect(CGMutablePathRef self,
                                       const CGAffineTransform * _Nullable xform,
                                       CGRect rect);
COREGRAPHICS_EXPORT void CGPathAddRoundedRect(CGMutablePathRef path,
                                              const CGAffineTransform * _Nullable transform,
                                              CGRect rect, CGFloat cornerWidth,
                                              CGFloat cornerHeight);
COREGRAPHICS_EXPORT void CGPathAddRects(CGMutablePathRef self,
                                        const CGAffineTransform * _Nullable xform,
                                        const CGRect *rects, size_t count);

COREGRAPHICS_EXPORT void CGPathAddArc(CGMutablePathRef self,
                                      const CGAffineTransform * _Nullable xform, CGFloat x,
                                      CGFloat y, CGFloat radius,
                                      CGFloat startRadian, CGFloat endRadian,
                                      bool clockwise);
COREGRAPHICS_EXPORT void CGPathAddRelativeArc(CGMutablePathRef self,
                                              const CGAffineTransform * _Nullable xform, CGFloat x,
                                              CGFloat y, CGFloat radius,
                                              CGFloat startAngle, CGFloat delta);
COREGRAPHICS_EXPORT void CGPathAddArcToPoint(CGMutablePathRef self,
                                             const CGAffineTransform * _Nullable xform,
                                             CGFloat tx1, CGFloat ty1,
                                             CGFloat tx2, CGFloat ty2,
                                             CGFloat radius);

COREGRAPHICS_EXPORT void CGPathAddEllipseInRect(CGMutablePathRef self,
                                                const CGAffineTransform * _Nullable xform,
                                                CGRect rect);

COREGRAPHICS_EXPORT void CGPathAddPath(CGMutablePathRef self,
                                       const CGAffineTransform * _Nullable xform,
                                       CGPathRef other);

COREGRAPHICS_EXPORT CGPathRef
CGPathCreateWithEllipseInRect(CGRect rect, const CGAffineTransform * _Nullable transform)
    CF_SWIFT_NAME(CGPath.init(ellipseIn:transform:));

COREGRAPHICS_EXPORT CGPathRef
CGPathCreateWithRect(CGRect rect, const CGAffineTransform * _Nullable transform)
    CF_SWIFT_NAME(CGPath.init(rect:transform:));

COREGRAPHICS_EXPORT CGPathRef CGPathCreateWithRoundedRect(
        CGRect rect, CGFloat cornerWidth, CGFloat cornerHeight,
        const CGAffineTransform * _Nullable transform)
    CF_SWIFT_NAME(CGPath.init(roundedRect:cornerWidth:cornerHeight:transform:));

COREGRAPHICS_EXPORT CGRect CGPathGetPathBoundingBox(CGPathRef path);

COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByTransformingPath(
        CGPathRef _Nullable path, const CGAffineTransform * _Nullable transform)
    CF_SWIFT_NAME(CGPath.copy(self:using:));

COREGRAPHICS_EXPORT CGMutablePathRef _Nullable CGPathCreateMutableCopyByTransformingPath(
        CGPathRef _Nullable path, const CGAffineTransform * _Nullable transform)
    CF_SWIFT_NAME(CGPath.mutableCopy(self:using:));

// Boolean operations (macOS 10.15 and later). Each takes the fill rule that decides what is inside of both paths
// (`evenOddFillRule`: even-odd, otherwise nonzero winding) and returns a new path, which the caller releases, or
// NULL if an argument is NULL, has a coordinate that is not finite (or beyond 1e30), or cannot be processed (out of
// memory, or geometry too degenerate for the clipper to resolve). DARLING: the result consists of line segments:
// curves are flattened first (see CGPath.m for the tolerance), where macOS keeps them.
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByUnioningPath(
        CGPathRef _Nullable path, CGPathRef _Nullable maskPath, bool evenOddFillRule);
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByIntersectingPath(
        CGPathRef _Nullable path, CGPathRef _Nullable maskPath, bool evenOddFillRule);
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyBySubtractingPath(
        CGPathRef _Nullable path, CGPathRef _Nullable maskPath, bool evenOddFillRule);
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyBySymmetricDifferenceOfPath(
        CGPathRef _Nullable path, CGPathRef _Nullable maskPath, bool evenOddFillRule);
// The lines of `path` (its subpaths, filled or not) that lie outside / inside of the region of `maskPath`.
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyOfLineBySubtractingPath(
        CGPathRef _Nullable path, CGPathRef _Nullable maskPath, bool evenOddFillRule);
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyOfLineByIntersectingPath(
        CGPathRef _Nullable path, CGPathRef _Nullable maskPath, bool evenOddFillRule);
// The same region without self-intersections or overlapping subpaths: boundaries that run counterclockwise (in a
// y-up space), holes clockwise.
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByNormalizing(
        CGPathRef _Nullable path, bool evenOddFillRule);
// An array of paths, one for each outer boundary of the normalized path with the holes inside it.
COREGRAPHICS_EXPORT CFArrayRef _Nullable CGPathCreateSeparateComponents(
        CGPathRef _Nullable path, bool evenOddFillRule);
// Whether the filled regions of the two paths overlap.
COREGRAPHICS_EXPORT bool CGPathIntersectsPath(
        CGPathRef _Nullable path1, CGPathRef _Nullable path2, bool evenOddFillRule);
// The path with every curve replaced by line segments that stay within `flatteningThreshold` of it (using at most
// 4096 segments per curve; NULL if the threshold is not a positive number).
COREGRAPHICS_EXPORT CGPathRef _Nullable CGPathCreateCopyByFlattening(
        CGPathRef _Nullable path, CGFloat flatteningThreshold);

// Private: not in the public documentation (GUESS, see CGPath.m).
COREGRAPHICS_EXPORT CGPathRef CGPathCreateWithContinuousRoundedRect(
        CGRect rect, CGFloat cornerWidth, CGFloat cornerHeight,
        const CGAffineTransform * _Nullable transform);

// Private: not in the public documentation (GUESS, see CGPath.m).
COREGRAPHICS_EXPORT size_t CGPathGetNumberOfElements(CGPathRef _Nullable path);
COREGRAPHICS_EXPORT size_t CGPathGetNumberOfPoints(CGPathRef _Nullable path);

#if __has_feature(blocks)
typedef void (^CGPathApplyBlock)(const CGPathElement *element);
typedef void (^CGPathApplyStoppableBlock)(const CGPathElement *element, bool *stop);

COREGRAPHICS_EXPORT void CGPathApplyWithBlock(CGPathRef path,
                                              CF_NOESCAPE CGPathApplyBlock block)
    CF_SWIFT_NAME(CGPath.applyWithBlock(self:_:));

// Private (GUESS, see CGPath.m): like CGPathApplyWithBlock, and the block can set *stop to end the walk early.
COREGRAPHICS_EXPORT void CGPathApplyWithBlock2(CGPathRef _Nullable path,
                                               CF_NOESCAPE CGPathApplyStoppableBlock block);
#endif

CF_ASSUME_NONNULL_END
CF_IMPLICIT_BRIDGING_DISABLED

#endif /* CGPATH_H */
