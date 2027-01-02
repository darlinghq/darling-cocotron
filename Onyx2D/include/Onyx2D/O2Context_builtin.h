/*------------------------------------------------------------------------
 *
 * Derivative of the OpenVG 1.0.1 Reference Implementation
 * -------------------------------------
 *
 * Copyright (c) 2007 The Khronos Group Inc.
 * Copyright (C) 2026 Marco Rolappe
 *
 * Permission is hereby granted, free of charge, to any person obtaining a
 * copy of this software and /or associated documentation files
 * (the "Materials "), to deal in the Materials without restriction,
 * including without limitation the rights to use, copy, modify, merge,
 * publish, distribute, sublicense, and/or sell copies of the Materials,
 * and to permit persons to whom the Materials are furnished to do so,
 * subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included
 * in all copies or substantial portions of the Materials.
 *
 * THE MATERIALS ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 * EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
 * MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
 * DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
 * OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE MATERIALS OR
 * THE USE OR OTHER DEALINGS IN THE MATERIALS.
 *
 *-------------------------------------------------------------------*/

#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2Paint.h>
#import <Onyx2D/O2Surface.h>
#import <Onyx2D/VGmath.h>

#ifdef __cplusplus
extern "C" {
#endif

@class O2Paint;

typedef enum {
    // These are winding masks, do not change value
    VG_EVEN_ODD = 1,
    VG_NON_ZERO = -1
} VGFillRuleMask;

typedef struct Edge {
    O2Point v0;
    O2Point v1;
    int direction;
    // These are init/modified during AET processing, should be broken out to
    // save memory
    struct Edge *next;
    int isVertical;
    int isFullCoverage;
    O2Float vdxwl;
    O2Float sxPre;
    O2Float exPre;
    O2Float bminx;
    O2Float bmaxx;
    int minx;
    // The value the edge gives each sample (see the fill), worked out when the
    // fill first needs them.
    O2Float *samples;
    // the number of values samples has room for
    int samplesCapacity;
    BOOL samplesReady;
    // At most the smallest value of samples: the edge is left of every sample
    // of a pixel whose value is at most this.
    O2Float minSample;
} Edge;

typedef void (*O2BlendSpan_argb8u)(O2argb8u *src, O2argb8u *dst, int length);
typedef void (*O2BlendSpan_argb32f)(O2argb32f *src, O2argb32f *dst, int length);
typedef void (*O2WriteCoverage_argb8u)(O2Surface *surface, O2Surface *mask,
                                       O2Paint *paint, int x, int y,
                                       int coverage, int length,
                                       O2BlendSpan_argb8u blendFunction);

@class O2Surface, O2Context_builtin;

@interface O2Context_builtin : O2BitmapContext {

    O2Paint *_paint;
    // Coverage (8-bit gray, one byte per device pixel) left by clipping to masks;
    // nil while no mask clips the context.
    O2Surface *_clipMask;
    // A mask that no clip state refers to any more, kept to be reused
    O2Surface *_clipMaskSpare;

    O2BlendSpan_argb8u _blend_argb8u_PRE;
    O2BlendSpan_argb32f _blend_argb32f_PRE;
    O2WriteCoverage_argb8u _writeCoverage_argb8u_PRE;
    void (*_blendFunction)();
    void (*_writeCoverageFunction)();

    int _vpx, _vpy, _vpwidth, _vpheight;

    int _edgeCount;
    int _edgeCapacity;
    // The edges allocated in _edges: the first _edgeCount are in use, the
    // others are kept for the next paths.
    int _edgesAllocated;
    Edge **_edges;
    // room for _edgeCapacity edges, to sort _edges
    Edge **_sortCache;
    // For each row a fill scans, the end in _edges of the edges loaded there.
    int *_rowEdgeEnd;
    int _rowEdgeEndCount;

    // Rasterizer scanline buffers, allocated lazily on the first fill that
    // needs them and sized to the fill's active width and sample count.
    int *_winding;
    size_t _windingCount;
    // The winding that edges add, in a row, to a pixel and to every pixel to its
    // right: numSamples values per pixel, like _winding.
    int *_windingCarry;
    size_t _windingCarryCount;
    int *_increase;
    size_t _increaseCount;

    int sampleSizeShift;
    int numSamples;
    int samplesWeight;
    O2Float *samplesX;
    O2Float samplesInitialY;
    O2Float samplesDeltaY;
    // the vertical position of each sample in its pixel
    O2Float *samplesY;
    // the samples at the vertices of the convex hull of their positions
    int *samplesHull;
    int samplesHullCount;
    int alias;
}

- (BOOL) beginShadowGroup;
- (void) setWidth: (size_t) width
                          height: (size_t) height
        reallocateOnlyIfRequired: (BOOL) roir;

void O2RasterizerDealloc(O2Context_builtin *self);
void O2RasterizerSetViewport(O2Context_builtin *self, int x, int y, int vpwidth,
                             int vpheight);
void O2RasterizerClear(O2Context_builtin *self);
void O2DContextAddEdge(O2Context_builtin *self, const O2Point v0,
                       const O2Point v1);
// The part of the surface edges are rasterized in.
void O2DContextGetViewport(O2Context_builtin *self, int *x, int *y, int *width,
                           int *height);
void O2RasterizerSetShouldAntialias(O2Context_builtin *self, BOOL antialias,
                                    int quality);
void O2RasterizerFill(O2Context_builtin *self, int fillRule);

void O2ContextSetupPaintAndBlendMode(O2Context_builtin *self, O2PaintRef paint,
                                     O2BlendMode blendMode);
O2Paint *O2ContextCreatePatternPaint(O2Context_builtin *self, O2ColorRef color,
                                     O2Rect painted);
void O2RasterizeSetMask(O2Context_builtin *self, O2Surface *mask);
void O2ContextSetPaint(O2Context_builtin *self, O2Paint *paint);

void O2ContextDeviceClipReset_builtin(O2Context_builtin *self);
void O2ContextDeviceClipToNonZeroPath_builtin(O2Context_builtin *self,
                                              O2Path *path);
void O2ContextDeviceClipToEvenOddPath_builtin(O2Context_builtin *self,
                                              O2Path *path);

void O2argb8u_sover_by_coverage(O2argb8u *src, O2argb8u *dst, unsigned coverage,
                                int length);

@end

#ifdef __cplusplus
}
#endif
