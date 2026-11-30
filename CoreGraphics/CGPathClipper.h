/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// Boolean operations on polygons and polylines, the geometry under CGPathCreateCopyByUnioningPath() and its
// relatives. Plain C on plain double points so that it can be tested on the host without CoreGraphics.
#ifndef CGPATHCLIPPER_H
#define CGPATHCLIPPER_H

#include <stdbool.h>
#include <stddef.h>

typedef struct {
    double x, y;
} CGClipPoint;

// One run of points. For fills every run is a polygon that closes itself, whatever `closed` says.
typedef struct {
    CGClipPoint *points;
    size_t count;
    bool closed;
} CGClipPolyline;

typedef struct {
    CGClipPolyline *lines;
    size_t count;
} CGClipShape;

typedef enum {
    kCGClipUnion,
    kCGClipIntersection,
    kCGClipDifference,
    kCGClipSymmetricDifference,
} CGClipOperation;

// The region where `op` of the regions a and b holds, as non-overlapping polygons: outer boundaries run
// counterclockwise and holes clockwise, so the nonzero and even-odd rules fill the result alike. Each input is
// resolved to a region with `evenOdd` first. `b` may be NULL for an empty region (with kCGClipUnion this
// normalizes `a`). Returns false when memory runs out or the geometry is too degenerate to trace; `result` is
// then empty. Free `result` with CGClipShapeFree().
bool CGClipFill(const CGClipShape *a, const CGClipShape *b, CGClipOperation op, bool evenOdd, CGClipShape *result);

// The parts of the polylines in `lines` that lie inside (keepInside) or outside the region of `mask`, as open
// polylines, plus the closed ones that are kept whole. Parts on the border of the mask are not specified.
bool CGClipLines(const CGClipShape *lines, const CGClipShape *mask, bool evenOdd, bool keepInside,
                 CGClipShape *result);

void CGClipShapeFree(CGClipShape *shape);

#endif
