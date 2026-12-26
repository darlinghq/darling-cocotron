// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef ONYX2D_VGPATH_FILL_MOCK_H
#define ONYX2D_VGPATH_FILL_MOCK_H

#include <float.h>
#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef int BOOL;
#define YES 1
#define NO 0

#ifdef __LP64__
typedef double O2Float;
#else
typedef float O2Float;
#endif

typedef struct {
    O2Float x;
    O2Float y;
} O2Point;

typedef struct {
    O2Float a, b, c, d, tx, ty;
} O2AffineTransform;

static inline O2Point O2PointMake(O2Float x, O2Float y) {
    O2Point p = {x, y};
    return p;
}

static inline O2Point O2PointApplyAffineTransform(O2Point p,
                                                  O2AffineTransform t)
{
    O2Point r = {t.a * p.x + t.c * p.y + t.tx, t.b * p.x + t.d * p.y + t.ty};
    return r;
}

static inline O2Point Vector2Subtract(O2Point v1, O2Point v2) {
    return O2PointMake(v1.x - v2.x, v1.y - v2.y);
}

static inline O2Float Vector2Dot(O2Point v1, O2Point v2) {
    return v1.x * v2.x + v1.y * v2.y;
}

#ifndef MAX
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#endif

static inline O2Float RI_MAX(O2Float a, O2Float b) {
    return (a > b) ? a : b;
}

static inline O2Float RI_MIN(O2Float a, O2Float b) {
    return (a < b) ? a : b;
}

static inline O2Float RI_CLAMP(O2Float a, O2Float l, O2Float h) {
    if (a != a)
        return l;
    return (a < l) ? l : (a > h) ? h : a;
}

#define RI_ASSERT(x) ((void) 0)
#define RI_FLOAT_MAX FLT_MAX
#define VG_CURVE_TOLERANCE ((O2Float) 1 / 32)
#define VG_CURVE_MAX_SEGMENTS 256

typedef enum {
    kO2PathElementMoveToPoint = 0,
    kO2PathElementAddLineToPoint = 1,
    kO2PathElementAddQuadCurveToPoint = 2,
    kO2PathElementAddCurveToPoint = 3,
    kO2PathElementCloseSubpath = 4,
} O2PathElementType;

enum VertexFlags {
    START_SUBPATH = (1 << 0),
    END_SUBPATH = (1 << 1),
    START_SEGMENT = (1 << 2),
    END_SEGMENT = (1 << 3),
    CLOSE_SUBPATH = (1 << 4),
    IMPLICIT_CLOSE_SUBPATH = (1 << 5)
};

typedef struct Vertex {
    O2Point userPosition;
    O2Point userTangent;
    double pathLength;
    unsigned int flags;
} Vertex;

typedef struct VertexIndex {
    int start;
    int end;
} VertexIndex;

typedef struct O2Path {
    unsigned char *elements;
    unsigned elementCount;
    unsigned elementCap;
    O2Point *points;
    unsigned pointCount;
    unsigned pointCap;
} O2Path;

typedef struct VGPath {
    O2Path *_path;
    int _vertexCount;
    int _vertexCapacity;
    Vertex *_vertices;
    int _segmentToVertexCapacity;
    VertexIndex *_segmentToVertex;
    O2Float m_userMinx;
    O2Float m_userMiny;
    O2Float m_userMaxx;
    O2Float m_userMaxy;
    O2Float _tessellationScale;
} VGPath;

typedef struct {
    O2Point v0;
    O2Point v1;
} MockEdge;

typedef struct O2Context_builtin {
    MockEdge *edges;
    size_t count;
    size_t cap;
    int recordEdges;
} O2Context_builtin;

static size_t gMockMallocs = 0;
static size_t gMockReallocs = 0;
static size_t gMockFrees = 0;
static int gFailReallocAt = -1;

static inline void reset_alloc_counts(void) {
    gMockMallocs = 0;
    gMockReallocs = 0;
    gMockFrees = 0;
    gFailReallocAt = -1;
}

static inline void *NSZoneMalloc(void *zone, size_t size) {
    (void) zone;
    gMockMallocs++;
    return malloc(size);
}

static inline void *NSZoneRealloc(void *zone, void *ptr, size_t size) {
    (void) zone;
    if (gFailReallocAt == 0)
        return NULL;
    if (gFailReallocAt > 0)
        gFailReallocAt--;
    gMockReallocs++;
    return realloc(ptr, size);
}

static inline void NSZoneFree(void *zone, void *ptr) {
    (void) zone;
    gMockFrees++;
    free(ptr);
}

static inline unsigned O2PathNumberOfElements(O2Path *p) {
    return p->elementCount;
}

static inline const unsigned char *O2PathElements(O2Path *p) {
    return p->elements;
}

static inline const O2Point *O2PathPoints(O2Path *p) {
    return p->points;
}

static inline void O2DContextAddEdge(O2Context_builtin *ctx, const O2Point v0,
                                     const O2Point v1)
{
    if (v0.y == v1.y)
        return;
    if (!ctx->recordEdges) {
        ctx->count++;
        return;
    }
    if (ctx->count == ctx->cap) {
        size_t newCap = ctx->cap ? ctx->cap * 2 : 64;
        ctx->edges = realloc(ctx->edges, newCap * sizeof(MockEdge));
        ctx->cap = newCap;
    }
    ctx->edges[ctx->count].v0 = v0;
    ctx->edges[ctx->count].v1 = v1;
    ctx->count++;
}

static inline void path_init(O2Path *p) {
    memset(p, 0, sizeof(*p));
}

static inline void path_free(O2Path *p) {
    free(p->elements);
    free(p->points);
    memset(p, 0, sizeof(*p));
}

static inline void path_push_elem(O2Path *p, unsigned char e) {
    if (p->elementCount == p->elementCap) {
        p->elementCap = p->elementCap ? p->elementCap * 2 : 16;
        p->elements = realloc(p->elements, p->elementCap);
    }
    p->elements[p->elementCount++] = e;
}

static inline void path_push_pt(O2Path *p, O2Float x, O2Float y) {
    if (p->pointCount == p->pointCap) {
        p->pointCap = p->pointCap ? p->pointCap * 2 : 32;
        p->points = realloc(p->points, p->pointCap * sizeof(O2Point));
    }
    p->points[p->pointCount++] = O2PointMake(x, y);
}

static inline void path_move(O2Path *p, O2Float x, O2Float y) {
    path_push_elem(p, kO2PathElementMoveToPoint);
    path_push_pt(p, x, y);
}

static inline void path_line(O2Path *p, O2Float x, O2Float y) {
    path_push_elem(p, kO2PathElementAddLineToPoint);
    path_push_pt(p, x, y);
}

static inline void path_quad(O2Path *p, O2Float cx, O2Float cy, O2Float x,
                             O2Float y)
{
    path_push_elem(p, kO2PathElementAddQuadCurveToPoint);
    path_push_pt(p, cx, cy);
    path_push_pt(p, x, y);
}

static inline void path_cubic(O2Path *p, O2Float c1x, O2Float c1y, O2Float c2x,
                              O2Float c2y, O2Float x, O2Float y)
{
    path_push_elem(p, kO2PathElementAddCurveToPoint);
    path_push_pt(p, c1x, c1y);
    path_push_pt(p, c2x, c2y);
    path_push_pt(p, x, y);
}

static inline void path_close(O2Path *p) {
    path_push_elem(p, kO2PathElementCloseSubpath);
}

static inline void mock_vgpath_init_base(VGPath *vp, O2Path *p) {
    memset(vp, 0, sizeof(*vp));
    vp->_path = p;
    vp->_vertexCapacity = 2;
    vp->_vertices = NSZoneMalloc(NULL, 2 * sizeof(Vertex));
    vp->_segmentToVertexCapacity = 2;
    vp->_segmentToVertex = NSZoneMalloc(NULL, 2 * sizeof(VertexIndex));
}

static inline void mock_vgpath_init_opt(VGPath *vp, O2Path *p) {
    memset(vp, 0, sizeof(*vp));
    vp->_path = p;
}

static inline void mock_vgpath_free(VGPath *vp) {
    if (vp->_vertices != NULL)
        NSZoneFree(NULL, vp->_vertices);
    if (vp->_segmentToVertex != NULL)
        NSZoneFree(NULL, vp->_segmentToVertex);
    vp->_vertices = NULL;
    vp->_segmentToVertex = NULL;
}

static inline void build_rounded_rect(O2Path *p, O2Float x, O2Float y,
                                      O2Float w, O2Float h, O2Float r)
{
    O2Float k = r * (O2Float) 0.552284749831;
    path_move(p, x + r, y);
    path_line(p, x + w - r, y);
    path_cubic(p, x + w - r + k, y, x + w, y + r - k, x + w, y + r);
    path_line(p, x + w, y + h - r);
    path_cubic(p, x + w, y + h - r + k, x + w - r + k, y + h, x + w - r, y + h);
    path_line(p, x + r, y + h);
    path_cubic(p, x + r - k, y + h, x, y + h - r + k, x, y + h - r);
    path_line(p, x, y + r);
    path_cubic(p, x, y + r - k, x + r - k, y, x + r, y);
    path_close(p);
}

#endif
