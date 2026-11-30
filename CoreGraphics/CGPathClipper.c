/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// Boolean operations on polygons, in four steps:
//  1. Node: cut every edge of both inputs at every point where it meets another edge, so that edges only touch at
//     their end points. Crossings, T junctions and overlapping collinear edges all come out the same way.
//  2. Merge: snap end points that lie within rounding error of each other together (the cut points of two
//     edges are computed twice and differ in the last bits) and fold edges that coincide into one. An edge keeps,
//     per input, its net count of directed copies along it, which is how much the winding number of that input
//     changes across it.
//  3. Classify: the winding numbers on both sides of an edge come from a ray cast downward from its midpoint over
//     the other edges; the fill rule and the operation turn them into "inside or outside the result" for each
//     side, and an edge with different answers on its two sides is part of the result's border.
//  4. Trace: link the border edges into rings, turning at each vertex into the first border edge clockwise
//     from where we came, which keeps every ring simple and the interior on its left.
// Nothing here relies on how the inputs are laid out, so touching, identical and self-intersecting inputs need no
// special cases. The cost is quadratic in the number of edges (every step compares edges pairwise).
// Rounding: points closer than 1e-10 of the largest coordinate count as one point. Geometry thinner than that
// (slivers the size of rounding error) may come out wrong; geometry a few ulp wider than that is fine.
#include "CGPathClipper.h"
// A fused multiply-add rounds once where a multiply and a subtract round twice, so orient() would no longer be
// exactly zero for edges that are collinear to the last bit, which the noding relies on (the build also passes
// -ffp-contract=off for compilers that ignore the pragma).
#pragma STDC FP_CONTRACT OFF
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef CGClipPoint Pt;

typedef struct {
    char *data;
    size_t count, cap, size;
} Vec;

#define VEC(T) ((Vec){ .size = sizeof(T) })
#define AT(vec, T, i) (((T *)(vec)->data)[i])

static bool vecPush(Vec *v, const void *item) {
    if (v->count == v->cap) {
        size_t cap = v->cap ? v->cap * 2 : 16;
        void *grown = realloc(v->data, cap * v->size);
        if (grown == NULL)
            return false;
        v->data = grown;
        v->cap = cap;
    }
    memcpy(v->data + v->count++ * v->size, item, v->size);
    return true;
}

static void vecFree(Vec *v) {
    free(v->data);
    *v = (Vec){ .size = v->size };
}

typedef struct {
    Pt a, b;
    int src; // 0 for the first input, 1 for the second
} Seg;

typedef struct {
    size_t seg;
    double t;
    Pt p;
} Split;

typedef struct {
    size_t u, v; // vertex ids, u < v, so the edge points to larger (x, then y)
    int na, nb;  // net count of directed copies of input a / b along u -> v
} Rec;

typedef struct {
    size_t from, to;
} Dir;

static double orient(Pt o, Pt a, Pt b) {
    return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
}

static int lexCompare(Pt a, Pt b) {
    if (a.x != b.x)
        return a.x < b.x ? -1 : 1;
    if (a.y != b.y)
        return a.y < b.y ? -1 : 1;
    return 0;
}

static double along(Seg s, Pt p) {
    double dx = s.b.x - s.a.x, dy = s.b.y - s.a.y;
    return ((p.x - s.a.x) * dx + (p.y - s.a.y) * dy) / (dx * dx + dy * dy);
}

static bool boxesOverlap(Seg s, Seg u) {
    return fmin(s.a.x, s.b.x) <= fmax(u.a.x, u.b.x) && fmin(u.a.x, u.b.x) <= fmax(s.a.x, s.b.x) &&
           fmin(s.a.y, s.b.y) <= fmax(u.a.y, u.b.y) && fmin(u.a.y, u.b.y) <= fmax(s.a.y, s.b.y);
}

// The end points of u that lie inside s: a T junction, or an overlap of collinear edges.
static size_t endpointsOn(Seg s, Seg u, Pt out[2]) {
    size_t n = 0;
    double t;
    if (orient(s.a, s.b, u.a) == 0 && (t = along(s, u.a)) > 0 && t < 1)
        out[n++] = u.a;
    if (orient(s.a, s.b, u.b) == 0 && (t = along(s, u.b)) > 0 && t < 1)
        out[n++] = u.b;
    return n;
}

// Where u crosses s, when the insides of both edges cross. This is computed once for the pair and the point
// is used for both edges: computing it from each side would give two points that differ, for edges that cross at
// a shallow angle, by far more than rounding error.
static bool crossing(Seg s, Seg u, Pt *out) {
    double o1 = orient(s.a, s.b, u.a), o2 = orient(s.a, s.b, u.b);
    double o3 = orient(u.a, u.b, s.a), o4 = orient(u.a, u.b, s.b);
    if (!(((o1 > 0 && o2 < 0) || (o1 < 0 && o2 > 0)) && ((o3 > 0 && o4 < 0) || (o3 < 0 && o4 > 0))))
        return false;
    double t = o3 / (o3 - o4);
    *out = (Pt){ s.a.x + t * (s.b.x - s.a.x), s.a.y + t * (s.b.y - s.a.y) };
    // a point on a vertical or horizontal edge keeps that coordinate exactly, so such edges stay straight
    if (s.a.x == s.b.x || u.a.x == u.b.x)
        out->x = s.a.x == s.b.x ? s.a.x : u.a.x;
    if (s.a.y == s.b.y || u.a.y == u.b.y)
        out->y = s.a.y == s.b.y ? s.a.y : u.a.y;
    return true;
}

static int splitCompare(const void *x, const void *y) {
    const Split *a = x, *b = y;
    if (a->seg != b->seg)
        return a->seg < b->seg ? -1 : 1;
    return a->t < b->t ? -1 : a->t > b->t;
}

// A reproducible displacement of at most `amount` in each coordinate, different for every point of every input.
static Pt jittered(Pt p, double amount, int src, size_t ring, size_t index, unsigned attempt) {
    uint64_t h = (src * 1000003ULL + ring) * 1000003ULL + index + attempt * 0x9E3779B97F4A7C15ULL;
    h = (h ^ (h >> 30)) * 0xBF58476D1CE4E5B9ULL;
    h = (h ^ (h >> 27)) * 0x94D049BB133111EBULL;
    h ^= h >> 31;
    return (Pt){ p.x + amount * ((double)(h & 0xFFFFFFFF) / 2147483648.0 - 1),
                 p.y + amount * ((double)(h >> 32) / 2147483648.0 - 1) };
}

static bool addSegments(Vec *segs, const CGClipShape *shape, int src, double amount, unsigned attempt) {
    for (size_t i = 0; shape != NULL && i < shape->count; i++) {
        const CGClipPolyline *line = &shape->lines[i];
        for (size_t j = 0; line->count >= 2 && j < line->count; j++) {
            size_t k = (j + 1) % line->count;
            Seg s = { jittered(line->points[j], amount, src, i, j, attempt),
                      jittered(line->points[k], amount, src, i, k, attempt), src };
            if (lexCompare(s.a, s.b) != 0 && !vecPush(segs, &s))
                return false;
        }
    }
    return true;
}

// Step 1: the same segments, cut at every meeting point; edges come out as segments in the same direction.
static bool nodeSegments(const Vec *segs, Vec *edges) {
    Vec splits = VEC(Split);
    bool ok = false;
    for (size_t i = 0; i < segs->count; i++) {
        for (size_t j = i + 1; j < segs->count; j++) {
            Seg s = AT(segs, Seg, i), u = AT(segs, Seg, j);
            Pt onS[2], onU[2], cross;
            if (!boxesOverlap(s, u))
                continue;
            size_t nS = endpointsOn(s, u, onS), nU = endpointsOn(u, s, onU);
            bool crosses = crossing(s, u, &cross);
            for (size_t k = 0; k < nS + nU + 2 * crosses; k++) {
                Split split;
                if (k < nS)
                    split = (Split){ i, along(s, onS[k]), onS[k] };
                else if (k < nS + nU)
                    split = (Split){ j, along(u, onU[k - nS]), onU[k - nS] };
                else if (k == nS + nU)
                    split = (Split){ i, along(s, cross), cross };
                else
                    split = (Split){ j, along(u, cross), cross };
                if (!vecPush(&splits, &split))
                    goto done;
            }
        }
    }
    if (splits.count > 0)
        qsort(splits.data, splits.count, sizeof(Split), splitCompare);
    size_t k = 0;
    for (size_t i = 0; i < segs->count; i++) {
        Seg s = AT(segs, Seg, i);
        Pt previous = s.a;
        for (; k < splits.count && AT(&splits, Split, k).seg == i; k++) {
            Seg edge = { previous, AT(&splits, Split, k).p, s.src };
            if (!vecPush(edges, &edge))
                goto done;
            previous = edge.b;
        }
        Seg last = { previous, s.b, s.src };
        if (!vecPush(edges, &last))
            goto done;
    }
    ok = true;
done:
    vecFree(&splits);
    return ok;
}

typedef struct {
    Pt p;
    size_t slot;
} Entry;

static int entryCompare(const void *x, const void *y) {
    const Entry *a = x, *b = y;
    int c = lexCompare(a->p, b->p);
    return c != 0 ? c : (a->slot > b->slot) - (a->slot < b->slot);
}

static int recCompare(const void *x, const void *y) {
    const Rec *a = x, *b = y;
    if (a->u != b->u)
        return a->u < b->u ? -1 : 1;
    return (a->v > b->v) - (a->v < b->v);
}

// Step 2: `verts` gets the distinct points in ascending (x, y) order, `recs` the distinct edges that change the
// winding number of either input.
static bool mergeEdges(const Vec *edges, double eps, Vec *verts, Vec *recs) {
    Vec entries = VEC(Entry);
    size_t *ids = malloc((edges->count * 2 + 1) * sizeof(size_t));
    bool ok = false;
    if (ids == NULL)
        goto done;
    for (size_t i = 0; i < edges->count; i++) {
        Seg e = AT(edges, Seg, i);
        Entry first = { e.a, 2 * i }, second = { e.b, 2 * i + 1 };
        if (!vecPush(&entries, &first) || !vecPush(&entries, &second))
            goto done;
    }
    if (entries.count > 0)
        qsort(entries.data, entries.count, sizeof(Entry), entryCompare);
    for (size_t i = 0; i < entries.count; i++) {
        Entry e = AT(&entries, Entry, i);
        size_t id = verts->count;
        for (size_t j = verts->count; j-- > 0 && AT(verts, Pt, j).x >= e.p.x - eps;) {
            if (fabs(AT(verts, Pt, j).y - e.p.y) <= eps) {
                id = j;
                break;
            }
        }
        if (id == verts->count && !vecPush(verts, &e.p))
            goto done;
        ids[e.slot] = id;
    }
    for (size_t i = 0; i < edges->count; i++) {
        size_t u = ids[2 * i], v = ids[2 * i + 1];
        int sign = 1;
        if (u == v)
            continue;
        if (u > v) {
            size_t t = u;
            u = v;
            v = t;
            sign = -1;
        }
        int src = AT(edges, Seg, i).src;
        Rec r = { u, v, src == 0 ? sign : 0, src == 1 ? sign : 0 };
        if (!vecPush(recs, &r))
            goto done;
    }
    if (recs->count > 0)
        qsort(recs->data, recs->count, sizeof(Rec), recCompare);
    size_t kept = 0;
    for (size_t i = 0; i < recs->count; i++) {
        Rec r = AT(recs, Rec, i);
        if (kept > 0 && AT(recs, Rec, kept - 1).u == r.u && AT(recs, Rec, kept - 1).v == r.v) {
            AT(recs, Rec, kept - 1).na += r.na;
            AT(recs, Rec, kept - 1).nb += r.nb;
        } else {
            AT(recs, Rec, kept++) = r;
        }
    }
    recs->count = kept;
    kept = 0;
    for (size_t i = 0; i < recs->count; i++) {
        if (AT(recs, Rec, i).na != 0 || AT(recs, Rec, i).nb != 0)
            AT(recs, Rec, kept++) = AT(recs, Rec, i);
    }
    recs->count = kept;
    ok = true;
done:
    free(ids);
    vecFree(&entries);
    return ok;
}

static bool inside(int winding, bool evenOdd) {
    return evenOdd ? (winding & 1) != 0 : winding != 0;
}

static bool combine(CGClipOperation op, bool a, bool b) {
    switch (op) {
    case kCGClipUnion:
        return a || b;
    case kCGClipIntersection:
        return a && b;
    case kCGClipDifference:
        return a && !b;
    case kCGClipSymmetricDifference:
        return a != b;
    }
    return false;
}

static int dirCompare(const void *x, const void *y) {
    const Dir *a = x, *b = y;
    if (a->from != b->from)
        return a->from < b->from ? -1 : 1;
    return (a->to > b->to) - (a->to < b->to);
}

// Step 3: the border edges of the result, each pointing so that the result lies on its left.
static bool borderEdges(const Vec *verts, const Vec *recs, CGClipOperation op, bool evenOdd, Vec *dirs) {
    for (size_t i = 0; i < recs->count; i++) {
        Rec e = AT(recs, Rec, i);
        Pt p = AT(verts, Pt, e.u), q = AT(verts, Pt, e.v);
        Pt m = { (p.x + q.x) / 2, (p.y + q.y) / 2 };
        int wa = 0, wb = 0;
        // Edges point toward larger (x, y), so that, as seen from the sheared plane x + epsilon * y that makes
        // vertical edges slant, every edge runs left to right: the left side of e is "above" it.
        for (size_t j = 0; j < recs->count; j++) {
            Rec f = AT(recs, Rec, j);
            Pt fp = AT(verts, Pt, f.u), fq = AT(verts, Pt, f.v);
            // half open in (x, y): a ray through a vertex counts exactly one of its two edges
            if (j != i && lexCompare(fp, m) <= 0 && lexCompare(m, fq) < 0 && orient(fp, fq, m) > 0) {
                wa += f.na;
                wb += f.nb;
            }
        }
        bool belowIn = combine(op, inside(wa, evenOdd), inside(wb, evenOdd));
        bool aboveIn = combine(op, inside(wa + e.na, evenOdd), inside(wb + e.nb, evenOdd));
        if (belowIn == aboveIn)
            continue;
        Dir d = aboveIn ? (Dir){ e.u, e.v } : (Dir){ e.v, e.u };
        if (!vecPush(dirs, &d))
            return false;
    }
    if (dirs->count > 0)
        qsort(dirs->data, dirs->count, sizeof(Dir), dirCompare);
    return true;
}

static bool collinear(Pt a, Pt b, Pt c) {
    double ux = b.x - a.x, uy = b.y - a.y, vx = c.x - b.x, vy = c.y - b.y;
    return fabs(ux * vy - uy * vx) <= 1e-12 * hypot(ux, uy) * hypot(vx, vy);
}

static size_t dropCollinear(Pt *p, size_t n) {
    for (bool changed = true; changed && n >= 3;) {
        changed = false;
        for (size_t i = 0; i < n && n >= 3; i++) {
            if (collinear(p[(i + n - 1) % n], p[i], p[(i + 1) % n])) {
                memmove(p + i, p + i + 1, (n - i - 1) * sizeof(Pt));
                n--;
                i--;
                changed = true;
            }
        }
    }
    return n;
}

static bool addLine(Vec *lines, const Pt *points, size_t n, bool closed) {
    CGClipPolyline line = { malloc(n * sizeof(Pt)), n, closed };
    if (line.points == NULL)
        return false;
    memcpy(line.points, points, n * sizeof(Pt));
    if (!vecPush(lines, &line)) {
        free(line.points);
        return false;
    }
    return true;
}

// The border edge that follows `cur`: the first one clockwise from the way back, or -1 at a dead end.
static size_t nextEdge(const Vec *verts, const Vec *dirs, const size_t *start, size_t cur) {
    Dir c = AT(dirs, Dir, cur);
    Pt at = AT(verts, Pt, c.to), back = AT(verts, Pt, c.from);
    double backAngle = atan2(back.y - at.y, back.x - at.x), best = 8;
    size_t chosen = SIZE_MAX;
    for (size_t i = start[c.to]; i < start[c.to + 1]; i++) {
        Pt far = AT(verts, Pt, AT(dirs, Dir, i).to);
        double turn = backAngle - atan2(far.y - at.y, far.x - at.x);
        while (turn <= 0)
            turn += 2 * M_PI;
        if (turn < best) {
            best = turn;
            chosen = i;
        }
    }
    return chosen;
}

// Step 4
static bool traceRings(const Vec *verts, const Vec *dirs, CGClipShape *result) {
    Vec lines = VEC(CGClipPolyline), ring = VEC(Pt);
    size_t *start = calloc(verts->count + 2, sizeof(size_t));
    bool *used = calloc(dirs->count + 1, sizeof(bool));
    bool ok = false;
    if (start == NULL || used == NULL)
        goto done;
    for (size_t i = 0; i < dirs->count; i++)
        start[AT(dirs, Dir, i).from + 1]++;
    for (size_t v = 0; v <= verts->count; v++)
        start[v + 1] += start[v];
    for (size_t first = 0; first < dirs->count; first++) {
        if (used[first])
            continue;
        ring.count = 0;
        size_t cur = first;
        do {
            if (used[cur])
                goto done; // the border does not close up: the input was too degenerate
            used[cur] = true;
            if (!vecPush(&ring, &AT(verts, Pt, AT(dirs, Dir, cur).from)))
                goto done;
            cur = nextEdge(verts, dirs, start, cur);
            if (cur == SIZE_MAX)
                goto done;
        } while (cur != first);
        size_t n = dropCollinear((Pt *)ring.data, ring.count);
        if (n >= 3 && !addLine(&lines, (Pt *)ring.data, n, true))
            goto done;
    }
    result->lines = (CGClipPolyline *)lines.data;
    result->count = lines.count;
    lines = VEC(CGClipPolyline);
    ok = true;
done:
    if (lines.data != NULL) {
        CGClipShape partial = { (CGClipPolyline *)lines.data, lines.count };
        CGClipShapeFree(&partial);
    }
    vecFree(&ring);
    free(start);
    free(used);
    return ok;
}

static double largestCoordinate(const CGClipShape *shape) {
    double m = 0;
    for (size_t i = 0; shape != NULL && i < shape->count; i++)
        for (size_t j = 0; j < shape->lines[i].count; j++)
            m = fmax(m, fmax(fabs(shape->lines[i].points[j].x), fabs(shape->lines[i].points[j].y)));
    return m;
}

static bool fillOnce(const CGClipShape *a, const CGClipShape *b, CGClipOperation op, bool evenOdd, double jitter,
                     unsigned attempt, CGClipShape *result) {
    Vec segs = VEC(Seg), edges = VEC(Seg), verts = VEC(Pt), recs = VEC(Rec), dirs = VEC(Dir);
    bool ok = false;
    *result = (CGClipShape){ NULL, 0 };
    double eps = 1e-10 * fmax(largestCoordinate(a), largestCoordinate(b));
    if (addSegments(&segs, a, 0, jitter, attempt) && addSegments(&segs, b, 1, jitter, attempt) &&
        nodeSegments(&segs, &edges) &&
        mergeEdges(&edges, eps, &verts, &recs) && borderEdges(&verts, &recs, op, evenOdd, &dirs))
        ok = traceRings(&verts, &dirs, result);
    vecFree(&segs);
    vecFree(&edges);
    vecFree(&verts);
    vecFree(&recs);
    vecFree(&dirs);
    return ok;
}

// Edges that nearly coincide, without doing so exactly (the same square after a rotation), can make the border of
// the result fail to close: whether a point is left or right of an edge is then decided by rounding error. The
// retries displace every point of the inputs by a different amount of up to 1e-9 of the largest coordinate, which
// makes the geometry general enough for the decisions to be right, at the price of that much accuracy.
bool CGClipFill(const CGClipShape *a, const CGClipShape *b, CGClipOperation op, bool evenOdd, CGClipShape *result) {
    double largest = fmax(largestCoordinate(a), largestCoordinate(b));
    for (unsigned attempt = 0; attempt < 4; attempt++) {
        if (fillOnce(a, b, op, evenOdd, attempt ? 1e-9 * largest : 0, attempt, result))
            return true;
    }
    return false;
}

static int windingNumber(const CGClipShape *shape, Pt p) {
    int w = 0;
    for (size_t i = 0; i < shape->count; i++) {
        const CGClipPolyline *line = &shape->lines[i];
        for (size_t j = 0; line->count >= 2 && j < line->count; j++) {
            Pt a = line->points[j], b = line->points[(j + 1) % line->count];
            if (a.y <= p.y) {
                if (b.y > p.y && orient(a, b, p) > 0)
                    w++;
            } else if (b.y <= p.y && orient(a, b, p) < 0) {
                w--;
            }
        }
    }
    return w;
}

typedef struct {
    Pt a, b;
    bool keep;
} Piece;

static bool flush(Vec *run, Vec *out) {
    bool ok = run->count < 2 || addLine(out, (Pt *)run->data, run->count, false);
    run->count = 0;
    return ok;
}

// One polyline cut at the mask's edges, the kept pieces joined up again.
static bool clipLine(const CGClipPolyline *line, const CGClipShape *mask, bool evenOdd, bool keepInside, Vec *out) {
    Vec pieces = VEC(Piece), splits = VEC(Split), run = VEC(Pt);
    bool ok = false;
    size_t count = line->closed ? line->count : line->count - 1;
    for (size_t i = 0; i < count; i++) {
        Seg s = { line->points[i], line->points[(i + 1) % line->count], 0 };
        if (lexCompare(s.a, s.b) == 0)
            continue;
        splits.count = 0;
        for (size_t m = 0; m < mask->count; m++) {
            for (size_t k = 0; mask->lines[m].count >= 2 && k < mask->lines[m].count; k++) {
                Seg u = { mask->lines[m].points[k], mask->lines[m].points[(k + 1) % mask->lines[m].count], 1 };
                Pt found[3];
                size_t n = 0;
                if (boxesOverlap(s, u)) {
                    n = endpointsOn(s, u, found);
                    n += crossing(s, u, &found[n]);
                }
                for (size_t f = 0; f < n; f++) {
                    Split split = { 0, along(s, found[f]), found[f] };
                    if (!vecPush(&splits, &split))
                        goto done;
                }
            }
        }
        if (splits.count > 0)
            qsort(splits.data, splits.count, sizeof(Split), splitCompare);
        Pt previous = s.a;
        for (size_t f = 0; f <= splits.count; f++) {
            Pt next = f < splits.count ? AT(&splits, Split, f).p : s.b;
            Pt mid = { (previous.x + next.x) / 2, (previous.y + next.y) / 2 };
            Piece piece = { previous, next, inside(windingNumber(mask, mid), evenOdd) == keepInside };
            if (lexCompare(previous, next) != 0 && !vecPush(&pieces, &piece))
                goto done;
            previous = next;
        }
    }
    // A closed line starts after a dropped piece, so that a kept run is never split at the start point.
    size_t first = 0;
    bool wholeLoop = line->closed;
    for (size_t i = 0; line->closed && i < pieces.count; i++) {
        if (!AT(&pieces, Piece, i).keep) {
            first = i + 1;
            wholeLoop = false;
            break;
        }
    }
    if (wholeLoop && pieces.count > 0) {
        for (size_t i = 0; i < pieces.count; i++)
            if (!vecPush(&run, &AT(&pieces, Piece, i).a))
                goto done;
        if (!addLine(out, (Pt *)run.data, run.count, true))
            goto done;
        run.count = 0;
    }
    for (size_t n = 0; !wholeLoop && n < pieces.count; n++) {
        Piece piece = AT(&pieces, Piece, (first + n) % pieces.count);
        if (!piece.keep) {
            if (!flush(&run, out))
                goto done;
            continue;
        }
        if ((run.count == 0 && !vecPush(&run, &piece.a)) || !vecPush(&run, &piece.b))
            goto done;
    }
    ok = flush(&run, out);
done:
    vecFree(&pieces);
    vecFree(&splits);
    vecFree(&run);
    return ok;
}

bool CGClipLines(const CGClipShape *lines, const CGClipShape *mask, bool evenOdd, bool keepInside,
                 CGClipShape *result) {
    Vec out = VEC(CGClipPolyline);
    bool ok = true;
    *result = (CGClipShape){ NULL, 0 };
    for (size_t i = 0; ok && i < lines->count; i++)
        ok = lines->lines[i].count < 2 || clipLine(&lines->lines[i], mask, evenOdd, keepInside, &out);
    if (ok) {
        result->lines = (CGClipPolyline *)out.data;
        result->count = out.count;
    } else if (out.data != NULL) {
        CGClipShape partial = { (CGClipPolyline *)out.data, out.count };
        CGClipShapeFree(&partial);
    }
    return ok;
}

void CGClipShapeFree(CGClipShape *shape) {
    for (size_t i = 0; i < shape->count; i++)
        free(shape->lines[i].points);
    free(shape->lines);
    *shape = (CGClipShape){ NULL, 0 };
}
