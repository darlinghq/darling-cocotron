// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
#include "onyx2d-ft-glyph-render-mock.h"

#include BLEND_INC
#include IMPL_INC

@implementation O2Context_builtin_FT
#include SHOW_INC
@end

static void base_apply_cov(O2argb8u *dst, const unsigned char *cov, const O2argb8u *src, int len) {
    for (int i = 0; i < len; i++) {
        int c = cov[i], ic = inverseCoverage(c);
        dst[i] = O2argb8uAdd(O2argb8uMultiplyByCoverage(src[i], c), O2argb8uMultiplyByCoverage(dst[i], ic));
    }
}
static void base_render(O2Context_builtin_FT *self, O2Surface *surface, FT_Bitmap *bitmap,
                        NSInteger x, NSInteger y, O2argb8u col, O2BlendSpan_argb8u fn) {
    if (!bitmap || !bitmap->buffer || !surface || !surface->_read_argb8u) return;
    NSInteger fw = bitmap->width, fh = bitmap->rows, pitch = bitmap->pitch;
    if (fw <= 0 || fh <= 0 || pitch == 0) return;
    NSInteger minX = MAX(x, self->_vpx), maxX = MIN(x + fw, self->_vpx + self->_vpwidth);
    NSInteger minY = MAX(y, self->_vpy), maxY = MIN(y + fh, self->_vpy + self->_vpheight);
    NSInteger rw = maxX - minX, rh = maxY - minY;
    if (rw <= 0 || rh <= 0) return;
    O2argb8u *dstBuf = malloc((size_t)rw * sizeof(O2argb8u)), *srcBuf = malloc((size_t)rw * sizeof(O2argb8u));
    if (!dstBuf || !srcBuf) abort();
    for (NSInteger row = 0; row < rh; row++) {
        NSInteger curY = minY + row, rib = curY - y;
        NSInteger ro = (pitch >= 0) ? (rib * pitch) : ((fh - 1 - rib) * (-pitch));
        const unsigned char *cov = bitmap->buffer + ro + (minX - x);
        O2argb8u *direct = surface->_read_argb8u(surface, (int)minX, (int)curY, dstBuf, (int)rw);
        O2argb8u *dst = direct ? direct : dstBuf;
        for (NSInteger i = 0; i < rw; i++) srcBuf[i] = col;
        if (fn) fn(srcBuf, dst, (int)rw); else O2BlendSpanNormal_8888(srcBuf, dst, (int)rw);
        base_apply_cov(dst, cov, srcBuf, (int)rw);
        if (!direct) O2SurfaceWriteSpan_argb8u_PRE(surface, (int)minX, (int)curY, dst, (int)rw);
    }
    free(srcBuf); free(dstBuf);
}
static O2Context_builtin_FT *make_ctx(O2Surface *s, O2GState *gs) {
    O2Context_builtin_FT *c = [[O2Context_builtin_FT alloc] init];
    c->_surface = s; c->_gState = gs;
    c->_vpx = 0; c->_vpy = 0; c->_vpwidth = s->width; c->_vpheight = s->height;
    c->_allowsAntialiasing = YES; c->_allowsFontSmoothing = YES;
    return c;
}
static void fill_pattern(O2argb8u *px, int n) {
    for (int i = 0; i < n; i++) {
        px[i] = (O2argb8u){ (uint8_t)((i * 37) & 255), (uint8_t)((i * 73 + 11) & 255),
                            (uint8_t)((i * 19 + 55) & 255), (uint8_t)((i * 53 + 128) & 255) };
    }
}

#if RUN_BENCH
static void bench_render(const char *name, int w, int h, O2BlendMode mode, O2Float alpha, int iters) {
    enum { RUNS = 15 };
    double bns[RUNS], ons[RUNS];
    size_t n = (size_t)(w * h);
    O2argb8u *p1 = malloc(n * sizeof(O2argb8u)), *p2 = malloc(n * sizeof(O2argb8u));
    unsigned char *cov = calloc(n, 1);
    for (int y = 2; y < h - 2; y++)
        for (int x = 3; x < w - 3; x++)
            if ((x + y) % 3 != 0) cov[y * w + x] = (unsigned char)((x * 17 + y * 31) & 255);
    fill_pattern(p1, (int)n); memcpy(p2, p1, n * sizeof(O2argb8u));
    O2Surface s1 = make_surface(w, h, YES, p1, mock_read_argb8u), s2 = make_surface(w, h, YES, p2, mock_read_argb8u);
    FT_Bitmap bm = { w, h, w, cov };
    O2GState *gs = [[O2GState alloc] init];
    O2Context_builtin_FT *c1 = make_ctx(&s1, gs), *c2 = make_ctx(&s2, gs);
    MockColor col = { 4, { 0.2f, 0.4f, 0.8f, alpha, 0 }, 1 };
    BOOL opq = NO; O2argb8u sc = solidColorFromFill(&col, 1.0f, &opq);
    O2BlendSpan_argb8u fn = blendFunctionForMode(mode, opq);
    for (int r = 0; r < RUNS; r++) {
        uint64_t t0 = now_ns();
        for (int i = 0; i < iters; i++) base_render(c1, &s1, &bm, 0, 0, sc, fn);
        bns[r] = (double)(now_ns() - t0) / iters;
        t0 = now_ns();
        for (int i = 0; i < iters; i++) renderFreeTypeBitmap(c2, &s2, &bm, 0, 0, sc, fn);
        ons[r] = (double)(now_ns() - t0) / iters;
    }
    qsort(bns, RUNS, sizeof(double), cmp_double); qsort(ons, RUNS, sizeof(double), cmp_double);
    printf("BENCH %-30s base=%8.1f ns  opt=%8.1f ns  speedup=%.2fx\n",
           name, bns[RUNS / 2], ons[RUNS / 2], bns[RUNS / 2] / ons[RUNS / 2]);
    [c1 release]; [c2 release]; [gs release];
    destroy_surface(&s1); destroy_surface(&s2); free(cov); free(p1); free(p2);
}
static void bench_show_glyphs(void) {
    enum { RUNS = 15, ITERS = 500 };
    double bns[RUNS], ons[RUNS];
    O2argb8u px[256]; fill_pattern(px, 256);
    unsigned char cov[64] = { 0 }; cov[20] = 200; cov[21] = 128;
    FT_Bitmap bm = { 8, 8, 8, cov };
    O2FreeTypeCachedGlyph *gl = [[O2FreeTypeCachedGlyph alloc] init];
    gl->bitmap = bm; g_mock_glyph = gl;
    O2Surface s = make_surface(16, 16, YES, px, mock_read_argb8u);
    O2Font_freetype *f = [[O2Font_freetype alloc] init]; f->_face = (FT_Face)1;
    MockColor col = { 4, { 0, 0, 0, 1, 0 }, 1 };
    O2GState *gs = [[O2GState alloc] init];
    gs->_fillColor = &col; gs->_alpha = 1.0f; gs->_blendMode = kO2BlendModeNormal;
    gs->_shouldAntialias = YES; gs->_shouldSmoothFonts = YES; gs->_pointSize = 13.0f; gs->_font = f;
    O2Context_builtin_FT *c = make_ctx(&s, gs);
    O2Glyph glyphs[16] = { 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16 };
    g_pref_present = 1; g_pref_is_number = 1; g_pref_value = 2;
    for (int r = 0; r < RUNS; r++) {
        uint64_t t0 = now_ns();
        for (int i = 0; i < ITERS; i++) {
            O2Size *adv = malloc(16 * sizeof(O2Size));
            O2Paint_color *p = [[O2Paint_color alloc] initWithRed: 0 green: 0 blue: 0 alpha: 1];
            unsigned sm = O2ContextFontSmoothingLevel();
            O2ContextGetDefaultAdvances(c, glyphs, adv, 16);
            O2BlendSpan_argb8u fn = blendFunctionForMode(gs->_blendMode, p->_opaque);
            @synchronized(f) {
                for (int g = 0; g < 16; g++) {
                    BOOL own = NO;
                    O2FreeTypeCachedGlyph *cg = O2FontFreeTypeRasterizeGlyphLocked(f, glyphs[g], 13.0f, NULL, 1, sm, 0, 16, &own);
                    base_render(c, &s, &cg->bitmap, 0, 0, p->_color, fn);
                }
            }
            [p release]; free(adv);
        }
        bns[r] = (double)(now_ns() - t0) / ITERS;
        t0 = now_ns();
        for (int i = 0; i < ITERS; i++) [c showGlyphs: glyphs advances: NULL count: 16];
        ons[r] = (double)(now_ns() - t0) / ITERS;
    }
    qsort(bns, RUNS, sizeof(double), cmp_double); qsort(ons, RUNS, sizeof(double), cmp_double);
    printf("BENCH %-30s base=%8.1f ns  opt=%8.1f ns  speedup=%.2fx\n",
           "show_glyphs_16_e2e", bns[RUNS / 2], ons[RUNS / 2], bns[RUNS / 2] / ons[RUNS / 2]);
    [c release]; [gs release]; [f release]; [gl release]; destroy_surface(&s);
}
#else
static int g_pass, g_fail;
#define CHECK(cond, msg) do { if (cond) g_pass++; else { g_fail++; fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); } } while (0)

typedef struct { O2Context_builtin_FT *shared_ctx; O2Font_freetype *font; int use_shared; int ok; } ThrArg;
static void *tsan_worker(void *arg) {
    ThrArg *ta = (ThrArg *)arg;
    O2Glyph glyphs[8] = { 1, 2, 3, 4, 5, 6, 7, 8 };
    if (ta->use_shared) {
        for (int i = 0; i < 40; i++) [ta->shared_ctx showGlyphs: glyphs advances: NULL count: 8];
        O2SurfaceLock(ta->shared_ctx->_surface);
        uint8_t cached = ta->shared_ctx->_fontSmoothingCached;
        O2SurfaceUnlock(ta->shared_ctx->_surface);
        ta->ok = (cached >= 1 && cached <= 4);
    } else {
        O2argb8u px[64]; fill_pattern(px, 64);
        O2Surface s = make_surface(8, 8, YES, px, mock_read_argb8u);
        MockColor col = { 4, { 0.1f, 0.2f, 0.3f, 1.0f, 0 }, 1 };
        O2GState *gs = [[O2GState alloc] init];
        gs->_fillColor = &col; gs->_alpha = 1.0f; gs->_blendMode = kO2BlendModeNormal;
        gs->_shouldAntialias = YES; gs->_shouldSmoothFonts = YES; gs->_pointSize = 13.0f; gs->_font = ta->font;
        O2Context_builtin_FT *c = make_ctx(&s, gs);
        for (int i = 0; i < 40; i++) [c showGlyphs: glyphs advances: NULL count: 8];
        ta->ok = (c->_fontSmoothingCached >= 1 && c->_fontSmoothingCached <= 4);
        [c release]; [gs release]; destroy_surface(&s);
    }
    return NULL;
}
#endif

int main(void) {
#if RUN_BENCH
    bench_render("glyph_render_opaque_16x16", 16, 16, kO2BlendModeNormal, 1.0f, 2000);
    bench_render("glyph_render_translucent_16x16", 16, 16, kO2BlendModeNormal, 0.5f, 2000);
    bench_show_glyphs();
    return 0;
#else
    // 1. Independent golden assertions for solidColorFromFill (NULL, gray, RGBA, clamp, CMYK ok/fail, 3-comp).
    MockColor gray = { 2, { 0.5f, 1.0f, 0, 0, 0 }, 0 };
    MockColor rgba = { 4, { 1.0f, 0.0f, 0.5f, 0.5f, 0 }, 0 };
    MockColor clamp = { 4, { 1.5f, -0.2f, 0.5f, 1.0f, 0 }, 0 };
    MockColor cmyk_ok = { 5, { 0.0f, 1.0f, 1.0f, 0.0f, 1.0f }, 1 };
    MockColor cmyk_bad = { 5, { 0.0f, 1.0f, 1.0f, 0.0f, 0.5f }, 0 };
    MockColor unk3 = { 3, { 0.2f, 0.4f, 0.6f, 0, 0 }, 0 };
    struct { O2ColorRef c; O2Float ga; O2argb8u exp; BOOL opq; } ccases[] = {
        { NULL, 1.0f, { 0, 0, 0, 255 }, YES },
        { NULL, 0.5f, { 0, 0, 0, 128 }, NO },
        { &gray, 1.0f, { 128, 128, 128, 255 }, YES },
        { &rgba, 1.0f, { 64, 0, 128, 128 }, NO },
        { &clamp, 1.0f, { 128, 0, 255, 255 }, YES },
        { &cmyk_ok, 1.0f, { 0, 0, 255, 255 }, YES },
        { &cmyk_bad, 1.0f, { 0, 0, 0, 255 }, YES },
        { &unk3, 0.5f, { 0, 0, 0, 128 }, NO },
    };
    int col_ok = 1;
    for (size_t i = 0; i < sizeof(ccases) / sizeof(ccases[0]); i++) {
        BOOL opq = NO; O2argb8u got = solidColorFromFill(ccases[i].c, ccases[i].ga, &opq);
        if (memcmp(&got, &ccases[i].exp, sizeof(got)) != 0 || opq != ccases[i].opq) col_ok = 0;
    }
    CHECK(col_ok, "solidColorFromFill golden values across all formats");

    // 2. Independent blendFunctionForMode mapping test (incl. fallbacks & invalid enum).
    struct { O2BlendMode m; BOOL opq; O2BlendSpan_argb8u exp; } bcases[] = {
        { kO2BlendModeNormal, YES, O2BlendSpanCopy_8888 },
        { kO2BlendModeNormal, NO, O2BlendSpanNormal_8888 },
        { kO2BlendModeCopy, NO, O2BlendSpanCopy_8888 },
        { kO2BlendModeClear, YES, O2BlendSpanClear_8888 },
        { kO2BlendModeSourceIn, NO, O2BlendSpanSourceIn_8888 },
        { kO2BlendModeSourceAtop, YES, O2BlendSpanSourceAtop_8888 },
        { kO2BlendModeXOR, NO, O2BlendSpanXOR_8888 },
        { kO2BlendModePlusLighter, YES, O2BlendSpanPlusLighter_8888 },
        { kO2BlendModeMultiply, YES, O2BlendSpanNormal_8888 },
        { kO2BlendModeSourceOut, NO, O2BlendSpanNormal_8888 },
        { kO2BlendModeDestinationOver, YES, O2BlendSpanNormal_8888 },
        { kO2BlendModePlusDarker, NO, O2BlendSpanNormal_8888 },
        { (O2BlendMode)99, YES, O2BlendSpanNormal_8888 },
    };
    int bf_ok = 1;
    for (size_t i = 0; i < sizeof(bcases) / sizeof(bcases[0]); i++) {
        if (blendFunctionForMode(bcases[i].m, bcases[i].opq) != bcases[i].exp) bf_ok = 0;
    }
    CHECK(bf_ok, "blendFunctionForMode matches O2ContextSetupPaintAndBlendMode");

    // 3. Exhaustive coverages 0..255 (explicitly verifies coverage==255 under COVERAGE_MULTIPLIER=256).
    unsigned char cov256[256]; O2argb8u d1[256], d2[256], sa[256];
    for (int i = 0; i < 256; i++) {
        cov256[i] = (unsigned char)i;
        d1[i] = d2[i] = (O2argb8u){ (uint8_t)i, (uint8_t)(255 - i), (uint8_t)((i * 3) & 255), (uint8_t)((i * 7) & 255) };
        sa[i] = (O2argb8u){ 200, 120, 40, 255 };
    }
    applyCoverageToSpan_lRGBA8888_PRE(d1, cov256, sa, 256);
    base_apply_cov(d2, cov256, sa, 256);
    CHECK(memcmp(d1, d2, sizeof(d1)) == 0, "all coverages 0..255 bit-exact (incl. 255)");

    // 4. Bit-exact differential: widths 256 & 257, spanLen==1, holes, direct/indirect, +/-pitch, clip, blend modes.
    O2BlendMode modes[] = { kO2BlendModeNormal, kO2BlendModeCopy, kO2BlendModeClear, kO2BlendModeSourceIn,
                            kO2BlendModeSourceAtop, kO2BlendModeXOR, kO2BlendModePlusLighter, kO2BlendModeMultiply };
    int bwidths[] = { 256, 257, 300 }, rnd_ok = 1;
    for (int wi = 0; wi < 3 && rnd_ok; wi++) {
        int bw = bwidths[wi], bh = 8, sw = bw + 20, sh = 12;
        unsigned char *cov = calloc((size_t)(bw * bh), 1);
        cov[1 * bw + 10] = 127; // spanLen == 1
        cov[2 * bw + 0] = 1; cov[2 * bw + bw - 1] = 255; // full width with interior zeros
        for (int x = 0; x < bw; x++) cov[4 * bw + x] = (unsigned char)((x * 13) & 255);
        for (int dir = 0; dir <= 1 && rnd_ok; dir++) {
            for (int np = 0; np <= 1 && rnd_ok; np++) {
                for (size_t mi = 0; mi < sizeof(modes) / sizeof(modes[0]) && rnd_ok; mi++) {
                    O2argb8u *p1 = malloc((size_t)(sw * sh) * sizeof(O2argb8u));
                    O2argb8u *p2 = malloc((size_t)(sw * sh) * sizeof(O2argb8u));
                    fill_pattern(p1, sw * sh); memcpy(p2, p1, (size_t)(sw * sh) * sizeof(O2argb8u));
                    O2Surface s1 = make_surface(sw, sh, (BOOL)dir, p1, mock_read_argb8u);
                    O2Surface s2 = make_surface(sw, sh, (BOOL)dir, p2, mock_read_argb8u);
                    O2GState *gs = [[O2GState alloc] init];
                    O2Context_builtin_FT *c1 = make_ctx(&s1, gs), *c2 = make_ctx(&s2, gs);
                    c1->_vpx = c2->_vpx = 2; c1->_vpwidth = c2->_vpwidth = sw - 4;
                    c1->_vpy = c2->_vpy = 1; c1->_vpheight = c2->_vpheight = sh - 2;
                    FT_Bitmap bm = { bw, bh, np ? -bw : bw, cov };
                    BOOL opq = (mi % 2 == 0); O2argb8u sc = solidColorFromFill(opq ? &gray : &rgba, 1.0f, &opq);
                    O2BlendSpan_argb8u fn = blendFunctionForMode(modes[mi], opq);
                    renderFreeTypeBitmap(c1, &s1, &bm, 2, 1, sc, fn);
                    base_render(c2, &s2, &bm, 2, 1, sc, fn);
                    if (memcmp(p1, p2, (size_t)(sw * sh) * sizeof(O2argb8u)) != 0) rnd_ok = 0;
                    [c1 release]; [c2 release]; [gs release];
                    destroy_surface(&s1); destroy_surface(&s2); free(p1); free(p2);
                }
            }
        }
        free(cov);
    }
    CHECK(rnd_ok, "bit-exact across widths 256/257/300, spanLen=1, blend modes, direct/indirect, +/-pitch");

    // 5. All-zero bitmap (direct/indirect, Copy/Normal, width 300) skips read/write & keeps pixels unchanged.
    int zero_ok = 1;
    unsigned char zcov[300 * 4] = { 0 }; FT_Bitmap zbm = { 300, 4, 300, zcov };
    O2argb8u zp_orig[320 * 4], zp[320 * 4]; fill_pattern(zp_orig, 320 * 4);
    for (int dir = 0; dir <= 1; dir++) {
        for (int cp = 0; cp <= 1; cp++) {
            memcpy(zp, zp_orig, sizeof(zp));
            O2Surface zs = make_surface(320, 4, (BOOL)dir, zp, mock_read_argb8u);
            O2GState *zgs = [[O2GState alloc] init]; O2Context_builtin_FT *zc = make_ctx(&zs, zgs);
            g_read_calls = g_write_calls = 0;
            renderFreeTypeBitmap(zc, &zs, &zbm, 0, 0, (O2argb8u){ 0,0,0,255 }, cp ? O2BlendSpanCopy_8888 : O2BlendSpanNormal_8888);
            if (g_read_calls != 0 || g_write_calls != 0 || memcmp(zp, zp_orig, sizeof(zp)) != 0) zero_ok = 0;
            [zc release]; [zgs release]; destroy_surface(&zs);
        }
    }
    CHECK(zero_ok, "all-zero 300w bitmap skips read/write and preserves pixels");

    // 6. Per-context caching, showGlyphs paths (count 64/65, NULL fill, non-Normal blend, alpha 0.5, non-NULL adv, indirect).
    O2argb8u px[64]; fill_pattern(px, 64); O2Surface s = make_surface(8, 8, NO, px, mock_read_argb8u);
    O2FreeTypeCachedGlyph *gl = [[O2FreeTypeCachedGlyph alloc] init];
    gl->bitmap = (FT_Bitmap){ 4, 4, 4, zcov }; g_mock_glyph = gl;
    O2Font_freetype *font = [[O2Font_freetype alloc] init]; font->_face = (FT_Face)1;
    O2GState *gs = [[O2GState alloc] init];
    gs->_fillColor = NULL; gs->_alpha = 0.5f; gs->_blendMode = kO2BlendModePlusLighter;
    gs->_shouldAntialias = YES; gs->_shouldSmoothFonts = YES; gs->_pointSize = 13.0f; gs->_font = font;
    O2Glyph g65[65]; O2Size adv64[64];
    for (int i = 0; i < 65; i++) { g65[i] = (O2Glyph)i; if (i < 64) adv64[i] = O2SizeMake(5, 0); }
    g_pref_present = 1; g_pref_is_number = 1; g_pref_value = 3;
    g_cfprefs_calls = g_face_calls = 0; g_face_calls_at_cfprefs = -1;
    O2Context_builtin_FT *ctx1 = make_ctx(&s, gs);
    for (int i = 0; i < 50; i++) [ctx1 showGlyphs: g65 advances: NULL count: 64];
    [ctx1 showGlyphs: g65 advances: NULL count: 65];
    [ctx1 showGlyphs: g65 advances: adv64 count: 64];
    CHECK(g_cfprefs_calls == 1 && g_face_calls_at_cfprefs == 0 && g_last_smoothing == 3,
          "pref cached once before font lock across count 64/65/advances/NULL color");
    [ctx1 release];

    int evals[][4] = { {1,1,0,0}, {1,1,-1,2}, {0,1,0,2}, {1,0,2,2}, {1,1,9,3} };
    int pref_ok = 1;
    for (size_t i = 0; i < sizeof(evals) / sizeof(evals[0]); i++) {
        __atomic_store_n(&g_pref_present, evals[i][0], __ATOMIC_RELAXED);
        __atomic_store_n(&g_pref_is_number, evals[i][1], __ATOMIC_RELAXED);
        __atomic_store_n(&g_pref_value, evals[i][2], __ATOMIC_RELAXED);
        O2Context_builtin_FT *cx = make_ctx(&s, gs);
        [cx showGlyphs: g65 advances: NULL count: 8];
        if ((int)g_last_smoothing != evals[i][3]) pref_ok = 0;
        [cx release];
    }
    CHECK(pref_ok, "new contexts handle 0, -1, absent, non-number, and >3 prefs");

    g_cfprefs_calls = 0; gs->_textDrawingMode = kO2TextInvisible;
    O2Context_builtin_FT *cinv = make_ctx(&s, gs);
    [cinv showGlyphs: g65 advances: NULL count: 8];
    CHECK(g_cfprefs_calls == 0, "invisible text skips CFPreferencesCopyValue");
    [cinv release];
    gs->_textDrawingMode = 0; gs->_shouldSmoothFonts = NO;
    O2Context_builtin_FT *cdis = make_ctx(&s, gs);
    [cdis showGlyphs: g65 advances: NULL count: 8];
    CHECK(g_cfprefs_calls == 0, "disabled smoothing skips CFPreferencesCopyValue");
    [cdis release];

    // 7. 8-thread TSan stress: 4 threads sharing ONE context + 4 on per-thread contexts sharing font.
    gs->_shouldSmoothFonts = YES; gs->_fillColor = &gray; gs->_alpha = 1.0f; gs->_blendMode = kO2BlendModeNormal;
    __atomic_store_n(&g_pref_present, 1, __ATOMIC_RELAXED);
    __atomic_store_n(&g_pref_is_number, 1, __ATOMIC_RELAXED);
    __atomic_store_n(&g_pref_value, 2, __ATOMIC_RELAXED);
    O2Context_builtin_FT *shared = make_ctx(&s, gs);
    pthread_t th[8]; ThrArg ta[8];
    for (int i = 0; i < 8; i++) {
        ta[i] = (ThrArg){ shared, font, (i < 4), 0 };
        if (pthread_create(&th[i], NULL, tsan_worker, &ta[i])) abort();
    }
    int thr_ok = 1;
    for (int i = 0; i < 8; i++) { pthread_join(th[i], NULL); if (!ta[i].ok) thr_ok = 0; }
    CHECK(thr_ok, "8-thread TSan stress (shared context + shared font)");
    [shared release]; [gs release]; [font release]; [gl release]; destroy_surface(&s);

    printf("SUMMARY: PASS=%d FAIL=%d\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
#endif
}
