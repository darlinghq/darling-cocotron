/*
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
 */
#import <Onyx2D/O2ClipPhase.h>
#import <Onyx2D/O2ClipState.h>
#import <Onyx2D/O2Color.h>
#import <Onyx2D/O2Pattern.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2Context_builtin.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2GraphicsState.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2MutablePath.h>
#import <Onyx2D/O2Paint_axialGradient.h>
#import <Onyx2D/O2Paint_conicGradient.h>
#import <Onyx2D/O2Paint_color.h>
#import <Onyx2D/O2Paint_image.h>
#import <Onyx2D/O2Paint_pattern.h>
#import <Onyx2D/O2Paint_radialGradient.h>
#import <Onyx2D/O2Shading.h>
#import <Onyx2D/O2Surface.h>
#import <Onyx2D/VGPath.h>
#include <limits.h>
#include <math.h>
#include <string.h>
#include "O2SourceOverSSE2.h"
#include "O2PixelSamples.h"

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
#include <arm_neon.h>
#endif

#define MAX_SAMPLES COVERAGE_MULTIPLIER

// The most edges a context keeps allocated for the next paths once a path is
// done: a path with more allocates the others again.
#define EDGES_KEPT 1024

void O2DContextClipAndFillEdges(O2Context_builtin *self, int fillRuleMask);

// The viewport and the mask that the first phaseCount phases of a clip state, and its soft mask, give on a surface
// of width x height. Immutable, so that the saved states that have these phases in common can share it.
@interface O2ClipRaster : NSObject {
  @public
    size_t _width, _height;
    NSUInteger _phaseCount;
    O2ClipPhase *_softMask;
    int _x, _y, _viewportWidth, _viewportHeight;
    O2Surface *_mask;
}
@end

@implementation O2ClipRaster
- (void) dealloc {
    [_softMask release];
    [_mask release];
    [super dealloc];
}
@end

@implementation O2Context_builtin

// Frees the allocated edges from index start on.
static void O2RasterizerFreeEdgesFrom(O2Context_builtin *self, int start) {
    int i;

    for (i = start; i < self->_edgesAllocated; i++) {
        NSZoneFree(NULL, self->_edges[i]->samples);
        NSZoneFree(NULL, self->_edges[i]);
    }
    self->_edgesAllocated = MIN(self->_edgesAllocated, start);
}

+ (BOOL) canInitBitmap {
    return YES;
}

- (void) reallocateForSurface {
    free(self->_winding);
    self->_winding = NULL;
    self->_windingCount = 0;
    free(self->_windingCarry);
    self->_windingCarry = NULL;
    self->_windingCarryCount = 0;
    free(self->_increase);
    self->_increase = NULL;
    self->_increaseCount = 0;
}

- initWithSurface: (O2Surface *) surface flipped: (BOOL) flipped {
    [super initWithSurface: surface flipped: flipped];

    _clipMask = nil;
    _clipMaskSpare = nil;

    O2PaintRef paint =
            [[O2Paint_color alloc] initWithGray: 0
                                          alpha: 1
                        surfaceToPaintTransform: O2AffineTransformIdentity];

    O2ContextSetupPaintAndBlendMode(self, paint, kO2BlendModeNormal);

    O2PaintRelease(paint);

    _vpwidth = self->_vpheight = 0;

    _edgeCount = 0;
    _edgesAllocated = 0;
    _edgeCapacity = 256;
    _edges = NSZoneMalloc(NULL, self->_edgeCapacity * sizeof(Edge *));
    _sortCache = NSZoneMalloc(NULL, self->_edgeCapacity * sizeof(Edge *));
    _rowEdgeEnd = NULL;
    _rowEdgeEndCount = 0;

    sampleSizeShift = 0;
    numSamples = 0;
    samplesWeight = 0;
    samplesX = NSZoneMalloc(NULL, MAX_SAMPLES * sizeof(O2Float));
    samplesY = NSZoneMalloc(NULL, MAX_SAMPLES * sizeof(O2Float));
    samplesHull = NSZoneMalloc(NULL, MAX_SAMPLES * sizeof(int));
    samplesHullCount = 0;

    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(_surface),
                            O2ImageGetHeight(_surface));
    return self;
}

- (void) dealloc {
    [_clipMask release];
    [_clipMaskSpare release];
    [_paint release];

    if (_edges != NULL) {
        O2RasterizerFreeEdgesFrom(self, 0);
        NSZoneFree(NULL, _edges);
    }
    if (_sortCache != NULL)
        NSZoneFree(NULL, _sortCache);
    free(_rowEdgeEnd);

    if (_winding != NULL)
        free(_winding);
    if (_windingCarry != NULL)
        free(_windingCarry);
    if (_increase != NULL)
        free(_increase);
    if (samplesX != NULL)
        NSZoneFree(NULL, samplesX);
    if (samplesY != NULL)
        NSZoneFree(NULL, samplesY);
    if (samplesHull != NULL)
        NSZoneFree(NULL, samplesHull);

    [super dealloc];
}

- (O2Surface *) surface {
    return _surface;
}

- (void) setWidth: (size_t) width
                          height: (size_t) height
        reallocateOnlyIfRequired: (BOOL) roir
{
    [_surface setWidth: width height: height reallocateOnlyIfRequired: roir];
    [self reallocateForSurface];
    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(_surface),
                            O2ImageGetHeight(_surface));
    O2AffineTransform flip = {1, 0, 0, -1, 0, O2ImageGetHeight(_surface)};
    O2GStateSetDeviceSpaceCTM(O2ContextCurrentGState(self), flip);
}

- (O2Surface *) createSurfaceWithWidth: (size_t) width height: (size_t) height {
    return [[[self surfaceClass] alloc]
               initWithBytes: NULL
                       width: width
                      height: height
            bitsPerComponent: O2ImageGetBitsPerComponent(_surface)
                 bytesPerRow: 0
                  colorSpace: O2ImageGetColorSpace(_surface)
                  bitmapInfo: O2ImageGetBitmapInfo(_surface)];
}

- (O2Size) size {
    return O2SizeMake(O2ImageGetWidth(_surface), O2ImageGetHeight(_surface));
}

- (O2ContextRef) createCompatibleContextWithSize: (O2Size) size
                                          unused: (NSDictionary *) unused
{
    // A layer (a transparency layer, a CGLayer) holds content that is composited onto the context
    // afterwards, so it needs an alpha channel even where the context's own surface has none.
    O2BitmapInfo bitmapInfo = O2ImageGetBitmapInfo(_surface);
    O2BitmapInfo alphaInfo = bitmapInfo & kO2BitmapAlphaInfoMask;

    if (alphaInfo == kO2ImageAlphaNoneSkipFirst || alphaInfo == kO2ImageAlphaNone)
        bitmapInfo = (bitmapInfo & ~kO2BitmapAlphaInfoMask) | kO2ImageAlphaPremultipliedFirst;
    else if (alphaInfo == kO2ImageAlphaNoneSkipLast)
        bitmapInfo = (bitmapInfo & ~kO2BitmapAlphaInfoMask) | kO2ImageAlphaPremultipliedLast;

    O2Surface *surface = [[[self surfaceClass] alloc] initWithBytes: NULL
                                                              width: ceil(size.width)
                                                             height: ceil(size.height)
                                                   bitsPerComponent: O2ImageGetBitsPerComponent(_surface)
                                                        bytesPerRow: 0
                                                         colorSpace: O2ImageGetColorSpace(_surface)
                                                         bitmapInfo: bitmapInfo];
    O2ContextRef result = [[[self class] alloc] initWithSurface: surface
                                                        flipped: NO];
    [surface release];
    return result;
}

// With a shadow in the graphics state, what an operation paints is painted as a group and composited with the shadow
// (as for a transparency layer, which turns the shadow off inside itself). YES when a group was begun: the caller then
// paints, ends the group with endTransparencyLayer and returns. NO when there is no shadow and nothing was begun.
// (No blocks here: the PowerPC slice is built with a compiler that has none.)
- (BOOL) beginShadowGroup {
    if (O2ContextCurrentGState(self)->_shadowKernel == NULL)
        return NO;

    [self beginTransparencyLayerWithInfo: nil];
    return YES;
}

- (void) beginTransparencyLayerWithInfo: (NSDictionary *) unused {
    O2LayerRef layer = O2LayerCreateWithContext(self, [self size], unused);

    [self->_layerStack addObject: layer];
    O2LayerRelease(layer);
    O2ContextSaveGState(self);

    /**
     * From Cocoa doc :
     * graphics state parameters remain unchanged except for alpha (which is set
     * to 1), shadow (which is turned off), blend mode (which is set to normal),
     * and other parameters that affect the final composite.
     */
    O2GStateSetBlendMode(O2ContextCurrentGState(self), kO2BlendModeNormal);
    [O2ContextCurrentGState(self) setShadowOffset: O2SizeZero
                                             blur: 0.
                                            color: nil];
    // The ring of a focus ring style goes around the group as a whole.
    O2GStateSetFocusRing(O2ContextCurrentGState(self), nil, 0, 0);
    O2GStateSetAlpha(O2ContextCurrentGState(self), 1.);
}

- (void) endTransparencyLayer {
    O2LayerRef layer = O2LayerRetain([self->_layerStack lastObject]);

    O2ContextRestoreGState(self);
    [self->_layerStack removeLastObject];

    O2Size size = [self size];

    // The layer holds device pixels, which go back where they are: neither the user CTM nor what the device transform has
    // besides the flip (the scale of the display, the place of the content in a surface with a window frame) applies.
    // That is in the base transform, whose units the offset of a shadow has.
    O2AffineTransform devicePixels = O2AffineTransformMake(1, 0, 0, -1, 0, size.height);
    O2GState *gState = O2ContextCurrentGState(self);
    O2AffineTransform base = O2AffineTransformConcat(
            O2AffineTransformInvert(gState->_userSpaceTransform),
            gState->_deviceSpaceTransform);
    O2ContextSaveGState(self);
    @try {
        // A group is laid over what is there: copying it would clear everything the group left transparent.
        if (O2ContextCurrentGState(self)->_blendMode == kO2BlendModeCopy)
            O2GStateSetBlendMode(O2ContextCurrentGState(self), kO2BlendModeNormal);
        O2GStateSetUserSpaceCTM(O2ContextCurrentGState(self),
                                O2AffineTransformIdentity);
        O2GStateSetDeviceSpaceCTM(O2ContextCurrentGState(self), devicePixels);

        if (O2ContextCurrentGState(self)->_shadowKernel) {
            O2Surface *shadow =
                    [self createSurfaceWithWidth: O2ImageGetWidth(_surface)
                                          height: O2ImageGetHeight(_surface)];

            O2SurfaceGaussianBlur(shadow, O2LayerGetSurface(layer),
                                  O2ContextCurrentGState(self)->_shadowKernel,
                                  O2ContextCurrentGState(self)->_shadowColor);
            O2Size shadowOffset = O2ContextCurrentGState(self)->_shadowOffset;
            // the shadow itself and the group are painted without a shadow of their own
            [O2ContextCurrentGState(self) setShadowOffset: O2SizeZero blur: 0. color: nil];
            O2Float shadowX = shadowOffset.width * base.a + shadowOffset.height * base.c;
            O2Float shadowY = -(shadowOffset.width * base.b + shadowOffset.height * base.d);
            O2ContextDrawImage(self, O2RectMake(shadowX, shadowY, size.width, size.height), shadow);
            [shadow release];
        }

        O2Rect bounds = O2RectMake(0, 0, size.width, size.height);
        O2GState *current = O2ContextCurrentGState(self);

        if (current->_focusRingColor == nil) {
            O2ContextDrawLayerInRect(self, bounds, layer);
        } else {
            // the ring around the group: below it, above it or in place of it
            int ordering = current->_focusRingOrdering;
            // like the group's surface, which has alpha where the context's own may have none
            O2Surface *group = O2LayerGetSurface(layer);
            O2Surface *ring = [[[self surfaceClass] alloc] initWithBytes: NULL
                                                                   width: O2ImageGetWidth(group)
                                                                  height: O2ImageGetHeight(group)
                                                        bitsPerComponent: O2ImageGetBitsPerComponent(group)
                                                             bytesPerRow: 0
                                                              colorSpace: O2ImageGetColorSpace(group)
                                                              bitmapInfo: O2ImageGetBitmapInfo(group)];

            O2SurfaceFocusRing(ring, group, current->_focusRingRadius, current->_focusRingColor);
            O2GStateSetFocusRing(current, nil, 0, 0);
            if (ordering == 2)
                O2ContextDrawLayerInRect(self, bounds, layer);
            O2ContextDrawImage(self, bounds, ring);
            if (ordering == 1)
                O2ContextDrawLayerInRect(self, bounds, layer);
            [ring release];
        }
    } @finally {
        O2ContextRestoreGState(self);
        O2LayerRelease(layer);
    }
}

void O2ContextDeviceClipReset_builtin(O2Context_builtin *self) {
    O2RasterizerSetViewport(self, 0, 0, O2ImageGetWidth(self->_surface),
                            O2ImageGetHeight(self->_surface));
}

ONYX2D_STATIC void O2ContextClipViewportToPath(O2Context_builtin *self,
                                               O2Path *path)
{
    O2Rect viewport =
            O2RectMake(self->_vpx, self->_vpy, self->_vpwidth, self->_vpheight);
    O2Rect rect = O2PathGetBoundingBox(path);

    rect = O2RectIntegral(rect);

    viewport = O2RectIntersection(viewport, rect);

    self->_vpx = viewport.origin.x;
    self->_vpy = viewport.origin.y;
    self->_vpwidth = viewport.size.width;
    self->_vpheight = viewport.size.height;
}

/* A clip to rectangles at whole pixels (the clips AppKit makes for a view that is
   redrawn in several places: each view of the hierarchy clips to the list of its
   dirty rectangles) needs no rasterizer: the mask keeps what is inside one of the
   rectangles and loses the rest. Painting the rectangles with the rasterizer into a
   surface, and multiplying the mask by it, took time in proportion to the area of the
   rectangles' bounding box for each clip. Done when the path is nothing but a few
   axis aligned rectangles whose edges are at whole pixels, which either all run the
   same way round (their union is the fill with the non-zero rule), or do not overlap
   (the union is the fill with either rule). Returns NO when the path is anything else. */
ONYX2D_STATIC BOOL O2ContextClipMaskToPixelRectangles(O2Path *path, BOOL evenOdd, uint8_t *bytes,
                                                      size_t bytesPerRow, long vx, long vy, long vw, long vh)
{
    enum { MaxRectangles = 16 };
    O2Rect rects[MaxRectangles];
    long x0[MaxRectangles], x1[MaxRectangles], y0[MaxRectangles], y1[MaxRectangles];
    BOOL sameDirection;
    NSUInteger count = O2PathGetRectangles(path, rects, MaxRectangles, &sameDirection), i, j;

    if (count == 0)
        return NO;
    for (i = 0; i < count; i++) {
        O2Rect r = rects[i];

        if (r.origin.x != floor(r.origin.x) || r.origin.y != floor(r.origin.y) || r.size.width != floor(r.size.width) ||
            r.size.height != floor(r.size.height))
            return NO;
        x0[i] = MAX(vx, (long) r.origin.x);
        y0[i] = MAX(vy, (long) r.origin.y);
        x1[i] = MIN(vx + vw, (long) (r.origin.x + r.size.width));
        y1[i] = MIN(vy + vh, (long) (r.origin.y + r.size.height));
    }
    if (!sameDirection || evenOdd) {
        for (i = 0; i < count; i++)
            for (j = i + 1; j < count; j++)
                if (rects[i].origin.x < rects[j].origin.x + rects[j].size.width &&
                    rects[j].origin.x < rects[i].origin.x + rects[i].size.width &&
                    rects[i].origin.y < rects[j].origin.y + rects[j].size.height &&
                    rects[j].origin.y < rects[i].origin.y + rects[i].size.height)
                    return NO;
    }

    // Only the viewport is read from the mask, so only the viewport is changed
    for (long y = vy; y < vy + vh; y++) {
        uint8_t *line = bytes + y * bytesPerRow;
        long from[MaxRectangles], to[MaxRectangles];
        NSUInteger spans = 0;

        // The spans of the row inside a rectangle, in order of their start
        for (i = 0; i < count; i++) {
            if (y < y0[i] || y >= y1[i] || x1[i] <= x0[i])
                continue;

            NSUInteger at = spans++;

            while (at > 0 && from[at - 1] > x0[i]) {
                from[at] = from[at - 1];
                to[at] = to[at - 1];
                at--;
            }
            from[at] = x0[i];
            to[at] = x1[i];
        }

        long done = vx;     // the pixels before this one are dealt with

        for (i = 0; i < spans; i++) {
            if (from[i] > done)
                memset(line + done, 0, from[i] - done);
            if (to[i] > done)
                done = to[i];
        }
        if (vx + vw > done)
            memset(line + done, 0, vx + vw - done);
    }
    return YES;
}

// Makes _clipMask a mask of width x height that nothing else refers to, holding what the clips so far left in the
// viewport. Only the viewport is read from a mask (everything outside is clipped away before the mask is looked at),
// so only the viewport is set.
ONYX2D_STATIC BOOL O2ContextMakeClipMaskWritable(O2Context_builtin *self, size_t width, size_t height)
{
    if (self->_clipMask != nil && [self->_clipMask retainCount] == 1)
        return YES;

    O2Surface *mask;

    if (self->_clipMaskSpare != nil && O2ImageGetWidth(self->_clipMaskSpare) == width &&
        O2ImageGetHeight(self->_clipMaskSpare) == height)
    {
        mask = self->_clipMaskSpare;
        self->_clipMaskSpare = nil;
    } else {
        O2ColorSpaceRef gray = O2ColorSpaceCreateDeviceGray();

        [self->_clipMaskSpare release];
        self->_clipMaskSpare = nil;
        mask = [[O2Surface alloc] initWithBytes: NULL
                                          width: width
                                         height: height
                               bitsPerComponent: 8
                                    bytesPerRow: 0
                                     colorSpace: gray
                                     bitmapInfo: kO2ImageAlphaNone];
        O2ColorSpaceRelease(gray);
        if (mask == nil)
            return NO;
    }

    long x0 = MAX(0, self->_vpx);
    long x1 = MIN((long) width, self->_vpx + self->_vpwidth);
    long y1 = MIN((long) height, self->_vpy + self->_vpheight);

    for (long y = MAX(0, self->_vpy); y < y1 && x0 < x1; y++) {
        uint8_t *line = (uint8_t *) O2SurfaceGetPixelBytes(mask) + y * O2SurfaceGetBytesPerRow(mask) + x0;

        if (self->_clipMask == nil)
            memset(line, 0xFF, x1 - x0);
        else
            memcpy(line,
                   (uint8_t *) O2SurfaceGetPixelBytes(self->_clipMask) +
                           y * O2SurfaceGetBytesPerRow(self->_clipMask) + x0,
                   x1 - x0);
    }
    [self->_clipMask release];
    self->_clipMask = mask;
    return YES;
}

/* Clipping to a path keeps the area the path covers, with the coverage of its
   edge pixels, in the per pixel clip mask that masks and earlier paths also
   use. An axis aligned rectangle only narrows the viewport, as before, so
   the common rectangular clips need no mask. The path is in device space. */
ONYX2D_STATIC void O2ContextClipToPathShape(O2Context_builtin *self,
                                            O2Path *path, BOOL evenOdd)
{
    O2Rect rect;

    if (O2PathIsRect(path, &rect)) {
        O2ContextClipViewportToPath(self, path);
        return;
    }
    O2ContextClipViewportToPath(self, path);

    size_t width = O2ImageGetWidth(self->_surface);
    size_t height = O2ImageGetHeight(self->_surface);

    if (width == 0 || height == 0)
        return;

    if (!O2ContextMakeClipMaskWritable(self, width, height))
        return;

    uint8_t *bytes = O2SurfaceGetPixelBytes(self->_clipMask);
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(self->_clipMask);

    if (self->_vpx >= 0 && self->_vpy >= 0 && self->_vpx + self->_vpwidth <= (long) width &&
        self->_vpy + self->_vpheight <= (long) height &&
        O2ContextClipMaskToPixelRectangles(path, evenOdd, bytes, bytesPerRow, self->_vpx, self->_vpy, self->_vpwidth,
                                           self->_vpheight))
        return;

    // The area the path can cover, in whole pixels of the surface.
    O2Rect box = O2PathGetBoundingBox(path);
    long x0 = MAX(0, (long) floor(box.origin.x));
    long y0 = MAX(0, (long) floor(box.origin.y));
    long x1 = MIN((long) width, (long) ceil(box.origin.x + box.size.width));
    long y1 = MIN((long) height, (long) ceil(box.origin.y + box.size.height));
    long boxWidth = x1 - x0, boxHeight = y1 - y0;

    // Everything outside the area is clipped away.
    for (long y = 0; y < (long) height; y++) {
        uint8_t *line = bytes + y * bytesPerRow;

        if (y < y0 || y >= y1 || boxWidth <= 0) {
            memset(line, 0, width);
        } else {
            memset(line, 0, x0);
            memset(line + x1, 0, width - x1);
        }
    }
    if (boxWidth <= 0 || boxHeight <= 0)
        return;

    // Coverage of the path, rendered white on black by the context's own
    // anti-aliasing rasterizer into a surface of the area's size.
    O2ColorSpaceRef gray = O2ColorSpaceCreateDeviceGray();
    O2Surface *coverage = [[O2Surface alloc] initWithBytes: NULL
                                                     width: boxWidth
                                                    height: boxHeight
                                          bitsPerComponent: 8
                                               bytesPerRow: 0
                                                colorSpace: gray
                                                bitmapInfo: kO2ImageAlphaNone];

    O2ColorSpaceRelease(gray);
    if (coverage == nil)
        return;
    memset(O2SurfaceGetPixelBytes(coverage), 0,
           O2SurfaceGetBytesPerRow(coverage) * boxHeight);

    // The path is in device space, which is what the coverage surface is in as
    // well: its context must not flip it a second time.
    O2Context_builtin *context = [[[self class] alloc] initWithSurface: coverage
                                                               flipped: YES];
    O2MutablePathRef moved = O2PathCreateMutableCopy(path);

    O2PathApplyTransform(moved, O2AffineTransformMakeTranslation(-x0, -y0));
    O2ContextAddPath(context, moved);
    O2ContextSetGrayFillColor(context, 1, 1);
    if (evenOdd)
        O2ContextEOFillPath(context);
    else
        O2ContextFillPath(context);
    O2PathRelease(moved);

    uint8_t *source = O2SurfaceGetPixelBytes(coverage);
    size_t sourceBytesPerRow = O2SurfaceGetBytesPerRow(coverage);

    for (long y = 0; y < boxHeight; y++) {
        uint8_t *line = bytes + (y0 + y) * bytesPerRow + x0;
        uint8_t *from = source + y * sourceBytesPerRow;

        for (long x = 0; x < boxWidth; x++)
            line[x] = (line[x] * (unsigned) from[x] + 127) / 255;
    }
    O2ContextRelease(context);
    [coverage release];
}

void O2ContextDeviceClipToNonZeroPath_builtin(O2Context_builtin *self,
                                              O2Path *path)
{
    O2ContextClipToPathShape(self, path, NO);
}

void O2ContextDeviceClipToEvenOddPath_builtin(O2Context_builtin *self,
                                              O2Path *path)
{
    O2ContextClipToPathShape(self, path, YES);
}

static void O2ContextDeviceClipToMask_builtin(O2Context_builtin *self,
                                              O2ClipPhase *phase);

- (void) clipToState: (O2ClipState *) clipState {
    O2ClipState *state = O2GStateClipState(O2ContextCurrentGState(self));
    NSArray *phases = [state clipPhases];
    O2ClipPhase *softMask = [state softMask];
    NSUInteger i, count = [phases count];
    size_t width = O2ImageGetWidth(_surface);
    size_t height = O2ImageGetHeight(_surface);
    O2ClipRaster *raster = O2ClipStateRaster(state);

    // A soft mask applies after the last phase, so a raster with one cannot take further phases
    BOOL reuse = raster != nil && raster->_width == width && raster->_height == height &&
                 raster->_softMask == softMask &&
                 (raster->_phaseCount == count || (raster->_phaseCount < count && softMask == nil));

    if (_clipMask != nil && [_clipMask retainCount] == 1) {
        [_clipMaskSpare release];
        _clipMaskSpare = _clipMask;
    } else
        [_clipMask release];
    _clipMask = nil;

    if (reuse) {
        O2RasterizerSetViewport(self, raster->_x, raster->_y, raster->_viewportWidth, raster->_viewportHeight);
        _clipMask = [raster->_mask retain];
        i = raster->_phaseCount;
        if (i == count)
            return;
    } else {
        O2ContextDeviceClipReset_builtin(self);
        i = 0;
    }
    // Dropped first, so that a mask which only this state held is written in place
    O2ClipStateSetRaster(state, nil);

    for (; i < count; i++) {
        O2ClipPhase *phase = [phases objectAtIndex: i];
        O2Path *path;

        switch (O2ClipPhasePhaseType(phase)) {

        case O2ClipPhaseNonZeroPath:;
            path = O2ClipPhaseObject(phase);
            O2ContextDeviceClipToNonZeroPath_builtin(self, path);
            break;

        case O2ClipPhaseEOPath:;
            path = O2ClipPhaseObject(phase);
            O2ContextDeviceClipToEvenOddPath_builtin(self, path);
            break;

        case O2ClipPhaseMask:
            O2ContextDeviceClipToMask_builtin(self, phase);
            break;
        }
    }

    if (softMask != nil)
        O2ContextDeviceClipToMask_builtin(self, softMask);

    // Without a mask the phases are only rectangles, which cost nothing to apply again
    if (_clipMask != nil) {
        raster = [[O2ClipRaster alloc] init];
        raster->_width = width;
        raster->_height = height;
        raster->_phaseCount = count;
        raster->_softMask = [softMask retain];
        raster->_x = _vpx;
        raster->_y = _vpy;
        raster->_viewportWidth = _vpwidth;
        raster->_viewportHeight = _vpheight;
        raster->_mask = [_clipMask retain];
        O2ClipStateSetRaster(state, raster);
        [raster release];
    }
}

ONYX2D_STATIC O2ColorRef matchColorToSurface(O2Context_builtin *self, O2ColorRef color,
                                           O2ColorRef *owned)
{
    *owned = NULL;
    O2ColorSpaceRef surfaceSpace = O2ImageGetColorSpace(self->_surface);
    O2ColorSpaceRef colorSpace = O2ColorGetColorSpace(color);
    O2ColorProfile surfaceProfile, colorProfile;

    // A device CMYK colour has no profile to match through; it is converted to the surface's RGB or gray.
    if (O2ColorSpaceGetModel(colorSpace) == kO2ColorSpaceModelCMYK &&
        O2ColorSpaceGetModel(surfaceSpace) != kO2ColorSpaceModelCMYK) {
        *owned = O2ColorCreateCopyByMatchingToColorSpace(surfaceSpace, color);
        if (*owned != NULL)
            return *owned;
    }

    CFStringRef surfaceName = O2ColorSpaceGetName(surfaceSpace);
    CFStringRef colorName = O2ColorSpaceGetName(colorSpace);
    if (surfaceName != NULL && colorName != NULL &&
        !CFEqual(surfaceName, colorName) &&
        O2ColorSpaceGetColorProfile(surfaceSpace, &surfaceProfile) &&
        O2ColorSpaceGetColorProfile(colorSpace, &colorProfile)) {
        *owned = O2ColorCreateCopyByMatchingToColorSpace(surfaceSpace, color);
        if (*owned != NULL)
            return *owned;
    }
    return color;
}

ONYX2D_STATIC void resolveRGBA(O2Context_builtin *self, O2ColorRef color,
                               O2Float *r, O2Float *g, O2Float *b, O2Float *a)
{
    O2GState *gState = O2ContextCurrentGState(self);
    O2Float globalAlpha = gState->_alpha;
    size_t count = O2ColorGetNumberOfComponents(color);
    const O2Float *components = O2ColorGetComponents(color);

    if (count == 2) {
        *r = *g = *b = components[0];
        *a = components[1] * globalAlpha;
    } else if (count == 4) {
        *r = components[0];
        *g = components[1];
        *b = components[2];
        *a = components[3] * globalAlpha;
    } else {
        *r = *g = *b = 0;
        *a = globalAlpha;
    }
}

// Also a colour of a pattern space in which no pattern was set yet
ONYX2D_STATIC BOOL isPatternColor(O2ColorRef color) {
    return O2ColorGetPattern(color) != NULL ||
           O2ColorSpaceGetModel(O2ColorGetColorSpace(color)) == kO2ColorSpaceModelPattern;
}

ONYX2D_STATIC O2Paint *createEmptyPaint(void) {
    return [[O2Paint_color alloc] initWithGray: 0 alpha: 0 surfaceToPaintTransform: O2AffineTransformIdentity];
}

/* The paint of a pattern colour: a tile at the resolution the pattern has on the device, repeated. Along each axis
   of pattern space the tile is one step of the tiling or, where a step is wider than what is painted, only that part:
   `painted` is the box of the shape in device space, cut to the clip. What the callback draws outside the bounds of
   its cell is kept, so the bounds don't limit the tile. Pattern space hangs off the default user space of the context,
   so the CTM neither moves nor scales it; the phase is an offset in that space. Observed on macOS 26.7.3 with our own
   patterns in a bitmap context. */
ONYX2D_STATIC O2Paint *createPatternPaint(O2Context_builtin *self, O2ColorRef color, O2Rect painted) {
    // Pixels of a tile, at most; a larger one is drawn at a lower resolution
    const double maxPixels = 4096.0 * 4096.0;
    // Cells that reach into a step from the steps before it, at most, counted over both axes together
    const double maxCells = 1024;
    // A longer step is taken as this one, which keeps the arithmetic finite
    const double maxStep = 1e9;
    // A step of up to this many pixels is one tile also for a smaller shape, which then samples it like a larger one
    const double smallStep = 1024;

    O2GState *gState = O2ContextCurrentGState(self);
    O2PatternRef pattern = O2ColorGetPattern(color);
    O2ColorSpaceRef baseSpace = O2ColorSpaceGetBaseColorSpace(O2ColorGetColorSpace(color));

    // QUIRK: a coloured pattern in a pattern space with a base space paints nothing. Not documented. Evidence:
    // black-box observation on macOS 26.7.3 (tier 2). Test: tests/coregraphics-pattern-drawing.c
    if (pattern == nil || (O2PatternIsColored(pattern) && baseSpace != NULL))
        return createEmptyPaint();

    // Whole device pixels, with two to spare for antialiasing
    double left = MAX(floor(O2RectGetMinX(painted)) - 2, MAX(self->_vpx, 0));
    double top = MAX(floor(O2RectGetMinY(painted)) - 2, MAX(self->_vpy, 0));
    double right = MIN(ceil(O2RectGetMaxX(painted)) + 2, self->_vpx + self->_vpwidth);
    double bottom = MIN(ceil(O2RectGetMaxY(painted)) + 2, self->_vpy + self->_vpheight);

    if (!(left < right && top < bottom))
        return createEmptyPaint();

    O2Rect bounds = [pattern bounds];
    double xStep = fmin(fabs([pattern xstep]), maxStep), yStep = fmin(fabs([pattern ystep]), maxStep);
    O2Size phase = O2GStatePatternPhase(gState);
    O2AffineTransform baseToDevice = O2AffineTransformConcat(O2AffineTransformInvert(gState->_userSpaceTransform),
                                                             gState->_deviceSpaceTransform);
    O2AffineTransform patternToBase = O2AffineTransformConcat(
            [pattern matrix], O2AffineTransformMakeTranslation(phase.width, phase.height));
    O2AffineTransform toDevice = O2AffineTransformConcat(patternToBase, baseToDevice);
    double xScale = hypot(toDevice.a, toDevice.b), yScale = hypot(toDevice.c, toDevice.d);
    double det = (double) toDevice.a * toDevice.d - (double) toDevice.b * toDevice.c;
    O2AffineTransform toPattern = O2AffineTransformInvert(toDevice);
    O2Rect whole = O2RectApplyAffineTransform(
            O2RectMake(0, 0, O2ImageGetWidth(self->_surface), O2ImageGetHeight(self->_surface)), toPattern);
    O2Rect shown = O2RectApplyAffineTransform(O2RectMake(left, top, right - left, bottom - top), toPattern);

    // Nothing to tile: paint nothing (a step of NaN passes fmin, so the step itself is asked)
    if (!(fabs([pattern xstep]) > 0 && fabs([pattern ystep]) > 0 && det != 0 && isfinite(det) &&
          isfinite(shown.size.width) && isfinite(shown.size.height) && isfinite(bounds.size.width) &&
          isfinite(bounds.size.height)))
        return createEmptyPaint();

    // Not repeating only where a step is wider than the painted part, and than the surface unless it is a large tile
    BOOL xRepeats = !(xStep > shown.size.width && (xStep > whole.size.width || xScale * xStep > smallStep));
    BOOL yRepeats = !(yStep > shown.size.height && (yStep > whole.size.height || yScale * yStep > smallStep));
    double width = xScale * (xRepeats ? xStep : shown.size.width);
    double height = yScale * (yRepeats ? yStep : shown.size.height);
    double shrink = width * height > maxPixels ? sqrt(maxPixels / (width * height)) : 1;
    double xPixels = xScale * shrink, yPixels = yScale * shrink; // of the tile, per unit of pattern space
    // A part of a step starts and ends on the pixel grid that starts at the bounds, whatever the shape, so that two
    // shapes sample the same cells. (The small numbers keep a side that is whole but for rounding from gaining a pixel.)
    double xFrom = floor((shown.origin.x - bounds.origin.x) * xPixels + 0.001);
    double yFrom = floor((shown.origin.y - bounds.origin.y) * yPixels + 0.001);
    double columnsWide = xRepeats ? ceil(width * shrink - 0.001)
                                  : ceil((O2RectGetMaxX(shown) - bounds.origin.x) * xPixels - 0.001) - xFrom;
    double rowsHigh = yRepeats ? ceil(height * shrink - 0.001)
                               : ceil((O2RectGetMaxY(shown) - bounds.origin.y) * yPixels - 0.001) - yFrom;
    O2Rect tile = O2RectMake(bounds.origin.x + (xRepeats ? 0 : xFrom / xPixels),
                             bounds.origin.y + (yRepeats ? 0 : yFrom / yPixels),
                             xRepeats ? xStep : MAX(1, columnsWide) / xPixels,
                             yRepeats ? yStep : MAX(1, rowsHigh) / yPixels);
    O2Size size = O2SizeMake(MIN(MAX(1, columnsWide), maxPixels), 1);
    size.height = MIN(MAX(1, rowsHigh), floor(maxPixels / size.width));

    O2ContextRef context = [self createCompatibleContextWithSize: size unused: nil];
    O2Float alpha = O2ColorGetAlpha(color) * gState->_alpha;

    O2ContextConcatCTM(context,
                       O2AffineTransformMakeScale(size.width / tile.size.width, size.height / tile.size.height));
    // QUIRK: what the callback draws outside the cell bounds is kept, although Apple's programming guide says cells
    // are clipped to them. Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/coregraphics-pattern-drawing.c ("drawing outside small bounds is kept")
    O2ContextConcatCTM(context, O2AffineTransformMakeTranslation(-tile.origin.x, -tile.origin.y));

    if (!O2PatternIsColored(pattern) && baseSpace != NULL) {
        // The callback starts with the given colour for fills and strokes
        O2ColorRef base = O2ColorCreate(baseSpace, O2ColorGetComponents(color));
        O2ColorRef opaque = O2ColorCreateCopyWithAlpha(base, 1);

        O2ContextSetFillColorWithColor(context, opaque);
        O2ContextSetStrokeColorWithColor(context, opaque);
        O2ColorRelease(opaque);
        O2ColorRelease(base);
    }

    // A step smaller than the cell lets the cells before it reach in; the later ones lie on top. The callback is not
    // clipped to the bounds: macOS 26.7.3 showed what it drew outside bounds that differ from the step.
    double columns = MAX(1, ceil(bounds.size.width / xStep)), rows = MAX(1, ceil(bounds.size.height / yStep));

    if (columns * rows > maxCells) {
        columns = MIN(columns, MAX(32, floor(maxCells / MIN(rows, 32))));
        rows = MIN(rows, floor(maxCells / columns));
    }

    // A part of a step can lie across the border of two of them. Both are drawn whole, the later one on top.
    double firstColumn = xRepeats ? 0 : floor((tile.origin.x - bounds.origin.x) / xStep);
    double firstRow = yRepeats ? 0 : floor((tile.origin.y - bounds.origin.y) / yStep);
    double lastColumn = xRepeats ? 0 : ceil((tile.origin.x + tile.size.width - bounds.origin.x) / xStep) - 1;
    double lastRow = yRepeats ? 0 : ceil((tile.origin.y + tile.size.height - bounds.origin.y) / yStep) - 1;
    O2Paint *result = nil;

    O2PatternRetain(pattern); // a callback may replace the colour that holds it
    @try {
        for (double stepRow = firstRow; stepRow <= lastRow; stepRow++) {
            for (double stepColumn = firstColumn; stepColumn <= lastColumn; stepColumn++) {
                for (int row = 1 - (int) rows; row <= 0; row++) {
                    for (int column = 1 - (int) columns; column <= 0; column++) {
                        O2ContextSaveGState(context);
                        O2ContextConcatCTM(context, O2AffineTransformMakeTranslation((stepColumn + column) * xStep,
                                                                                     (stepRow + row) * yStep));
                        [pattern drawInContext: context];
                        O2ContextRestoreGState(context);
                    }
                }
            }
        }

        // Device pixel -> pattern space -> pixel of the tile
        O2AffineTransform patternToTile = O2AffineTransformConcat(
                O2AffineTransformConcat(
                        O2AffineTransformMakeTranslation(-tile.origin.x, -tile.origin.y),
                        O2AffineTransformMakeScale(size.width / tile.size.width, size.height / tile.size.height)),
                O2AffineTransformMake(1, 0, 0, -1, 0, size.height));
        result = [[O2Paint_pattern alloc]
                      initWithImage: [(O2Context_builtin *) context surface]
            surfaceToPaintTransform: O2AffineTransformConcat(O2AffineTransformInvert(toDevice), patternToTile)
                              alpha: alpha];
    } @finally {
        O2ContextRelease(context);
        O2PatternRelease(pattern);
    }
    return result;
}

O2Paint *O2ContextCreatePatternPaint(O2Context_builtin *self, O2ColorRef color,
                                     O2Rect painted)
{
    if (color == NULL || !isPatternColor(color))
        return nil;

    return createPatternPaint(self, color, painted);
}

ONYX2D_STATIC O2Paint *paintFromColor(O2Context_builtin *self, O2ColorRef color,
                                      O2AffineTransform surfaceToPaintMatrix, O2Rect painted)
{
    O2Paint *result = nil;
    O2PatternRef pattern = O2ColorGetPattern(color);
    O2ColorRef converted = NULL;

    if (isPatternColor(color))
        result = createPatternPaint(self, color, painted);
    else {
        color = matchColorToSurface(self, color, &converted);
        O2Float r, g, b, a;
        resolveRGBA(self, color, &r, &g, &b, &a);
        result = [[O2Paint_color alloc] initWithRed: r
                                              green: g
                                               blue: b
                                              alpha: a
                            surfaceToPaintTransform: surfaceToPaintMatrix];
    }

    O2ColorRelease(converted);
    return result;
}

ONYX2D_STATIC BOOL tryFillAxisAlignedSolidRects(O2Context_builtin *self,
                                                O2GState *gState,
                                                O2PathDrawingMode drawingMode)
{
#ifndef __LITTLE_ENDIAN__
    (void)self;
    (void)gState;
    (void)drawingMode;
    return NO;
#else
    enum { MaxFastRectangles = 16 };
    const double epsilon = 1.0e-6;

    if (drawingMode != kO2PathFill && drawingMode != kO2PathEOFill)
        return NO;
    if (self->_clipMask != nil)
        return NO;

    O2BlendMode mode = gState->_blendMode;
    if (mode != kO2BlendModeNormal && mode != kO2BlendModeCopy &&
        mode != kO2BlendModeClear)
        return NO;
    if (mode != kO2BlendModeClear &&
        (gState->_fillColor == NULL || isPatternColor(gState->_fillColor)))
        return NO;

    O2Surface *surface = ([self->_layerStack count] > 0)
            ? O2LayerGetSurface([self->_layerStack lastObject])
            : self->_surface;
    if (surface == nil)
        return NO;

    O2BitmapInfo surfaceInfo = O2ImageGetBitmapInfo(surface);
    O2BitmapInfo surfaceAlpha = surfaceInfo & kO2BitmapAlphaInfoMask;
    if (O2ImageGetBitsPerComponent(surface) != 8 ||
        O2ImageGetBitsPerPixel(surface) != 32 ||
        O2ColorSpaceGetModel(O2ImageGetColorSpace(surface)) != kO2ColorSpaceModelRGB ||
        (surfaceInfo & kO2BitmapByteOrderMask) != kO2BitmapByteOrder32Little ||
        (surfaceAlpha != kO2ImageAlphaPremultipliedFirst &&
         surfaceAlpha != kO2ImageAlphaNoneSkipFirst))
        return NO;

    uint8_t *pixels = O2SurfaceGetPixelBytes(surface);
    if (pixels == NULL)
        return NO;

    O2AffineTransform ut = gState->_userSpaceTransform;
    double det = (double)ut.a * (double)ut.d - (double)ut.b * (double)ut.c;
    if (!isfinite(det) || fabs(det) <= 1.0e-12)
        return NO;

    O2AffineTransform baseToDevice = O2AffineTransformConcat(
            O2AffineTransformInvert(ut), gState->_deviceSpaceTransform);
    if (!isfinite(baseToDevice.a) || !isfinite(baseToDevice.b) ||
        !isfinite(baseToDevice.c) || !isfinite(baseToDevice.d) ||
        !isfinite(baseToDevice.tx) || !isfinite(baseToDevice.ty))
        return NO;
    if (baseToDevice.b != 0.0f || baseToDevice.c != 0.0f ||
        baseToDevice.a == 0.0f || baseToDevice.d == 0.0f)
        return NO;

    O2Rect rects[MaxFastRectangles];
    BOOL sameDirection = NO;
    NSUInteger count = O2PathGetRectangles(self->_path, rects, MaxFastRectangles,
                                           &sameDirection);
    if (count == 0)
        return NO;

    long rx0[MaxFastRectangles], rx1[MaxFastRectangles];
    long ry0[MaxFastRectangles], ry1[MaxFastRectangles];
    for (NSUInteger i = 0; i < count; i++) {
        double ax = (double)rects[i].origin.x * baseToDevice.a + baseToDevice.tx;
        double bx = ((double)rects[i].origin.x + rects[i].size.width) *
                    baseToDevice.a + baseToDevice.tx;
        double ay = (double)rects[i].origin.y * baseToDevice.d + baseToDevice.ty;
        double by = ((double)rects[i].origin.y + rects[i].size.height) *
                    baseToDevice.d + baseToDevice.ty;

        double left = ax < bx ? ax : bx;
        double right = ax > bx ? ax : bx;
        double top = ay < by ? ay : by;
        double bottom = ay > by ? ay : by;
        if (!isfinite(left) || !isfinite(right) || !isfinite(top) ||
            !isfinite(bottom))
            return NO;

        double rl = round(left), rr = round(right);
        double rt = round(top), rb = round(bottom);
        if (fabs(left - rl) > epsilon || fabs(right - rr) > epsilon ||
            fabs(top - rt) > epsilon || fabs(bottom - rb) > epsilon)
            return NO;

        if (rl < -1e9 || rr > 1e9 || rt < -1e9 || rb > 1e9)
            return NO;

        rx0[i] = (long)rl;
        rx1[i] = (long)rr;
        ry0[i] = (long)rt;
        ry1[i] = (long)rb;
    }

    O2argb8u solid = {0, 0, 0, 0};
    O2BlendMode effectiveMode = mode;
    if (mode == kO2BlendModeClear) {
        effectiveMode = kO2BlendModeCopy;
    } else {
        O2ColorRef converted = NULL;
        O2ColorRef matched = matchColorToSurface(self, gState->_fillColor, &converted);
        O2Float r, g, b, a;
        resolveRGBA(self, matched, &r, &g, &b, &a);
        O2ColorRelease(converted);
        O2argb32f c32 = O2argb32fPremultiply(O2argb32fClamp(O2argb32fInit(r, g, b, a)));
        solid = O2argb8uFromO2argb32f(c32);
    }

    if (effectiveMode == kO2BlendModeNormal && solid.a < 255 &&
        surfaceAlpha == kO2ImageAlphaNoneSkipFirst)
        return NO;

    BOOL useCopy = (effectiveMode == kO2BlendModeCopy || solid.a == 255);
    if (count > 1 && (!sameDirection || drawingMode == kO2PathEOFill || !useCopy)) {
        for (NSUInteger i = 0; i < count; i++) {
            for (NSUInteger j = i + 1; j < count; j++) {
                if (rx0[i] < rx1[j] && rx0[j] < rx1[i] &&
                    ry0[i] < ry1[j] && ry0[j] < ry1[i])
                    return NO;
            }
        }
    }

    if (effectiveMode == kO2BlendModeNormal && solid.a == 0) {
        O2PathReset(self->_path);
        return YES;
    }

    long surfW = (long)O2ImageGetWidth(surface);
    long surfH = (long)O2ImageGetHeight(surface);
    long vx0 = MAX(0L, (long)self->_vpx);
    long vy0 = MAX(0L, (long)self->_vpy);
    long vx1 = MIN(surfW, (long)self->_vpx + (long)self->_vpwidth);
    long vy1 = MIN(surfH, (long)self->_vpy + (long)self->_vpheight);
    if (vx0 < vx1 && vy0 < vy1) {
        size_t bytesPerRow = O2SurfaceGetBytesPerRow(surface);
        for (NSUInteger i = 0; i < count; i++) {
            long x0 = MAX(vx0, rx0[i]);
            long x1 = MIN(vx1, rx1[i]);
            long y0 = MAX(vy0, ry0[i]);
            long y1 = MIN(vy1, ry1[i]);
            if (x0 >= x1 || y0 >= y1)
                continue;
            int spanLen = (int)(x1 - x0);
            for (long y = y0; y < y1; y++) {
                O2argb8u *dst = (O2argb8u *)(pixels + (size_t)y * bytesPerRow) + x0;
                if (useCopy)
                    O2argb8u_copy_solid_by_coverage(solid, dst, COVERAGE_MULTIPLIER, spanLen);
                else
                    O2argb8u_sover_solid_by_coverage(solid, dst, COVERAGE_MULTIPLIER, spanLen);
            }
        }
    }

    O2PathReset(self->_path);
    return YES;
#endif
}

- (void) drawPath: (O2PathDrawingMode) drawingMode {
    if ([self beginShadowGroup]) {
        [self drawPath: drawingMode];
        [self endTransparencyLayer];
        return;
    }

    O2GState *gState = O2ContextCurrentGState(self);

    if (tryFillAxisAlignedSolidRects(self, gState, drawingMode))
        return;

    O2RasterizerSetShouldAntialias(self, gState->_shouldAntialias,
                                   gState->_antialiasingQuality);

    /* Path construction is affected by the CTM, and the stroke pen is affected
     * by the CTM , this means path points and the stroke can be affected by
     * different transforms as the CTM can change during path construction and
     * before stroking. For example, creation of transformed shapes which are
     * drawn using an untransformed pen. The current tesselator expects
     * everything to be in user coordinates and it tesselates from there into
     * device space, but the path points are already in base coordinates. So,
     * path points are brought from base coordinates into the active coordinate
     * space using an inverted transform and then everything is tesselated using
     * the CTM into device space.  */

    O2AffineTransform userToSurfaceMatrix = gState->_deviceSpaceTransform;

    O2PathApplyTransform(_path,
                         O2AffineTransformInvert(gState->_userSpaceTransform));
    VGPath *vgPath = [[VGPath alloc] initWithKGPath: _path];

    if (drawingMode != kO2PathStroke) {
        O2AffineTransform surfaceToPaintMatrix =
                userToSurfaceMatrix; // context->m_pathUserToSurface *
                                     // context->m_fillPaintToUser;

        surfaceToPaintMatrix = O2AffineTransformInvert(surfaceToPaintMatrix);

        O2Paint *paint = paintFromColor(
                self, gState->_fillColor, surfaceToPaintMatrix,
                O2RectApplyAffineTransform(O2PathGetBoundingBox(_path), userToSurfaceMatrix));

        O2ContextSetupPaintAndBlendMode(self, paint, gState->_blendMode);
        O2PaintRelease(paint);

        VGPathFill(vgPath, userToSurfaceMatrix, self);

        VGFillRuleMask fillRule =
                (drawingMode == kO2PathFill || drawingMode == kO2PathFillStroke)
                        ? VG_NON_ZERO
                        : VG_EVEN_ODD;

        O2DContextClipAndFillEdges(self, fillRule);
    }

    if (drawingMode >= kO2PathStroke) {
        if (gState->_lineWidth > 0.0f) {
            O2AffineTransform surfaceToPaintMatrix =
                    userToSurfaceMatrix; // = context->m_pathUserToSurface *
                                         // context->m_strokePaintToUser;

            surfaceToPaintMatrix =
                    O2AffineTransformInvert(surfaceToPaintMatrix);

            // How far a miter or a square cap can reach from the path
            O2Float reach = gState->_lineWidth * RI_MAX(gState->_miterLimit, 1.5f) / 2;
            O2Rect box = O2PathGetBoundingBox(_path);
            O2Paint *paint = paintFromColor(
                    self, gState->_strokeColor, surfaceToPaintMatrix,
                    O2RectApplyAffineTransform(O2RectMake(box.origin.x - reach, box.origin.y - reach,
                                                          box.size.width + 2 * reach, box.size.height + 2 * reach),
                                               userToSurfaceMatrix));
            O2ContextSetupPaintAndBlendMode(self, paint, gState->_blendMode);
            O2PaintRelease(paint);

            O2RasterizerClear(self);

            VGPathStroke(vgPath, userToSurfaceMatrix, self,
                         gState->_dashLengths, gState->_dashLengthsCount,
                         gState->_dashPhase,
                         YES /* context->m_strokeDashPhaseReset ? YES : NO*/,
                         gState->_lineWidth, gState->_lineCap,
                         gState->_lineJoin, RI_MAX(gState->_miterLimit, 1.0f));

            O2DContextClipAndFillEdges(self, VG_NON_ZERO);
        }
    }

    O2ContextSetPaint(self, nil);
    [vgPath release];
    O2RasterizerClear(self);
    O2PathReset(_path);
}

- (void) showGlyphs: (const O2Glyph *) glyphs
           advances: (const O2Size *) advances
              count: (NSUInteger) count
{
#if 0
   O2FontRef font=O2ContextCurrentGState(self)->_font;
   int i;
   
   for(i=0;i<count;i++){
    O2Glyph    glyph=glyphs[i];
    O2ImageRef stencil;
   }
#endif
}

// A coordinate as a whole device pixel, clamped far beyond any surface so that
// a huge value cannot overflow; NO for NaN.
static BOOL copyBitsPixel(O2Float value, long *pixel) {
    if (isnan(value))
        return NO;
    *pixel = lround(MAX(MIN(value, (O2Float) 1e9), (O2Float) -1e9));
    return YES;
}

// What NSCopyBits and so -[NSView scrollRect:by:] ask for: the pixels of rect
// are copied to the rectangle of the same size at point, both in user space,
// by whole device pixels (the offset is rounded to them). What would land off
// the surface is left out; the clip is not consulted. The rectangle is taken in
// the context's current state: Darling keeps no graphics state under the number
// gState, so the documented source state cannot be looked up. A rotation other
// than a quarter turn moves the device bounding box of rect.
- (void) copyBitsInRect: (O2Rect) rect
                toPoint: (O2Point) point
                 gState: (int) gState
{
    O2Surface *surface = [_layerStack count] > 0
            ? O2LayerGetSurface([_layerStack lastObject])
            : _surface;
    O2AffineTransform toDevice = O2ContextGetUserSpaceToDeviceSpaceTransform(self);
    uint8_t *pixels = O2SurfaceGetPixelBytes(surface);
    size_t bitsPerPixel = O2ImageGetBitsPerPixel((O2ImageRef) surface);

    if (pixels == NULL || bitsPerPixel == 0 || bitsPerPixel % 8 != 0)
        return;

    size_t bytesPerPixel = bitsPerPixel / 8;
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(surface);
    long width = (long) O2ImageGetWidth((O2ImageRef) surface);
    long height = (long) O2ImageGetHeight((O2ImageRef) surface);

    // the device box of rect, and the offset as the linear part of the
    // transform makes it
    O2Point corners[4] = {
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMinX(rect), O2RectGetMinY(rect)), toDevice),
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMaxX(rect), O2RectGetMinY(rect)), toDevice),
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMaxX(rect), O2RectGetMaxY(rect)), toDevice),
        O2PointApplyAffineTransform(O2PointMake(O2RectGetMinX(rect), O2RectGetMaxY(rect)), toDevice),
    };
    O2Float minX = corners[0].x, maxX = corners[0].x;
    O2Float minY = corners[0].y, maxY = corners[0].y;
    for (int i = 1; i < 4; i++) {
        minX = fmin(minX, corners[i].x);
        maxX = fmax(maxX, corners[i].x);
        minY = fmin(minY, corners[i].y);
        maxY = fmax(maxY, corners[i].y);
    }
    O2Float offsetX = point.x - rect.origin.x, offsetY = point.y - rect.origin.y;
    long left, right, top, bottom, dx, dy;

    if (!copyBitsPixel(minX, &left) || !copyBitsPixel(maxX, &right) ||
        !copyBitsPixel(minY, &top) || !copyBitsPixel(maxY, &bottom) ||
        !copyBitsPixel(toDevice.a * offsetX + toDevice.c * offsetY, &dx) ||
        !copyBitsPixel(toDevice.b * offsetX + toDevice.d * offsetY, &dy))
        return;

    if (dx == 0 && dy == 0)
        return;

    // the pixels of the box that exist and land on the surface
    long fromLeft = MAX(MAX(left, 0L), -dx), fromRight = MIN(MIN(right, width), width - dx);
    long fromTop = MAX(MAX(top, 0L), -dy), fromBottom = MIN(MIN(bottom, height), height - dy);

    if (fromLeft >= fromRight || fromTop >= fromBottom)
        return;

    // rows are copied in the order that never reads one already written
    for (long i = 0; i < fromBottom - fromTop; i++) {
        long row = dy > 0 ? fromBottom - 1 - i : fromTop + i;

        memmove(pixels + (row + dy) * bytesPerRow + (fromLeft + dx) * bytesPerPixel,
                pixels + row * bytesPerRow + fromLeft * bytesPerPixel,
                (fromRight - fromLeft) * bytesPerPixel);
    }
}

- (void) drawShading: (O2Shading *) shading {
    if ([self beginShadowGroup]) {
        [self drawShading: shading];
        [self endTransparencyLayer];
        return;
    }

    O2GState *gState = O2ContextCurrentGState(self);
    O2ClipState *clipState = O2GStateClipState(gState);
    O2Paint *paint;

    O2RasterizerSetShouldAntialias(self, gState->_shouldAntialias,
                                   gState->_antialiasingQuality);

    if ([shading isConic]) {
        paint = [[O2Paint_conicGradient alloc]
                initWithShading: shading
                deviceTransform: gState->_deviceSpaceTransform];
        // a colour space the ramp cannot turn into colours draws nothing
        if (paint == nil)
            return;
    } else if ([shading isAxial])
        paint = [[O2Paint_axialGradient alloc]
                initWithShading: shading
                deviceTransform: gState->_deviceSpaceTransform];
    else
        paint = [[O2Paint_radialGradient alloc]
                initWithShading: shading
                deviceTransform: gState->_deviceSpaceTransform];

    [(O2Paint_ramp *) paint setAlpha: gState->_alpha];
    O2ContextSetupPaintAndBlendMode(self, paint, gState->_blendMode);
    O2PaintRelease(paint);

    switch (O2ClipStateGetType(clipState)) {

    case O2ClipStateTypeOnePath:
    case O2ClipStateTypeOneRectOnePath:;
        VGPath *vgPath =
                [[VGPath alloc] initWithKGPath: O2ClipStateOnePath(clipState)];
        VGPathFill(vgPath, O2AffineTransformIdentity, self);
        // the edges are copies, the path is not needed past the fill
        [vgPath release];
        break;

    default:
    case O2ClipStateTypeNone:
    case O2ClipStateTypeOneRect:
    case O2ClipStateTypeOneRectManyPaths:
    case O2ClipStateTypeManyPaths:
    case O2ClipStateTypeManyPathsAndMasks:
        O2DContextAddEdge(self, O2PointMake(0, 0),
                          O2PointMake(0, O2ImageGetHeight(_surface)));
        O2DContextAddEdge(self, O2PointMake(O2ImageGetWidth(_surface), 0),
                          O2PointMake(O2ImageGetWidth(_surface),
                                      O2ImageGetHeight(_surface)));
        break;
    }

    O2DContextClipAndFillEdges(self, VG_NON_ZERO);
    O2ContextSetPaint(self, nil);
    O2RasterizerClear(self);
}

static inline O2AffineTransform
createImageToSurfaceTransform(O2ImageRef image, O2Rect rect,
                              O2AffineTransform deviceTransform)
{
    O2AffineTransform result =
            O2AffineTransformMakeTranslation(rect.origin.x, rect.origin.y);

    result = O2AffineTransformScale(
            result, rect.size.width / (O2Float) O2ImageGetWidth(image),
            rect.size.height / (O2Float) O2ImageGetHeight(image));
    result = O2AffineTransformConcat(result, deviceTransform);

    O2AffineTransform i2u =
            O2AffineTransformMakeTranslation(0, O2ImageGetHeight(image));
    i2u = O2AffineTransformScale(i2u, 1, -1);

    result = O2AffineTransformConcat(i2u, result);

    return result;
}

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
static const uint8_t kO2SwapTbl[16] = {
    2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15
};
#endif

/* Premultiplied source over: each channel s + d * (1 - a), at most 255. A color above its alpha is legal input. */
ONYX2D_STATIC_INLINE uint32_t O2PixelOver_PRE(uint32_t pixel, uint32_t under) {
    uint32_t keep = 255 - (pixel >> 24);
    uint32_t rb = (pixel & 0x00FF00FFu) + Mul8x2(under, keep);
    uint32_t ag = ((pixel >> 8) & 0x00FF00FFu) + Mul8x2(under >> 8, keep);
    if ((rb | ag) & 0x01000100u) {
        rb = O2SaturatePair(rb);
        ag = O2SaturatePair(ag);
    }
    return rb | (ag << 8);
}

ONYX2D_STATIC_INLINE void O2BlendPixelSpan_PRE(const uint32_t *from,
                                                uint32_t *to,
                                                int count,
                                                BOOL swap)
{
    int i = 0;
#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
    static const uint8_t alphaBcast[16] = {
        3, 3, 3, 3, 7, 7, 7, 7, 11, 11, 11, 11, 15, 15, 15, 15
    };
    uint8x16_t vswap = vld1q_u8(kO2SwapTbl);
    uint8x16_t valphaBcast = vld1q_u8(alphaBcast);
    uint16x8_t vhalf = vdupq_n_u16(0x80u);
    uint8x16_t v255 = vdupq_n_u8(255);

    for (; i + 4 <= count; i += 4) {
        uint8x16_t raw = vld1q_u8((const uint8_t *)(from + i));
        uint8x16_t s8 = swap ? vqtbl1q_u8(raw, vswap) : raw;
        uint32x4_t s32 = vreinterpretq_u32_u8(s8);
        if (vmaxvq_u32(s32) == 0)
            continue;
        if (vminvq_u32(s32) >= 0xFF000000u) {
            vst1q_u8((uint8_t *)(to + i), s8);
            continue;
        }
        uint8x16_t a8 = vqtbl1q_u8(s8, valphaBcast);
        if (vmaxvq_u8(vcgtq_u8(s8, a8)) != 0) {
            for (int j = 0; j < 4; j++) {
                uint32_t pixel = from[i + j];
                if (swap)
                    pixel = (pixel & 0xFF00FF00u) | ((pixel & 0xFFu) << 16) |
                            ((pixel >> 16) & 0xFFu);
                uint32_t a = pixel >> 24;
                if (a == 255) {
                    to[i + j] = pixel;
                    continue;
                }
                if (a == 0)
                    continue;
                to[i + j] = O2PixelOver_PRE(pixel, to[i + j]);
            }
            continue;
        }
        uint8x16_t keep8 = vsubq_u8(v255, a8);
        uint8x16_t d8 = vld1q_u8((const uint8_t *)(to + i));
        uint16x8_t lo = vmlal_u8(vhalf, vget_low_u8(d8), vget_low_u8(keep8));
        uint16x8_t hi = vmlal_u8(vhalf, vget_high_u8(d8), vget_high_u8(keep8));
        uint8x8_t sl = vshrn_n_u16(vaddq_u16(lo, vshrq_n_u16(lo, 8)), 8);
        uint8x8_t sh = vshrn_n_u16(vaddq_u16(hi, vshrq_n_u16(hi, 8)), 8);
        vst1q_u8((uint8_t *)(to + i), vqaddq_u8(s8, vcombine_u8(sl, sh)));
    }
#elif defined(__SSE2__)
    const __m128i pair = _mm_set1_epi32(0x00FF00FF), low = _mm_set1_epi32(0xFF);

    for (; i + 4 <= count; i += 4) {
        __m128i s = _mm_loadu_si128((const __m128i *) (from + i));
        if (swap)
            s = _mm_or_si128(_mm_andnot_si128(pair, s),
                             _mm_or_si128(_mm_slli_epi32(_mm_and_si128(s, low), 16),
                                          _mm_and_si128(_mm_srli_epi32(s, 16), low)));
        O2SourceOver4(s, to + i);
    }
#endif
    for (; i < count; i++) {
        uint32_t pixel = from[i];
        if (swap)
            pixel = (pixel & 0xFF00FF00u) | ((pixel & 0xFFu) << 16) |
                    ((pixel >> 16) & 0xFFu);
        uint32_t a = pixel >> 24;
        if (a == 255) {
            to[i] = pixel;
            continue;
        }
        if (a == 0)
            continue;
        to[i] = O2PixelOver_PRE(pixel, to[i]);
    }
}

/* Whether the image's reader gives premultiplied pixels for a layout that is not 32-bit RGB: gray and RGB samples of
   8 or 16 bits, packed RGB of 8. */
ONYX2D_STATIC BOOL readsPremultipliedSamples(O2Image *image) {
    O2ColorSpaceRef space = O2ImageGetColorSpace(image);
    size_t bits = O2ImageGetBitsPerComponent(image);

    if (space == NULL || (bits != 8 && bits != 16) || (O2ImageGetBitmapInfo(image) & kO2BitmapFloatComponents) || image->_read_argb8u == NULL)
        return NO;
    O2ColorSpaceModel model = O2ColorSpaceGetModel(space);
    size_t channels = O2ImageGetBitsPerPixel(image) / bits;
    if (model == kO2ColorSpaceModelMonochrome)
        return channels <= 2;
    return model == kO2ColorSpaceModelRGB && (channels == 3 || (channels == 4 && bits == 16));
}

/* An image drawn pixel for pixel (moved by whole pixels, perhaps flipped)
   and clipped to a rectangle, as a GL frame or a window's contents are: its
   rows are copied, not resampled and blended a pixel at a time. Images in
   the surface's order (BGRA) are copied as they are, RGBA ones swapped. */
ONYX2D_STATIC BOOL drawImagePixelForPixel(O2Context_builtin *self,
                                          O2Image *image,
                                          O2AffineTransform imageToSurface)
{
    O2GState *gState = O2ContextCurrentGState(self);
    O2Surface *surface = self->_surface;
    const O2Float epsilon = 1.0e-4;

#ifdef __BIG_ENDIAN__
    /* The loops below handle a pixel as one 32-bit value and know where its
       channels lie in that value on a little-endian host. On a big-endian one
       they lie elsewhere: the general path draws the image. */
    return NO;
#endif
    if (O2ImageGetMask(image) != NULL || O2ImageIsMask(image) ||
        O2ImageGetDecode(image) != NULL || self->_clipMask != nil ||
        [self->_layerStack count] > 0 || gState->_alpha != 1 ||
        (gState->_blendMode != kO2BlendModeNormal &&
         gState->_blendMode != kO2BlendModeCopy))
        return NO;
    if (fabs(imageToSurface.a - 1) > epsilon || imageToSurface.b != 0 ||
        imageToSurface.c != 0 || fabs(fabs(imageToSurface.d) - 1) > epsilon)
        return NO;
    int tx = (int) lround(imageToSurface.tx);
    int ty = (int) lround(imageToSurface.ty);
    if (fabs(imageToSurface.tx - tx) > epsilon ||
        fabs(imageToSurface.ty - ty) > epsilon)
        return NO;
    BOOL flipped = imageToSurface.d < 0;

    O2BitmapInfo surfaceInfo = O2ImageGetBitmapInfo(surface);
    O2BitmapInfo surfaceAlpha = surfaceInfo & kO2BitmapAlphaInfoMask;
    if (O2ImageGetBitsPerPixel(surface) != 32 ||
        (surfaceInfo & kO2BitmapByteOrderMask) != kO2BitmapByteOrder32Little ||
        (surfaceAlpha != kO2ImageAlphaPremultipliedFirst &&
         surfaceAlpha != kO2ImageAlphaNoneSkipFirst))
        return NO;

    O2BitmapInfo info = O2ImageGetBitmapInfo(image);
    O2BitmapInfo alpha = info & kO2BitmapAlphaInfoMask;
    O2BitmapInfo order = info & kO2BitmapByteOrderMask;
    BOOL swap = NO, opaque, convert = NO;
    if (O2ImageGetBitsPerComponent(image) != 8 ||
        O2ImageGetBitsPerPixel(image) != 32 ||
        O2ColorSpaceGetModel(O2ImageGetColorSpace(image)) !=
                kO2ColorSpaceModelRGB) {
        if (!readsPremultipliedSamples(image))
            return NO;
        convert = YES;
        opaque = alpha == kO2ImageAlphaNone || alpha == kO2ImageAlphaNoneSkipFirst ||
                 alpha == kO2ImageAlphaNoneSkipLast;
    } else if (order == kO2BitmapByteOrder32Little &&
        (alpha == kO2ImageAlphaPremultipliedFirst ||
         alpha == kO2ImageAlphaNoneSkipFirst)) {
        swap = NO;
        opaque = alpha == kO2ImageAlphaNoneSkipFirst;
    } else if ((order == kO2BitmapByteOrderDefault ||
                order == kO2BitmapByteOrder32Big) &&
               (alpha == kO2ImageAlphaPremultipliedLast ||
                alpha == kO2ImageAlphaNoneSkipLast)) {
        swap = YES;
        opaque = alpha == kO2ImageAlphaNoneSkipLast;
    } else
        return NO;

    int width = (int) O2ImageGetWidth(image);
    int height = (int) O2ImageGetHeight(image);
    size_t bytesPerRow = O2ImageGetBytesPerRow(image);
    const uint8_t *bytes = convert ? NULL : [image directBytes];
    if (!convert && (bytes == NULL || [[image directData] length] < bytesPerRow * height))
        return NO;

    /* The image's pixels in the surface, within the clip. */
    int top = flipped ? ty - height : ty;
    int x0 = MAX(tx, MAX(self->_vpx, 0));
    int x1 = MIN(tx + width,
                 MIN(self->_vpx + self->_vpwidth, (int) O2ImageGetWidth(surface)));
    int y0 = MAX(top, MAX(self->_vpy, 0));
    int y1 = MIN(top + height, MIN(self->_vpy + self->_vpheight,
                                   (int) O2ImageGetHeight(surface)));
    if (x0 >= x1 || y0 >= y1)
        return YES;

    uint8_t *pixels = O2SurfaceGetPixelBytes(surface);
    size_t surfaceBytesPerRow = O2ImageGetBytesPerRow(surface);
    BOOL blend = !opaque && gState->_blendMode == kO2BlendModeNormal;
    int count = x1 - x0;
    O2argb8u *converted = NULL;
    if (convert && !opaque) {
        converted = malloc((size_t) count * sizeof(O2argb8u));
        if (converted == NULL)
            return NO;
    }

#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
    uint8x16_t vswap = vld1q_u8(kO2SwapTbl);
    uint8x16_t vopaqueMask = vreinterpretq_u8_u32(vdupq_n_u32(0xFF000000u));
#endif

    for (int y = y0; y < y1; y++) {
        int row = flipped ? ty - y - 1 : y - ty;
        uint32_t *to = (uint32_t *) (pixels + y * surfaceBytesPerRow) + x0;
        if (convert) {
            O2argb8u *span = opaque ? (O2argb8u *) to : converted;
            O2argb8u *direct = image->_read_argb8u(image, x0 - tx, row, span, count);
            if (direct != NULL)
                span = direct;
            if (blend)
                O2BlendPixelSpan_PRE((const uint32_t *) span, to, count, NO);
            else if (span != (O2argb8u *) to)
                memcpy(to, span, (size_t) count * sizeof(*to));
            continue;
        }
        const uint32_t *from =
                (const uint32_t *) (bytes + row * bytesPerRow) + (x0 - tx);

        if (!swap && !opaque && !blend)
            memcpy(to, from, (size_t) count * 4);
        else if (!swap && opaque) {
            int i = 0;
#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
            for (; i + 4 <= count; i += 4)
                vst1q_u8((uint8_t *)(to + i),
                         vorrq_u8(vld1q_u8((const uint8_t *)(from + i)), vopaqueMask));
#endif
            for (; i < count; i++)
                to[i] = from[i] | 0xFF000000u;
        } else if (opaque) {
            int i = 0;
#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
            for (; i + 4 <= count; i += 4) {
                uint8x16_t b = vqtbl1q_u8(vld1q_u8((const uint8_t *)(from + i)), vswap);
                vst1q_u8((uint8_t *)(to + i), vorrq_u8(b, vopaqueMask));
            }
#endif
            for (; i < count; i++) {
                uint32_t pixel = from[i];
                to[i] = (pixel & 0x0000FF00u) | ((pixel & 0xFFu) << 16) |
                        ((pixel >> 16) & 0xFFu) | 0xFF000000u;
            }
        } else if (!blend) {
            int i = 0;
#if defined(__aarch64__) && defined(__LITTLE_ENDIAN__)
            for (; i + 4 <= count; i += 4) {
                uint8x16_t b = vqtbl1q_u8(vld1q_u8((const uint8_t *)(from + i)), vswap);
                vst1q_u8((uint8_t *)(to + i), b);
            }
#endif
            for (; i < count; i++) {
                uint32_t pixel = from[i];
                to[i] = (pixel & 0xFF00FF00u) | ((pixel & 0xFFu) << 16) |
                        ((pixel >> 16) & 0xFFu);
            }
        } else if (swap) {
            O2BlendPixelSpan_PRE(from, to, count, YES);
        } else {
            O2BlendPixelSpan_PRE(from, to, count, NO);
        }
    }
    free(converted);
    return YES;
}

// The coverage that a sample of a mask image gives to the pixels it covers:
// the alpha of an image that has one, the value of a gray image, and the
// inverse of an image mask (whose sample 0 marks the area to paint).
static uint8_t O2ClipMaskCoverage(O2Image *image, O2argb8u pixel) {
    if (O2ImageIsMask(image))
        return 255 - pixel.r;

    switch (O2ImageGetAlphaInfo(image)) {
    case kO2ImageAlphaPremultipliedLast:
    case kO2ImageAlphaPremultipliedFirst:
    case kO2ImageAlphaLast:
    case kO2ImageAlphaFirst:
    case kO2ImageAlphaOnly:
        return pixel.a;
    default:
        return (pixel.r + pixel.g + pixel.b) / 3;
    }
}

// Clipping to a mask keeps only the area of the mask image, weighted by its
// coverage, so the result is kept per device pixel and multiplied into what
// earlier masks left. Where a pixel of the surface falls outside the image
// nothing is painted.
static void O2ContextDeviceClipToMask_builtin(O2Context_builtin *self,
                                              O2ClipPhase *phase)
{
    O2Image *image = O2ClipPhaseObject(phase);
    size_t imageWidth = O2ImageGetWidth(image);
    size_t imageHeight = O2ImageGetHeight(image);
    size_t width = O2ImageGetWidth(self->_surface);
    size_t height = O2ImageGetHeight(self->_surface);
    O2Rect rect = O2ClipPhaseRect(phase);

    if (width == 0 || height == 0)
        return;

    if (!O2ContextMakeClipMaskWritable(self, width, height))
        return;

    uint8_t *bytes = O2SurfaceGetPixelBytes(self->_clipMask);
    size_t bytesPerRow = O2SurfaceGetBytesPerRow(self->_clipMask);
    O2AffineTransform imageToSurface = createImageToSurfaceTransform(
            image, rect, O2ClipPhaseTransform(phase));
    O2AffineTransform surfaceToImage = O2AffineTransformInvert(imageToSurface);

    BOOL degenerate = imageWidth == 0 || imageHeight == 0 ||
                      rect.size.width == 0 || rect.size.height == 0;

    // The area of the image on the surface, in whole pixels.
    O2Point corners[4] = {
        O2PointMake(0, 0), O2PointMake(imageWidth, 0),
        O2PointMake(imageWidth, imageHeight), O2PointMake(0, imageHeight)};
    O2Float minX = 0, maxX = 0, minY = 0, maxY = 0;
    for (int i = 0; i < 4; i++) {
        O2Point p = O2PointApplyAffineTransform(corners[i], imageToSurface);
        if (i == 0 || p.x < minX)
            minX = p.x;
        if (i == 0 || p.x > maxX)
            maxX = p.x;
        if (i == 0 || p.y < minY)
            minY = p.y;
        if (i == 0 || p.y > maxY)
            maxY = p.y;
    }
    long x0 = degenerate ? 0 : MAX(0, (long) floor(minX));
    long x1 = degenerate ? 0 : MIN((long) width, (long) ceil(maxX));
    long y0 = degenerate ? 0 : MAX(0, (long) floor(minY));
    long y1 = degenerate ? 0 : MIN((long) height, (long) ceil(maxY));

    O2argb8u *row = malloc(imageWidth * sizeof(O2argb8u));
    long rowIndex = -1;

    for (long y = 0; y < (long) height; y++) {
        uint8_t *line = bytes + y * bytesPerRow;

        if (y < y0 || y >= y1) {
            memset(line, 0, width);
            continue;
        }
        for (long x = 0; x < (long) width; x++) {
            if (x < x0 || x >= x1) {
                line[x] = 0;
                continue;
            }

            O2Point p = O2PointApplyAffineTransform(
                    O2PointMake(x + 0.5, y + 0.5), surfaceToImage);
            long u = (long) floor(p.x);
            long v = (long) floor(p.y);

            if (u < 0 || v < 0 || u >= (long) imageWidth ||
                v >= (long) imageHeight)
            {
                line[x] = 0;
                continue;
            }

            if (v != rowIndex) {
                O2argb8u *direct =
                        O2Image_read_argb8u(image, 0, (int) v, row,
                                            (int) imageWidth);
                if (direct != NULL)
                    memcpy(row, direct, imageWidth * sizeof(O2argb8u));
                rowIndex = v;
            }
            line[x] = (line[x] * (unsigned) O2ClipMaskCoverage(image, row[u]) +
                       127) / 255;
        }
    }
    free(row);
}

ONYX2D_STATIC void releaseConvertedBytes(void *info, const void *data, size_t size) {
    free(info);
}

/* The colour profile an image or surface is interpreted in: its own for the named spaces, sRGB for an unnamed RGB
   (device) space. Spaces without a profile (device gray, CMYK, indexed ...) are not converted. */
ONYX2D_STATIC BOOL profileForImageSpace(O2ColorSpaceRef space,
                                        CFStringRef *name,
                                        O2ColorProfile *profile)
{
    *name = O2ColorSpaceGetName(space);
    if (*name != NULL)
        return O2ColorSpaceGetColorProfile(space, profile);
    if (O2ColorSpaceGetModel(space) != kO2ColorSpaceModelRGB)
        return NO;
    *name = CFSTR("kCGColorSpaceSRGB");
    return O2ColorProfileForName("kCGColorSpaceSRGB", profile);
}

/* An image drawn into a surface of another profiled space is converted to the surface's space first, as a colour
   is (see paintFromColor). Returns the converted copy, or NULL when the image can be drawn as it is. The copy is
   premultiplied RGBA at the working depth; for gray every channel holds the converted gray value. */
ONYX2D_STATIC O2ImageRef createImageInSurfaceSpace(O2Context_builtin *self,
                                                   O2ImageRef image)
{
    O2ColorSpaceRef surfaceSpace = O2ImageGetColorSpace(self->_surface);
    O2ColorSpaceRef imageSpace = O2ImageGetColorSpace(image);
    CFStringRef surfaceName, imageName;
    O2ColorProfile surfaceProfile, imageProfile;

    if (imageSpace == NULL || surfaceSpace == NULL)
        return NULL;
    if (!profileForImageSpace(surfaceSpace, &surfaceName, &surfaceProfile) ||
        !profileForImageSpace(imageSpace, &imageName, &imageProfile) ||
        CFEqual(surfaceName, imageName))
        return NULL;

    // QUIRK: neutral Generic Gray Gamma 2.2 samples draw at the same encoded value in sRGB.
    // Evidence: black-box observation, macOS 27.3. Test: coregraphics-image-source-depths.
    if (CFEqual(imageName, kO2ColorSpaceGenericGrayGamma2_2) && CFEqual(surfaceName, kO2ColorSpaceSRGB))
        return NULL;

    size_t width = O2ImageGetWidth(image), height = O2ImageGetHeight(image);
    BOOL wide = O2ImageGetBitsPerComponent(self->_surface) == 16;
    size_t pixelBytes = wide ? 8 : 4;
    if (width == 0 || height == 0 || width > INT_MAX || height > INT_MAX ||
        width > SIZE_MAX / pixelBytes / height || width > SIZE_MAX / sizeof(O2argb32f))
        return NULL;

    uint8_t *bytes = malloc(width * height * pixelBytes);
    O2argb32f *span = malloc(width * sizeof(O2argb32f));
    if (bytes == NULL || span == NULL) {
        free(bytes);
        free(span);
        return NULL;
    }

    for (size_t y = 0; y < height; y++) {
        O2argb32f *row = O2Image_read_argb32f(image, 0, (int) y, span, (int) width);
        if (row == NULL)
            row = span;
        uint8_t *out = bytes + y * width * pixelBytes;

        for (size_t x = 0; x < width; x++, out += pixelBytes) {
            O2argb32f pixel = row[x];
            double in[3] = {0, 0, 0}, result[3] = {0, 0, 0};

            if (pixel.a > 0) {
                in[0] = pixel.r / pixel.a;
                in[1] = imageProfile.isGray ? 0 : pixel.g / pixel.a;
                in[2] = imageProfile.isGray ? 0 : pixel.b / pixel.a;
                O2ColorProfileConvert(&imageProfile, &surfaceProfile, in, result);
            }
            if (surfaceProfile.isGray)
                result[1] = result[2] = result[0];
            if (wide) {
                for (int i = 0; i < 3; i++)
                    O2WriteSample16BE(out + 2 * i, (unsigned) (RI_CLAMP(result[i], 0.0, 1.0) * pixel.a * 65535 + 0.5));
                O2WriteSample16BE(out + 6, (unsigned) (pixel.a * 65535 + 0.5));
            } else {
                for (int i = 0; i < 3; i++)
                    out[i] = O2ByteFromFloat(RI_CLAMP(result[i], 0.0, 1.0) * pixel.a);
                out[3] = O2ByteFromFloat(pixel.a);
            }
        }
    }
    free(span);

    O2ColorSpaceRef resultSpace = surfaceProfile.isGray ? O2ColorSpaceCreateDeviceRGB()
                                                        : O2ColorSpaceRetain(surfaceSpace);
    O2DataProviderRef provider = O2DataProviderCreateWithData(bytes, bytes, width * height * pixelBytes, releaseConvertedBytes);
    O2BitmapInfo info = kO2ImageAlphaPremultipliedLast | (wide ? kO2BitmapByteOrder16Big : kO2BitmapByteOrderDefault);
    O2ImageRef converted = O2ImageCreate(width, height, wide ? 16 : 8, pixelBytes * 8, width * pixelBytes,
                                         resultSpace, info,
                                         provider, NULL, O2ImageGetShouldInterpolate(image),
                                         kO2RenderingIntentDefault);
    [converted setMask: O2ImageGetMask(image)];
    O2DataProviderRelease(provider);
    O2ColorSpaceRelease(resultSpace);
    return converted;
}

- (void) drawImage: (O2Image *) image inRect: (O2Rect) rect {
    if ([self beginShadowGroup]) {
        [self drawImage: image inRect: rect];
        [self endTransparencyLayer];
        return;
    }

    O2ImageRef converted = createImageInSurfaceSpace(self, image);

    if (converted != NULL) {
        [self drawImageAsIs: converted inRect: rect];
        O2ImageRelease(converted);
        return;
    }
    [self drawImageAsIs: image inRect: rect];
}

- (void) drawImageAsIs: (O2Image *) image inRect: (O2Rect) rect {
    O2GState *gState = O2ContextCurrentGState(self);
    O2ImageRef softMask = O2ImageGetMask(image);

    O2AffineTransform imageToSurface = createImageToSurfaceTransform(
            image, rect, gState->_deviceSpaceTransform);
    if (drawImagePixelForPixel(self, image, imageToSurface))
        return;
    O2AffineTransform maskToSurface;

    if (softMask == NULL)
        maskToSurface = O2AffineTransformIdentity;
    else
        maskToSurface = createImageToSurfaceTransform(
                softMask, rect, gState->_deviceSpaceTransform);

    // transform image corners into the surface space
    O2Point p0 = O2PointMake(0, 0);
    O2Point p1 = O2PointMake(0, (O2Float) O2ImageGetHeight(image));
    O2Point p2 = O2PointMake((O2Float) O2ImageGetWidth(image),
                             (O2Float) O2ImageGetHeight(image));
    O2Point p3 = O2PointMake((O2Float) O2ImageGetWidth(image), 0);
    p0 = O2PointApplyAffineTransform(p0, imageToSurface);
    p1 = O2PointApplyAffineTransform(p1, imageToSurface);
    p2 = O2PointApplyAffineTransform(p2, imageToSurface);
    p3 = O2PointApplyAffineTransform(p3, imageToSurface);

    O2RasterizerSetShouldAntialias(self, gState->_shouldAntialias,
                                   gState->_antialiasingQuality);

    // FIX, adjustable, do we even need this ??
    O2AffineTransform fillPaintToUser = O2AffineTransformIdentity;

    O2AffineTransform surfaceToPaintMatrix =
            O2AffineTransformConcat(imageToSurface, fillPaintToUser);

    surfaceToPaintMatrix = O2AffineTransformInvert(surfaceToPaintMatrix);

    // Only a mask is painted with the fill colour; a pattern colour would run its callback for nothing
    O2Rect painted = O2RectApplyAffineTransform(
            O2RectMake(0, 0, O2ImageGetWidth(image), O2ImageGetHeight(image)), imageToSurface);
    O2Paint *paint =
            O2ImageIsMask(image) ? paintFromColor(self, gState->_fillColor, surfaceToPaintMatrix, painted) : nil;
    O2InterpolationQuality iq;
    if (gState->_interpolationQuality == kO2InterpolationDefault)
        iq = kO2InterpolationLow;
    else
        iq = gState->_interpolationQuality;

    O2SurfaceMode imageMode =
            O2ImageIsMask(image) ? VG_DRAW_IMAGE_STENCIL : VG_DRAW_IMAGE_NORMAL;
    O2Paint *imagePaint = [[O2Paint_image allocWithZone: NULL]
                   initWithImage: image
                            mask: softMask
                            mode: imageMode
                           paint: paint
            interpolationQuality: iq
                  surfaceToImage: O2AffineTransformInvert(imageToSurface)
                   surfaceToMask: O2AffineTransformInvert(maskToSurface)];

    if (imageMode == VG_DRAW_IMAGE_NORMAL && [imagePaint isKindOfClass: [O2Paint_image class]]) {
        [(O2Paint_image *)imagePaint setAlpha: gState->_alpha];
    }

    O2ContextSetupPaintAndBlendMode(self, imagePaint, gState->_blendMode);

    O2PaintRelease(paint);
    O2PaintRelease(imagePaint);

    O2DContextAddEdge(self, p0, p1);
    O2DContextAddEdge(self, p1, p2);
    O2DContextAddEdge(self, p2, p3);
    O2DContextAddEdge(self, p3, p0);
    O2DContextClipAndFillEdges(self, VG_EVEN_ODD);

    O2ContextSetPaint(self, nil);

    O2RasterizerClear(self);
}

- (void) drawLayer: (O2LayerRef) layer inRect: (O2Rect) rect {
    O2ImageRef image = O2LayerGetSurface(layer);

    [self drawImage: image inRect: rect];
}

void O2RasterizerSetViewport(O2Context_builtin *self, int x, int y, int width,
                             int height)
{
    RI_ASSERT(vpwidth >= 0 && vpheight >= 0);
    self->_vpx = x;
    self->_vpy = y;
    self->_vpwidth = width;
    self->_vpheight = height;
}

void O2RasterizerClear(O2Context_builtin *self) {
    O2RasterizerFreeEdgesFrom(self, EDGES_KEPT);
    self->_edgeCount = 0;
}

void O2DContextGetViewport(O2Context_builtin *self, int *x, int *y, int *width,
                           int *height)
{
    *x = self->_vpx;
    *y = self->_vpy;
    *width = self->_vpwidth;
    *height = self->_vpheight;
}

void O2DContextAddEdge(O2Context_builtin *self, const O2Point v0,
                       const O2Point v1)
{

    if (v0.y == v1.y)
        return; // skip horizontal edges (they don't affect rasterization since
                // we scan horizontally)

    if (v0.y < self->_vpy && v1.y < self->_vpy) // ignore below miny
        return;

    int MaxY = self->_vpy + self->_vpheight;

    if (v0.y >= MaxY && v1.y >= MaxY) // ignore above maxy
        return;

    if (self->_edgeCount + 1 >= self->_edgeCapacity) {
        self->_edgeCapacity *= 2;
        self->_edges = NSZoneRealloc(NULL, self->_edges,
                                     self->_edgeCapacity * sizeof(Edge *));
        self->_sortCache =
                NSZoneRealloc(NULL, self->_sortCache,
                              self->_edgeCapacity * sizeof(Edge *));
    }

    Edge *edge;

    if (self->_edgeCount < self->_edgesAllocated)
        edge = self->_edges[self->_edgeCount];
    else {
        edge = NSZoneMalloc(NULL, sizeof(Edge));
        edge->samples = NULL;
        edge->samplesCapacity = 0;
        self->_edges[self->_edgeCount] = edge;
        self->_edgesAllocated++;
    }
    self->_edgeCount++;

    if (v0.y < v1.y) { // edge is going upward
        edge->v0 = v0;
        edge->v1 = v1;
        edge->direction = 1;
    } else { // edge is going downward
        edge->v0 = v1;
        edge->v1 = v0;
        edge->direction = -1;
    }

    edge->next = NULL;
}

// Returns a radical inverse of a given integer for Hammersley point set.
ONYX2D_STATIC double radicalInverseBase2(unsigned int i) {
    if (i == 0)
        return 0.0;
    double p = 0.0;
    double f = 0.5f;
    double ff = f;
    unsigned int j;
    for (j = 0; j < 32; j++) {
        if (i & (1 << j))
            p += f;
        f *= ff;
    }
    return p;
}

static O2Float samplesCross(O2Context_builtin *self, int o, int a, int b) {
    return (self->samplesX[a] - self->samplesX[o]) *
                   (self->samplesY[b] - self->samplesY[o]) -
           (self->samplesY[a] - self->samplesY[o]) *
                   (self->samplesX[b] - self->samplesX[o]);
}

// Finds the samples at the vertices of the convex hull of the sample positions
// (Andrew's monotone chain). The value an edge gives a sample is linear in the
// sample's position, so the smallest is at one of them.
static void O2RasterizerFindSamplesHull(O2Context_builtin *self) {
    int n = self->numSamples, order[MAX_SAMPLES], hull[2 * MAX_SAMPLES];
    int i, j, k = 0;

    if (n < 3) {
        for (i = 0; i < n; i++)
            self->samplesHull[i] = i;
        self->samplesHullCount = n;
        return;
    }
    // by x, then y
    for (i = 0; i < n; i++) {
        for (j = i; j > 0; j--) {
            int a = order[j - 1];
            if (self->samplesX[a] < self->samplesX[i] ||
                (self->samplesX[a] == self->samplesX[i] &&
                 self->samplesY[a] <= self->samplesY[i]))
                break;
            order[j] = a;
        }
        order[j] = i;
    }
    for (i = 0; i < n; i++) {
        while (k >= 2 && samplesCross(self, hull[k - 2], hull[k - 1], order[i]) <= 0)
            k--;
        hull[k++] = order[i];
    }
    for (i = n - 2, j = k + 1; i >= 0; i--) {
        while (k >= j && samplesCross(self, hull[k - 2], hull[k - 1], order[i]) <= 0)
            k--;
        hull[k++] = order[i];
    }
    // the last is the first again
    for (i = 0; i < k - 1; i++)
        self->samplesHull[i] = hull[i];
    self->samplesHullCount = k - 1;
}

void O2RasterizerSetShouldAntialias(O2Context_builtin *self, BOOL antialias,
                                    int quality)
{
    quality = RI_INT_CLAMP(quality, 1, MAX_SAMPLES);

    self->alias = (!antialias || quality == 1) ? YES : NO;

#if 0
   {
    self->numSamples=1;
			self->samplesX[0] = 0.5;
			self->samplesInitialY = 0.5;
			self->samplesDeltaY = 0;
			self->samplesWeight = MAX_SAMPLES;
   }
   else
#endif

    if (self->numSamples == quality)
        return;

    int shift;
    int numberOfSamples = 1;

    for (shift = 0; numberOfSamples < quality; shift++)
        numberOfSamples <<= 1;

    // quality is a hint and may not match the number of samples, recheck for
    // optimization
    if (self->numSamples == numberOfSamples)
        return;

    self->sampleSizeShift = shift;
    self->numSamples = numberOfSamples;

    self->samplesInitialY = ((O2Float)(0.5f)) / (O2Float) numberOfSamples;
    self->samplesDeltaY = ((O2Float)(1.0f)) / (O2Float) numberOfSamples;

    int i;
    O2Float sampleY = self->samplesInitialY;

    for (i = 0; i < numberOfSamples; i++, sampleY += self->samplesDeltaY) {
        // A lone sample sits at the pixel's centre, where images are sampled.
        self->samplesX[i] = numberOfSamples == 1 ? 0.5 : (O2Float) radicalInverseBase2(i);
        self->samplesY[i] = sampleY;
        self->samplesWeight = MAX_SAMPLES / numberOfSamples;
    }
    O2RasterizerFindSamplesHull(self);
}

ONYX2D_STATIC void O2ApplyCoverageAndMaskToSpan_largb32f_PRE(O2argb32f *dst,
                                                             int icoverage,
                                                             O2Float *mask,
                                                             O2argb32f *src,
                                                             int length)
{
    int i;

    for (i = 0; i < length; i++) {
        O2argb32f r = src[i];
        O2argb32f d = dst[i];
        O2Float coverage = zeroToOneFromCoverage(icoverage);
        O2Float cov = mask[i] * coverage;

        dst[i] = O2argb32fAdd(O2argb32fMultiplyByFloat(r, cov),
                              O2argb32fMultiplyByFloat(d, (1.0f - cov)));
    }
}

ONYX2D_STATIC void O2ApplyCoverageToSpan_largb32f_PRE(O2argb32f *dst,
                                                      int icoverage,
                                                      O2argb32f *src,
                                                      int length)
{
    int i;
    O2Float coverage = zeroToOneFromCoverage(icoverage);

    for (i = 0; i < length; i++) {
        O2argb32f r = src[i];
        O2argb32f d = dst[i];

        dst[i] = O2argb32fAdd(O2argb32fMultiplyByFloat(r, coverage),
                              O2argb32fMultiplyByFloat(d, (1.0f - coverage)));
    }
}

/* Paint functions can selectively paint or not paint at all, e.g. gradients
 * with extend turned off, they do this by returning a negative chunk for a
 * pixels which aren't generated and positive chunk for pixels that are. We need
 * to make sure we cover the entire span so we loop until the span is complete.
 */
ONYX2D_STATIC_INLINE void O2RasterizeWriteCoverageSpan8888_Normal(
        O2Surface *surface, O2Surface *mask, O2Paint *paint, int x, int y,
        int coverage, int length, O2BlendSpan_argb8u blendFunction)
{
    O2argb8u *dst = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = surface->_read_argb8u(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb8u solid;

    if (O2PaintGetSolidColor_argb8u_PRE(paint, &solid)) {
        O2argb8u_sover_solid_by_coverage(solid, dst, coverage, length);
        if (direct == NULL)
            O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, length);
        return;
    }

    O2argb8u *src = __builtin_alloca(length * sizeof(O2argb8u));

    while (YES) {
        int chunk = O2PaintReadSpan_argb8u_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            O2argb8u_sover_by_coverage(src, dst, coverage, chunk);
            // FIXME: doesnt handle mask if present

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, chunk);
            }
        }
        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void O2RasterizeWriteCoverageSpan8888_Copy(
        O2Surface *surface, O2Surface *mask, O2Paint *paint, int x, int y,
        int coverage, int length, O2BlendSpan_argb8u blendFunction)
{
    O2argb8u *dst = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = surface->_read_argb8u(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb8u solid;

    if (O2PaintGetSolidColor_argb8u_PRE(paint, &solid)) {
        O2argb8u_copy_solid_by_coverage(solid, dst, coverage, length);
        if (direct == NULL)
            O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, length);
        return;
    }

    O2argb8u *src = __builtin_alloca(length * sizeof(O2argb8u));

    while (YES) {
        int chunk = O2PaintReadSpan_argb8u_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            O2argb8u_copy_by_coverage(src, dst, coverage, chunk);
            // FIXME: doesnt handle mask if present

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, chunk);
            }
        }

        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void
O2RasterizeWriteCoverageSpan8888(O2Surface *surface, O2Surface *mask,
                                 O2Paint *paint, int x, int y, int coverage,
                                 int length, O2BlendSpan_argb8u blendFunction)
{
    O2argb8u *dst = __builtin_alloca(length * sizeof(O2argb8u));
    O2argb8u *direct = surface->_read_argb8u(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb8u *src = __builtin_alloca(length * sizeof(O2argb8u));

    while (YES) {
        int chunk = O2PaintReadSpan_argb8u_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            blendFunction(src, dst, chunk);

            // apply masking
            if (mask == NULL)
                O2ApplyCoverageToSpan_largb8u_PRE(dst, coverage, src, chunk);
            else {
                uint8_t maskSpan[chunk];

                O2Image_read_a8u(mask, x, y, maskSpan, chunk);
                O2ApplyCoverageAndMaskToSpan_largb8u_PRE(dst, coverage,
                                                         maskSpan, src, chunk);
            }

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_argb8u_PRE(surface, x, y, dst, chunk);
            }
        }

        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

ONYX2D_STATIC_INLINE void
O2RasterizeWriteCoverageSpanffff(O2Surface *surface, O2Surface *mask,
                                 O2Paint *paint, int x, int y, int coverage,
                                 int length, O2BlendSpan_argb32f blendFunction)
{
    O2argb32f *dst = __builtin_alloca(length * sizeof(O2argb32f));
    O2argb32f *direct = O2Image_read_argb32f(surface, x, y, dst, length);

    if (direct != NULL)
        dst = direct;

    O2argb32f *src = __builtin_alloca(length * sizeof(O2argb32f));

    while (YES) {
        int chunk = O2PaintReadSpan_largb32f_PRE(paint, x, y, src, length);

        if (chunk < 0) // skip
            chunk = -chunk;
        else {
            blendFunction(src, dst, chunk);

            // apply masking
            if (mask == NULL)
                O2ApplyCoverageToSpan_largb32f_PRE(dst, coverage, src, chunk);
            else {
                O2Float maskSpan[length];

                O2ImageReadSpan_Af_MASK(mask, x, y, maskSpan, chunk);
                O2ApplyCoverageAndMaskToSpan_largb32f_PRE(dst, coverage,
                                                          maskSpan, src, chunk);
            }

            if (direct == NULL) {
                // write result to the destination surface
                O2SurfaceWriteSpan_largb32f_PRE(surface, x, y, dst, chunk);
            }
        }

        length -= chunk;
        if (length == 0)
            break;

        x += chunk;
        src += chunk;
        dst += chunk;
    }
}

// The row, counted from firstY, whose scan loads an edge whose lowest point is
// at y: the first whose top is above y. Rows from ylimit on are never scanned.
ONYX2D_STATIC_INLINE int edgeLoadRow(O2Float y, int firstY, int ylimit) {
    if (!(y >= firstY + 1))
        return 0;
    if (y >= ylimit)
        return ylimit - firstY;
    return (int) floor(y) - firstY;
}

// The column of an edge's leftmost point on a scanline, at least the viewport's left edge. Coordinates beyond int's
// range stop at a column right of every surface, so the edge is skipped there instead of overflowing to a column
// left of the winding buffer.
ONYX2D_STATIC_INLINE int edgeMinX(O2Float minx, int vpx) {
    if (!(minx > vpx))
        return vpx;
    return minx < INT_MAX / 2 ? (int) minx : INT_MAX / 2;
}

ONYX2D_STATIC_INLINE void initEdgeForAET(O2Context_builtin *self, Edge *edge,
                                         int scany)
{
    // compute edge min and max x-coordinates for this scanline

    O2Point vd = Vector2Subtract(edge->v1, edge->v0);
    O2Float wl = 1.0f / vd.y;
    edge->vdxwl = vd.x * wl;

    if (edge->v0.x < edge->v1.x) {
        edge->isVertical = 0;
        edge->bminx = edge->v0.x;
        edge->bmaxx = edge->v1.x;
    } else {
        edge->isVertical = (edge->v0.x == edge->v1.x) ? 1 : 0;
        edge->bminx = edge->v1.x;
        edge->bmaxx = edge->v0.x;
    }

    edge->sxPre = edge->v0.x - (edge->v0.y * edge->vdxwl);
    edge->exPre = edge->sxPre;
    edge->sxPre += (scany - 1) * edge->vdxwl;
    edge->exPre += (scany + 1) * edge->vdxwl;

    O2Float autosx = RI_CLAMP(edge->sxPre, edge->bminx, edge->bmaxx);
    O2Float autoex = RI_CLAMP(edge->exPre, edge->bminx, edge->bmaxx);
    O2Float minx = RI_MIN(autosx, autoex);

    edge->minx = edgeMinX(minx, self->_vpx);

    O2Float normalX = edge->v0.y - edge->v1.y;
    O2Float normalY = edge->v0.x - edge->v1.x;
    O2Float min = INFINITY;
    int i;

    for (i = 0; i < self->samplesHullCount; i++) {
        int sample = self->samplesHull[i];
        O2Float value = self->samplesY[sample] * normalY -
                        self->samplesX[sample] * normalX;

        min = MIN(min, value);
    }
    // less a margin far larger than the rounding of the values: a smaller
    // bound only makes the fill look at a pixel's samples one by one more often
    edge->minSample = min - (fabs(normalX) + fabs(normalY)) * 1e-5;
    edge->samplesReady = NO;
}

// The value the edge gives each sample: a sample is right of the edge in a
// pixel if this is at least the pixel's value (pcxnormal in the fill).
ONYX2D_STATIC_INLINE BOOL edgeSetupSamples(O2Context_builtin *self, Edge *edge) {
    int i, numberOfSamples = self->numSamples;

    if (edge->samplesCapacity < numberOfSamples) {
        NSZoneFree(NULL, edge->samples);
        edge->samples = NSZoneMalloc(NULL, sizeof(O2Float) * numberOfSamples);
        edge->samplesCapacity = edge->samples != NULL ? numberOfSamples : 0;
        if (edge->samples == NULL)
            return NO;
    }

    O2Float *pre = edge->samples;
    const O2Float *samplesX = self->samplesX, *samplesY = self->samplesY;
    O2Float normalX = edge->v0.y - edge->v1.y;
    O2Float normalY = edge->v0.x - edge->v1.x;

    for (i = 0; i < numberOfSamples; i++)
        pre[i] = samplesY[i] * normalY - samplesX[i] * normalX;
    edge->samplesReady = YES;
    return YES;
}

ONYX2D_STATIC_INLINE void incrementEdgeForAET(Edge *edge, int vpx) {
    edge->sxPre += edge->vdxwl;
    edge->exPre += edge->vdxwl;

    O2Float autosx = RI_CLAMP(edge->sxPre, edge->bminx, edge->bmaxx);
    O2Float autoex = RI_CLAMP(edge->exPre, edge->bminx, edge->bmaxx);
    O2Float minx = RI_MIN(autosx, autoex);

    edge->minx = edgeMinX(minx, vpx);
}

// The number of samples of row scany whose position is below y. The samples
// of a row are at scany + samplesY[k], in order: the positions that stepping by
// samplesDeltaY from the first gives, as all are multiples of
// 1 / (2 * numSamples), a power of two, which O2Float holds exactly while
// scany * 2 * numSamples is below 2^53 (2^24 where O2Float is a float).
// Finding the first at or above y from its estimate saves going through the
// samples one by one for every edge in every row.
ONYX2D_STATIC_INLINE int samplesBelow(O2Context_builtin *self, int scany,
                                      O2Float y)
{
    const O2Float *samplesY = self->samplesY;
    int n = self->numSamples;

    if (!(scany + samplesY[0] < y))
        return 0;
    if (scany + samplesY[n - 1] < y)
        return n;

    O2Float estimate = (y - (scany + samplesY[0])) / self->samplesDeltaY;
    int k = estimate < n ? (int) estimate + 1 : n - 1;

    k = MIN(MAX(k, 1), n - 1);
    while (k > 1 && !(scany + samplesY[k - 1] < y))
        k--;
    while (scany + samplesY[k] < y)
        k++;
    return k;
}

typedef struct CoverageNode {
    struct CoverageNode *next;
    int scanx;
    int coverage;
    int length;
} CoverageNode;

void O2DContextFillEdgesOnSurface(O2Context_builtin *self, O2Surface *surface,
                                  O2Image *mask, O2Paint *paint,
                                  int fillRuleMask)
{
    int edgeCount = self->_edgeCount;
    Edge **edges = self->_edges;

    CoverageNode *freeCoverage = NULL;
    CoverageNode *currentCoverage = NULL;

    // The shortcuts for the usual blend modes paint a whole span with one
    // coverage; with a mask clipping the context the span is blended pixel by
    // pixel.
    void (*writeCoverage)() = self->_writeCoverageFunction;
    void (*blendFunction)() = self->_blendFunction;
    if (mask != nil && self->_writeCoverage_argb8u_PRE != NULL &&
        self->_blend_argb8u_PRE != NULL)
    {
        writeCoverage = O2RasterizeWriteCoverageSpan8888;
        blendFunction = self->_blend_argb8u_PRE;
    }

    int ylimit = self->_vpy + self->_vpheight;
    int xlimit = self->_vpx + self->_vpwidth;
    int firstY = self->_vpy;

    // Only the rows and columns the edges reach can change. Scanning the whole
    // viewport made the time to fill a small path grow with the size of the
    // surface: the edges that cover part of a row add their winding to every
    // pixel to the right of them up to the viewport's edge.
    if (edgeCount > 0) {
        O2Float minY = edges[0]->v0.y, maxY = edges[0]->v1.y, maxX = -INFINITY;
        int i;

        for (i = 0; i < edgeCount; i++) {
            // QUIRK: a fill of a path with an infinite or NaN coordinate paints
            // nothing. Not documented. Evidence: black-box observation of the
            // result on macOS 10.14.4 and 26.7.3 (tier 2; the same on both).
            // Test: tests/onyx2d-quirk-fill-non-finite-coordinate.c
            // Without it the bounds below depend on the order of the edges, as
            // NaN compares false in MIN and MAX, and the fill painted a large
            // shape for such a path.
            if (!isfinite(edges[i]->v0.x) || !isfinite(edges[i]->v0.y) ||
                !isfinite(edges[i]->v1.x) || !isfinite(edges[i]->v1.y))
                return;
            minY = MIN(minY, MIN(edges[i]->v0.y, edges[i]->v1.y));
            maxY = MAX(maxY, MAX(edges[i]->v0.y, edges[i]->v1.y));
            maxX = MAX(maxX, MAX(edges[i]->v0.x, edges[i]->v1.x));
        }
        if (minY > firstY)
            firstY = MAX(self->_vpy, (int) floor(minY));
        if (maxY + 1 < ylimit)
            ylimit = MAX(firstY, (int) ceil(maxY) + 1);
        // one pixel more than the rightmost vertex for the pixel it lies in
        if (maxX <= (O2Float) self->_vpx - 2)
            xlimit = self->_vpx;
        else if (maxX + 2 < xlimit)
            xlimit = MAX(self->_vpx, (int) ceil(maxX) + 2);
    }

    // The edges in the order of the rows that load them, in any order within a
    // row (the windings they add do not depend on it): sorting them by their
    // lowest point took a good part of the time of filling the many small paths
    // of strokes.
    ylimit = MAX(ylimit, firstY);
    if (edgeCount == 0 || ylimit <= firstY || xlimit <= self->_vpx || xlimit <= 0)
        return;

    int rows = ylimit - firstY;
    if (rows + 2 > self->_rowEdgeEndCount) {
        free(self->_rowEdgeEnd);
        self->_rowEdgeEnd = malloc((rows + 2) * sizeof(int));
        self->_rowEdgeEndCount = rows + 2;
        if (self->_rowEdgeEnd == NULL) {
            self->_rowEdgeEndCount = 0;
            return;
        }
    }
    int *rowEdgeEnd = self->_rowEdgeEnd;
    {
        Edge **sorted = self->_sortCache;
        int i, row;

        memset(rowEdgeEnd, 0, (rows + 2) * sizeof(int));
        for (i = 0; i < edgeCount; i++)
            rowEdgeEnd[edgeLoadRow(edges[i]->v0.y, firstY, ylimit) + 1]++;
        for (row = 1; row < rows + 2; row++)
            rowEdgeEnd[row] += rowEdgeEnd[row - 1];
        // each row's start becomes its end
        for (i = 0; i < edgeCount; i++)
            sorted[rowEdgeEnd[edgeLoadRow(edges[i]->v0.y, firstY, ylimit)]++] =
                    edges[i];
        memcpy(edges, sorted, edgeCount * sizeof(Edge *));
    }

    Edge *activeRoot = NULL;
    int nextAvailableEdge = 0;

    int scany;

    // A value for every sample of every pixel up to xlimit, sized to the active
    // fill width and current sample count instead of width * MAX_SAMPLES.
    size_t increaseCount = (size_t) xlimit;
    if (increaseCount > (SIZE_MAX / sizeof(int) - 1) >> self->sampleSizeShift)
        return;
    size_t carryCount = increaseCount << self->sampleSizeShift;
    // +1 so callers can address one past the last sample without a bounds check
    size_t windingCount = carryCount + 1;

    if (windingCount > self->_windingCount) {
        free(self->_winding);
        self->_winding = calloc(windingCount, sizeof(int));
        if (self->_winding == NULL) {
            self->_windingCount = 0;
            return;
        }
        self->_windingCount = windingCount;
    }

    if (carryCount > self->_windingCarryCount) {
        free(self->_windingCarry);
        self->_windingCarry = calloc(carryCount, sizeof(int));
        if (self->_windingCarry == NULL) {
            self->_windingCarryCount = 0;
            return;
        }
        self->_windingCarryCount = carryCount;
    }

    if (increaseCount > self->_increaseCount) {
        free(self->_increase);
        self->_increase = malloc(increaseCount * sizeof(int));
        if (self->_increase == NULL) {
            self->_increaseCount = 0;
            return;
        }
        for (size_t i = 0; i < increaseCount; i++)
            self->_increase[i] = INT_MAX;
        self->_increaseCount = increaseCount;
    }

    int *winding = self->_winding;
    int *windingCarry = self->_windingCarry;
    // the winding carried to each sample of the pixel the accumulation of a row
    // is at
    int carried[MAX_SAMPLES];
    int numberOfSamples = self->numSamples;
    int shiftNumberOfSamples = self->sampleSizeShift;
    int totalActiveEdges = 0;
    int totalActiveVerticalEdgesFullCoverage = 0;

    for (scany = firstY; scany < ylimit; scany++) {
        Edge *edge, *previous = NULL;
        int unchangedActiveEdges = 1;

        // increment and remove edges out of range
        for (edge = activeRoot; edge != NULL; edge = edge->next) {
            if (edge->v1.y > scany) {
                incrementEdgeForAET(edge, self->_vpx);
                previous = edge;

                if (edge->isVertical) {
                    if (edge->v0.y < scany && edge->v1.y >= (scany + 1)) {
                        if (!edge->isFullCoverage) {
                            edge->isFullCoverage = 1;
                            unchangedActiveEdges = 0;
                            totalActiveVerticalEdgesFullCoverage++;
                        }
                    } else {
                        if (edge->isFullCoverage) {
                            edge->isFullCoverage = 0;
                            unchangedActiveEdges = 0;
                            totalActiveVerticalEdgesFullCoverage--;
                        }
                    }
                }
            } else {
                unchangedActiveEdges = 0;

                totalActiveEdges--;
                if (edge->isVertical && edge->isFullCoverage)
                    totalActiveVerticalEdgesFullCoverage--;

                if (previous == NULL)
                    activeRoot = edge->next;
                else
                    previous->next = edge->next;
            }
        }

        // load more available edges
        for (; nextAvailableEdge < rowEdgeEnd[scany - firstY];
             nextAvailableEdge++) {
            edge = edges[nextAvailableEdge];
            unchangedActiveEdges = 0;
            edge->next = activeRoot;
            activeRoot = edge;
            initEdgeForAET(self, edge, scany);
            totalActiveEdges++;

            if (edge->isVertical) {
                if (edge->v0.y < scany && edge->v1.y >= (scany + 1)) {
                    edge->isFullCoverage = 1;
                    totalActiveVerticalEdgesFullCoverage++;
                } else {
                    edge->isFullCoverage = 0;
                }
            }
        }

        if (unchangedActiveEdges) {
            if (activeRoot == NULL && nextAvailableEdge == edgeCount)
                break;

            if (totalActiveVerticalEdgesFullCoverage == totalActiveEdges) {
                CoverageNode *node;

                for (node = currentCoverage; node != NULL; node = node->next) {
#if 0
       if(node->scanx<self->_vpx || node->scanx+node->length>xlimit || scany>=ylimit || scany<self->_vpy){
        NSLog(@"drawing out of viewport, node %d %d %d",node->scanx,scany,node->length);
        NSLog(@"viewport=%d %d %d %d",self->_vpx,self->_vpy,self->_vpwidth,self->_vpheight);
        NSLog(@"xlimit=%d,ylimit=%d",xlimit,ylimit);
        }
#endif
                    writeCoverage(surface, mask, paint, node->scanx, scany,
                                  node->coverage, node->length,
                                  blendFunction);
                }
                continue;
            }
        }

        int minx = xlimit, maxx = 0;
        int *increase = self->_increase;
        int rowHasCarry = 0;

        for (edge = activeRoot; edge != NULL; edge = edge->next) {
            if (edge->minx >= xlimit) {
                maxx = MAX(maxx, xlimit);
                continue;
            }

            // the samples of the row the edge spans
            int belowY = samplesBelow(self, scany, edge->v0.y);
            int aboveY = (scany + 1 < edge->v1.y)
                                 ? numberOfSamples
                                 : samplesBelow(self, scany, edge->v1.y);

            // it is possible for the edge to be inside the scanline a tiny bit
            // and below/above first/last sample, skip it
            if (aboveY <= belowY)
                continue;

            int direction = edge->direction;
            int scanx = edge->minx;

            minx = MIN(minx, scanx);

            O2Float normalX = edge->v0.y - edge->v1.y;
            O2Float normalY = edge->v0.x - edge->v1.x;
            O2Float pcxnormal = (scanx - edge->v0.x) * normalX -
                                (scany - edge->v0.y) * normalY;

            int *windptr = winding + ((size_t) scanx << shiftNumberOfSamples);

            for (;; pcxnormal += normalX, windptr += numberOfSamples) {

                if (increase[scanx] == INT_MAX)
                    increase[scanx] = 0;

                if (pcxnormal <= edge->minSample) {
                    // The edge is left of every sample of this pixel, and so of
                    // every pixel to its right (pcxnormal only decreases): it
                    // adds the same winding to all of them, which the
                    // accumulation of the row carries. Writing it to each of
                    // them made filling take time in proportion to the number
                    // of edges times the width of the path, as the short edges
                    // a curve is cut into mostly end within a row.
                    if (belowY == 0 && aboveY == numberOfSamples)
                        increase[scanx] += direction;
                    else {
                        int *carry = windingCarry +
                                     ((size_t) scanx << shiftNumberOfSamples);
                        int idx;

                        for (idx = belowY; idx < aboveY; idx++)
                            carry[idx] += direction;
                        rowHasCarry = 1;
                    }
                    break;
                } else {
                    if (!edge->samplesReady && !edgeSetupSamples(self, edge))
                        break;

                    // The samples right of the edge add its winding. Without a
                    // branch, as the order of the samples alternates them left
                    // and right of an edge.
                    const O2Float *pre = edge->samples;
                    int idx;

                    for (idx = belowY; idx < aboveY; idx++)
                        windptr[idx] += (pcxnormal <= pre[idx]) ? direction : 0;
                }

                scanx++;
                if (scanx == xlimit)
                    break;
            }

            maxx = MAX(maxx, scanx);
        }
        minx = MAX(self->_vpx, minx);
        maxx = MIN(xlimit, maxx + 1);

        int *maxAdvance = increase + maxx;

        increase += minx;
        for (; increase < maxAdvance; increase++)
            if (*increase != INT_MAX) {
                break;
            }

        // the winding of every sample from the pixels left of the one the
        // accumulation is at
        int accum = 0;

        CoverageNode *node;
        for (node = currentCoverage; node != NULL;) {
            CoverageNode *next = node->next;
            node->next = freeCoverage;
            freeCoverage = node;
            node = next;
        }
        currentCoverage = NULL;

        if (rowHasCarry)
            memset(carried, 0, numberOfSamples * sizeof(int));

        // Each sample's winding is the sum of what the edges added to it, to
        // its pixel and to the pixels left of it: no step depends on the
        // sample before, so the loops can work on several samples at once.
        for (; increase < maxAdvance;) {
            int coverage = 0;
            int *windptr = winding +
                           ((increase - self->_increase) << shiftNumberOfSamples);
            int idx;

            accum += *increase;
            if (rowHasCarry) {
                int *carry = windingCarry + (windptr - winding);

                for (idx = 0; idx < numberOfSamples; idx++) {
                    carried[idx] += carry[idx];
                    carry[idx] = 0;
                    windptr[idx] += carried[idx];
                }
            }
            if (fillRuleMask == 1) {
                for (idx = 0; idx < numberOfSamples; idx++) {
                    coverage += (accum + windptr[idx]) & 0x01;
                    windptr[idx] = 0;
                }
            } else {
                for (idx = 0; idx < numberOfSamples; idx++) {
                    coverage += (accum + windptr[idx]) != 0;
                    windptr[idx] = 0;
                }
            }

            int *advance = increase + 1;
            for (; advance < maxAdvance; advance++)
                if (*advance != INT_MAX) {
                    break;
                }

            if (coverage > 0) {

                if (self->alias)
                    coverage = 256;
                else
                    coverage *= self->samplesWeight;

                int scanx = increase - self->_increase;

                CoverageNode *node;

                if (freeCoverage == NULL)
                    node = NSZoneMalloc(NULL, sizeof(CoverageNode));
                else {
                    node = freeCoverage;
                    freeCoverage = freeCoverage->next;
                }
                node->next = currentCoverage;
                currentCoverage = node;
                node->scanx = scanx;
                node->coverage = coverage;
                node->length = (advance - increase);
            }

            *increase = INT_MAX;
            increase = advance;
        }

        for (node = currentCoverage; node != NULL; node = node->next) {
#if 0
#warning viewport assert enabled
       if(node->scanx<self->_vpx || node->scanx+node->length>xlimit || scany>=ylimit || scany<self->_vpy){
        NSLog(@"drawing out of viewport, node %d %d %d",node->scanx,scany,node->length);
        NSLog(@"viewport=%d %d %d %d",self->_vpx,self->_vpy,self->_vpwidth,self->_vpheight);
        NSLog(@"xlimit=%d,ylimit=%d",xlimit,ylimit);
        }
#endif
            writeCoverage(surface, mask, paint, node->scanx, scany,
                          node->coverage, node->length, blendFunction);
        }
    }

    CoverageNode *node, *next;
    for (node = freeCoverage; node != NULL; node = next) {
        next = node->next;
        NSZoneFree(NULL, node);
    }
    for (node = currentCoverage; node != NULL; node = next) {
        next = node->next;
        NSZoneFree(NULL, node);
    }
}

void O2DContextClipAndFillEdges(O2Context_builtin *self, int fillRuleMask) {
    O2Image *mask = self->_clipMask;
    O2Surface *surface;

    if ([self->_layerStack count] > 0)
        surface = O2LayerGetSurface([self->_layerStack lastObject]);
    else
        surface = self->_surface;

    O2DContextFillEdgesOnSurface(self, surface, mask, self->_paint,
                                 fillRuleMask);
}

void O2ContextSetupPaintAndBlendMode(O2Context_builtin *self, O2PaintRef paint,
                                     O2BlendMode blendMode)
{
    RI_ASSERT(blendMode >= kO2BlendModeNormal &&
              blendMode <= kO2BlendModePlusLighter);

    self->_blend_argb8u_PRE = NULL;
    self->_writeCoverage_argb8u_PRE = NULL;

    O2ContextSetPaint(self, paint);

    if (O2PaintIsOpaque(self->_paint) && (blendMode == kO2BlendModeNormal))
        blendMode = kO2BlendModeCopy;

    switch (blendMode) {

    case kO2BlendModeNormal:
        self->_blend_argb8u_PRE = O2BlendSpanNormal_8888;
        self->_blend_argb32f_PRE = O2BlendSpanNormal_ffff;
        self->_writeCoverage_argb8u_PRE =
                O2RasterizeWriteCoverageSpan8888_Normal;
        break;

    case kO2BlendModeMultiply:
        self->_blend_argb32f_PRE = O2BlendSpanMultiply_ffff;
        break;

    case kO2BlendModeScreen:
        self->_blend_argb32f_PRE = O2BlendSpanScreen_ffff;
        break;

    case kO2BlendModeOverlay:
        self->_blend_argb32f_PRE = O2BlendSpanOverlay_ffff;
        break;

    case kO2BlendModeDarken:
        self->_blend_argb32f_PRE = O2BlendSpanDarken_ffff;
        break;

    case kO2BlendModeLighten:
        self->_blend_argb32f_PRE = O2BlendSpanLighten_ffff;
        break;

    case kO2BlendModeColorDodge:
        self->_blend_argb32f_PRE = O2BlendSpanColorDodge_ffff;
        break;

    case kO2BlendModeColorBurn:
        self->_blend_argb32f_PRE = O2BlendSpanColorBurn_ffff;
        break;

    case kO2BlendModeHardLight:
        self->_blend_argb32f_PRE = O2BlendSpanHardLight_ffff;
        break;

    case kO2BlendModeSoftLight:
        self->_blend_argb32f_PRE = O2BlendSpanSoftLight_ffff;
        break;

    case kO2BlendModeDifference:
        self->_blend_argb32f_PRE = O2BlendSpanDifference_ffff;
        break;

    case kO2BlendModeExclusion:
        self->_blend_argb32f_PRE = O2BlendSpanExclusion_ffff;
        break;

    case kO2BlendModeHue:
        self->_blend_argb32f_PRE = O2BlendSpanHue_ffff;
        break;

    case kO2BlendModeSaturation:
        self->_blend_argb32f_PRE = O2BlendSpanSaturation_ffff;
        break;

    case kO2BlendModeColor:
        self->_blend_argb32f_PRE = O2BlendSpanColor_ffff;
        break;

    case kO2BlendModeLuminosity:
        self->_blend_argb32f_PRE = O2BlendSpanLuminosity_ffff;
        break;

    case kO2BlendModeClear:
        self->_blend_argb8u_PRE = O2BlendSpanClear_8888;
        self->_blend_argb32f_PRE = O2BlendSpanClear_ffff;
        break;

    case kO2BlendModeCopy:
        self->_blend_argb8u_PRE = O2BlendSpanCopy_8888;
        self->_blend_argb32f_PRE = O2BlendSpanCopy_ffff;
        self->_writeCoverage_argb8u_PRE = O2RasterizeWriteCoverageSpan8888_Copy;
        break;

    case kO2BlendModeSourceIn:
        self->_blend_argb8u_PRE = O2BlendSpanSourceIn_8888;
        self->_blend_argb32f_PRE = O2BlendSpanSourceIn_ffff;
        break;

    case kO2BlendModeSourceOut:
        self->_blend_argb32f_PRE = O2BlendSpanSourceOut_ffff;
        break;

    case kO2BlendModeSourceAtop:
        self->_blend_argb8u_PRE = O2BlendSpanSourceAtop_8888;
        self->_blend_argb32f_PRE = O2BlendSpanSourceAtop_ffff;
        break;

    case kO2BlendModeDestinationOver:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationOver_ffff;
        break;

    case kO2BlendModeDestinationIn:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationIn_ffff;
        break;

    case kO2BlendModeDestinationOut:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationOut_ffff;
        break;

    case kO2BlendModeDestinationAtop:
        self->_blend_argb32f_PRE = O2BlendSpanDestinationAtop_ffff;
        break;

    case kO2BlendModeXOR:
        self->_blend_argb8u_PRE = O2BlendSpanXOR_8888;
        self->_blend_argb32f_PRE = O2BlendSpanXOR_ffff;
        break;

    case kO2BlendModePlusDarker:
        self->_blend_argb32f_PRE = O2BlendSpanPlusDarker_ffff;
        break;

    case kO2BlendModePlusLighter:
        self->_blend_argb8u_PRE = O2BlendSpanPlusLighter_8888;
        self->_blend_argb32f_PRE = O2BlendSpanPlusLighter_ffff;
        break;
    }

    // A surface with more than 8 bits a component is painted in floats, which keeps them
    if (O2ImageGetBitsPerComponent(self->_surface) == 16) {
        self->_blend_argb8u_PRE = NULL;
        self->_writeCoverage_argb8u_PRE = NULL;
    }

    if (self->_writeCoverage_argb8u_PRE != NULL) {
        self->_blendFunction = NULL;
        self->_writeCoverageFunction = self->_writeCoverage_argb8u_PRE;
    } else {
        if (self->_blend_argb8u_PRE != NULL) {
            self->_blendFunction = self->_blend_argb8u_PRE;
            self->_writeCoverageFunction = O2RasterizeWriteCoverageSpan8888;
        } else {
            self->_blendFunction = self->_blend_argb32f_PRE;
            self->_writeCoverageFunction = O2RasterizeWriteCoverageSpanffff;
        }
    }
}

void O2ContextSetPaint(O2Context_builtin *self, O2PaintRef paint) {
    paint = O2PaintRetain(paint);
    O2PaintRelease(self->_paint);
    self->_paint = paint;
}

@end
