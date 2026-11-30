// Copyright (C) 2026 Darling Developers
//
// Host-side test of the polygon clipper under CGPathCreateCopyByUnioningPath() and its relatives
// (CoreGraphics/CGPathClipper.c). It needs no Darling and no CoreGraphics:
//
//   cc -O1 -g -ffp-contract=off -fsanitize=address,undefined -I CoreGraphics tests/coregraphics-path-clipper-host.c -lm -o clipper-host
//   ./clipper-host
//
// Random polygons on a coarse integer grid (so that edges touch, overlap, coincide and cross at vertices all the
// time), four operations, both fill rules, are checked point by point against an oracle that does not share code
// with the clipper: the winding number from the summed angles to the polygon's vertices. Points that lie within
// 1e-6 of an edge of an input or of the result are skipped, since the border itself is not specified.
#include "../CoreGraphics/CGPathClipper.c"
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; \
    fprintf(stderr, "line %d: %s\n", __LINE__, #cond); } } while (0)

static unsigned long long rngState = 88172645463325252ULL;
static unsigned rnd(unsigned n) {
    rngState ^= rngState << 13; rngState ^= rngState >> 7; rngState ^= rngState << 17;
    return (unsigned)((rngState >> 11) % n);
}

static int oracleWinding(const CGClipShape *s, Pt p) {
    int w = 0;
    for (size_t i = 0; i < s->count; i++) {
        double sum = 0;
        for (size_t j = 0; j < s->lines[i].count; j++) {
            Pt a = s->lines[i].points[j], b = s->lines[i].points[(j + 1) % s->lines[i].count];
            sum += atan2((a.x - p.x) * (b.y - p.y) - (a.y - p.y) * (b.x - p.x),
                         (a.x - p.x) * (b.x - p.x) + (a.y - p.y) * (b.y - p.y));
        }
        w += (int)lround(sum / (2 * M_PI));
    }
    return w;
}

static double distanceToEdges(const CGClipShape *s, Pt p) {
    double best = 1e300;
    for (size_t i = 0; i < s->count; i++) {
        size_t n = s->lines[i].count;
        for (size_t j = 0; j < n; j++) {
            Pt a = s->lines[i].points[j], b = s->lines[i].points[(j + 1) % n];
            double dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy;
            double t = len2 == 0 ? 0 : fmax(0, fmin(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2));
            best = fmin(best, hypot(p.x - a.x - t * dx, p.y - a.y - t * dy));
        }
    }
    return best;
}

static double signedArea(const CGClipShape *s) {
    double area = 0;
    for (size_t i = 0; i < s->count; i++)
        for (size_t j = 0; j < s->lines[i].count; j++) {
            Pt a = s->lines[i].points[j], b = s->lines[i].points[(j + 1) % s->lines[i].count];
            area += (a.x * b.y - b.x * a.y) / 2;
        }
    return area;
}

static CGClipShape shape(size_t rings, const size_t *sizes, const double *xy) {
    CGClipShape s = { calloc(rings, sizeof(CGClipPolyline)), rings };
    for (size_t i = 0; i < rings; i++) {
        s.lines[i].count = sizes[i];
        s.lines[i].closed = true;
        s.lines[i].points = malloc(sizes[i] * sizeof(Pt));
        for (size_t j = 0; j < sizes[i]; j++, xy += 2)
            s.lines[i].points[j] = (Pt){ xy[0], xy[1] };
    }
    return s;
}

static CGClipShape rect(double x0, double y0, double x1, double y1) {
    size_t n = 4;
    double xy[] = { x0, y0, x1, y0, x1, y1, x0, y1 };
    return shape(1, &n, xy);
}

static double rotation;

static CGClipShape randomShape(bool fine) {
    size_t rings = 1 + rnd(2), sizes[2];
    double xy[2 * 2 * 8];
    size_t k = 0;
    for (size_t i = 0; i < rings; i++) {
        sizes[i] = 3 + rnd(5);
        for (size_t j = 0; j < sizes[i]; j++) {
            // the coarse grid makes edges touch and overlap; the fine one makes crossings fall anywhere
            xy[k++] = fine ? rnd(600) / 100.0 : rnd(6);
            xy[k++] = fine ? rnd(600) / 100.0 : rnd(6);
        }
    }
    for (size_t i = 0; i < k; i += 2) { // the same turn for every shape of a case
        double x = xy[i] - 3, y = xy[i + 1] - 3;
        xy[i] = 3 + x * cos(rotation) - y * sin(rotation);
        xy[i + 1] = 3 + x * sin(rotation) + y * cos(rotation);
    }
    return shape(rings, sizes, xy);
}

static void randomCases(int cases) {
    int skipped = 0, compared = 0, traceFailures = 0;
    for (int c = 0; c < cases; c++) {
        bool fine = c % 3 == 1;
        rotation = c % 3 == 2 ? 0.7 : 0; // a turned grid: edges that should coincide are only close to it
        CGClipShape a = randomShape(fine), b = randomShape(fine), r;
        CGClipOperation op = (CGClipOperation)rnd(4);
        bool evenOdd = rnd(2);
        if (!CGClipFill(&a, &b, op, evenOdd, &r)) {
            traceFailures++;
            if (getenv("CLIP_DUMP")) {
                CGClipShape *both[2] = { &a, &b };
                fprintf(stderr, "trace failure, op %d evenOdd %d\n", op, evenOdd);
                for (int q = 0; q < 2; q++)
                    for (size_t i = 0; i < both[q]->count; i++) {
                        fprintf(stderr, " %c ring:", "ab"[q]);
                        for (size_t j = 0; j < both[q]->lines[i].count; j++)
                            fprintf(stderr, " {%.17g,%.17g},", both[q]->lines[i].points[j].x, both[q]->lines[i].points[j].y);
                        fputc('\n', stderr);
                    }
            }
            CGClipShapeFree(&a); CGClipShapeFree(&b);
            continue;
        }
        for (int i = 0; i < 200; i++) {
            Pt p = { rnd(100000) / 100000.0 * 7 - 0.5, rnd(100000) / 100000.0 * 7 - 0.5 };
            if (distanceToEdges(&a, p) < 1e-6 || distanceToEdges(&b, p) < 1e-6 || distanceToEdges(&r, p) < 1e-6) {
                skipped++;
                continue;
            }
            bool want = combine(op, inside(oracleWinding(&a, p), evenOdd), inside(oracleWinding(&b, p), evenOdd));
            bool gotNonzero = oracleWinding(&r, p) != 0, gotEvenOdd = (oracleWinding(&r, p) & 1) != 0;
            compared++;
            if (gotNonzero != want || gotEvenOdd != want) {
                if (failures < 10)
                    fprintf(stderr, "case %d op %d evenOdd %d point %g,%g want %d nonzero %d evenodd %d\n", c, op,
                            evenOdd, p.x, p.y, want, gotNonzero, gotEvenOdd);
                failures++;
                break;
            }
        }
        for (size_t i = 0; i < r.count; i++)
            CHECK(r.lines[i].count >= 3);
        CGClipShapeFree(&a); CGClipShapeFree(&b); CGClipShapeFree(&r);
    }
    CHECK(traceFailures == 0);
    printf("random: %d points compared, %d skipped near edges, %d trace failures\n", compared, skipped,
           traceFailures);
}

static double length(const CGClipShape *s) {
    double total = 0;
    for (size_t i = 0; i < s->count; i++) {
        size_t n = s->lines[i].count, segments = s->lines[i].closed ? n : n - 1;
        for (size_t j = 0; j < segments; j++) {
            Pt a = s->lines[i].points[j], b = s->lines[i].points[(j + 1) % n];
            total += hypot(b.x - a.x, b.y - a.y);
        }
    }
    return total;
}

// Random open and closed lines against a random mask: the pieces inside and the pieces outside together are the
// whole line, and every piece is on the side it was asked for.
static void randomLines(int cases) {
    for (int c = 0; c < cases; c++) {
        bool fine = c % 2, evenOdd = rnd(2);
        rotation = 0;
        CGClipShape mask = randomShape(fine), lines = randomShape(fine), in, out;
        for (size_t i = 0; i < lines.count; i++)
            lines.lines[i].closed = rnd(2);
        CHECK(CGClipLines(&lines, &mask, evenOdd, true, &in) && CGClipLines(&lines, &mask, evenOdd, false, &out));
        double whole = length(&lines);
        if (fabs(length(&in) + length(&out) - whole) > 1e-9 * (1 + whole)) {
            failures++;
            fprintf(stderr, "line case %d: %g inside + %g outside != %g\n", c, length(&in), length(&out), whole);
        }
        for (int side = 0; side < 2; side++) {
            const CGClipShape *kept = side ? &out : &in;
            for (size_t i = 0; i < kept->count; i++) {
                size_t n = kept->lines[i].count, segments = kept->lines[i].closed ? n : n - 1;
                for (size_t j = 0; j < segments; j++) {
                    Pt a = kept->lines[i].points[j], b = kept->lines[i].points[(j + 1) % n];
                    Pt mid = { (a.x + b.x) / 2, (a.y + b.y) / 2 };
                    if (distanceToEdges(&mask, mid) < 1e-6)
                        continue;
                    if (inside(oracleWinding(&mask, mid), evenOdd) != (side == 0)) {
                        failures++;
                        fprintf(stderr, "line case %d: a piece is on the wrong side\n", c);
                    }
                }
            }
        }
        CGClipShapeFree(&mask); CGClipShapeFree(&lines); CGClipShapeFree(&in); CGClipShapeFree(&out);
    }
}

static void areaCase(const char *name, CGClipShape a, CGClipShape b, CGClipOperation op, bool evenOdd,
                     double area, size_t rings) {
    CGClipShape r;
    bool ok = CGClipFill(&a, &b, op, evenOdd, &r);
    if (!ok || fabs(signedArea(&r) - area) > 1e-12 || r.count != rings) {
        failures++;
        fprintf(stderr, "%s: ok %d area %g (want %g) rings %zu (want %zu)\n", name, ok, signedArea(&r), area,
                r.count, rings);
    }
    CGClipShapeFree(&r); CGClipShapeFree(&a); CGClipShapeFree(&b);
}

static void fixedCases(void) {
    // two 10x10 squares overlapping by 5x5
    areaCase("union", rect(0, 0, 10, 10), rect(5, 5, 15, 15), kCGClipUnion, false, 175, 1);
    areaCase("intersection", rect(0, 0, 10, 10), rect(5, 5, 15, 15), kCGClipIntersection, false, 25, 1);
    areaCase("difference", rect(0, 0, 10, 10), rect(5, 5, 15, 15), kCGClipDifference, false, 75, 1);
    areaCase("xor", rect(0, 0, 10, 10), rect(5, 5, 15, 15), kCGClipSymmetricDifference, false, 150, 2);
    // sharing an edge: the union is one rectangle, the intersection empty
    areaCase("adjacent union", rect(0, 0, 10, 10), rect(10, 0, 20, 10), kCGClipUnion, false, 200, 1);
    {
        CGClipShape r, a = rect(0, 0, 10, 10), b = rect(10, 0, 20, 10);
        CHECK(CGClipFill(&a, &b, kCGClipUnion, false, &r) && r.count == 1 && r.lines[0].count == 4);
        CGClipShapeFree(&r); CGClipShapeFree(&a); CGClipShapeFree(&b);
    }
    // where a slanted edge crosses a vertical or horizontal one, the point is exactly on that edge
    for (int c = 0; c < 200; c++) {
        size_t n = 3;
        double triangle[6];
        for (int i = 0; i < 6; i++)
            triangle[i] = rnd(2000) / 70.0 - 5;
        CGClipShape r, a = rect(0, 0, 10, 10), b = shape(1, &n, triangle);
        if (c % 2) { // the square second, so that the slanted edge comes first
            CGClipShape t = a; a = b; b = t;
        }
        CHECK(CGClipFill(&a, &b, kCGClipIntersection, false, &r));
        for (size_t i = 0; i < r.count; i++)
            for (size_t j = 0; j < r.lines[i].count; j++) {
                Pt p = r.lines[i].points[j];
                CHECK((fabs(p.x) > 1e-12 || p.x == 0) && (fabs(p.x - 10) > 1e-12 || p.x == 10));
                CHECK((fabs(p.y) > 1e-12 || p.y == 0) && (fabs(p.y - 10) > 1e-12 || p.y == 10));
            }
        CGClipShapeFree(&r); CGClipShapeFree(&a); CGClipShapeFree(&b);
    }
    // the corner of one square on the side of the other: a T junction
    areaCase("t junction union", rect(0, 0, 10, 10), rect(5, 10, 15, 20), kCGClipUnion, false, 200, 1);
    areaCase("adjacent intersection", rect(0, 0, 10, 10), rect(10, 0, 20, 10), kCGClipIntersection, false, 0, 0);
    // meeting at a corner only
    areaCase("corner union", rect(0, 0, 10, 10), rect(10, 10, 20, 20), kCGClipUnion, false, 200, 2);
    areaCase("disjoint union", rect(0, 0, 1, 1), rect(5, 5, 6, 6), kCGClipUnion, false, 2, 2);
    areaCase("disjoint intersection", rect(0, 0, 1, 1), rect(5, 5, 6, 6), kCGClipIntersection, false, 0, 0);
    areaCase("identical union", rect(0, 0, 4, 4), rect(0, 0, 4, 4), kCGClipUnion, false, 16, 1);
    areaCase("identical difference", rect(0, 0, 4, 4), rect(0, 0, 4, 4), kCGClipDifference, false, 0, 0);
    areaCase("identical xor", rect(0, 0, 4, 4), rect(0, 0, 4, 4), kCGClipSymmetricDifference, false, 0, 0);
    // a square inside a square: a hole (negative area, so 100 - 16)
    areaCase("hole", rect(0, 0, 10, 10), rect(3, 3, 7, 7), kCGClipDifference, false, 84, 2);
    areaCase("contained union", rect(0, 0, 10, 10), rect(3, 3, 7, 7), kCGClipUnion, false, 100, 1);
    areaCase("contained intersection", rect(0, 0, 10, 10), rect(3, 3, 7, 7), kCGClipIntersection, false, 16, 1);
    // a bow tie: self intersecting, the two lobes wind in opposite directions; the rules agree on the area
    {
        size_t n = 4;
        double bow[] = { 0, 0, 10, 10, 10, 0, 0, 10 };
        areaCase("bow tie nonzero", shape(1, &n, bow), (CGClipShape){ NULL, 0 }, kCGClipUnion, false, 50, 2);
        areaCase("bow tie even-odd", shape(1, &n, bow), (CGClipShape){ NULL, 0 }, kCGClipUnion, true, 50, 2);
    }
    // two nested squares wound the same way: nonzero fills the middle, even-odd leaves a hole
    {
        size_t sizes[2] = { 4, 4 };
        double nest[] = { 0, 0, 10, 0, 10, 10, 0, 10, 3, 3, 7, 3, 7, 7, 3, 7 };
        areaCase("nested nonzero", shape(2, sizes, nest), (CGClipShape){ NULL, 0 }, kCGClipUnion, false, 100, 1);
        areaCase("nested even-odd", shape(2, sizes, nest), (CGClipShape){ NULL, 0 }, kCGClipUnion, true, 84, 2);
    }
}

// Squares that share whole edges, in two inputs, turned by an angle: the edges coincide to the last bit, and the
// union must be one square without a crack (a fused multiply-add in the edge tests used to leave one).
static void rotatedTiles(void) {
    for (int c = 0; c < 400; c++) {
        double angle = 0.01 + c * 0.0157, offset = 100;
        {
            CGClipShape in[2] = { { calloc(5, sizeof(CGClipPolyline)), 0 }, { calloc(5, sizeof(CGClipPolyline)), 0 } }, r;
            for (int i = 0; i < 3; i++)
                for (int j = 0; j < 3; j++) {
                    CGClipShape *side = &in[(i + j) % 2];
                    CGClipPolyline *ring = &side->lines[side->count++];
                    double corners[4][2] = { { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j + 1 } };
                    ring->points = malloc(4 * sizeof(Pt));
                    ring->count = 4;
                    ring->closed = true;
                    for (int k = 0; k < 4; k++) {
                        double x = corners[k][0] * 10, y = corners[k][1] * 10;
                        ring->points[k] = (Pt){ offset + x * cos(angle) - y * sin(angle),
                                                offset + x * sin(angle) + y * cos(angle) };
                    }
                }
            CHECK(CGClipFill(&in[0], &in[1], kCGClipUnion, false, &r));
            CHECK(r.count == 1 && fabs(signedArea(&r) - 900) < 1e-6);
            CGClipShapeFree(&r); CGClipShapeFree(&in[0]); CGClipShapeFree(&in[1]);
        }
    }
}

static void lineCases(void) {
    CGClipShape mask = rect(0, 0, 10, 10), result;
    double xy[] = { -5, 5, 15, 5 };
    size_t n = 2;
    CGClipShape line = shape(1, &n, xy);
    line.lines[0].closed = false;
    CHECK(CGClipLines(&line, &mask, false, true, &result));
    CHECK(result.count == 1 && result.lines[0].count == 2 && result.lines[0].points[0].x == 0 &&
          result.lines[0].points[1].x == 10 && !result.lines[0].closed);
    CGClipShapeFree(&result);
    CHECK(CGClipLines(&line, &mask, false, false, &result));
    CHECK(result.count == 2 && result.lines[0].points[0].x == -5 && result.lines[0].points[1].x == 0 &&
          result.lines[1].points[0].x == 10 && result.lines[1].points[1].x == 15);
    CGClipShapeFree(&result);
    // a closed line wholly inside is kept closed; one wholly outside gives nothing
    CGClipShape ring = rect(2, 2, 4, 4), far = rect(20, 20, 24, 24);
    CHECK(CGClipLines(&ring, &mask, false, true, &result) && result.count == 1 && result.lines[0].closed &&
          result.lines[0].count == 4);
    CGClipShapeFree(&result);
    CHECK(CGClipLines(&far, &mask, false, true, &result) && result.count == 0);
    CGClipShapeFree(&result);
    // a closed line cut by the mask joins its two ends: the square 5..15 against the mask keeps one L shape
    CGClipShape cut = rect(5, 5, 15, 15);
    CHECK(CGClipLines(&cut, &mask, false, true, &result) && result.count == 1 && result.lines[0].count == 3);
    CGClipShapeFree(&result);
    CGClipShapeFree(&line); CGClipShapeFree(&mask); CGClipShapeFree(&ring); CGClipShapeFree(&far);
    CGClipShapeFree(&cut);
}

int main(void) {
    if (getenv("CLIP_SEED"))
        rngState = strtoull(getenv("CLIP_SEED"), NULL, 10) * 2654435761ULL + 1;
    fixedCases();
    lineCases();
    rotatedTiles();
    // CLIP_CASES and CLIP_SEED widen the search
    randomLines(20000);
    randomCases(getenv("CLIP_CASES") ? atoi(getenv("CLIP_CASES")) : 30000);
    if (failures) {
        fprintf(stderr, "%d failures\n", failures);
        return 1;
    }
    puts("clipper: fixed cases, line clipping and randomized checks passed");
    return 0;
}
