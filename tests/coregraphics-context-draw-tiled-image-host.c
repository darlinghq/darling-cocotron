// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* CGContextDrawTiledImage tiles the rectangle, on a grid through its origin in user space, over the whole clip:
 * every device pixel centre of the clip lies in exactly one drawn tile, under any CTM. The number of tiles stays
 * bounded and the graphics state is restored. The .sh extracts the real function from CoreGraphics. */
#include <math.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { double x, y; } CGPoint;
typedef struct { double width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
typedef const void *CGImageRef;
typedef CGImageRef O2ImageRef;
typedef double CGFloat;

static CGRect CGRectMake(double x, double y, double w, double h) { return (CGRect) {{x, y}, {w, h}}; }
static double CGRectGetMinX(CGRect r) { return r.origin.x; }
static double CGRectGetMinY(CGRect r) { return r.origin.y; }
static double CGRectGetMaxX(CGRect r) { return r.origin.x + r.size.width; }
static double CGRectGetMaxY(CGRect r) { return r.origin.y + r.size.height; }
static CGRect CGRectStandardize(CGRect r) {
    if (r.size.width < 0)
        r = CGRectMake(r.origin.x + r.size.width, r.origin.y, -r.size.width, r.size.height);
    if (r.size.height < 0)
        r = CGRectMake(r.origin.x, r.origin.y + r.size.height, r.size.width, -r.size.height);
    return r;
}

// The device is SIZE by SIZE pixels and device = (a b; c d) user + (tx, ty).
enum { SIZE = 64 };
typedef struct {
    double a, b, c, d, tx, ty;
    CGRect clip; // in device space
    bool countOnly; // tiles are counted, pixels not looked at
    int quality; // samples a pixel
    const void *repeated;
    long unannounced; // tiles drawn outside O2ContextSetRepeatedImage
    int depth, hits[SIZE][SIZE];
    long tiles, antialiased;
    CGSize tile;
    CGPoint anchor;
    bool offGrid;
} *CGContextRef;
typedef CGContextRef O2ContextRef;

static CGPoint toUser(CGContextRef g, double x, double y) {
    double det = g->a * g->d - g->b * g->c;
    x -= g->tx, y -= g->ty;
    return (CGPoint) {(g->d * x - g->c * y) / det, (g->a * y - g->b * x) / det};
}

static CGRect CGContextGetClipBoundingBox(CGContextRef g) {
    CGRect r = g->clip;
    if (!(r.size.width > 0))
        return CGRectMake(INFINITY, INFINITY, 0, 0);
    double x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
    for (int i = 0; i < 4; i++) {
        CGPoint p = toUser(g, r.origin.x + (i & 1) * r.size.width, r.origin.y + (i >> 1) * r.size.height);
        x0 = fmin(x0, p.x), x1 = fmax(x1, p.x), y0 = fmin(y0, p.y), y1 = fmax(y1, p.y);
    }
    return CGRectMake(x0, y0, x1 - x0, y1 - y0);
}

static void CGContextSaveGState(CGContextRef g) { g->depth++; }
static void CGContextRestoreGState(CGContextRef g) { g->depth--, g->quality = 64; }
static void O2ContextSetAntialiasingQuality(O2ContextRef g, int quality) { g->quality = quality; }

static void O2ContextSetRepeatedImage(O2ContextRef g, O2ImageRef image) { g->repeated = image; }

static long pools; // autorelease pools opened

static bool onGrid(double value, double step) { return fabs(value / step - round(value / step)) < 1e-6; }

static void CGContextDrawImage(CGContextRef g, CGRect r, CGImageRef image) {
    g->tiles++;
    g->unannounced += g->repeated != image;
    if (g->tiles > 5000000) {
        printf("FAIL: the number of tiles is not bounded\n");
        exit(1);
    }
    g->antialiased += g->quality != 1 || g->depth == 0;
    g->tile = r.size;
    g->offGrid |= !onGrid(r.origin.x - g->anchor.x, r.size.width) || !onGrid(r.origin.y - g->anchor.y, r.size.height);
    if (g->countOnly)
        return;
    for (int y = 0; y < SIZE; y++)
        for (int x = 0; x < SIZE; x++) {
            CGPoint p = toUser(g, x + 0.5, y + 0.5);
            g->hits[y][x] += p.x >= r.origin.x && p.x < CGRectGetMaxX(r) && p.y >= r.origin.y && p.y < CGRectGetMaxY(r);
        }
}

#include TILED_INC

static int failures;

static void check(const char *name, CGRect rect, double a, double b, double c, double d, CGRect clip) {
    static __typeof__(*(CGContextRef) 0) g;
    g = (__typeof__(g)) {a, b, c, d, 3.25, 5.75, clip, false, 64};
    g.anchor = CGRectStandardize(rect).origin;
    pools = 0;
    CGContextDrawTiledImage(&g, rect, "image");
    int missed = 0, twice = 0;
    for (int y = 0; y < SIZE; y++)
        for (int x = 0; x < SIZE; x++) {
            if (x + 0.5 < clip.origin.x || x + 0.5 >= CGRectGetMaxX(clip) || y + 0.5 < clip.origin.y ||
                y + 0.5 >= CGRectGetMaxY(clip))
                continue;
            missed += g.hits[y][x] == 0;
            twice += g.hits[y][x] > 1;
        }
    bool sameSize = g.tile.width == fabs(rect.size.width) && g.tile.height == fabs(rect.size.height);
    if (missed || twice || g.offGrid || !sameSize || g.antialiased || g.depth != 0 || g.quality != 64 || g.unannounced || g.repeated) {
        printf("FAIL %s: %d pixels missed, %d drawn twice, off grid %d, size kept %d, antialiased %ld, depth %d\n",
               name, missed, twice, g.offGrid, sameSize, g.antialiased, g.depth);
        failures++;
    }
    if (pools == 0) {
        printf("FAIL %s: no autorelease pool\n", name);
        failures++;
    }
}

// The number of tiles drawn, for inputs that must not draw one tile for each rectangle's worth of clip.
static void bounded(const char *name, CGRect rect, CGRect clip, long atMost) {
    static __typeof__(*(CGContextRef) 0) g;
    g = (__typeof__(g)) {1, 0, 0, 1, 0, 0, clip, true, 64};
    CGContextDrawTiledImage(&g, rect, "image");
    if (g.tiles > atMost || g.depth != 0) {
        printf("FAIL %s: %ld tiles (at most %ld)\n", name, g.tiles, atMost);
        failures++;
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    CGRect all = {{0, 0}, {SIZE, SIZE}}, part = {{10, 20}, {30, 17}};
    double s = sin(0.5), c = cos(0.5);
    check("identity", CGRectMake(7, 9, 10, 6), 1, 0, 0, 1, all);
    check("origin outside the clip", CGRectMake(-501.5, 333, 13, 11), 1, 0, 0, 1, part);
    check("scale", CGRectMake(1.3, -2, 3.7, 2.2), 2.5, 0, 0, 0.75, all);
    check("flip", CGRectMake(4, 4, 9, 5), 1, 0, 0, -1, part);
    check("rotation", CGRectMake(2, 3, 8, 5), c, s, -s, c, all);
    check("shear and rotation", CGRectMake(2, 3, 8, 5), c, s, 1.5, 0.8, part);
    check("negative size", CGRectMake(20, 30, -8, -6), 1, 0, 0, 1, all);
    check("larger than the clip", CGRectMake(-100, -100, 1000, 1000), c, s, -s, c, all);

    bounded("empty width", CGRectMake(0, 0, 0, 5), all, 0);
    bounded("empty height", CGRectMake(0, 0, 5, 0), all, 0);
    bounded("empty clip", CGRectMake(0, 0, 5, 5), CGRectMake(0, 0, 0, 0), 0);
    bounded("NaN origin", CGRectMake(NAN, 0, 5, 5), all, 0);
    bounded("infinite origin", CGRectMake(INFINITY, 0, 5, 5), all, 0);
    bounded("tiny rectangle", CGRectMake(0, 0, 1e-9, 1e-9), all, 1 << 22);
    bounded("denormal width", CGRectMake(0, 0, 1e-320, 5), all, 1 << 22);
    bounded("huge clip", CGRectMake(0, 0, 1, 1), CGRectMake(-1e12, -1e12, 2e12, 2e12), 1 << 22);

    static __typeof__(*(CGContextRef) 0) g;
    g = (__typeof__(g)) {1, 0, 0, 1, 0, 0, {{0, 0}, {3840, 2160}}, true, 64};
    CGContextDrawTiledImage(&g, CGRectMake(0, 0, 2, 2), "image");
    if (g.tile.width != 2 || g.tile.height != 2) {
        printf("FAIL 2x2 tiles on 3840x2160: drawn as %gx%g\n", g.tile.width, g.tile.height);
        failures++;
    }
    printf("%s: %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
