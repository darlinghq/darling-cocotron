// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* With one sample a pixel the edge rasterizer paints the pixels whose centre the shape holds, where images are
 * sampled too, so shapes sharing an edge split its pixels between them. With the default samples, drawing without
 * antialiasing still paints every pixel the shape touches. The .sh extracts the real rasterizer from Onyx2D. */
#include <limits.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef double O2Float;
typedef signed char BOOL;
#define YES 1
#define NO 0
#define nil NULL
#define ONYX2D_STATIC static
#define ONYX2D_STATIC_INLINE static inline
#define COVERAGE_MULTIPLIER 256
#define MAX_SAMPLES COVERAGE_MULTIPLIER
#define EDGES_KEPT 1024
#define RI_ASSERT(x)
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))
#define RI_MIN(a, b) MIN(a, b)
#define RI_CLAMP(a, l, h) ((a) < (l) ? (l) : (a) > (h) ? (h) : (a))
#define RI_INT_CLAMP(a, l, h) RI_CLAMP(a, l, h)
#define NSZoneMalloc(zone, size) malloc(size)
#define NSZoneRealloc(zone, pointer, size) realloc(pointer, size)
#define NSZoneFree(zone, pointer) free(pointer)
typedef struct { double x, y; } O2Point;
typedef void O2Surface, O2Image, O2Paint;
static O2Point Vector2Subtract(O2Point a, O2Point b) { return (O2Point) {a.x - b.x, a.y - b.y}; }
#include "edge.inc"
typedef struct {
    void (*_blendFunction)(), (*_writeCoverageFunction)();
    void *_blend_argb8u_PRE, *_writeCoverage_argb8u_PRE;
    int _vpx, _vpy, _vpwidth, _vpheight, _edgeCount, _edgeCapacity, _edgesAllocated;
    Edge **_edges, **_sortCache;
    int *_rowEdgeEnd, _rowEdgeEndCount, *_winding, *_windingCarry, *_increase;
    size_t _windingCount, _windingCarryCount, _increaseCount;
    int sampleSizeShift, numSamples, samplesWeight;
    O2Float *samplesX, samplesInitialY, samplesDeltaY, *samplesY;
    int *samplesHull, samplesHullCount, alias;
} O2Context_builtin;
static void O2RasterizerFreeEdgesFrom(O2Context_builtin *self, int n) {}
static void O2RasterizeWriteCoverageSpan8888() { abort(); }
#include "raster.inc"

enum { SIZE = 16 };
static int hits[SIZE][SIZE];

static void record(O2Surface *surface, O2Image *mask, O2Paint *paint, int x, int y, int coverage, int length,
                   void *blend) {
    for (int i = x; i < x + length; i++)
        hits[y][i] += coverage == 256;
}

static void fill(O2Context_builtin *g, int quality, double x0, double y0, double x1, double y1) {
    O2RasterizerSetShouldAntialias(g, NO, quality);
    O2Point p0 = {x0, y0}, p1 = {x1, y0}, p2 = {x1, y1}, p3 = {x0, y1};
    O2DContextAddEdge(g, p0, p1);
    O2DContextAddEdge(g, p1, p2);
    O2DContextAddEdge(g, p2, p3);
    O2DContextAddEdge(g, p3, p0);
    O2DContextFillEdgesOnSurface(g, g, NULL, NULL, 1);
    O2RasterizerClear(g);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    static O2Context_builtin g;
    g._writeCoverageFunction = record;
    g._vpwidth = g._vpheight = SIZE;
    g._edgeCapacity = 16;
    g._edges = malloc(16 * sizeof(Edge *));
    g._sortCache = malloc(16 * sizeof(Edge *));
    g.samplesX = malloc(MAX_SAMPLES * sizeof(O2Float));
    g.samplesY = malloc(MAX_SAMPLES * sizeof(O2Float));
    g.samplesHull = malloc(2 * MAX_SAMPLES * sizeof(int));

    double edges[] = {2.3, 2.5, 2.8};
    int wrong = 0, touched = 0;
    for (int i = 0; i < 3; i++) {
        double lo = edges[i], mid = lo + 4, hi = mid + 5;
        // two rectangles sharing an edge, side by side and then one above the other
        for (int stacked = 0; stacked < 2; stacked++) {
            memset(hits, 0, sizeof hits);
            fill(&g, 1, lo, lo, stacked ? hi : mid, stacked ? mid : hi);
            fill(&g, 1, stacked ? lo : mid, stacked ? mid : lo, hi, hi);
            for (int y = 0; y < SIZE; y++)
                for (int x = 0; x < SIZE; x++)
                    wrong += hits[y][x] != (x + 0.5 >= lo && x + 0.5 < hi && y + 0.5 >= lo && y + 0.5 < hi);
        }
        // the default 64 samples without antialiasing: any pixel touched
        memset(hits, 0, sizeof hits);
        fill(&g, 64, lo, lo, mid, mid);
        for (int y = 0; y < SIZE; y++)
            for (int x = 0; x < SIZE; x++)
                touched += hits[y][x] != (x >= 2 && x < ceil(mid) && y >= 2 && y < ceil(mid));
    }
    printf("%s: one sample, %d pixels not as their centre says; 64 samples, %d not as touched says\n",
           wrong || touched ? "FAIL" : "PASS", wrong, touched);
    return wrong || touched;
}
