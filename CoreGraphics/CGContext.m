/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted,free of charge,to any person obtaining a copy of
this software and associated documentation files (the "Software"),to deal in the
Software without restriction,including without limitation the rights to
use,copy,modify,merge,publish,distribute,sublicense,and/or sell copies of the
Software,and to permit persons to whom the Software is furnished to do
so,subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS",WITHOUT WARRANTY OF ANY KIND,EXPRESS OR
IMPLIED,INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,DAMAGES OR OTHER LIABILITY,WHETHER IN
AN ACTION OF CONTRACT,TORT OR OTHERWISE,ARISING FROM,OUT OF OR IN CONNECTION
WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import "CGConversions.h"
#import "CGGradientPrivate.h"
#import "CGContextInternal.h"
#import <CoreGraphics/CGContext.h>
#import <CoreGraphics/CGFunction.h>
#import <CoreGraphics/CGGradient.h>
#import <CoreGraphics/CGShading.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Onyx2D/O2Context.h>
#import <Onyx2D/O2GraphicsState.h>
#import <Onyx2D/O2MutablePath.h>
#include <math.h>

CGContextRef CGContextRetain(CGContextRef context) {
    return (CGContextRef)O2ContextRetain((O2ContextRef)context);
}

void CGContextRelease(CGContextRef context) {
    O2ContextRelease((O2ContextRef)context);
}

void CGContextSetAllowsAntialiasing(CGContextRef context, bool yesOrNo) {
    O2ContextSetAllowsAntialiasing((O2ContextRef)context, yesOrNo);
}

bool CGContextGetAllowsAntialiasing(CGContextRef context) {
    return O2ContextGetAllowsAntialiasing((O2ContextRef)context);
}

void CGContextBeginTransparencyLayer(CGContextRef context,
                                     CFDictionaryRef unused)
{
    O2ContextBeginTransparencyLayer((O2ContextRef)context, (NSDictionary *) unused);
}

// The rectangle only bounds the layer, a hint to the renderer, so the layer's
// contents do not depend on it; it is not used to clip.
void CGContextBeginTransparencyLayerWithRect(CGContextRef context, CGRect rect,
                                             CFDictionaryRef auxiliaryInfo)
{
    // a context delegate is told the rectangle
    if (_CGContextDelegateBeginLayer(context, rect, auxiliaryInfo))
        return;
    CGContextBeginTransparencyLayer(context, auxiliaryInfo);
}

void CGContextEndTransparencyLayer(CGContextRef context) {
    O2ContextEndTransparencyLayer((O2ContextRef)context);
}

bool CGContextIsPathEmpty(CGContextRef context) {
    return O2ContextIsPathEmpty((O2ContextRef)context);
}

CGPoint CGContextGetPathCurrentPoint(CGContextRef context) {
    return O2ContextGetPathCurrentPoint((O2ContextRef)context);
}

CGRect CGContextGetPathBoundingBox(CGContextRef context) {
    return O2ContextGetPathBoundingBox((O2ContextRef)context);
}

bool CGContextSupportsGlobalAlpha(CGContextRef context) {
    return O2ContextSupportsGlobalAlpha((O2ContextRef)context);
}

bool CGContextIsBitmapContext(CGContextRef context) {
    return O2ContextIsBitmapContext((O2ContextRef)context);
}

bool CGContextPathContainsPoint(CGContextRef context, CGPoint point,
                                CGPathDrawingMode pathMode)
{
    return O2ContextPathContainsPoint((O2ContextRef)context, point, (O2PathDrawingMode)pathMode);
}

void CGContextBeginPath(CGContextRef context) {
    O2ContextBeginPath((O2ContextRef)context);
}

void CGContextClosePath(CGContextRef context) {
    O2ContextClosePath((O2ContextRef)context);
}

void CGContextMoveToPoint(CGContextRef context, CGFloat x, CGFloat y) {
    O2ContextMoveToPoint((O2ContextRef)context, x, y);
}

void CGContextAddLineToPoint(CGContextRef context, CGFloat x, CGFloat y) {
    O2ContextAddLineToPoint((O2ContextRef)context, x, y);
}

void CGContextAddCurveToPoint(CGContextRef context, CGFloat cx1, CGFloat cy1,
                              CGFloat cx2, CGFloat cy2, CGFloat x, CGFloat y)
{
    O2ContextAddCurveToPoint((O2ContextRef)context, cx1, cy1, cx2, cy2, x, y);
}

void CGContextAddQuadCurveToPoint(CGContextRef context, CGFloat cx1,
                                  CGFloat cy1, CGFloat x, CGFloat y)
{
    O2ContextAddQuadCurveToPoint((O2ContextRef)context, cx1, cy1, x, y);
}

void CGContextAddLines(CGContextRef context, const CGPoint *points,
                       unsigned count)
{
    O2ContextAddLines((O2ContextRef)context, points, count);
}

// macOS 26.7.3 adds nothing for the null rectangle here and for the ellipse below. CGContextAddRects, CGPathAddRect
// and CGPathAddEllipseInRect do add it (black-box observation). Test: tests/coregraphics-ellipse-points.c
void CGContextAddRect(CGContextRef context, CGRect rect) {
    if (CGRectIsNull(rect))
        return;
    O2ContextAddRect((O2ContextRef)context, rect);
}

void CGContextAddRects(CGContextRef context, const CGRect *rects,
                       unsigned count)
{
    O2ContextAddRects((O2ContextRef)context, rects, count);
}

void CGContextAddArc(CGContextRef context, CGFloat x, CGFloat y, CGFloat radius,
                     CGFloat startRadian, CGFloat endRadian, bool clockwise)
{
    O2ContextAddArc((O2ContextRef)context, x, y, radius, startRadian, endRadian, clockwise);
}

void CGContextAddArcToPoint(CGContextRef context, CGFloat x1, CGFloat y1,
                            CGFloat x2, CGFloat y2, CGFloat radius)
{
    O2ContextAddArcToPoint((O2ContextRef)context, x1, y1, x2, y2, radius);
}

void CGContextAddEllipseInRect(CGContextRef context, CGRect rect) {
    if (CGRectIsNull(rect))
        return;
    O2ContextAddEllipseInRect((O2ContextRef)context, rect);
}

void CGContextAddPath(CGContextRef context, CGPathRef path) {
    O2ContextAddPath((O2ContextRef)context, (O2PathRef)path);
}

void CGContextReplacePathWithStrokedPath(CGContextRef context) {
    O2ContextReplacePathWithStrokedPath((O2ContextRef)context);
}

CGPathRef CGContextCopyPath(CGContextRef context) {
    return (CGPathRef)O2ContextCopyPath((O2ContextRef)context);
}

void CGContextSaveGState(CGContextRef context) {
    O2ContextSaveGState((O2ContextRef)context);
}

void CGContextRestoreGState(CGContextRef context) {
    O2ContextRestoreGState((O2ContextRef)context);
}

void CGContextResetState(CGContextRef context) {
    O2ContextResetState((O2ContextRef)context);
}

CGAffineTransform
CGContextGetUserSpaceToDeviceSpaceTransform(CGContextRef context)
{
    return CGAffineTransformFromO2(
            O2ContextGetUserSpaceToDeviceSpaceTransform((O2ContextRef)context));
}

CGAffineTransform CGContextGetCTM(CGContextRef context) {
    return CGAffineTransformFromO2(O2ContextGetCTM((O2ContextRef)context));
}

CGRect CGContextGetClipBoundingBox(CGContextRef context) {
    return O2ContextGetClipBoundingBox((O2ContextRef)context);
}

CGAffineTransform CGContextGetTextMatrix(CGContextRef context) {
    return CGAffineTransformFromO2(O2ContextGetTextMatrix((O2ContextRef)context));
}

CGInterpolationQuality CGContextGetInterpolationQuality(CGContextRef context) {
    return (CGInterpolationQuality)O2ContextGetInterpolationQuality((O2ContextRef)context);
}

CGPoint CGContextGetTextPosition(CGContextRef context) {
    return O2ContextGetTextPosition((O2ContextRef)context);
}

CGPoint CGContextConvertPointToDeviceSpace(CGContextRef context, CGPoint point)
{
    return O2ContextConvertPointToDeviceSpace((O2ContextRef)context, point);
}

CGPoint CGContextConvertPointToUserSpace(CGContextRef context, CGPoint point) {
    return O2ContextConvertPointToUserSpace((O2ContextRef)context, point);
}

CGSize CGContextConvertSizeToDeviceSpace(CGContextRef context, CGSize size) {
    return O2ContextConvertSizeToDeviceSpace((O2ContextRef)context, size);
}

CGSize CGContextConvertSizeToUserSpace(CGContextRef context, CGSize size) {
    return O2ContextConvertSizeToUserSpace((O2ContextRef)context, size);
}

CGRect CGContextConvertRectToDeviceSpace(CGContextRef context, CGRect rect) {
    return O2ContextConvertRectToDeviceSpace((O2ContextRef)context, rect);
}

CGRect CGContextConvertRectToUserSpace(CGContextRef context, CGRect rect) {
    return O2ContextConvertRectToUserSpace((O2ContextRef)context, rect);
}

void CGContextSetCTM(CGContextRef context, CGAffineTransform matrix) {
    O2ContextSetCTM((O2ContextRef)context, O2AffineTransformFromCG(matrix));
}

void CGContextConcatCTM(CGContextRef context, CGAffineTransform matrix) {
    O2ContextConcatCTM((O2ContextRef)context, O2AffineTransformFromCG(matrix));
}

void CGContextTranslateCTM(CGContextRef context, CGFloat tx, CGFloat ty) {
    O2ContextTranslateCTM((O2ContextRef)context, tx, ty);
}

void CGContextScaleCTM(CGContextRef context, CGFloat scalex, CGFloat scaley) {
    O2ContextScaleCTM((O2ContextRef)context, scalex, scaley);
}

void CGContextRotateCTM(CGContextRef context, CGFloat radians) {
    O2ContextRotateCTM((O2ContextRef)context, radians);
}

void CGContextClip(CGContextRef context) {
    O2ContextClip((O2ContextRef)context);
}

void CGContextEOClip(CGContextRef context) {
    O2ContextEOClip((O2ContextRef)context);
}

void CGContextClipToMask(CGContextRef context, CGRect rect, CGImageRef image) {
    O2ContextClipToMask((O2ContextRef)context, rect, (O2ImageRef)image);
}

void CGContextClipToRect(CGContextRef context, CGRect rect) {
    O2ContextClipToRect((O2ContextRef)context, rect);
}

void CGContextClipToRects(CGContextRef context, const CGRect *rects,
                          unsigned count)
{
    O2ContextClipToRects((O2ContextRef)context, rects, count);
}

void CGContextSetStrokeColorSpace(CGContextRef context,
                                  CGColorSpaceRef colorSpace)
{
    // QUIRK: a NULL colour space does not crash: the colour becomes black, the initial colour of a colour space.
    // Not documented. Evidence: black-box observation on macOS 10.14.4 x86_64 (tier 2).
    // Test: tests/src/coregraphics_null_colorspace.c (test_quirk_null_colorspace_black)
    if (colorSpace == NULL) {
        CGContextSetGrayStrokeColor(context, 0, 1);
        return;
    }
    O2ContextSetStrokeColorSpace((O2ContextRef)context, (O2ColorSpaceRef)colorSpace);
}

void CGContextSetFillColorSpace(CGContextRef context,
                                CGColorSpaceRef colorSpace)
{
    // QUIRK: see CGContextSetStrokeColorSpace
    if (colorSpace == NULL) {
        CGContextSetGrayFillColor(context, 0, 1);
        return;
    }
    O2ContextSetFillColorSpace((O2ContextRef)context, (O2ColorSpaceRef)colorSpace);
}

void CGContextSetStrokeColor(CGContextRef context, const CGFloat *components) {
    O2ContextSetStrokeColor((O2ContextRef)context, components);
}

void CGContextSetStrokeColorWithColor(CGContextRef context, CGColorRef color) {
    O2ContextSetStrokeColorWithColor((O2ContextRef)context, (O2ColorRef)color);
}

void CGContextSetGrayStrokeColor(CGContextRef context, CGFloat gray,
                                 CGFloat alpha)
{
    O2ContextSetGrayStrokeColor((O2ContextRef)context, gray, alpha);
}

void CGContextSetRGBStrokeColor(CGContextRef context, CGFloat r, CGFloat g,
                                CGFloat b, CGFloat alpha)
{
    O2ContextSetRGBStrokeColor((O2ContextRef)context, r, g, b, alpha);
}

void CGContextSetCMYKStrokeColor(CGContextRef context, CGFloat c, CGFloat m,
                                 CGFloat y, CGFloat k, CGFloat alpha)
{
    O2ContextSetCMYKStrokeColor((O2ContextRef)context, c, m, y, k, alpha);
}

void CGContextSetFillColor(CGContextRef context, const CGFloat *components) {
    O2ContextSetFillColor((O2ContextRef)context, components);
}

void CGContextSetFillColorWithColor(CGContextRef context, CGColorRef color) {
    O2ContextSetFillColorWithColor((O2ContextRef)context, (O2ColorRef)color);
}

void CGContextSetGrayFillColor(CGContextRef context, CGFloat gray,
                               CGFloat alpha)
{
    O2ContextSetGrayFillColor((O2ContextRef)context, gray, alpha);
}

void CGContextSetRGBFillColor(CGContextRef context, CGFloat r, CGFloat g,
                              CGFloat b, CGFloat alpha)
{
    O2ContextSetRGBFillColor((O2ContextRef)context, r, g, b, alpha);
}

void CGContextSetCMYKFillColor(CGContextRef context, CGFloat c, CGFloat m,
                               CGFloat y, CGFloat k, CGFloat alpha)
{
    O2ContextSetCMYKFillColor((O2ContextRef)context, c, m, y, k, alpha);
}

void CGContextSetAlpha(CGContextRef context, CGFloat alpha) {
    O2ContextSetAlpha((O2ContextRef)context, alpha);
}

void CGContextSetPatternPhase(CGContextRef context, CGSize phase) {
    O2ContextSetPatternPhase((O2ContextRef)context, phase);
}

void CGContextSetStrokePattern(CGContextRef context, CGPatternRef pattern,
                               const CGFloat *components)
{
    O2ContextSetStrokePattern((O2ContextRef)context, (O2PatternRef)pattern, components);
}

void CGContextSetFillPattern(CGContextRef context, CGPatternRef pattern,
                             const CGFloat *components)
{
    O2ContextSetFillPattern((O2ContextRef)context, (O2PatternRef)pattern, components);
}

void CGContextSetTextMatrix(CGContextRef context, CGAffineTransform matrix) {
    O2ContextSetTextMatrix((O2ContextRef)context, O2AffineTransformFromCG(matrix));
}

void CGContextSetTextPosition(CGContextRef context, CGFloat x, CGFloat y) {
    O2ContextSetTextPosition((O2ContextRef)context, x, y);
}

void CGContextSetCharacterSpacing(CGContextRef context, CGFloat spacing) {
    O2ContextSetCharacterSpacing((O2ContextRef)context, spacing);
}

void CGContextSetTextDrawingMode(CGContextRef context,
                                 CGTextDrawingMode textMode)
{
    O2ContextSetTextDrawingMode((O2ContextRef)context, (O2TextDrawingMode)textMode);
}

void CGContextSetFont(CGContextRef context, CGFontRef font) {
    O2ContextSetFont((O2ContextRef)context, (O2FontRef)font);
}

void CGContextSetFontSize(CGContextRef context, CGFloat size) {
    O2ContextSetFontSize((O2ContextRef)context, size);
}

void CGContextSelectFont(CGContextRef context, const char *name, CGFloat size,
                         CGTextEncoding encoding)
{
    O2ContextSelectFont((O2ContextRef)context, name, size, (O2TextEncoding)encoding);
}

void CGContextSetShouldSmoothFonts(CGContextRef context, bool yesOrNo) {
    O2ContextSetShouldSmoothFonts((O2ContextRef)context, yesOrNo);
}

bool CGContextGetShouldSmoothFonts(CGContextRef context) {
    return O2ContextGetShouldSmoothFonts((O2ContextRef)context);
}

void CGContextSetLineWidth(CGContextRef context, CGFloat width) {
    O2ContextSetLineWidth((O2ContextRef)context, width);
}

void CGContextSetLineCap(CGContextRef context, CGLineCap lineCap) {
    O2ContextSetLineCap((O2ContextRef)context, (O2LineCap)lineCap);
}

void CGContextSetLineJoin(CGContextRef context, CGLineJoin lineJoin) {
    O2ContextSetLineJoin((O2ContextRef)context, (O2LineJoin)lineJoin);
}

void CGContextSetMiterLimit(CGContextRef context, CGFloat miterLimit) {
    O2ContextSetMiterLimit((O2ContextRef)context, miterLimit);
}

void CGContextSetLineDash(CGContextRef context, CGFloat phase,
                          const CGFloat *lengths, unsigned count)
{
    O2ContextSetLineDash((O2ContextRef)context, phase, lengths, count);
}

// Private. Number of dash lengths in the current dash pattern, 0 for none.
size_t CGContextGetLineDashCount(CGContextRef context) {
    if (context == NULL)
        return 0;
    O2GState *state = O2ContextCurrentGState((O2ContextRef)context);
    return state->_dashLengths != NULL ? state->_dashLengthsCount : 0;
}

// Private. Writes the dash phase to *phase and up to `capacity` dash lengths
// to `lengths`.
// QUIRK: the dash phase is written even when capacity is 0, and a context with
// no dash gets phase 0 and no lengths. The macOS function also returns a value
// whose meaning is unknown (not the count), so none is declared here.
// Evidence: black-box calls on macOS 26.7.3 with capacities 0, 1, 2, 3 and 10
// against a phase 2, lengths {3,5,7} dash (tier 2).
// Test: coregraphics-private-context-functions.c
void CGContextGetLineDashPattern(CGContextRef context, CGFloat *phase,
                                 CGFloat *lengths, size_t capacity)
{
    if (context == NULL)
        return;
    O2GState *state = O2ContextCurrentGState((O2ContextRef)context);
    if (phase != NULL)
        *phase = state->_dashLengths != NULL ? state->_dashPhase : 0;
    if (lengths != NULL && state->_dashLengths != NULL) {
        size_t count = state->_dashLengthsCount;
        for (size_t i = 0; i < count && i < capacity; i++)
            lengths[i] = state->_dashLengths[i];
    }
}

// Private. The "composite operation" is the context's blend mode seen through
// a renumbering: operation 2 is the default (normal), 13..27 are the blend modes
// Multiply..Luminosity (CGBlendMode 1..15) and 0, 1 and 3..12 are Clear, Copy,
// SourceIn ... PlusLighter (CGBlendMode 16..27).
// QUIRK: the numbering is undocumented. Evidence: black-box calls on macOS 26.7.3
// (tier 2): the getter's value after CGContextSetBlendMode(m) for every public
// mode m, and the pixel drawn after the setter for every operation 0..27.
// On the Mac the getter reports 2 for a blend mode outside the public range. The
// setter's result for an operation outside 0..27 is undefined (it crashed in
// some observations); here such operations are ignored.
// Test: coregraphics-private-context-functions.c
static const int8_t compositeOperationForBlendMode[28] = {
    2, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27,
    0, 1, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
};

int _CGCompositeOperationForO2BlendMode(int mode) {
    return (unsigned) mode < 28 ? compositeOperationForBlendMode[mode] : 2;
}

int CGContextGetCompositeOperation(CGContextRef context) {
    if (context == NULL)
        return 2;
    return _CGCompositeOperationForO2BlendMode(
            (int) O2GStateBlendMode(O2ContextCurrentGState((O2ContextRef) context)));
}

void CGContextSetCompositeOperation(CGContextRef context, int operation) {
    if (context == NULL)
        return;
    for (int mode = 0; mode < 28; mode++) {
        if (compositeOperationForBlendMode[mode] == operation) {
            CGContextSetBlendMode(context, (CGBlendMode)mode);
            return;
        }
    }
}

// Attributes the memory behind a context to the task the token names. Darling
// does not account memory per task, so there is nothing to record; the call
// accepts any token and leaves the context unchanged, as observed on macOS
// 26.7.3 (test cg-context-set-owner-identity.c).
void CGContextSetOwnerIdentity(CGContextRef context, task_id_token_t owner) {
    (void) context;
    (void) owner;
}

void CGContextSetRenderingIntent(CGContextRef context,
                                 CGColorRenderingIntent renderingIntent)
{
    O2ContextSetRenderingIntent((O2ContextRef)context, (O2ColorRenderingIntent)renderingIntent);
}

void CGContextSetBlendMode(CGContextRef context, CGBlendMode blendMode) {
    O2ContextSetBlendMode((O2ContextRef)context, (O2BlendMode)blendMode);
}

void CGContextSetFlatness(CGContextRef context, CGFloat flatness) {
    O2ContextSetFlatness((O2ContextRef)context, flatness);
}

void CGContextSetInterpolationQuality(CGContextRef context,
                                      CGInterpolationQuality quality)
{
    O2ContextSetInterpolationQuality((O2ContextRef)context, (O2InterpolationQuality)quality);
}

void CGContextSetShadowWithColor(CGContextRef context, CGSize offset,
                                 CGFloat blur, CGColorRef color)
{
    O2ContextSetShadowWithColor((O2ContextRef)context, offset, blur, (O2ColorRef)color);
}

void CGContextSetShadow(CGContextRef context, CGSize offset, CGFloat blur) {
    O2ContextSetShadow((O2ContextRef)context, offset, blur);
}

void CGContextSetShouldAntialias(CGContextRef context, bool yesOrNo) {
    O2ContextSetShouldAntialias((O2ContextRef)context, yesOrNo);
}

void CGContextStrokeLineSegments(CGContextRef context, const CGPoint *points,
                                 unsigned count)
{
    O2ContextStrokeLineSegments((O2ContextRef)context, points, count);
}

void CGContextStrokeRect(CGContextRef context, CGRect rect) {
    O2ContextStrokeRect((O2ContextRef)context, rect);
}

void CGContextStrokeRectWithWidth(CGContextRef context, CGRect rect,
                                  CGFloat width)
{
    O2ContextStrokeRectWithWidth((O2ContextRef)context, rect, width);
}

void CGContextStrokeEllipseInRect(CGContextRef context, CGRect rect) {
    O2ContextStrokeEllipseInRect((O2ContextRef)context, rect);
}

void CGContextFillRect(CGContextRef context, CGRect rect) {
    O2ContextFillRect((O2ContextRef)context, rect);
}

void CGContextFillRects(CGContextRef context, const CGRect *rects,
                        unsigned count)
{
    O2ContextFillRects((O2ContextRef)context, rects, count);
}

void CGContextFillEllipseInRect(CGContextRef context, CGRect rect) {
    O2ContextFillEllipseInRect((O2ContextRef)context, rect);
}

void CGContextDrawPath(CGContextRef context, CGPathDrawingMode pathMode) {
    O2ContextDrawPath((O2ContextRef)context, (O2PathDrawingMode)pathMode);
}

void CGContextStrokePath(CGContextRef context) {
    O2ContextStrokePath((O2ContextRef)context);
}

void CGContextFillPath(CGContextRef context) {
    O2ContextFillPath((O2ContextRef)context);
}

void CGContextEOFillPath(CGContextRef context) {
    O2ContextEOFillPath((O2ContextRef)context);
}

void CGContextClearRect(CGContextRef context, CGRect rect) {
    O2ContextClearRect((O2ContextRef)context, rect);
}

void CGContextShowGlyphs(CGContextRef context, const CGGlyph *glyphs,
                         unsigned count)
{
    O2ContextShowGlyphs((O2ContextRef)context, glyphs, count);
}

void CGContextShowGlyphsAtPoint(CGContextRef context, CGFloat x, CGFloat y,
                                const CGGlyph *glyphs, unsigned count)
{
    O2ContextShowGlyphsAtPoint((O2ContextRef)context, x, y, glyphs, count);
}

void CGContextShowGlyphsWithAdvances(CGContextRef context,
                                     const CGGlyph *glyphs,
                                     const CGSize *advances, unsigned count)
{
    O2ContextShowGlyphsWithAdvances((O2ContextRef)context, glyphs, advances, count);
}

void CGContextShowText(CGContextRef context, const char *text, unsigned count) {
    O2ContextShowText((O2ContextRef)context, text, count);
}

void CGContextShowTextAtPoint(CGContextRef context, CGFloat x, CGFloat y,
                              const char *text, unsigned count)
{
    O2ContextShowTextAtPoint((O2ContextRef)context, x, y, text, count);
}

void CGContextDrawShading(CGContextRef context, CGShadingRef shading) {
    O2ContextDrawShading((O2ContextRef)context, (O2ShadingRef)shading);
}

void CGContextDrawImage(CGContextRef context, CGRect rect, CGImageRef image) {
    O2ContextDrawImage((O2ContextRef)context, rect, (O2ImageRef)image);
}

void CGContextDrawLayerAtPoint(CGContextRef context, CGPoint point,
                               CGLayerRef layer)
{
    O2ContextDrawLayerAtPoint((O2ContextRef)context, point, (O2LayerRef)layer);
}

void CGContextDrawLayerInRect(CGContextRef context, CGRect rect,
                              CGLayerRef layer)
{
    O2ContextDrawLayerInRect((O2ContextRef)context, rect, (O2LayerRef)layer);
}

void CGContextDrawPDFPage(CGContextRef context, CGPDFPageRef page) {
    O2ContextDrawPDFPage((O2ContextRef)context, (O2PDFPageRef)page);
}

// The media box of the page is mapped onto the rectangle, each axis scaled on its own; the page's rotation is not applied
// (observed on Mac OS X 10.14.4, i386). A page the document does not have draws nothing.
void CGContextDrawPDFDocument(CGContextRef context, CGRect rect, CGPDFDocumentRef document, int pageNumber) {
    CGPDFPageRef page = pageNumber > 0 ? CGPDFDocumentGetPage(document, (size_t) pageNumber) : NULL;

    if (!page)
        return;

    CGRect box = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);

    if (box.size.width <= 0 || box.size.height <= 0)
        return;
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, rect.origin.x, rect.origin.y);
    CGContextScaleCTM(context, rect.size.width / box.size.width, rect.size.height / box.size.height);
    CGContextTranslateCTM(context, -box.origin.x, -box.origin.y);
    CGContextDrawPDFPage(context, page);
    CGContextRestoreGState(context);
}

// Onyx2D draws a page's content stream only, not the appearance of its
// annotations, so there is no annotation to ask the callback about.
void CGContextDrawPDFPageWithAnnotations(CGContextRef context, CGPDFPageRef page, CGPDFAnnotationDrawCallbackType callback) {
    (void) callback;
    CGContextDrawPDFPage(context, page);
}

void CGContextFlush(CGContextRef context) {
    O2ContextFlush((O2ContextRef)context);
}

void CGContextSynchronize(CGContextRef context) {
    O2ContextSynchronize((O2ContextRef)context);
}

void CGContextBeginPage(CGContextRef context, const CGRect *mediaBox) {
    O2ContextBeginPage((O2ContextRef)context, mediaBox);
}

void CGContextEndPage(CGContextRef context) {
    O2ContextEndPage((O2ContextRef)context);
}

/// temporary hacks

void CGContextResetClip(CGContextRef context) {
    O2ContextResetClip((O2ContextRef)context);
}

void CGContextCopyBits(CGContextRef context, CGRect rect, CGPoint point,
                       int gState)
{
    O2ContextCopyBits((O2ContextRef)context, rect, point, gState);
}

CFDataRef CGContextCaptureBitmap(CGContextRef context, CGRect rect) {
    return (CFDataRef) O2ContextCaptureBitmap((O2ContextRef)context, rect);
}

void CGContextSetAllowsFontSmoothing(CGContextRef context,
                                     bool allowsFontSmoothing)
{
    O2ContextSetAllowsFontSmoothing((O2ContextRef) context,
                                    allowsFontSmoothing);
}

bool CGContextGetAllowsFontSmoothing(CGContextRef context) {
    return O2ContextGetAllowsFontSmoothing((O2ContextRef) context);
}

void CGContextSetFontSmoothingStyle(CGContextRef context, uint32_t style) {
    O2ContextSetFontSmoothingStyle((O2ContextRef) context, style);
}

uint32_t CGContextGetFontSmoothingStyle(CGContextRef context) {
    return O2ContextGetFontSmoothingStyle((O2ContextRef) context);
}

// Private. Calendar imports it. The prototype, void (CGContextRef, CGColorRef), is the one Mozilla's
// gfx/2d/CGTextDrawing.h:21 (gecko-dev revision 137940f2af78) calls through dlsym; its use there: the color is the
// background that font smoothing assumes the text is drawn on. A real Mac returns for a color and for a NULL color
// (macOS 26.1, probe 11 section 5, darling_probe11.txt lines 68-70). The color is stored on the graphics state and
// reported by CGContextGetFontSmoothingBackgroundColor; Onyx2D has no subpixel text antialiasing that would use it.
// Not observed, GUESS: a NULL context is tolerated (other CoreGraphics context functions crash on one).
void CGContextSetFontSmoothingBackgroundColor(CGContextRef context, CGColorRef color) {
    O2ContextSetFontSmoothingBackgroundColor((O2ContextRef) context, (O2ColorRef) color);
}

// Private. Observed on macOS (probe X80): NULL by default, the very color that was set (same pointer), NULL after a NULL
// set, NULL for a NULL context. The getter that pairs with CGContextSetFontSmoothingBackgroundColor above:
// returns the color last set on the context's current graphics state (a borrowed reference), NULL when none was
// set. Whether the color follows CGContextSaveGState was not probed; GUESS: it does, as the sibling smoothing style.
// Test: coregraphics-font-rendering-style-roundtrip
CGColorRef CGContextGetFontSmoothingBackgroundColor(CGContextRef context) {
    return (CGColorRef) O2ContextGetFontSmoothingBackgroundColor((O2ContextRef) context);
}

// Private. The font rendering style of the current graphics state; Onyx2D does not draw differently for it. Observed on
// macOS (probe X80): a new context reads 0x3f, a set of 0..5 reads back 0x30 or 0x30|value (see O2GraphicsState.m), a
// NULL context reads 0. Test: coregraphics-font-rendering-style-roundtrip
void CGContextSetFontRenderingStyle(CGContextRef context, uint32_t style) {
    O2ContextSetFontRenderingStyle((O2ContextRef) context, style);
}

uint32_t CGContextGetFontRenderingStyle(CGContextRef context) {
    return O2ContextGetFontRenderingStyle((O2ContextRef) context);
}

void CGContextSetAllowsFontSubpixelQuantization(
        CGContextRef context, bool allowsFontSubpixelQuantization)
{
    O2ContextSetAllowsFontSubpixelQuantization((O2ContextRef) context,
                                               allowsFontSubpixelQuantization);
}

void CGContextSetShouldSubpixelQuantizeFonts(CGContextRef context,
                                             bool shouldSubpixelQuantizeFonts)
{
    O2ContextSetShouldSubpixelQuantizeFonts((O2ContextRef) context,
                                            shouldSubpixelQuantizeFonts);
}

void CGContextSetAllowsFontSubpixelPositioning(
        CGContextRef context, bool allowsFontSubpixelPositioning)
{
    O2ContextSetAllowsFontSubpixelPositioning((O2ContextRef) context,
                                              allowsFontSubpixelPositioning);
}

void CGContextSetShouldSubpixelPositionFonts(CGContextRef context,
                                             bool shouldSubpixelPositionFonts)
{
    O2ContextSetShouldSubpixelPositionFonts((O2ContextRef) context,
                                            shouldSubpixelPositionFonts);
}

/* The shading samples the stops through a CGFunction of position. */
static void CGGradientEvaluate(void *info, const CGFloat *in, CGFloat *out) {
    CGGradientColorAtLocation((CGGradientRef)info, in[0], out);
}

/* The colour function of a gradient, from location 0 to 1. */
static CGFunctionRef CGGradientCreateFunction(CGGradientRef gradient) {
    CGFloat domain[] = { 0.0, 1.0 };
    CGFloat range[2 * CGGradientMaximumComponents];
    CGFunctionCallbacks callbacks;
    size_t i, numberOfComponents = gradient->numberOfComponents;

    /* One 0...1 range pair per output component, as CGFunctionCreate expects. */
    for (i = 0; i < numberOfComponents; i++) {
        range[2 * i] = 0.0;
        range[2 * i + 1] = 1.0;
    }

    memset(&callbacks, 0, sizeof(callbacks));
    callbacks.evaluate = CGGradientEvaluate;

    return CGFunctionCreate((void *)gradient, 1, domain, numberOfComponents,
                            range, &callbacks);
}

static CGShadingRef CGGradientCreateShading(CGGradientRef gradient,
                                             CGPoint startPoint,
                                             CGFloat startRadius,
                                             CGPoint endPoint,
                                             CGFloat endRadius,
                                             bool isRadial,
                                             CGGradientDrawingOptions options) {
    CGFunctionRef function;
    CGShadingRef shading;

    function = CGGradientCreateFunction(gradient);
    if (function == NULL) {
        NSLog(@"CGContextDraw%sGradient, could not create the colour function",
              isRadial ? "Radial" : "Linear");
        return NULL;
    }

    if (isRadial)
        shading = CGShadingCreateRadial(
                gradient->colorSpace, startPoint, startRadius, endPoint,
                endRadius, function,
                (options & kCGGradientDrawsBeforeStartLocation) != 0,
                (options & kCGGradientDrawsAfterEndLocation) != 0);
    else
        shading = CGShadingCreateAxial(
                gradient->colorSpace, startPoint, endPoint, function,
                (options & kCGGradientDrawsBeforeStartLocation) != 0,
                (options & kCGGradientDrawsAfterEndLocation) != 0);

    /* The function keeps the gradient pointer unretained (O2FunctionInit), so a
     * deferred shading must not outlive the gradient; both callers release it before returning. */
    CGFunctionRelease(function);
    return shading;
}

void CGContextDrawLinearGradient(CGContextRef c,
                                 CGGradientRef gradient, CGPoint startPoint, CGPoint endPoint,
                                 CGGradientDrawingOptions options)
{
    CGShadingRef shading;

    if (c == NULL || gradient == NULL)
        return;

    shading = CGGradientCreateShading(gradient, startPoint, 0.0, endPoint, 0.0,
                                      false, options);
    if (shading == NULL)
        return;

    CGContextDrawShading(c, shading);
    CGShadingRelease(shading);
}

void CGContextDrawRadialGradient(CGContextRef c,
                                 CGGradientRef gradient, CGPoint startCenter, CGFloat startRadius,
                                 CGPoint endCenter, CGFloat endRadius, CGGradientDrawingOptions options)
{
    CGShadingRef shading;

    if (c == NULL || gradient == NULL)
        return;

    shading = CGGradientCreateShading(gradient, startCenter, startRadius,
                                      endCenter, endRadius, true, options);
    if (shading == NULL)
        return;

    CGContextDrawShading(c, shading);
    CGShadingRelease(shading);
}

// Documented contract: the image is scaled to the rectangle and repeated, on a grid through the rectangle's origin
// in user space, until it fills the clip.
void CGContextDrawTiledImage(CGContextRef c, CGRect rect, CGImageRef image)
{
    // Enough for tiles of 2x2 pixels on a 3840x2160 surface (2 million); it only bounds the time of absurd input.
    const double maxTiles = 1 << 22;

    if (c == NULL || image == NULL)
        return;
    rect = CGRectStandardize(rect);
    CGRect clip = CGContextGetClipBoundingBox(c);
    double width = rect.size.width, height = rect.size.height;
    // An empty clip is CGRectNull, whose size is zero.
    if (!(width > 0 && height > 0 && clip.size.width > 0 && clip.size.height > 0))
        return;

    // Keeps the edges off the sample points, where the last bit of a coordinate decides which side a sample is
    // on: a shift of the grid far below a pixel.
    rect.origin.x -= width * 1.7e-9;
    rect.origin.y -= height * 1.3e-9;

    double first, bottom, columns, rows;
    for (;;) {
        first = floor((CGRectGetMinX(clip) - rect.origin.x) / width);
        bottom = floor((CGRectGetMinY(clip) - rect.origin.y) / height);
        columns = ceil((CGRectGetMaxX(clip) - rect.origin.x) / width) - first;
        rows = ceil((CGRectGetMaxY(clip) - rect.origin.y) / height) - bottom;
        if (columns * rows <= maxTiles)
            break;
        // Too many tiles to draw one by one: draw larger ones, on a grid through the same origin.
        if (columns >= rows)
            width *= 2;
        else
            height *= 2;
        if (!isfinite(width) || !isfinite(height)) // non-finite input
            return;
    }

    CGContextSaveGState(c);
    // With one sample a pixel, at the same place in every pixel, each pixel belongs to exactly one of two tiles
    // that share an edge. Antialiased edges would leave seams, and painting every touched pixel paints some twice.
    O2ContextSetAntialiasingQuality((O2ContextRef) c, 1);
    O2ContextSetRepeatedImage((O2ContextRef) c, (O2ImageRef) image);
    for (long row = 0; row < (long) rows; row++) {
        // A PDF context makes objects for every tile: each row releases its own.
        // Not @autoreleasepool: the PowerPC slice is built with GCC, which lacks it.
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        for (long column = 0; column < (long) columns; column++) {
            CGRect tile = CGRectMake(rect.origin.x + (first + column) * width,
                                     rect.origin.y + (bottom + row) * height, width, height);
            CGContextDrawImage(c, tile, image);
        }
        [pool release];
    }
    O2ContextSetRepeatedImage((O2ContextRef) c, NULL);
    CGContextRestoreGState(c);
}

void CGContextShowGlyphsAtPositions(CGContextRef c,
                                    const CGGlyph *glyphs, const CGPoint *positions,
                                    size_t count)
{
    if (c == NULL || glyphs == NULL || positions == NULL)
        return;
    // A context delegate gets the run as it is, with the text matrix.
    if (_CGContextDelegateShowGlyphsAtPositions(c, glyphs, positions, count))
        return;
    // Each position is in text space: the text matrix is applied to it to
    // find where the glyph origin lands (a shear or translation in the text
    // matrix moves the glyph). The text matrix and text position are left as
    // they were.
    CGAffineTransform matrix = CGContextGetTextMatrix(c);
    CGPoint saved = CGContextGetTextPosition(c);
    if (![(O2Context *) c showsGlyphsAtAdvances]) {
        for (size_t i = 0; i < count; i++) {
            CGPoint origin = CGPointApplyAffineTransform(positions[i], matrix);
            CGContextShowGlyphsAtPoint(c, origin.x, origin.y, glyphs + i, 1);
        }
        CGContextSetTextMatrix(c, matrix);
        CGContextSetTextPosition(c, saved.x, saved.y);
        return;
    }
    // The glyphs are drawn as one run, each advancing to the next one's position: showing a run has a cost of its
    // own (the paint, the preferences that shape the glyphs) that is large next to the drawing of one glyph.
    enum { kChunk = 128 };
    CGSize advances[kChunk];
    for (size_t first = 0; first < count; first += kChunk) {
        size_t length = count - first < kChunk ? count - first : kChunk;
        for (size_t i = 0; i < length; i++) {
            size_t next = first + i + 1 < count ? first + i + 1 : first + i;
            advances[i] = CGSizeMake(positions[next].x - positions[first + i].x,
                                     positions[next].y - positions[first + i].y);
        }
        CGPoint origin = CGPointApplyAffineTransform(positions[first], matrix);
        CGContextSetTextPosition(c, origin.x, origin.y);
        CGContextShowGlyphsWithAdvances(c, glyphs + first, advances, length);
    }
    CGContextSetTextMatrix(c, matrix);
    CGContextSetTextPosition(c, saved.x, saved.y);
}

CGAffineTransform CGContextGetBaseCTM(CGContextRef context) {
    return CGAffineTransformFromO2(O2ContextGetBaseCTM((O2ContextRef)context));
}

void CGContextSetBaseCTM(CGContextRef context, CGAffineTransform transform) {
    O2ContextSetBaseCTM((O2ContextRef)context, O2AffineTransformFromCG(transform));
}

CGColorRef CGContextGetFillColorAsColor(CGContextRef context) {
    if (context == NULL)
        return NULL;
    return (CGColorRef)O2ContextFillColor((O2ContextRef)context);
}

CGColorRef CGContextGetStrokeColorAsColor(CGContextRef context) {
    if (context == NULL)
        return NULL;
    return (CGColorRef)O2ContextStrokeColor((O2ContextRef)context);
}

bool CGContextGetShouldAntialias(CGContextRef context) {
    return O2ContextGetShouldAntialias((O2ContextRef)context);
}

void CGContextSetShouldAntialiasFonts(CGContextRef context, bool shouldAntialiasFonts) {
    O2ContextSetShouldAntialiasFonts((O2ContextRef)context, shouldAntialiasFonts);
}

// SPI. The styles are not implemented: whether text is antialiased stays what
// CGContextSetShouldAntialiasFonts set, whatever the style (0 is the default style, not "off").
void CGContextSetFontAntialiasingStyle(CGContextRef context, int style) {
    (void) context;
    (void) style;
}

bool CGContextGetShouldAntialiasFonts(CGContextRef context) {
    return O2ContextGetShouldAntialiasFonts((O2ContextRef)context);
}

// A bitmap context's destination is its bitmap; the others (PDF, delegate
// contexts) have no colour space of their own and report the device RGB space.
CGColorSpaceRef CGContextCopyDeviceColorSpace(CGContextRef context) {
    if (context == NULL)
        return NULL;
    CGContextType type = CGContextGetType(context);
    if (type == kCGContextTypeBitmap || type == kCGContextTypeIOSurface) {
        CGColorSpaceRef space = CGBitmapContextGetColorSpace(context);
        if (space != NULL)
            return CGColorSpaceRetain(space);
    }
    return CGColorSpaceCreateDeviceRGB();
}

void CGContextDrawPathDirect(CGContextRef context, CGPathDrawingMode mode,
                             CGPathRef path, const CGRect *boundingBox)
{
    (void) boundingBox;
    O2ContextDrawPathDirect((O2ContextRef)context, (O2PathDrawingMode)mode, (O2PathRef)path);
}

void CGContextDrawConicGradient(CGContextRef context, CGGradientRef gradient,
                                CGPoint center, CGFloat angle)
{
    if (context == NULL || gradient == NULL)
        return;

    CGFunctionRef function = CGGradientCreateFunction(gradient);
    if (function == NULL)
        return;
    CGShadingRef shading = CGShadingCreateConic(gradient->colorSpace, center, angle, function);
    CGFunctionRelease(function);
    if (shading == NULL)
        return;

    /* The function keeps the gradient pointer unretained; the shading is
     * released before returning. */
    CGContextDrawShading(context, shading);
    CGShadingRelease(shading);
}

#if defined(__LP64__) && __has_attribute(swiftcall)
// The Swift overlay's CGContext.draw(_:in:by:options:), which is closed: its symbol and calling convention, with the
// method as the CGToneMapping number (0 is the default, 5 is none). PQ and HLG cannot be decoded here, and no tones are
// mapped, so such images are refused, and extended-range ones where a method asks for more than the clipping they get.
COREGRAPHICS_EXPORT __attribute__((swiftcall)) bool CGContextSwiftDrawToneMapped(
        CGImageRef image, CGRect rect, uint32_t method, CFDictionaryRef options,
        __attribute__((swift_context)) CGContextRef context)
        __asm__("_$sSo12CGContextRefa12CoreGraphicsE4draw_2in2by7optionsSbSo07CGImageB0a_So6CGRectVSo13CGToneMappingVSo012CFDictionaryB0aSgtF");

__attribute__((swiftcall)) bool CGContextSwiftDrawToneMapped(CGImageRef image, CGRect rect, uint32_t method,
        CFDictionaryRef options, __attribute__((swift_context)) CGContextRef context) {
    CGColorSpaceRef space = CGImageGetColorSpace(image);
    bool maps = method != 0 && method != 5 && CGImageGetContentHeadroom(image) != 1;
    if (space != NULL && (CGColorSpaceUsesITUR_2100TF(space) || (maps && CGColorSpaceUsesExtendedRange(space)))) {
        fprintf(stderr, "CoreGraphics: an HDR image that needs tone mapping or PQ or HLG decoding is not drawn\n");
        return false;
    }
    CGContextDrawImage(context, rect, image);
    return true;
}
#endif
