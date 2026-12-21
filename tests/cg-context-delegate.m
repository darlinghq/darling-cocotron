// Copyright (C) 2026 Lubos Dolezel
//
// Guest test for CGContextDelegate, CGGState, CGRenderingState, and CGContext
// SPIs/getters declared in CGContextDelegatePrivate.h and CoreGraphicsPrivate.h.

#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <objc/runtime.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

static int nearVal(double a, double b) { return fabs(a - b) < 1e-4; }

typedef struct {
    int paths, altPaths, images, glyphs, layersBegun, layersEnded;
    int seenCompositeOp;
    CGFloat seenLineWidth;
} TestState;

static CGError onDrawPath(CGContextDelegateRef d, CGRenderingStateRef r, CGGStateRef g,
                          CGPathDrawingMode m, CGPathRef p) {
    (void) r; (void) m; (void) p;
    TestState *st = (TestState *) CGContextDelegateGetInfo(d);
    if (st) {
        st->paths++;
        st->seenCompositeOp = CGGStateGetCompositeOperation(g);
        st->seenLineWidth = CGGStateGetLineWidth(g);
    }
    return kCGErrorSuccess;
}

static CGError onDrawPathAlt(CGContextDelegateRef d, CGRenderingStateRef r, CGGStateRef g,
                             CGPathDrawingMode m, CGPathRef p) {
    (void) r; (void) g; (void) m; (void) p;
    TestState *st = (TestState *) CGContextDelegateGetInfo(d);
    if (st) st->altPaths++;
    return kCGErrorSuccess;
}

static CGError onDrawImage(CGContextDelegateRef d, CGRenderingStateRef r, CGGStateRef g,
                           CGRect rect, CGImageRef img) {
    (void) r; (void) g; (void) rect; (void) img;
    TestState *st = (TestState *) CGContextDelegateGetInfo(d);
    if (st) st->images++;
    return kCGErrorSuccess;
}

static CGError onDrawGlyphs(CGContextDelegateRef d, CGRenderingStateRef r, CGGStateRef g,
                            const CGAffineTransform *tm, const CGGlyph glyphs[],
                            const CGPoint pos[], size_t count) {
    (void) r; (void) g; (void) tm; (void) glyphs; (void) pos;
    TestState *st = (TestState *) CGContextDelegateGetInfo(d);
    if (st) st->glyphs += (int) count;
    return kCGErrorSuccess;
}

static CGContextDelegateRef onBeginLayer(CGContextDelegateRef d, CGRenderingStateRef r,
                                         CGGStateRef g, CGRect rect, CFDictionaryRef info,
                                         CGContextDelegateRef ld) {
    (void) r; (void) g; (void) rect; (void) info;
    TestState *st = (TestState *) CGContextDelegateGetInfo(d);
    if (st) st->layersBegun++;
    return ld;
}

static CGContextDelegateRef onEndLayer(CGContextDelegateRef d, CGRenderingStateRef r, CGGStateRef g) {
    (void) r; (void) g;
    TestState *st = (TestState *) CGContextDelegateGetInfo(d);
    if (st) st->layersEnded++;
    return d;
}

static void testLifecycleAndCallbacks(void) {
    TestState st;
    memset(&st, 0, sizeof(st));

    CGContextDelegateRef nullInfoDel = CGContextDelegateCreate(NULL);
    CHECK(nullInfoDel != NULL && CGContextDelegateGetInfo(nullInfoDel) == NULL, "delegate with NULL info");
    CGContextDelegateRelease(nullInfoDel);

    CGContextDelegateRef delegate = CGContextDelegateCreate(&st);
    CHECK(delegate != NULL, "create delegate");
    CHECK(CFGetTypeID(delegate) == CGContextDelegateGetTypeID(), "delegate CFTypeID matches");
    CHECK(CFGetRetainCount(delegate) == 1, "initial retain count is 1");
    CHECK(CGContextDelegateGetInfo(delegate) == &st, "get info returns user pointer");

    CHECK(CGContextDelegateRetain(delegate) == delegate, "retain returns delegate");
    CHECK(CFGetRetainCount(delegate) == 2, "retain increments retain count");
    CGContextDelegateRelease(delegate);
    CHECK(CFGetRetainCount(delegate) == 1, "release decrements retain count");

    CGContextDelegateSetCallback(NULL, deDrawPath, (CGContextDelegateCallback) onDrawPath);
    CGContextDelegateSetCallback(delegate, (CGContextDelegateCallbackName) -1, (CGContextDelegateCallback) onDrawPath);
    CGContextDelegateSetCallback(delegate, (CGContextDelegateCallbackName) 64, (CGContextDelegateCallback) onDrawPath);
    CGContextDelegateSetCallback(delegate, deDrawPath, (CGContextDelegateCallback) onDrawPath);
    CGContextDelegateSetCallback(delegate, deDrawImage, (CGContextDelegateCallback) onDrawImage);
    CGContextDelegateSetCallback(delegate, deDrawGlyphs, (CGContextDelegateCallback) onDrawGlyphs);
    CGContextDelegateSetCallback(delegate, deBeginLayer, (CGContextDelegateCallback) onBeginLayer);
    CGContextDelegateSetCallback(delegate, deEndLayer, (CGContextDelegateCallback) onEndLayer);

    CGContextRef ctx = CGContextCreateWithDelegate(delegate, kCGContextTypeDisplayList, NULL, NULL);
    CHECK(ctx != NULL, "create context with delegate");
    CHECK(CGContextGetType(ctx) == kCGContextTypeDisplayList, "context type is DisplayList");
    CHECK(CFGetRetainCount(delegate) == 2, "context retains delegate");
    CHECK(CGContextRetain(ctx) == ctx, "CGContextRetain returns context");
    CGContextRelease(ctx);

    // Release caller reference early; context retention must keep delegate valid.
    CGContextDelegateRelease(delegate);
    CHECK(CFGetRetainCount(delegate) == 1, "context still holds sole retain on delegate");
    CHECK(CGContextGetDelegate(ctx) == delegate, "CGContextGetDelegate returns retained delegate");
    CHECK(CGContextGetDelegateInfo(ctx) == &st, "CGContextGetDelegateInfo returns info");

    CGContextSetBlendMode(ctx, kCGBlendModeMultiply);
    CGContextSetLineWidth(ctx, 4.5);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 10));
    CHECK(st.paths == 1 && st.seenCompositeOp == 13 && nearVal(st.seenLineWidth, 4.5),
          "deDrawPath callback invoked with expected composite op and line width");

    CGContextDelegateSetCallback(delegate, deDrawPath, (CGContextDelegateCallback) onDrawPathAlt);
    CGContextFillRect(ctx, CGRectMake(0, 0, 5, 5));
    CHECK(st.altPaths == 1 && st.paths == 1, "replaced callback is invoked");
    CGContextDelegateSetCallback(delegate, deDrawPath, NULL);
    CGContextFillRect(ctx, CGRectMake(0, 0, 5, 5));
    CHECK(st.altPaths == 1 && st.paths == 1, "cleared callback is not invoked");

    CGGlyph glyph = 3;
    CGPoint pos = CGPointZero;
    CGContextShowGlyphsAtPositions(ctx, &glyph, &pos, 1);
    CHECK(st.glyphs == 1, "deDrawGlyphs callback invoked");

    CGContextBeginTransparencyLayer(ctx, NULL);
    CGContextEndTransparencyLayer(ctx);
    CHECK(st.layersBegun == 1 && st.layersEnded == 1, "layer callbacks invoked");

    // Re-retain before releasing context so we can verify context releases its retain.
    CGContextDelegateRetain(delegate);
    CGContextRelease(ctx);
    CHECK(CFGetRetainCount(delegate) == 1, "releasing context releases its delegate retain");
    CGContextDelegateRelease(delegate);

    // Non-delegate contexts (bitmap and PDF) must return NULL for delegate getters.
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef bmp = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGImageRef img = CGBitmapContextCreateImage(bmp);
    CHECK(CGContextGetDelegate(bmp) == NULL && CGContextGetDelegateInfo(bmp) == NULL, "bitmap context has no delegate");

    CFMutableDataRef pdfData = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(pdfData);
    CGRect box = CGRectMake(0, 0, 20, 20);
    CGContextRef pdf = CGPDFContextCreate(consumer, &box, NULL);
    CHECK(CGContextGetDelegate(pdf) == NULL && CGContextGetDelegateInfo(pdf) == NULL, "PDF context has no delegate");
    CGContextRelease(pdf);
    CGDataConsumerRelease(consumer);
    CFRelease(pdfData);

    CGContextDelegateRef imgDel = CGContextDelegateCreate(&st);
    CGContextDelegateSetCallback(imgDel, deDrawImage, (CGContextDelegateCallback) onDrawImage);
    CGContextRef imgCtx = CGContextCreateWithDelegate(imgDel, kCGContextTypeUnknown, NULL, NULL);
    CGContextDrawImage(imgCtx, CGRectMake(0, 0, 4, 4), img);
    CHECK(st.images == 1, "deDrawImage callback invoked");
    CGContextRelease(imgCtx);
    CGContextDelegateRelease(imgDel);
    CGImageRelease(img);
    CGContextRelease(bmp);
    CGColorSpaceRelease(rgb);
}

static void testGStateAndContextGetters(void) {
    CGContextDelegateRef delegate = CGContextDelegateCreate(NULL);
    CGGStateRef initial = CGGStateCreate();
    CHECK(initial != NULL, "CGGStateCreate returns non-NULL");
    CHECK(CGGStateGetShouldAntialias(initial) && CGGStateGetShouldAntialiasFonts(initial) && CGGStateGetShouldSmoothFonts(initial),
          "fresh gstate antialias/smooth defaults");
    CHECK(nearVal(CGGStateGetLineWidth(initial), 1.0) && CGGStateGetCompositeOperation(initial) == 2,
          "fresh gstate lineWidth/compositeOp defaults");
    CHECK(CGGStateRetain(initial) == initial, "CGGStateRetain returns state");
    CHECK([(id) initial retainCount] == 2, "CGGStateRetain increments retain count");
    CGGStateRelease(initial);
    CHECK([(id) initial retainCount] == 1, "CGGStateRelease decrements retain count");

    // Seed initial gstate via a temporary context, then pass it to CGContextCreateWithDelegate.
    CGContextRef seedCtx = CGContextCreateWithDelegate(delegate, kCGContextTypeUnknown, NULL, initial);
    CGContextSetLineWidth(seedCtx, 7.0);
    CGGStateRef seeded = CGContextCopyTopGState(seedCtx);
    CGContextRelease(seedCtx);
    CGGStateRelease(initial);

    CGContextRef ctx = CGContextCreateWithDelegate(delegate, kCGContextTypeUnknown, NULL, seeded);
    CHECK(nearVal(CGContextGetLineWidth(ctx), 7.0), "context copies non-default initial gstate");
    CGGStateRelease(seeded);

    // Check fresh dash state before setting dash.
    CGGStateRef gs = CGContextGetGState(ctx);
    CHECK(gs != NULL, "CGContextGetGState returns current gstate");
    CGFloat phase = 9.0;
    const CGFloat *outLengths = (const CGFloat *) 0x1;
    size_t count = 9;
    CHECK(CGGStateGetLineDash(gs, &phase, &outLengths, &count) == NULL && phase == 0.0 && outLengths == NULL && count == 0,
          "fresh gstate has no line dash");

    CGContextSetBlendMode(ctx, kCGBlendModeScreen);
    CGContextSetTextDrawingMode(ctx, kCGTextStroke);
    CGContextSetShouldAntialias(ctx, false);
    CGContextSetShouldAntialiasFonts(ctx, false);
    CGContextSetShouldSmoothFonts(ctx, false);
    CGContextSetFontSmoothingStyle(ctx, 0x12);
    CGContextSetLineWidth(ctx, 3.25);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinBevel);
    CGContextSetMiterLimit(ctx, 14.0);
    CGContextSetFlatness(ctx, 0.75);
    CGContextSetFontSize(ctx, 19.0);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationLow);
    CGContextSetRenderingIntent(ctx, kCGRenderingIntentPerceptual);
    CGContextSetCharacterSpacing(ctx, 2.5);
    CGContextSetPatternPhase(ctx, CGSizeMake(6.0, 8.0));
    CGFloat dashes[2] = {4.0, 2.0};
    CGContextSetLineDash(ctx, 1.5, dashes, 2);

    CGStyleRef style = CGStyleCreateShadow2(CGSizeMake(2, 3), 5, NULL);
    CGContextSetStyle(ctx, style);

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextSetFillColorSpace(ctx, rgb);
    CGFloat fillC[4] = {1, 0, 0, 1};
    CGContextSetFillColor(ctx, fillC);
    CGContextSetStrokeColorSpace(ctx, rgb);
    CGContextSetStrokeColor(ctx, fillC);

    CHECK(CGGStateGetCompositeOperation(gs) == 14 && CGContextGetCompositeOperation(ctx) == 14, "composite operation");
    CHECK(CGContextGetBlendMode(ctx) == kCGBlendModeScreen, "context blend mode");
    CHECK(CGGStateGetTextDrawingMode(gs) == kCGTextStroke && CGContextGetTextDrawingMode(ctx) == kCGTextStroke, "text drawing mode");
    CHECK(!CGGStateGetShouldAntialias(gs) && !CGGStateGetShouldAntialiasFonts(gs) && !CGGStateGetShouldSmoothFonts(gs), "antialias/smooth flags");
    CHECK(CGGStateGetShouldSubpixelPositionFonts(gs) && CGGStateGetShouldSubpixelQuantizeFonts(gs) && !CGGStateGetShouldDrawBitmapRuns(gs), "subpixel flags and no bitmap runs by default");
    CHECK(CGGStateGetFontRenderingStyle(gs) == 0 && CGGStateGetFontSmoothingStyle(gs) == 0x12 && CGGStateGetFontAntialiasingStyle(gs) == 0, "font styles");
    CHECK(CGGStateGetFontSmoothingBackgroundColor(gs) == NULL && CGGStateGetFontSmoothingContrast(gs) == 0.0, "font smoothing bg/contrast");
    CHECK(CGSizeEqualToSize(CGGStateGetFontDilation(gs), CGSizeZero) && CGGStateGetFontSubpixelQuantizationLevel(gs) == 0 && CGGStateGetFontSubpixelQuantizationStyle(gs) == 0, "font dilation/quant");
    CHECK(nearVal(CGGStateGetLineWidth(gs), 3.25) && nearVal(CGGStateGetAdjustedLineWidth(gs), 3.25) && nearVal(CGContextGetLineWidth(ctx), 3.25), "line width");
    CHECK(CGGStateGetLineCap(gs) == kCGLineCapRound && CGContextGetLineCap(ctx) == kCGLineCapRound, "line cap");
    CHECK(CGGStateGetLineJoin(gs) == kCGLineJoinBevel && CGContextGetLineJoin(ctx) == kCGLineJoinBevel, "line join");
    CHECK(nearVal(CGGStateGetMiterLimit(gs), 14.0) && nearVal(CGContextGetMiterLimit(ctx), 14.0), "miter limit");
    CHECK(nearVal(CGGStateGetFlatness(gs), 0.75) && nearVal(CGContextGetFlatness(ctx), 0.75), "flatness");
    CHECK(nearVal(CGContextGetFontSize(ctx), 19.0) && CGContextGetStyle(ctx) == style, "font size and style");
    CHECK(CGGStateGetInterpolationQuality(gs) == kCGInterpolationLow, "interpolation quality");
    CHECK(CGGStateGetRenderingIntent(gs) == kCGRenderingIntentPerceptual && CGGStateGetImageRenderingIntent(gs) == kCGRenderingIntentPerceptual && CGContextGetRenderingIntent(ctx) == kCGRenderingIntentPerceptual, "rendering intent");
    CHECK(nearVal(CGGStateGetCharacterSpacing(gs), 2.5) && nearVal(CGContextGetCharacterSpacing(ctx), 2.5), "character spacing");
    CHECK(nearVal(CGGStateGetPatternPhase(gs).width, 6.0) && nearVal(CGGStateGetPatternPhase(gs).height, 8.0), "gstate pattern phase");
    CHECK(nearVal(CGContextGetPatternPhase(ctx).width, 6.0) && nearVal(CGContextGetPatternPhase(ctx).height, 8.0), "context pattern phase");
    CHECK(CGColorSpaceGetModel(CGContextGetFillColorSpace(ctx)) == kCGColorSpaceModelRGB, "fill color space");
    CHECK(CGColorSpaceGetModel(CGContextGetStrokeColorSpace(ctx)) == kCGColorSpaceModelRGB, "stroke color space (non-default)");
    CHECK(CGContextGetRenderingState(ctx) == NULL && !CGGStateGetAlphaIsShape(gs) && CGGStateGetSoftMask(gs) == NULL && CGGStateGetClipStack(gs) == NULL, "gstate misc defaults");
    CHECK(!CGGStateGetStrokeAdjust(gs) && nearVal(CGGStateGetEDRTargetHeadroom(gs), 1.0f) && CGGStateGetContentToneMappingInfo(gs) == NULL && CGGStateCopyContentToneMappingInfo(gs) == NULL, "gstate hdr/tone");
    CHECK(CGGStateGetTextKnockout(gs) && CGGStateGetTextGreekingThreshold(gs) == 0.0, "text knockout on by default, no greeking");
    CGContextSetSoftMask(ctx, (void *) 0x1);
    CHECK(!CGContextGetAlphaIsShape(ctx) && CGContextGetSoftMask(ctx) == NULL && nearVal(CGContextGetEDRTargetHeadroom(ctx), 1.0f) && CGContextGetContentToneMappingInfo(ctx) == NULL, "context misc getters");

    // Clip bounding box: unclipped -> infinite, clipped -> rect, disjoint -> null.
    CHECK(CGRectEqualToRect(CGGStateGetClipBoundingBox(gs), CGRectInfinite), "unclipped gstate bbox is infinite");
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, CGRectMake(2, 3, 10, 20));
    CHECK(CGRectEqualToRect(CGGStateGetClipBoundingBox(CGContextGetGState(ctx)), CGRectMake(2, 3, 10, 20)), "clipped gstate bbox");
    CGContextClipToRect(ctx, CGRectMake(50, 50, 5, 5));
    CHECK(CGRectIsNull(CGGStateGetClipBoundingBox(CGContextGetGState(ctx))), "disjoint clip bbox is null");
    CGContextRestoreGState(ctx);

    void *dashPtr = CGGStateGetLineDash(gs, &phase, &outLengths, &count);
    CHECK(dashPtr != NULL && outLengths != NULL && count == 2 && nearVal(phase, 1.5) && nearVal(outLengths[0], 4.0) && nearVal(outLengths[1], 2.0), "gstate line dash");
    CHECK(CGGStateGetLineDash(gs, NULL, NULL, NULL) != NULL, "line dash tolerates NULL out pointers");

    // Deep-copy / retain independence for lineWidth, dash, and style.
    CGGStateRef topCopy = CGContextCopyTopGState(ctx);
    CGGStateRef gstateCopy = CGGStateCreateCopy(gs);
    CHECK(topCopy != NULL && topCopy != gs && gstateCopy != NULL && gstateCopy != gs, "copies produce distinct gstates");
    CGContextSetLineWidth(ctx, 9.0);
    CGContextSetLineDash(ctx, 0.0, dashes, 0);
    CGContextSetStyle(ctx, NULL);
    CHECK(CGContextGetStyle(ctx) == NULL, "clearing style clears CGContextGetStyle");
    CHECK(CGGStateGetLineDash(gs, &phase, &outLengths, &count) == NULL && phase == 0.0 && outLengths == NULL && count == 0,
          "clearing dash with count 0 resets dash");
    CHECK(nearVal(CGGStateGetLineWidth(topCopy), 3.25) && nearVal(CGGStateGetLineWidth(gstateCopy), 3.25), "copied lineWidth independent");
    size_t copyCount = 0;
    CHECK(CGGStateGetLineDash(topCopy, NULL, NULL, &copyCount) != NULL && copyCount == 2, "copied dash independent");
    CHECK(CGGStateGetStyle(topCopy) == style && CGGStateGetStyle(gstateCopy) == style, "copied style independent");
    CGStyleRelease(style);
    CGGStateRelease(gstateCopy);
    CGGStateRelease(topCopy);

    // Retain borrowed gs across context release.
    CGGStateRetain(gs);
    CGColorSpaceRelease(rgb);
    CGContextRelease(ctx);
    CHECK(nearVal(CGGStateGetLineWidth(gs), 9.0), "retained gstate survives context release");
    CGGStateRelease(gs);
    CGContextDelegateRelease(delegate);
}

static void testNullSafetyAndRenderingState(void) {
    CHECK(CGContextDelegateGetInfo(NULL) == NULL && CGContextDelegateRetain(NULL) == NULL, "NULL delegate");
    CGContextDelegateRelease(NULL);
    CHECK(CGContextCreateWithDelegate(NULL, kCGContextTypeUnknown, NULL, NULL) == NULL, "NULL delegate context creation");
    CHECK(CGContextGetDelegate(NULL) == NULL && CGContextGetDelegateInfo(NULL) == NULL, "NULL context delegate getters");
    CHECK(CGContextGetGState(NULL) == NULL && CGContextCopyTopGState(NULL) == NULL && CGContextGetRenderingState(NULL) == NULL, "NULL context state getters");

    CHECK(CGGStateRetain(NULL) == NULL && CGGStateCreateCopy(NULL) == NULL, "NULL gstate retain/copy");
    CGGStateRelease(NULL);
    CHECK(CGGStateGetCompositeOperation(NULL) == 2 && CGGStateGetTextDrawingMode(NULL) == kCGTextFill, "NULL gstate composite/text");
    CHECK(!CGGStateGetShouldAntialias(NULL) && !CGGStateGetShouldAntialiasFonts(NULL) && !CGGStateGetShouldSmoothFonts(NULL), "NULL gstate bools");
    CHECK(!CGGStateGetShouldSubpixelPositionFonts(NULL) && !CGGStateGetShouldSubpixelQuantizeFonts(NULL) && !CGGStateGetShouldDrawBitmapRuns(NULL), "NULL gstate font flags");
    CHECK(CGGStateGetFontRenderingStyle(NULL) == 0 && CGGStateGetFontSmoothingStyle(NULL) == 0 && CGGStateGetFontAntialiasingStyle(NULL) == 0, "NULL gstate font styles");
    CHECK(CGGStateGetFontSmoothingBackgroundColor(NULL) == NULL && CGGStateGetFontSmoothingContrast(NULL) == 0.0, "NULL gstate font smoothing bg/contrast");
    CHECK(CGSizeEqualToSize(CGGStateGetFontDilation(NULL), CGSizeZero) && CGGStateGetFontSubpixelQuantizationLevel(NULL) == 0 && CGGStateGetFontSubpixelQuantizationStyle(NULL) == 0, "NULL gstate dilation/quant");
    CHECK(CGGStateGetLineWidth(NULL) == 0.0 && CGGStateGetAdjustedLineWidth(NULL) == 0.0 && CGGStateGetMiterLimit(NULL) == 0.0 && CGGStateGetFlatness(NULL) == 0.0, "NULL gstate floats");
    CHECK(CGGStateGetLineCap(NULL) == kCGLineCapButt && CGGStateGetLineJoin(NULL) == kCGLineJoinMiter, "NULL gstate line cap/join");
    CHECK(CGGStateGetInterpolationQuality(NULL) == kCGInterpolationDefault && CGGStateGetRenderingIntent(NULL) == kCGRenderingIntentDefault && CGGStateGetImageRenderingIntent(NULL) == kCGRenderingIntentDefault, "NULL gstate enums");
    CHECK(CGGStateGetCharacterSpacing(NULL) == 0.0 && CGSizeEqualToSize(CGGStateGetPatternPhase(NULL), CGSizeZero), "NULL gstate spacing/phase");
    CHECK(!CGGStateGetAlphaIsShape(NULL) && CGGStateGetSoftMask(NULL) == NULL && CGGStateGetClipStack(NULL) == NULL, "NULL gstate mask/clip");
    CHECK(CGRectIsNull(CGGStateGetClipBoundingBox(NULL)) && !CGGStateGetStrokeAdjust(NULL) && CGGStateGetEDRTargetHeadroom(NULL) == 0.0f, "NULL gstate clip/edr");
    CHECK(CGGStateGetContentToneMappingInfo(NULL) == NULL && CGGStateCopyContentToneMappingInfo(NULL) == NULL && !CGGStateGetTextKnockout(NULL) && CGGStateGetTextGreekingThreshold(NULL) == 0.0, "NULL gstate tone/text");

    CGFloat phase = 99;
    const CGFloat *lengths = (const CGFloat *) 0x1;
    size_t count = 99;
    CHECK(CGGStateGetLineDash(NULL, &phase, &lengths, &count) == NULL && phase == 0 && lengths == NULL && count == 0, "NULL gstate dash");

    CGRenderingStateRef rstates[2] = {NULL, (CGRenderingStateRef) 0x1};
    for (size_t i = 0; i < 2; i++) {
        CGRenderingStateRef rs = rstates[i];
        CHECK(CGAffineTransformIsIdentity(CGRenderingStateGetBaseCTM(rs)), "rendering state base CTM");
        CHECK(CGRenderingStateGetAllowsAntialiasing(rs) && CGRenderingStateGetAllowsFontAntialiasing(rs) && CGRenderingStateGetAllowsFontSmoothing(rs), "rendering state antialiasing");
        CHECK(CGRenderingStateGetAllowsFontSubpixelPositioning(rs) && CGRenderingStateGetAllowsFontSubpixelQuantization(rs), "rendering state subpixel");
        CHECK(CGRenderingStateGetFontRenderingStyle(rs) == 0 && CGRenderingStateGetAllowedFontRenderingStyle(rs) == 0, "rendering state font style");
        CHECK(CGRenderingStateGetMaxInterpolationQuality(rs) == kCGInterpolationHigh && CGRenderingStateGetMinInterpolationQuality(rs) == kCGInterpolationNone, "rendering state interp");
        CHECK(CGSizeEqualToSize(CGRenderingStateGetRenderingResolution(rs), CGSizeMake(72.0, 72.0)), "rendering state resolution");
        CHECK(CGRenderingStateGetAllowsDithering(rs) && !CGRenderingStateGetAllowsAcceleration(rs) && CGRenderingStateGetVectorCapabilities(rs) == 0, "rendering state misc");
    }

    CGContextSetSoftMask(NULL, NULL);
    CHECK(CGContextGetBlendMode(NULL) == kCGBlendModeNormal && CGContextGetTextDrawingMode(NULL) == kCGTextFill, "NULL context blend/text");
    CHECK(CGContextGetLineWidth(NULL) == 0.0 && CGContextGetLineCap(NULL) == kCGLineCapButt && CGContextGetLineJoin(NULL) == kCGLineJoinMiter, "NULL context line");
    CHECK(CGContextGetMiterLimit(NULL) == 0.0 && CGContextGetFlatness(NULL) == 0.0 && CGContextGetFontSize(NULL) == 0.0, "NULL context floats");
    CHECK(CGContextGetStyle(NULL) == NULL && CGContextGetRenderingIntent(NULL) == kCGRenderingIntentDefault, "NULL context style/intent");
    CHECK(CGContextGetCharacterSpacing(NULL) == 0.0 && CGSizeEqualToSize(CGContextGetPatternPhase(NULL), CGSizeZero), "NULL context spacing/phase");
    CHECK(!CGContextGetAlphaIsShape(NULL) && CGContextGetSoftMask(NULL) == NULL && CGContextGetEDRTargetHeadroom(NULL) == 0.0f, "NULL context mask/edr");
    CHECK(CGContextGetContentToneMappingInfo(NULL) == NULL && CGContextGetFillColorSpace(NULL) == NULL && CGContextGetStrokeColorSpace(NULL) == NULL, "NULL context color spaces");
}

static NSUInteger savedStateDepth(CGContextRef ctx) {
    Ivar iv = class_getInstanceVariable(object_getClass((id) ctx), "_stateStack");
    return [(NSArray *) object_getIvar((id) ctx, iv) count];
}

// Painted pixels in one column of a 4x4 bitmap; columns do not depend on the row order.
static int paintedInColumn(CGContextRef ctx, size_t x) {
    const uint8_t *data = CGBitmapContextGetData(ctx);
    int n = 0;
    for (size_t y = 0; y < 4; y++)
        n += data[y * CGBitmapContextGetBytesPerRow(ctx) + x * 4 + 3] != 0;
    return n;
}

static void testResetState(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef fresh = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGContextRef ctx = CGBitmapContextCreate(NULL, 4, 4, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    NSUInteger base = savedStateDepth(ctx);
    CHECK(base == savedStateDepth(fresh), "fresh contexts start at the same depth");

    CGContextSetFillColorSpace(ctx, cmyk);
    CGContextSetLineWidth(ctx, 9.0);
    CGContextSaveGState(ctx);
    CGContextSetLineWidth(ctx, 5.0);
    CGContextSaveGState(ctx);
    CHECK(savedStateDepth(ctx) == base + 2, "two saves deepen the stack");

    CGContextResetState(ctx);
    CHECK(savedStateDepth(ctx) == base, "reset drops saved states");
    CHECK(nearVal(CGContextGetLineWidth(ctx), CGContextGetLineWidth(fresh)), "reset restores default line width");
    CHECK(CGColorSpaceGetModel(CGContextGetFillColorSpace(ctx)) == CGColorSpaceGetModel(CGContextGetFillColorSpace(fresh)),
          "reset restores default fill colour space");
    CHECK(CGAffineTransformEqualToTransform(CGContextGetUserSpaceToDeviceSpaceTransform(ctx),
                                            CGContextGetUserSpaceToDeviceSpaceTransform(fresh)),
          "reset keeps the device space");

    CGContextSaveGState(ctx);
    CGContextRestoreGState(ctx);
    CHECK(savedStateDepth(ctx) == base, "save and restore still balance after reset");
    CGContextResetState(NULL);

    // The bottom state's CTM is live: a scale at depth 0 must not survive a reset.
    CGContextScaleCTM(ctx, 2, 2);
    CGContextResetState(ctx);
    CGAffineTransform ctm = CGContextGetCTM(ctx), freshCtm = CGContextGetCTM(fresh);
    CHECK(CGAffineTransformEqualToTransform(ctm, freshCtm), "reset undoes a scale made at depth 0");
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(1, 1, 1, 1));
    CHECK(paintedInColumn(ctx, 1) == 1 && paintedInColumn(ctx, 2) == 0 && paintedInColumn(ctx, 3) == 0, "a 1x1 fill after reset lands on its own pixel");
    CGContextClearRect(ctx, CGRectMake(0, 0, 4, 4));

    // The rasterizer's clip is dropped too.
    CGContextClipToRect(ctx, CGRectMake(0, 0, 1, 1));
    CGContextResetState(ctx);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 4, 4));
    CHECK(paintedInColumn(ctx, 0) == 4 && paintedInColumn(ctx, 3) == 4, "a full fill after reset ignores the old clip");

    // With a layer open the reset is refused, so ending the layer stays balanced.
    CGContextBeginTransparencyLayer(ctx, NULL);
    NSUInteger inLayer = savedStateDepth(ctx);
    CGContextResetState(ctx);
    CHECK(savedStateDepth(ctx) == inLayer, "reset does nothing while a layer is open");
    CGContextEndTransparencyLayer(ctx);
    CHECK(savedStateDepth(ctx) == base, "ending the layer after a refused reset is balanced");
    CGContextResetState(NULL);

    // A delegate context counts its layers on its own, apart from the base class.
    CGContextDelegateRef delegate = CGContextDelegateCreate(NULL);
    CGContextRef dctx = CGContextCreateWithDelegate(delegate, kCGContextTypeUnknown, NULL, NULL);
    NSUInteger dbase = savedStateDepth(dctx);
    CGContextBeginTransparencyLayer(dctx, NULL);
    NSUInteger dInLayer = savedStateDepth(dctx);
    CGContextResetState(dctx);
    CHECK(dInLayer == dbase + 1 && savedStateDepth(dctx) == dInLayer, "delegate context refuses a reset while a layer is open");
    CGContextEndTransparencyLayer(dctx);
    CHECK(savedStateDepth(dctx) == dbase, "ending a delegate layer after a refused reset is balanced");
    CGContextRelease(dctx);
    CGContextDelegateRelease(delegate);

    CGColorSpaceRelease(cmyk);
    CGContextRelease(ctx);
    CGContextRelease(fresh);
    CGColorSpaceRelease(rgb);
}

// An entry the way RenderBox lays it out: the kind in the low 32 bits of the
// first word, the callback in the second.
typedef struct {
    uint64_t kind;
    CGContextDelegateCallback callback;
} CallbackEntry;

static void testSetCallbacks(void) {
#if !__LP64__
    // The callback table of this SPI is made of two 64-bit words per entry (kind, function pointer); the SPI exists in
    // 64-bit processes only, so the i386 slice has nothing to check here.
    return;
#endif
    TestState st;
    memset(&st, 0, sizeof(st));
    CGContextDelegateRef delegate = CGContextDelegateCreate(&st);
    CGContextRef ctx = CGContextCreateWithDelegate(delegate, kCGContextTypeUnknown, NULL, NULL);

    CallbackEntry valid[2] = {
        {deDrawPath, (CGContextDelegateCallback) onDrawPath},
        {deDrawGlyphs, (CGContextDelegateCallback) onDrawGlyphs},
    };
    CGContextDelegateSetCallbacks(delegate, valid, 2);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 10));
    CGGlyph glyph = 3;
    CGPoint pos = CGPointZero;
    CGContextShowGlyphsAtPositions(ctx, &glyph, &pos, 1);
    CHECK(st.paths == 1 && st.glyphs == 1, "a valid table installs both callbacks");

    // Entry 0 is fine but entry 1 is not: the whole table is refused, so the
    // alternate path callback must not replace onDrawPath.
    CallbackEntry invalid[2] = {
        {deDrawPath, (CGContextDelegateCallback) onDrawPathAlt},
        {200, (CGContextDelegateCallback) onDrawImage},
    };
    CGContextDelegateSetCallbacks(delegate, invalid, 2);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 10));
    CHECK(st.altPaths == 0 && st.paths == 2, "a table with kind 200 installs nothing");

    // Only the low 32 bits of the first word are the kind.
    CallbackEntry highBits[1] = {{(1ULL << 32) | deDrawPath, (CGContextDelegateCallback) onDrawPathAlt}};
    CGContextDelegateSetCallbacks(delegate, highBits, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 10));
    CHECK(st.altPaths == 1, "high bits of the kind word are ignored");
    CGContextDelegateSetCallbacks(delegate, valid, 1);

    // Fewer than 64 kinds exist, so a larger count is not a table.
    CallbackEntry big[65];
    for (int i = 0; i < 65; i++) {
        big[i].kind = deDrawPath;
        big[i].callback = (CGContextDelegateCallback) onDrawPathAlt;
    }
    CGContextDelegateSetCallbacks(delegate, big, 65);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 10));
    CHECK(st.altPaths == 1 && st.paths == 3, "a count above 64 installs nothing");

    CallbackEntry nullCallback[1] = {{deDrawPath, NULL}};
    CGContextDelegateSetCallbacks(delegate, nullCallback, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 10));
    CHECK(st.paths == 4, "a table with a NULL callback installs nothing");

    CGContextDelegateSetCallbacks(NULL, valid, 2);
    CGContextDelegateSetCallbacks(delegate, NULL, 2);
    CGContextDelegateSetCallbacks(delegate, valid, 0);

    CGContextRelease(ctx);
    CGContextDelegateRelease(delegate);
}

static void testPathIsPrimitive(void) {
    CGMutablePathRef rect = CGPathCreateMutable();
    CGPathAddRect(rect, NULL, CGRectMake(0, 0, 10, 10));
    CHECK(!CGPathIsPrimitive(rect), "a rectangle path is not primitive");
    CGPathRelease(rect);
    CGMutablePathRef empty = CGPathCreateMutable();
    CHECK(!CGPathIsPrimitive(empty), "an empty path is not primitive");
    CGPathRelease(empty);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    testLifecycleAndCallbacks();
    testGStateAndContextGetters();
    testNullSafetyAndRenderingState();
    testSetCallbacks();
    testResetState();
    testPathIsPrimitive();
    [pool drain];
    if (failures == 0)
        printf("PASS: cg-context-delegate\n");
    return failures != 0;
}
