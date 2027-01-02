#import <Onyx2D/O2Context_builtin_FT.h>
#import <Onyx2D/O2Font_freetype.h>
#import <Onyx2D/O2GraphicsState.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>

@implementation O2Context (O2BitmapContext)

+ (O2Context *) createWithBytes: (void *) bytes
                          width: (size_t) width
                         height: (size_t) height
               bitsPerComponent: (size_t) bitsPerComponent
                    bytesPerRow: (size_t) bytesPerRow
                     colorSpace: (O2ColorSpaceRef) colorSpace
                     bitmapInfo: (O2BitmapInfo) bitmapInfo
                releaseCallback:
                        (O2BitmapContextReleaseDataCallback) releaseCallback
                    releaseInfo: (void *) releaseInfo
{

    return [[O2Context_builtin_FT alloc] initWithBytes: bytes
                                                 width: width
                                                height: height
                                      bitsPerComponent: bitsPerComponent
                                           bytesPerRow: bytesPerRow
                                            colorSpace: colorSpace
                                            bitmapInfo: bitmapInfo
                                       releaseCallback: releaseCallback
                                           releaseInfo: releaseInfo];
}

@end

@implementation O2Context_builtin_FT

- initWithSurface: (O2Surface *) surface flipped: (BOOL) flipped {
    if ([super initWithSurface: surface flipped: flipped] == nil)
        return nil;

    return self;
}

- (void) dealloc {
    [super dealloc];
}

- (void) establishFontStateInDeviceIfDirty {
    O2GState *gState = O2ContextCurrentGState(self);

    if (gState->_fontIsDirty) {
        O2GStateClearFontIsDirty(gState);
    }
}

static O2argb8u solidColorFromFill(O2ColorRef color, O2Float globalAlpha, BOOL *outOpaque) {
    O2argb32f c = O2argb32fInit(0, 0, 0, globalAlpha);

    if (color != NULL) {
        size_t count = O2ColorGetNumberOfComponents(color);
        const O2Float *components = O2ColorGetComponents(color);

        if (count == 2) {
            c = O2argb32fInit(components[0], components[0], components[0],
                              components[1] * globalAlpha);
        } else if (count == 4) {
            c = O2argb32fInit(components[0], components[1], components[2],
                              components[3] * globalAlpha);
        } else if (count == 5) { // device CMYK and alpha
            O2Float rgba[4];

            if (O2ColorConvertComponentsToDeviceRGB(O2ColorGetColorSpace(color), components, rgba)) {
                c = O2argb32fInit(rgba[0], rgba[1], rgba[2],
                                  rgba[3] * globalAlpha);
            }
        }
    }

    if (outOpaque != NULL)
        *outOpaque = (c.a == 1.0f);

    c = O2argb32fClamp(c);
    c = O2argb32fPremultiply(c);
    return O2argb8uFromO2argb32f(c);
}

static O2BlendSpan_argb8u blendFunctionForMode(O2BlendMode blendMode, BOOL isOpaque) {
    if (isOpaque && blendMode == kO2BlendModeNormal)
        blendMode = kO2BlendModeCopy;

    switch (blendMode) {
    case kO2BlendModeCopy:
        return O2BlendSpanCopy_8888;
    case kO2BlendModeClear:
        return O2BlendSpanClear_8888;
    case kO2BlendModeSourceIn:
        return O2BlendSpanSourceIn_8888;
    case kO2BlendModeSourceAtop:
        return O2BlendSpanSourceAtop_8888;
    case kO2BlendModeXOR:
        return O2BlendSpanXOR_8888;
    case kO2BlendModePlusLighter:
        return O2BlendSpanPlusLighter_8888;
    case kO2BlendModeNormal:
    default:
        return O2BlendSpanNormal_8888;
    }
}

static void applyCoverageToSpan_lRGBA8888_PRE(O2argb8u *dst,
                                              const unsigned char *coverageSpan,
                                              const O2argb8u *src, int length)
{
    for (int i = 0; i < length; i++) {
        unsigned coverage = coverageSpan[i];
        // Branchless: (v * 256) / 256 == v and (v * 0) / 256 == 0 for all uint8_t v.
        unsigned oneMinusCoverage = inverseCoverage(coverage);
        dst[i] = O2argb8uAdd(O2argb8uMultiplyByCoverageNoBypass(src[i], coverage),
                             O2argb8uMultiplyByCoverageNoBypass(dst[i], oneMinusCoverage));
    }
}

/* The AppleFontSmoothing default: 0 turns smoothing off, 1 light, 2 medium and
 * 3 strong. Not set means medium, as on macOS. */
static unsigned O2ContextFontSmoothingLevel(void) {
    unsigned level = 2;
    CFPropertyListRef value = CFPreferencesCopyValue(
            CFSTR("AppleFontSmoothing"), kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost);

    if (value != NULL) {
        int number;
        if (CFGetTypeID(value) == CFNumberGetTypeID() &&
            CFNumberGetValue(value, kCFNumberIntType, &number) && number >= 0) {
            level = number > 3 ? 3 : (unsigned) number;
        }
        CFRelease(value);
    }
    return level;
}

static unsigned cachedFontSmoothingLevel(O2Context_builtin_FT *self) {
    if (self->_fontSmoothingCached == 0) {
        self->_fontSmoothingCached = (uint8_t) (O2ContextFontSmoothingLevel() + 1);
    }
    return (unsigned) (self->_fontSmoothingCached - 1);
}

static void renderFreeTypeBitmap(O2Context_builtin_FT *self, O2Surface *surface,
                                 FT_Bitmap *bitmap, NSInteger x, NSInteger y,
                                 O2argb8u solidColor, O2Paint *patternPaint,
                                 O2BlendSpan_argb8u blendFn)
{
    if (bitmap == NULL || bitmap->buffer == NULL || surface == NULL)
        return;

    // Glyphs are blended with the destination, which needs a span reader.
    if (!surface->_read_argb8u)
        return;
    NSInteger fullWidth = bitmap->width;
    NSInteger fullHeight = bitmap->rows;
    NSInteger pitch = bitmap->pitch;

    if (fullWidth <= 0 || fullHeight <= 0 || pitch == 0)
        return;

    NSInteger minX = MAX(x, self->_vpx);
    NSInteger maxX = MIN(x + fullWidth, self->_vpx + self->_vpwidth);
    NSInteger minY = MAX(y, self->_vpy);
    NSInteger maxY = MIN(y + fullHeight, self->_vpy + self->_vpheight);

    NSInteger renderWidth = maxX - minX;
    NSInteger renderHeight = maxY - minY;

    if (renderWidth <= 0 || renderHeight <= 0 || renderWidth > INT_MAX)
        return;

    enum { STACK_SPAN_WIDTH = 256 };
    O2argb8u stackDst[STACK_SPAN_WIDTH];
    O2argb8u stackSrc[STACK_SPAN_WIDTH];
    O2argb8u *heapDst = NULL;
    O2argb8u *heapSrc = NULL;
    BOOL needSrc = (patternPaint != nil) || (blendFn != O2BlendSpanCopy_8888);
    // A clip that is no single rectangle (a path, or several rectangles) is in the mask; the viewport above only bounds
    // it. Test: tests/coregraphics-text-clip-mask.m
    O2Surface *mask = self->_clipMask;
    unsigned char stackMasked[STACK_SPAN_WIDTH];
    unsigned char *heapMasked = NULL;

    if (renderWidth > STACK_SPAN_WIDTH) {
        if ((size_t) renderWidth > SIZE_MAX / sizeof(O2argb8u))
            return;
        heapDst = malloc((size_t) renderWidth * sizeof(O2argb8u));
        if (heapDst == NULL)
            return;
        if (needSrc) {
            heapSrc = malloc((size_t) renderWidth * sizeof(O2argb8u));
            if (heapSrc == NULL) {
                free(heapDst);
                return;
            }
        }
        if (mask != nil) {
            heapMasked = malloc(renderWidth);
            if (heapMasked == NULL) {
                free(heapDst);
                free(heapSrc);
                return;
            }
        }
    }

    O2argb8u *dstBuffer = (heapDst != NULL) ? heapDst : stackDst;
    O2argb8u *srcBuffer = (heapSrc != NULL) ? heapSrc : stackSrc;

    for (NSInteger row = 0; row < renderHeight; row++) {
        NSInteger curY = minY + row;
        NSInteger rowInBitmap = curY - y;
        NSInteger rowOffset = (pitch >= 0) ? (rowInBitmap * pitch) : ((fullHeight - 1 - rowInBitmap) * (-pitch));
        const unsigned char *coverage = bitmap->buffer + rowOffset + (minX - x);

        if (mask != nil) {
            const unsigned char *clip = (const unsigned char *) O2SurfaceGetPixelBytes(mask) +
                                        curY * O2SurfaceGetBytesPerRow(mask) + minX;
            unsigned char *masked = (heapMasked != NULL) ? heapMasked : stackMasked;

            for (NSInteger i = 0; i < renderWidth; i++)
                masked[i] = (coverage[i] * clip[i] + 127) / 255;
            coverage = masked;
        }

        NSInteger first = 0;
        while (first < renderWidth && coverage[first] == 0)
            first++;
        if (first == renderWidth)
            continue;

        NSInteger last = renderWidth - 1;
        while (last > first && coverage[last] == 0)
            last--;

        NSInteger spanX = minX + first;
        int spanLen = (int) (last - first + 1);
        const unsigned char *cov = coverage + first;

        O2argb8u *direct = surface->_read_argb8u(surface, spanX, curY, dstBuffer, spanLen);
        O2argb8u *dst = (direct != NULL) ? direct : dstBuffer;

        if (patternPaint != nil) {
            int rem = spanLen;
            int px = (int) spanX;
            O2argb8u *dstCur = dst;
            const unsigned char *covCur = cov;
            while (rem > 0) {
                int chunk = O2PaintReadSpan_argb8u_PRE(patternPaint, px, (int) curY, srcBuffer, rem);
                if (chunk < 0) {
                    if (chunk == INT_MIN || chunk <= -rem)
                        break;
                    chunk = -chunk;
                } else {
                    if (chunk == 0)
                        break;
                    if (chunk > rem)
                        chunk = rem;
                    if (blendFn != O2BlendSpanCopy_8888)
                        blendFn(srcBuffer, dstCur, chunk);
                    applyCoverageToSpan_lRGBA8888_PRE(dstCur, covCur, srcBuffer, chunk);
                }
                rem -= chunk;
                px += chunk;
                dstCur += chunk;
                covCur += chunk;
            }
        } else if (blendFn == O2BlendSpanCopy_8888) {
            for (int i = 0; i < spanLen; i++) {
                unsigned c = cov[i];
                dst[i] = O2argb8uAdd(
                        O2argb8uMultiplyByCoverageNoBypass(solidColor, c),
                        O2argb8uMultiplyByCoverageNoBypass(dst[i], inverseCoverage(c)));
            }
        } else {
            for (int i = 0; i < spanLen; i++)
                srcBuffer[i] = solidColor;
            blendFn(srcBuffer, dst, spanLen);
            applyCoverageToSpan_lRGBA8888_PRE(dst, cov, srcBuffer, spanLen);
        }

        if (direct == NULL) {
            O2SurfaceWriteSpan_argb8u_PRE(surface, spanX, curY, dst, spanLen);
        }
    }

    free(heapMasked);
    free(heapSrc);
    free(heapDst);
}

- (BOOL) showsGlyphsAtAdvances {
    return YES;
}

// Draws the colour bitmap of a glyph at the text position; NO when it has none. Observed on macOS 26 (black-box,
// Apple Color Emoji): it is drawn in every text drawing mode, with the alpha and blend mode of the context; of the fill
// colour only a zero alpha matters, which hides it.
- (BOOL) showColorGlyph: (O2Glyph) glyph {
    O2GState *gState = O2ContextCurrentGState(self);
    O2Font_freetype *font = (O2Font_freetype *) gState->_font;
    O2AffineTransform Trm = O2ContextGetTextRenderingMatrix(self);
    O2Float pixelsPerEm = O2GStatePointSize(gState) * sqrt((Trm.b * Trm.b) + (Trm.d * Trm.d));

    if (!(pixelsPerEm > 0 && isfinite(pixelsPerEm)))
        return NO;
    O2FreeTypeColorGlyph *picture = [font copyColorGlyph: glyph pixelsPerEm: pixelsPerEm];
    if (picture == nil)
        return NO;

    if (O2ColorGetAlpha(gState->_fillColor) > 0) {
        O2Float unit = O2GStatePointSize(gState) / O2FontGetUnitsPerEm(font);

        O2ContextSaveGState(self);
        O2ContextConcatCTM(self, _textMatrix);
        O2ContextScaleCTM(self, unit, unit);
        O2ContextSetInterpolationQuality(self, kO2InterpolationLow);
        [self drawImage: picture->image inRect: picture->rect];
        O2ContextRestoreGState(self);
    }
    [picture release];
    return YES;
}

- (void) showGlyphs: (const O2Glyph *) glyphs
           advances: (const O2Size *) advances
              count: (NSUInteger) count
{
    if (count == 0 || glyphs == NULL)
        return;

    if (_surface == NULL)
        return;

    if ([self beginShadowGroup]) {
        [self showGlyphs: glyphs advances: advances count: count];
        [self endTransparencyLayer];
        return;
    }

    if (![(O2Font_freetype *) O2ContextCurrentGState(self)->_font hasColorBitmaps]) {
        [self showMaskGlyphs: glyphs advances: advances count: count];
        return;
    }
    for (NSUInteger i = 0; i < count; i++) {
        O2Size advance;
        if (advances != NULL)
            advance = advances[i];
        else
            O2ContextGetDefaultAdvances(self, glyphs + i, &advance, 1);
        if ([self showColorGlyph: glyphs[i]])
            O2ContextConcatAdvancesToTextMatrix(self, &advance, 1);
        else
            [self showMaskGlyphs: glyphs + i advances: &advance count: 1];
    }
}

// Glyphs in the fill colour, from their coverage. A NULL advances stands for those of the font.
- (void) showMaskGlyphs: (const O2Glyph *) glyphs
               advances: (const O2Size *) advances
                  count: (NSUInteger) count
{
    O2GState *gState = O2ContextCurrentGState(self);
    BOOL invisible = gState->_textDrawingMode == kO2TextInvisible;
    // Build pattern paint before taking surface or font locks so pattern
    // callbacks cannot deadlock; use the clipped viewport since glyph bitmaps
    // are not rasterized until under the font lock.
    O2Paint *patternPaint = nil;
    if (!invisible && gState->_fillColor != NULL) {
        O2Rect painted = O2RectMake(_vpx, _vpy, _vpwidth, _vpheight);
        patternPaint = O2ContextCreatePatternPaint(self, gState->_fillColor, painted);
    }

    enum { STACK_ADVANCES = 64 };
    O2Size stackAdvances[STACK_ADVANCES];
    O2Size *heapAdvances = NULL;
    O2Size *defaultAdvances = NULL;
    if (advances == NULL) {
        if (count <= STACK_ADVANCES) {
            defaultAdvances = stackAdvances;
        } else {
            if (count > SIZE_MAX / sizeof(*heapAdvances)) {
                O2PaintRelease(patternPaint);
                return;
            }
            heapAdvances = malloc(count * sizeof(*heapAdvances));
            if (heapAdvances == NULL) {
                O2PaintRelease(patternPaint);
                return;
            }
            defaultAdvances = heapAdvances;
        }
    }

    O2SurfaceLock(_surface);

    // The glyphs go to the open transparency layer when there is one.
    O2Surface *target = [_layerStack count] > 0 ? O2LayerGetSurface([_layerStack lastObject]) : _surface;

    gState = O2ContextCurrentGState(self);
    invisible = gState->_textDrawingMode == kO2TextInvisible;
    BOOL antialias = gState->_shouldAntialias && _allowsAntialiasing;
    // Resolve cached defaults and paint before taking the shared font lock.
    unsigned smoothing = (!invisible && antialias && gState->_shouldSmoothFonts && _allowsFontSmoothing)
            ? cachedFontSmoothingLevel(self) : 0;
    BOOL isOpaque = NO;
    O2argb8u solidColor = { 0, 0, 0, 0 };
    O2BlendSpan_argb8u blendFn = O2BlendSpanNormal_8888;
    if (!invisible) {
        if (patternPaint != nil) {
            blendFn = blendFunctionForMode(gState->_blendMode, O2PaintIsOpaque(patternPaint));
        } else {
            solidColor = solidColorFromFill(gState->_fillColor, gState->_alpha, &isOpaque);
            blendFn = blendFunctionForMode(gState->_blendMode, isOpaque);
        }
    }

    O2AffineTransform Trm = O2ContextGetTextRenderingMatrix(self);

    NSPoint point = O2PointApplyAffineTransform(NSMakePoint(0, 0), Trm);

    // Only use the scaling part of the current transform to scale the font size
    O2Float scaleX = sqrt((Trm.a * Trm.a) + (Trm.c * Trm.c));
    O2Float scaleY = sqrt((Trm.b * Trm.b) + (Trm.d * Trm.d));
    O2AffineTransform scalingTransform =
            O2AffineTransformMakeScale(scaleX, scaleY);
    O2Size fontSize = O2SizeApplyAffineTransform(
            O2SizeMake(0, O2GStatePointSize(gState)), scalingTransform);

    [self establishFontStateInDeviceIfDirty];

    O2Font_freetype *font = (O2Font_freetype *) gState->_font;
    /* FT_Load_Glyph replaces the shared face glyph slot and bitmap.
     * Hold the same font lock used by metric queries through rasterization. */
    @synchronized(font) {
        FT_Face face = [font face];

        NSUInteger i;

        if (face == NULL) {
            NSLog(@"face is NULL");
            O2SurfaceUnlock(_surface);
            free(heapAdvances);
            O2PaintRelease(patternPaint);
            return;
        }

        if (!(fontSize.height > 0 && isfinite(fontSize.height))) {
            O2SurfaceUnlock(_surface);
            free(heapAdvances);
            O2PaintRelease(patternPaint);
            return;
        }

        if (advances == NULL)
            O2ContextGetDefaultAdvances(self, glyphs, defaultAdvances, count);

        const O2Size *useAdvances = (advances != NULL) ? advances : defaultAdvances;

        // Text settings of the context and graphics state.
        BOOL subpixel = _allowsFontSubpixelPositioning && _shouldSubpixelPositionFonts;
        BOOL quantize = _allowsFontSubpixelQuantization && _shouldSubpixelQuantizeFonts;
        NSUInteger steps = O2FreeTypeSubpixelSteps(quantize);

        // The linear part of the text rendering matrix, other than the scaling that is
        // already folded into the size (rotation, shear, and a reflection when the text
        // matrix and the current transform flip the glyphs), is applied to the glyph
        // outlines. Device y points down while FreeType's y points up, so the outline
        // space is (x, -y) of the device: an upright glyph (negative d) maps to the
        // identity and a vertically mirrored one (positive d) to a vertical flip.
        O2FreeTypeGlyphMatrix glyphMatrix = { 0x10000, 0, 0, 0x10000 };
        const O2FreeTypeGlyphMatrix *matrix = NULL;
        O2Float scale = scaleY;
        if (scale > 0 && (fabs(Trm.b) > 1e-6 || fabs(Trm.c) > 1e-6 || Trm.d > 0 || Trm.a < 0)) {
            glyphMatrix.xx = (FT_Fixed) lround(Trm.a / scale * 0x10000);
            glyphMatrix.xy = (FT_Fixed) lround(Trm.c / scale * 0x10000);
            glyphMatrix.yx = (FT_Fixed) lround(-Trm.b / scale * 0x10000);
            glyphMatrix.yy = (FT_Fixed) lround(-Trm.d / scale * 0x10000);
            matrix = &glyphMatrix;
        }

        for (i = 0; i < count; i++) {
            // Glyph origin on the pixel grid plus the fractional offset the
            // bitmap is rendered at; without subpixel positioning the origin
            // is rounded to a whole pixel across.
            NSInteger originX;
            unsigned subpixelIndex = 0;
            if (!antialias) {
                // QUIRK: a one-bit glyph is never drawn at a fraction of a pixel, whatever the text settings are, and
                // the fraction is dropped, not rounded. Its outline is fitted to whole pixels; moved by a part of one,
                // some of its stems get two pixels wide. Not documented. Evidence: black-box observation of bitmap
                // contexts on macOS 26.7.3 (tier 2). Test: tests/coregraphics-one-bit-text-position.c.
                originX = (NSInteger) floor(point.x + 1.0 / 512);
            } else if (subpixel) {
                O2Float quantized = floor(point.x * steps + 0.5);
                O2Float whole = floor(quantized / steps);
                originX = (NSInteger) whole;
                subpixelIndex = (unsigned) (quantized - whole * steps);
            } else {
                originX = (NSInteger) floor(point.x + 0.5);
            }
            // QUIRK: the baseline goes to a whole row and is never rounded up
            // the page: a glyph at 24.9 lands where one at 24 does, and only
            // within a thousandth of 25 on 25's row. Programs that draw each
            // glyph into a bitmap of its own, placed by its bounding rectangle,
            // rely on it; rounding to the nearest row puts their letters a row
            // apart. Not documented. Evidence: black-box observation of bitmap
            // contexts on macOS 26.7.3 (tier 2), with flipped, scaled and
            // rotated transforms alike. Device y points down here.
            // Test: tests/coregraphics-glyph-origin-row.c.
            NSInteger originY = (NSInteger) ceil(point.y - 1.0 / 512);

            // Invisible text only advances the text position, as when text is measured.
            BOOL ownedGlyph = NO;
            O2FreeTypeCachedGlyph *cached = invisible ? nil :
                    O2FontFreeTypeRasterizeGlyphLocked(
                            font, glyphs[i], fontSize.height, matrix,
                            antialias ? O2FreeTypeGlyphAntialiased : 0,
                            smoothing, subpixelIndex, (unsigned) steps,
                            &ownedGlyph);

            if (cached != nil) {
                renderFreeTypeBitmap(self, target, &cached->bitmap,
                                     originX + cached->left,
                                     originY - cached->top,
                                     solidColor, patternPaint, blendFn);
                if (ownedGlyph)
                    [cached release];
            }

            // Advances are in text space, so only the linear part of Trm applies.
            O2Size step = O2SizeApplyAffineTransform(useAdvances[i], Trm);
            point.x += step.width;
            point.y += step.height;
        }

        O2ContextConcatAdvancesToTextMatrix(self, useAdvances, count);
        free(heapAdvances);

    } /* font lock */
    O2SurfaceUnlock(_surface);
    O2PaintRelease(patternPaint);
}

@end
