/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Context delegates: a context whose drawing operations go to client
// callbacks. The context is an Onyx2D context that keeps the graphics state
// like any other and, where a drawing context would rasterize, calls the
// delegate's callback for the operation instead.
//
// Delivered: path drawing (fills, strokes, rectangles, ellipses, clears and
// everything else drawn as a path) to deDrawPath, images (and CGLayers, as an
// image of the layer) to deDrawImage, glyphs (CGContextShowGlyphs* and
// CTFontDrawGlyphs) to deDrawGlyphs, and transparency layers to deBeginLayer
// and deEndLayer. Not delivered, and not drawn: shadings and gradients (there
// is no callback kind for them in the known set), and PDF pages other than
// through the paths, images and glyphs their content draws.

#import "CGContextInternal.h"
#import <CoreFoundation/CFRuntime.h>
#import <Onyx2D/O2BitmapContext.h>
#import <Onyx2D/O2ClipState.h>
#import <Onyx2D/O2Context.h>
#import <Onyx2D/O2GraphicsState.h>
#import <Onyx2D/O2Layer.h>
#import <Onyx2D/O2MutablePath.h>
#import <Onyx2D/O2PDFContext.h>
#import <Onyx2D/O2Surface.h>
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

// Callback kinds are small numbers; a kind outside the table is accepted and
// never called.
#define CGContextDelegateCallbackCount 64

struct CGContextDelegate {
    CFRuntimeBase base;
    void *info;
    CGContextDelegateCallback callbacks[CGContextDelegateCallbackCount];
};

static CFTypeID delegateTypeID;
static CFRuntimeClass delegateClass;
static pthread_once_t registerDelegateOnce = PTHREAD_ONCE_INIT;

static void registerDelegate(void) {
    memset(&delegateClass, 0, sizeof(delegateClass));
    delegateClass.version = 0;
    delegateClass.className = "CGContextDelegate";
    delegateTypeID = _CFRuntimeRegisterClass(&delegateClass);
}

CFTypeID CGContextDelegateGetTypeID(void) {
    pthread_once(&registerDelegateOnce, registerDelegate);
    return delegateTypeID;
}

CGContextDelegateRef CGContextDelegateCreate(void *info) {
    CGContextDelegateRef delegate = (CGContextDelegateRef) _CFRuntimeCreateInstance(
            NULL, CGContextDelegateGetTypeID(),
            sizeof(struct CGContextDelegate) - sizeof(CFRuntimeBase), NULL);
    if (delegate == NULL)
        return NULL;
    delegate->info = info;
    memset(delegate->callbacks, 0, sizeof(delegate->callbacks));
    return delegate;
}

CGContextDelegateRef CGContextDelegateRetain(CGContextDelegateRef delegate) {
    if (delegate == NULL)
        return NULL;
    return (CGContextDelegateRef) CFRetain(delegate);
}

void CGContextDelegateRelease(CGContextDelegateRef delegate) {
    if (delegate != NULL)
        CFRelease(delegate);
}

void *CGContextDelegateGetInfo(CGContextDelegateRef delegate) {
    return delegate != NULL ? delegate->info : NULL;
}

void CGContextDelegateSetCallback(CGContextDelegateRef delegate,
        CGContextDelegateCallbackName name, CGContextDelegateCallback callback)
{
    if (delegate == NULL || name < 0 || name >= CGContextDelegateCallbackCount)
        return;
    __atomic_store_n(&delegate->callbacks[name], callback, __ATOMIC_RELEASE);
}

// The table layout is inferred from register values seen at run time, not from
// a disassembly, so a table that does not fit it is rejected whole rather than
// half installed.
void CGContextDelegateSetCallbacks(CGContextDelegateRef delegate,
        const void *table, size_t count)
{
    if (delegate == NULL || table == NULL)
        return;
    // No more entries than there are kinds, so a count that large is not a table.
    if (count > CGContextDelegateCallbackCount) {
        static int reportedCount;
        if (!__atomic_exchange_n(&reportedCount, 1, __ATOMIC_RELAXED))
            fprintf(stderr, "CGContextDelegateSetCallbacks: count %zu is more than the %d callback kinds; table ignored\n",
                    count, CGContextDelegateCallbackCount);
        return;
    }
    typedef struct {
        CGContextDelegateCallbackName name;
        CGContextDelegateCallback callback;
    } CGContextDelegateCallbackEntry;
    const CGContextDelegateCallbackEntry *entries = (const CGContextDelegateCallbackEntry *) table;
    for (size_t i = 0; i < count; i++) {
        if ((uint32_t) entries[i].name >= CGContextDelegateCallbackCount || entries[i].callback == NULL) {
            static int reported;
            if (!__atomic_exchange_n(&reported, 1, __ATOMIC_RELAXED))
                fprintf(stderr, "CGContextDelegateSetCallbacks: entry %zu is not a {kind, callback} pair; table ignored\n", i);
            return;
        }
    }
    for (size_t i = 0; i < count; i++)
        CGContextDelegateSetCallback(delegate, entries[i].name, entries[i].callback);
}

static CGContextDelegateCallback callbackFor(CGContextDelegateRef delegate,
        CGContextDelegateCallbackName name)
{
    if (delegate == NULL || name < 0 || name >= CGContextDelegateCallbackCount)
        return NULL;
    return __atomic_load_n(&delegate->callbacks[name], __ATOMIC_ACQUIRE);
}

@interface CGContextDelegateContext : O2Context {
    CGContextDelegateRef _delegate;
    CGContextType _type;
    // transparency layers begun and not yet ended
    NSUInteger _layerDepth;
}

- initWithDelegate: (CGContextDelegateRef) delegate
              type: (CGContextType) type
       graphicsState: (O2GState *) state;
- (CGContextType) contextType;
- (CGContextDelegateRef) contextDelegate;
- (void) beginLayerInRect: (O2Rect) rect info: (NSDictionary *) info;
- (void) deliverGlyphs: (const O2Glyph *) glyphs
             positions: (const CGPoint *) positions
                 count: (size_t) count;

@end

@implementation CGContextDelegateContext

- initWithDelegate: (CGContextDelegateRef) delegate
              type: (CGContextType) type
       graphicsState: (O2GState *) state
{
    if ([super initWithGraphicsState: state] == nil)
        return nil;
    _delegate = CGContextDelegateRetain(delegate);
    _type = type;
    return self;
}

- (void) dealloc {
    CGContextDelegateRelease(_delegate);
    [super dealloc];
}

- (CGContextType) contextType {
    return _type;
}

- (CGContextDelegateRef) contextDelegate {
    return _delegate;
}

- (BOOL) isBitmapContext {
    return NO;
}

- (BOOL) supportsGlobalAlpha {
    return YES;
}

- (O2Size) size {
    return O2SizeMake(0, 0);
}

- (void) clipToState: (O2ClipState *) clipState {
}

- (void) copyBitsInRect: (O2Rect) rect
                toPoint: (O2Point) point
                 gState: (int) gState
{
}

- (NSData *) captureBitmapInRect: (NSRect) rect {
    return nil;
}

// A CGLayer made for this context draws into a bitmap; drawing the layer
// hands an image of it to the delegate.
- (O2ContextRef) createCompatibleContextWithSize: (O2Size) size
                                          unused: (NSDictionary *) unused
{
    size_t width = size.width > 0 ? (size_t) ceil(size.width) : 1;
    size_t height = size.height > 0 ? (size_t) ceil(size.height) : 1;
    O2ColorSpaceRef space = O2ColorSpaceCreateDeviceRGB();
    O2ContextRef result = O2BitmapContextCreate(NULL, width, height, 8, 0, space,
            kO2BitmapByteOrder32Little | kO2ImageAlphaPremultipliedFirst);
    O2ColorSpaceRelease(space);
    return result;
}

- (void) drawPath: (O2PathDrawingMode) pathMode {
    CGContextDelegateDrawPathCallback callback =
            (CGContextDelegateDrawPathCallback) callbackFor(_delegate, deDrawPath);

    if (callback != NULL && !O2PathIsEmpty(_path)) {
        O2PathRef path = O2PathCreateCopy(_path);
        callback(_delegate, NULL, (CGGStateRef) O2ContextCurrentGState(self),
                 (CGPathDrawingMode) pathMode, (CGPathRef) path);
        O2PathRelease(path);
    }
    O2PathReset(_path);
}

- (void) drawImage: (O2Image *) image inRect: (O2Rect) rect {
    CGContextDelegateDrawImageCallback callback =
            (CGContextDelegateDrawImageCallback) callbackFor(_delegate, deDrawImage);

    if (callback != NULL && image != nil)
        callback(_delegate, NULL, (CGGStateRef) O2ContextCurrentGState(self),
                 rect, (CGImageRef) image);
}

- (void) drawLayer: (O2LayerRef) layer inRect: (O2Rect) rect {
    O2Surface *surface = O2LayerGetSurface(layer);
    if (surface == nil)
        return;
    O2ImageRef image = O2SurfaceCreateImage(surface);
    [self drawImage: image inRect: rect];
    O2ImageRelease(image);
}

// No callback kind takes a shading; it is not drawn.
- (void) drawShading: (O2Shading *) shading {
}

- (void) deliverGlyphs: (const O2Glyph *) glyphs
             positions: (const CGPoint *) positions
                 count: (size_t) count
{
    CGContextDelegateDrawGlyphsCallback callback =
            (CGContextDelegateDrawGlyphsCallback) callbackFor(_delegate, deDrawGlyphs);

    if (callback == NULL || count == 0)
        return;
    CGAffineTransform textMatrix = {_textMatrix.a, _textMatrix.b, _textMatrix.c,
                                    _textMatrix.d, _textMatrix.tx, _textMatrix.ty};
    callback(_delegate, NULL, (CGGStateRef) O2ContextCurrentGState(self),
             &textMatrix, glyphs, positions, count);
}

// Glyphs drawn at the text position: they are given positions in text space
// starting at the origin (the text matrix holds the text position), each the
// previous one plus its advance, and the text position moves past them.
- (void) showGlyphs: (const O2Glyph *) glyphs
           advances: (const O2Size *) advances
              count: (NSUInteger) count
{
    if (glyphs == NULL || count == 0)
        return;
    if (count > SIZE_MAX / (sizeof(O2Size) + sizeof(CGPoint)))
        return;

    O2Size *defaultAdvances = NULL;
    if (advances == NULL) {
        defaultAdvances = calloc(count, sizeof(O2Size));
        if (defaultAdvances == NULL)
            return;
        if (O2GStateFont(O2ContextCurrentGState(self)) != nil)
            O2ContextGetDefaultAdvances(self, glyphs, defaultAdvances, count);
        advances = defaultAdvances;
    }
    CGPoint *positions = malloc(count * sizeof(CGPoint));
    if (positions != NULL) {
        CGPoint position = CGPointZero;
        for (NSUInteger i = 0; i < count; i++) {
            positions[i] = position;
            position.x += advances[i].width;
            position.y += advances[i].height;
        }
        [self deliverGlyphs: glyphs positions: positions count: count];
        free(positions);
    }
    O2ContextConcatAdvancesToTextMatrix(self, advances, count);
    free(defaultAdvances);
}

// The callback is given the state the layer is begun in (its alpha, shadow
// and blend mode are those the layer is composited with); inside the layer
// they start over, as for any transparency layer.
- (void) beginLayerInRect: (O2Rect) rect info: (NSDictionary *) info {
    CGContextDelegateBeginLayerCallback callback =
            (CGContextDelegateBeginLayerCallback) callbackFor(_delegate, deBeginLayer);

    // The delegate the callback returns, meant for the drawing inside the
    // layer, is not used: the layer's drawing goes to this context's delegate.
    if (callback != NULL)
        callback(_delegate, NULL, (CGGStateRef) O2ContextCurrentGState(self),
                 rect, (CFDictionaryRef) info, _delegate);

    O2ContextSaveGState(self);
    O2GState *gState = O2ContextCurrentGState(self);
    O2GStateSetAlpha(gState, 1);
    O2GStateSetBlendMode(gState, kO2BlendModeNormal);
    [gState setShadowOffset: O2SizeMake(0, 0) blur: 0 color: nil];
    O2GStateSetStyle(gState, NULL);
    O2GStateSetFocusRing(gState, nil, 0, 0);
    _layerDepth++;
}

- (void) beginTransparencyLayerWithInfo: (NSDictionary *) info {
    [self beginLayerInRect: O2ContextGetClipBoundingBox(self) info: info];
}

- (BOOL) hasOpenTransparencyLayer {
    return _layerDepth > 0;
}

- (void) endTransparencyLayer {
    if (_layerDepth == 0)
        return;
    _layerDepth--;
    O2ContextRestoreGState(self);

    CGContextDelegateEndLayerCallback callback =
            (CGContextDelegateEndLayerCallback) callbackFor(_delegate, deEndLayer);
    if (callback != NULL)
        callback(_delegate, NULL, (CGGStateRef) O2ContextCurrentGState(self));
}

@end

CGContextRef CGContextCreateWithDelegate(CGContextDelegateRef delegate,
        CGContextType type, CGRenderingStateRef renderingState, CGGStateRef gstate)
{
    (void) renderingState;
    if (delegate == NULL)
        return NULL;
    if ((int) type < 0 || type >= kCGContextTypeCount)
        type = kCGContextTypeUnknown;

    O2GState *state = gstate != NULL
            ? O2GStateCopyWithZone((O2GState *) gstate, NULL)
            : [[O2GState alloc] init];
    CGContextDelegateContext *context =
            [[CGContextDelegateContext alloc] initWithDelegate: delegate
                                                          type: type
                                                 graphicsState: state];
    [state release];
    return (CGContextRef) context;
}

bool _CGContextDelegateShowGlyphsAtPositions(CGContextRef context,
        const CGGlyph *glyphs, const CGPoint *positions, size_t count)
{
    id object = (id) context;
    if (![object isKindOfClass: [CGContextDelegateContext class]])
        return false;
    [(CGContextDelegateContext *) object deliverGlyphs: glyphs
                                             positions: positions
                                                 count: count];
    return true;
}

bool _CGContextDelegateBeginLayer(CGContextRef context, CGRect rect,
        CFDictionaryRef auxiliaryInfo)
{
    id object = (id) context;
    if (![object isKindOfClass: [CGContextDelegateContext class]])
        return false;
    [(CGContextDelegateContext *) object beginLayerInRect: rect
                                                     info: (NSDictionary *) auxiliaryInfo];
    return true;
}

// Window contexts are bitmap contexts in Darling (Onyx2D draws windows into
// bitmaps), so they report kCGContextTypeBitmap.
CGContextType CGContextGetType(CGContextRef context) {
    id object = (id) context;

    if (object == nil)
        return kCGContextTypeUnknown;
    if ([object isKindOfClass: [CGContextDelegateContext class]])
        return [(CGContextDelegateContext *) object contextType];
#ifndef __ppc__ // IOSurface contexts did not exist before Mac OS X 10.6
    if (_CGIOSurfaceContextIsIOSurfaceContext(context))
        return kCGContextTypeIOSurface;
#endif
    if ([object isKindOfClass: [O2PDFContext class]])
        return kCGContextTypePDF;
    if ([object isKindOfClass: [O2BitmapContext class]])
        return kCGContextTypeBitmap;
    return kCGContextTypeUnknown;
}

CGFloat CGGStateGetAlpha(CGGStateRef gstate) {
    return gstate != NULL ? O2GStateAlpha((O2GState *) gstate) : 0;
}

CGFontRef CGGStateGetFont(CGGStateRef gstate) {
    return gstate != NULL ? (CGFontRef) O2GStateFont((O2GState *) gstate) : NULL;
}

CGFloat CGGStateGetFontSize(CGGStateRef gstate) {
    return gstate != NULL ? O2GStatePointSize((O2GState *) gstate) : 0;
}

// The CTM as CGContextGetCTM reports it. O2AffineTransform has the layout of
// CGAffineTransform (six CGFloat fields in the same order).
const CGAffineTransform *CGGStateGetCTM(CGGStateRef gstate) {
    if (gstate == NULL)
        return NULL;
    return (const CGAffineTransform *) &((O2GState *) gstate)->_userSpaceTransform;
}

CGColorRef CGGStateGetFillColor(CGGStateRef gstate) {
    return gstate != NULL ? (CGColorRef) O2GStateFillColor((O2GState *) gstate) : NULL;
}

CGColorRef CGGStateGetStrokeColor(CGGStateRef gstate) {
    return gstate != NULL ? (CGColorRef) O2GStateStrokeColor((O2GState *) gstate) : NULL;
}

CGContextDelegateRef CGContextGetDelegate(CGContextRef context) {
    id object = (id) context;
    if (object != nil && [object isKindOfClass: [CGContextDelegateContext class]])
        return [(CGContextDelegateContext *) object contextDelegate];
    return NULL;
}

void *CGContextGetDelegateInfo(CGContextRef context) {
    return CGContextDelegateGetInfo(CGContextGetDelegate(context));
}

CGGStateRef CGContextGetGState(CGContextRef context) {
    if (context == NULL)
        return NULL;
    return (CGGStateRef) O2ContextCurrentGState((O2ContextRef) context);
}

CGGStateRef CGContextCopyTopGState(CGContextRef context) {
    O2GState *gs = context != NULL ? O2ContextCurrentGState((O2ContextRef) context) : nil;
    return gs != nil ? (CGGStateRef) O2GStateCopyWithZone(gs, NULL) : NULL;
}

CGRenderingStateRef CGContextGetRenderingState(CGContextRef context) {
    (void) context;
    return NULL;
}

CGGStateRef CGGStateRetain(CGGStateRef gstate) {
    return gstate != NULL ? (CGGStateRef) [(id) gstate retain] : NULL;
}

void CGGStateRelease(CGGStateRef gstate) {
    if (gstate != NULL)
        [(id) gstate release];
}

CGGStateRef CGGStateCreate(void) {
    return (CGGStateRef) [[O2GState alloc] init];
}

CGGStateRef CGGStateCreateCopy(CGGStateRef gstate) {
    return gstate != NULL ? (CGGStateRef) O2GStateCopyWithZone((O2GState *) gstate, NULL) : NULL;
}

// Matches CGContextGetCompositeOperation: maps O2BlendMode to the renumbered
// composite operation (2 for kCGBlendModeNormal / NULL).
int CGGStateGetCompositeOperation(CGGStateRef gstate) {
    if (gstate == NULL)
        return 2;
    return _CGCompositeOperationForO2BlendMode((int) O2GStateBlendMode((O2GState *) gstate));
}

CGTextDrawingMode CGGStateGetTextDrawingMode(CGGStateRef gstate) {
    return gstate != NULL ? (CGTextDrawingMode) ((O2GState *) gstate)->_textDrawingMode : kCGTextFill;
}

bool CGGStateGetShouldAntialias(CGGStateRef gstate) {
    return gstate != NULL ? (((O2GState *) gstate)->_shouldAntialias ? true : false) : false;
}

bool CGGStateGetShouldAntialiasFonts(CGGStateRef gstate) {
    return gstate != NULL ? (((O2GState *) gstate)->_shouldAntialiasFonts ? true : false) : false;
}

bool CGGStateGetShouldSmoothFonts(CGGStateRef gstate) {
    return gstate != NULL ? (((O2GState *) gstate)->_shouldSmoothFonts ? true : false) : false;
}

// O2Context keeps subpixel font flags on the context rather than O2GState.
bool CGGStateGetShouldSubpixelPositionFonts(CGGStateRef gstate) {
    return gstate != NULL;
}

bool CGGStateGetShouldSubpixelQuantizeFonts(CGGStateRef gstate) {
    return gstate != NULL;
}

// Bitmap runs are not drawn by default (a bitmap context on macOS 26.7.3 reports false).
bool CGGStateGetShouldDrawBitmapRuns(CGGStateRef gstate) {
    (void) gstate;
    return false;
}

uint32_t CGGStateGetFontRenderingStyle(CGGStateRef gstate) {
    (void) gstate;
    return 0;
}

uint32_t CGGStateGetFontSmoothingStyle(CGGStateRef gstate) {
    return gstate != NULL ? ((O2GState *) gstate)->_fontSmoothingStyle : 0;
}

uint32_t CGGStateGetFontAntialiasingStyle(CGGStateRef gstate) {
    (void) gstate;
    return 0;
}

CGColorRef CGGStateGetFontSmoothingBackgroundColor(CGGStateRef gstate) {
    (void) gstate;
    return NULL;
}

CGFloat CGGStateGetFontSmoothingContrast(CGGStateRef gstate) {
    (void) gstate;
    return 0.0;
}

CGSize CGGStateGetFontDilation(CGGStateRef gstate) {
    (void) gstate;
    return CGSizeZero;
}

uint32_t CGGStateGetFontSubpixelQuantizationLevel(CGGStateRef gstate) {
    (void) gstate;
    return 0;
}

uint32_t CGGStateGetFontSubpixelQuantizationStyle(CGGStateRef gstate) {
    (void) gstate;
    return 0;
}

CGFloat CGGStateGetLineWidth(CGGStateRef gstate) {
    return gstate != NULL ? ((O2GState *) gstate)->_lineWidth : 0.0;
}

CGFloat CGGStateGetAdjustedLineWidth(CGGStateRef gstate) {
    return CGGStateGetLineWidth(gstate);
}

CGLineCap CGGStateGetLineCap(CGGStateRef gstate) {
    return gstate != NULL ? (CGLineCap) ((O2GState *) gstate)->_lineCap : kCGLineCapButt;
}

CGLineJoin CGGStateGetLineJoin(CGGStateRef gstate) {
    return gstate != NULL ? (CGLineJoin) ((O2GState *) gstate)->_lineJoin : kCGLineJoinMiter;
}

CGFloat CGGStateGetMiterLimit(CGGStateRef gstate) {
    return gstate != NULL ? ((O2GState *) gstate)->_miterLimit : 0.0;
}

CGFloat CGGStateGetFlatness(CGGStateRef gstate) {
    return gstate != NULL ? ((O2GState *) gstate)->_flatness : 0.0;
}

CGInterpolationQuality CGGStateGetInterpolationQuality(CGGStateRef gstate) {
    return gstate != NULL ? (CGInterpolationQuality) ((O2GState *) gstate)->_interpolationQuality : kCGInterpolationDefault;
}

CGColorRenderingIntent CGGStateGetRenderingIntent(CGGStateRef gstate) {
    return gstate != NULL ? (CGColorRenderingIntent) ((O2GState *) gstate)->_renderingIntent : kCGRenderingIntentDefault;
}

CGColorRenderingIntent CGGStateGetImageRenderingIntent(CGGStateRef gstate) {
    return CGGStateGetRenderingIntent(gstate);
}

CGFloat CGGStateGetCharacterSpacing(CGGStateRef gstate) {
    return gstate != NULL ? ((O2GState *) gstate)->_characterSpacing : 0.0;
}

CGSize CGGStateGetPatternPhase(CGGStateRef gstate) {
    if (gstate == NULL)
        return CGSizeZero;
    O2Size p = ((O2GState *) gstate)->_patternPhase;
    return CGSizeMake(p.width, p.height);
}

bool CGGStateGetAlphaIsShape(CGGStateRef gstate) {
    (void) gstate;
    return false;
}

void *CGGStateGetSoftMask(CGGStateRef gstate) {
    (void) gstate;
    return NULL;
}

void *CGGStateGetClipStack(CGGStateRef gstate) {
    (void) gstate;
    return NULL;
}

CGRect CGGStateGetClipBoundingBox(CGGStateRef gstate) {
    if (gstate == NULL)
        return CGRectNull;
    O2GState *gs = (O2GState *) gstate;
    if ([[O2GStateClipState(gs) clipPhases] count] > 0)
        return [gs clipBoundingBoxWithinDeviceBounds: O2RectZero];
    return CGRectInfinite;
}

bool CGGStateGetStrokeAdjust(CGGStateRef gstate) {
    (void) gstate;
    return false;
}

float CGGStateGetEDRTargetHeadroom(CGGStateRef gstate) {
    return gstate != NULL ? ((O2GState *) gstate)->_edrTargetHeadroom : 0.0f;
}

void *CGGStateGetContentToneMappingInfo(CGGStateRef gstate) {
    (void) gstate;
    return NULL;
}

void *CGGStateCopyContentToneMappingInfo(CGGStateRef gstate) {
    (void) gstate;
    return NULL;
}

// Text knockout is on by default (a bitmap context on macOS 26.7.3 reports true).
bool CGGStateGetTextKnockout(CGGStateRef gstate) {
    return gstate != NULL;
}

CGFloat CGGStateGetTextGreekingThreshold(CGGStateRef gstate) {
    (void) gstate;
    return 0.0;
}

void *CGGStateGetLineDash(CGGStateRef gstate, CGFloat *phase, const CGFloat **lengths, size_t *count) {
    if (gstate == NULL) {
        if (phase) *phase = 0;
        if (lengths) *lengths = NULL;
        if (count) *count = 0;
        return NULL;
    }
    O2GState *gs = (O2GState *) gstate;
    size_t n = gs->_dashLengths != NULL ? gs->_dashLengthsCount : 0;
    if (phase) *phase = n > 0 ? gs->_dashPhase : 0;
    if (lengths) *lengths = n > 0 ? (const CGFloat *) gs->_dashLengths : NULL;
    if (count) *count = n;
    return n > 0 ? gs->_dashLengths : NULL;
}

CGAffineTransform CGRenderingStateGetBaseCTM(CGRenderingStateRef rstate) { (void) rstate; return CGAffineTransformIdentity; }
bool CGRenderingStateGetAllowsAntialiasing(CGRenderingStateRef rstate) { (void) rstate; return true; }
bool CGRenderingStateGetAllowsFontAntialiasing(CGRenderingStateRef rstate) { (void) rstate; return true; }
bool CGRenderingStateGetAllowsFontSmoothing(CGRenderingStateRef rstate) { (void) rstate; return true; }
bool CGRenderingStateGetAllowsFontSubpixelPositioning(CGRenderingStateRef rstate) { (void) rstate; return true; }
bool CGRenderingStateGetAllowsFontSubpixelQuantization(CGRenderingStateRef rstate) { (void) rstate; return true; }
uint32_t CGRenderingStateGetFontRenderingStyle(CGRenderingStateRef rstate) { (void) rstate; return 0; }
uint32_t CGRenderingStateGetAllowedFontRenderingStyle(CGRenderingStateRef rstate) { (void) rstate; return 0; }
CGInterpolationQuality CGRenderingStateGetMaxInterpolationQuality(CGRenderingStateRef rstate) { (void) rstate; return kCGInterpolationHigh; }
CGInterpolationQuality CGRenderingStateGetMinInterpolationQuality(CGRenderingStateRef rstate) { (void) rstate; return kCGInterpolationNone; }
CGSize CGRenderingStateGetRenderingResolution(CGRenderingStateRef rstate) { (void) rstate; return CGSizeMake(72.0, 72.0); }
bool CGRenderingStateGetAllowsDithering(CGRenderingStateRef rstate) { (void) rstate; return true; }
bool CGRenderingStateGetAllowsAcceleration(CGRenderingStateRef rstate) { (void) rstate; return false; }
uint32_t CGRenderingStateGetVectorCapabilities(CGRenderingStateRef rstate) { (void) rstate; return 0; }

CGBlendMode CGContextGetBlendMode(CGContextRef context) {
    CGGStateRef gs = CGContextGetGState(context);
    return gs != NULL ? (CGBlendMode) O2GStateBlendMode((O2GState *) gs) : kCGBlendModeNormal;
}

CGTextDrawingMode CGContextGetTextDrawingMode(CGContextRef context) { return CGGStateGetTextDrawingMode(CGContextGetGState(context)); }
CGFloat CGContextGetLineWidth(CGContextRef context) { return CGGStateGetLineWidth(CGContextGetGState(context)); }
CGLineCap CGContextGetLineCap(CGContextRef context) { return CGGStateGetLineCap(CGContextGetGState(context)); }
CGLineJoin CGContextGetLineJoin(CGContextRef context) { return CGGStateGetLineJoin(CGContextGetGState(context)); }
CGFloat CGContextGetMiterLimit(CGContextRef context) { return CGGStateGetMiterLimit(CGContextGetGState(context)); }
CGFloat CGContextGetFlatness(CGContextRef context) { return CGGStateGetFlatness(CGContextGetGState(context)); }
CGFloat CGContextGetFontSize(CGContextRef context) { return CGGStateGetFontSize(CGContextGetGState(context)); }
CGStyleRef CGContextGetStyle(CGContextRef context) { return CGGStateGetStyle(CGContextGetGState(context)); }
CGColorRenderingIntent CGContextGetRenderingIntent(CGContextRef context) { return CGGStateGetRenderingIntent(CGContextGetGState(context)); }
CGFloat CGContextGetCharacterSpacing(CGContextRef context) { return CGGStateGetCharacterSpacing(CGContextGetGState(context)); }
CGSize CGContextGetPatternPhase(CGContextRef context) { return CGGStateGetPatternPhase(CGContextGetGState(context)); }
bool CGContextGetAlphaIsShape(CGContextRef context) { return CGGStateGetAlphaIsShape(CGContextGetGState(context)); }
void *CGContextGetSoftMask(CGContextRef context) { return CGGStateGetSoftMask(CGContextGetGState(context)); }
void CGContextSetSoftMask(CGContextRef context, void *softMask) { (void) context; (void) softMask; }
float CGContextGetEDRTargetHeadroom(CGContextRef context) { return CGGStateGetEDRTargetHeadroom(CGContextGetGState(context)); }
// Not public. GUESS: the argument types, from the name. What the threshold changes is not known: it is ignored.
void CGContextSetLineWidthThreshold(CGContextRef context, CGFloat threshold) {
}

// Public CoreGraphics API (macOS 15.0+): matches the CGContext.h formula
// (headroom < 0.0f) ? 0.0f : (headroom > 0.0f && headroom < 1.0f) ? 1.0f : headroom.
// GUESS: NaN and +INFINITY behavior is unprobed on macOS; rejected as false without
// modifying the current gstate.
// Test: tests/coregraphics-edr-target-headroom.c
bool CGContextSetEDRTargetHeadroom(CGContextRef context, float headroom) {
    CGGStateRef gs = CGContextGetGState(context);
    if (gs == NULL || isnan(headroom) || headroom == INFINITY)
        return false;
    if (headroom < 0.0f)
        headroom = 0.0f;
    else if (headroom > 0.0f && headroom < 1.0f)
        headroom = 1.0f;
    ((O2GState *) gs)->_edrTargetHeadroom = headroom;
    return true;
}
void *CGContextGetContentToneMappingInfo(CGContextRef context) { return CGGStateGetContentToneMappingInfo(CGContextGetGState(context)); }

CGColorSpaceRef CGContextGetFillColorSpace(CGContextRef context) {
    CGColorRef c = CGGStateGetFillColor(CGContextGetGState(context));
    return c != NULL ? CGColorGetColorSpace(c) : NULL;
}

CGColorSpaceRef CGContextGetStrokeColorSpace(CGContextRef context) {
    CGColorRef c = CGGStateGetStrokeColor(CGContextGetGState(context));
    return c != NULL ? CGColorGetColorSpace(c) : NULL;
}
