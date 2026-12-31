// Contract: NEON solid span blitters, axis-aligned solid rect fills, and NEON
// pixel-for-pixel image blits match the scalar/rasterizer reference bit-for-bit
// across lengths, alignments, coverages, alphas, pixel formats, and fallback gates.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Onyx2D/O2argb8u.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int g_failures = 0;

static void expect(int cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    }
}

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static uint32_t mul8x2_ref(uint32_t pair, uint32_t alpha) {
    uint32_t p = pair & 0x00FF00FFu;
    uint32_t v = alpha * p + 0x00800080u;
    return ((v + ((v >> 8) & 0x00FF00FFu)) >> 8) & 0x00FF00FFu;
}

static uint32_t pack_argb(O2argb8u c) {
    uint32_t w;
    memcpy(&w, &c, 4);
    return w;
}

static void ref_copy_solid(O2argb8u s, O2argb8u *dst, unsigned cov, int len) {
    if (cov == 256) {
        for (int i = 0; i < len; i++) dst[i] = s;
        return;
    }
    uint32_t omc = 256u - cov;
    uint32_t sw = pack_argb(s);
    uint32_t srb = ((sw & 0x00FF00FFu) * cov >> 8) & 0x00FF00FFu;
    uint32_t sag = (((sw >> 8) & 0x00FF00FFu) * cov >> 8) & 0x00FF00FFu;
    for (int i = 0; i < len; i++) {
        uint32_t dw = pack_argb(dst[i]);
        uint32_t drb = ((dw & 0x00FF00FFu) * omc >> 8) & 0x00FF00FFu;
        uint32_t dag = (((dw >> 8) & 0x00FF00FFu) * omc >> 8) & 0x00FF00FFu;
        O2argb8u r;
        r.a = (uint8_t)MIN((sag + dag) >> 16, 255u);
        r.g = (uint8_t)MIN((sag + dag) & 0xFFFFu, 255u);
        r.r = (uint8_t)MIN((srb + drb) >> 16, 255u);
        r.b = (uint8_t)MIN((srb + drb) & 0xFFFFu, 255u);
        dst[i] = r;
    }
}

static void ref_sover_solid(O2argb8u s, O2argb8u *dst, unsigned cov, int len) {
    uint32_t omc = 256u - cov;
    uint32_t sw = pack_argb(s);
    for (int i = 0; i < len; i++) {
        uint32_t dw = pack_argb(dst[i]);
        uint32_t srb = sw & 0x00FF00FFu, sag = (sw >> 8) & 0x00FF00FFu;
        uint32_t sa = 255u - (sag >> 16);
        uint32_t drb = dw & 0x00FF00FFu, dag = (dw >> 8) & 0x00FF00FFu;
        srb += mul8x2_ref(drb, sa);
        sag += mul8x2_ref(dag, sa);
        if (cov == 256) {
            uint32_t out = (sag << 8) | srb;
            memcpy(dst + i, &out, 4);
            continue;
        }
        srb = ((srb * cov) >> 8) & 0x00FF00FFu;
        sag = ((sag * cov) >> 8) & 0x00FF00FFu;
        drb = ((drb * omc) >> 8) & 0x00FF00FFu;
        dag = ((dag * omc) >> 8) & 0x00FF00FFu;
        O2argb8u r;
        r.a = (uint8_t)MIN((sag + dag) >> 16, 255u);
        r.g = (uint8_t)MIN((sag + dag) & 0xFFFFu, 255u);
        r.r = (uint8_t)MIN((srb + drb) >> 16, 255u);
        r.b = (uint8_t)MIN((srb + drb) & 0xFFFFu, 255u);
        dst[i] = r;
    }
}

static void fill_pattern(O2argb8u *buf, int n, uint32_t seed) {
    uint32_t x = seed;
    for (int i = 0; i < n; i++) {
        x = x * 1664525u + 1013904223u;
        uint32_t w = (i == 0) ? 0u : (i == 1 ? 0xFFFFFFFFu : x);
        memcpy(buf + i, &w, 4);
    }
}

static void test_solid_span_blitters(void) {
    const unsigned covs[] = {0, 1, 64, 127, 128, 255, 256};
    const int lens[] = {0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 33, 37};
    const O2argb8u srcs[] = {
        {0, 0, 0, 0},
        {255, 128, 64, 255},
        {50, 90, 120, 128},
        {1, 0, 1, 1},
        {254, 253, 252, 254},
        {200, 150, 220, 100}, /* super-luminous guard case */
    };
    O2argb8u a[48], b[48];
    int mismatches = 0;
    for (int align = 0; align < 4; align++) {
        for (size_t si = 0; si < sizeof(srcs) / sizeof(srcs[0]); si++) {
            for (size_t ci = 0; ci < sizeof(covs) / sizeof(covs[0]); ci++) {
                for (size_t li = 0; li < sizeof(lens) / sizeof(lens[0]); li++) {
                    int len = lens[li];
                    fill_pattern(a, 48, (uint32_t)(si * 97 + ci * 13 + align));
                    memcpy(b, a, sizeof(a));
                    O2argb8u_copy_solid_by_coverage(srcs[si], a + align, covs[ci], len);
                    ref_copy_solid(srcs[si], b + align, covs[ci], len);
                    if (memcmp(a, b, sizeof(a)) != 0) mismatches++;

                    fill_pattern(a, 48, (uint32_t)(si * 53 + ci * 29 + align + 7));
                    memcpy(b, a, sizeof(a));
                    O2argb8u_sover_solid_by_coverage(srcs[si], a + align, covs[ci], len);
                    ref_sover_solid(srcs[si], b + align, covs[ci], len);
                    if (memcmp(a, b, sizeof(a)) != 0) mismatches++;
                }
            }
        }
    }
    expect(mismatches == 0, "solid span blitters match scalar oracle across all alignments/coverages");
}

static void add_fallback_rect(CGContextRef ctx, CGRect r) {
    // Five straight segments keep exact geometry while making O2PathGetRectangles
    // return 0, forcing the general rasterizer path.
    CGContextMoveToPoint(ctx, r.origin.x, r.origin.y);
    CGContextAddLineToPoint(ctx, r.origin.x + r.size.width, r.origin.y);
    CGContextAddLineToPoint(ctx, r.origin.x + r.size.width, r.origin.y + r.size.height);
    CGContextAddLineToPoint(ctx, r.origin.x, r.origin.y + r.size.height);
    CGContextAddLineToPoint(ctx, r.origin.x, r.origin.y + r.size.height * 0.5);
    CGContextClosePath(ctx);
}

static void seed_surface(uint32_t *p, int n, uint32_t seed, int forceOpaque) {
    uint32_t x = seed;
    for (int i = 0; i < n; i++) {
        x = x * 1664525u + 1013904223u;
        p[i] = forceOpaque ? (x | 0xFF000000u) : x;
    }
}

static void test_rect_fills_differential(CGColorSpaceRef cs) {
    const int W = 40, H = 32;
    uint32_t bufA[40 * 32], bufB[40 * 32];
    CGBitmapInfo fmts[] = {
        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
        kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little,
    };

    for (size_t fi = 0; fi < 2; fi++) {
        int isBGRX = (fi == 1);
        for (int pass = 0; pass < 17; pass++) {
            seed_surface(bufA, W * H, (uint32_t)(100 + pass * 17 + fi), isBGRX);
            memcpy(bufB, bufA, sizeof(bufA));
            uint32_t origOut = bufA[25 * W + 7], origIn = bufA[16 * W + 15];
            CGContextRef cA = CGBitmapContextCreate(bufA, W, H, 8, W * 4, cs, fmts[fi]);
            CGContextRef cB = CGBitmapContextCreate(bufB, W, H, 8, W * 4, cs, fmts[fi]);
            expect(cA && cB, "rect context creation");

            for (int which = 0; which < 2; which++) {
                CGContextRef c = which == 0 ? cA : cB;
                CGRect r = CGRectMake(3, 5, 19, 13);
                if (pass == 0) CGContextSetRGBFillColor(c, 0.2, 0.6, 0.8, 1.0);
                else if (pass == 1) CGContextSetRGBFillColor(c, 0.2, 0.6, 0.8, 0.45);
                else if (pass == 2) { CGContextSetBlendMode(c, kCGBlendModeCopy); CGContextSetRGBFillColor(c, 0.1, 0.3, 0.5, 0.4); }
                else if (pass == 3) { CGContextTranslateCTM(c, 0, H); CGContextScaleCTM(c, 1, -1); CGContextSetRGBFillColor(c, 0.9, 0.2, 0.1, 0.6); }
                else if (pass == 4) { CGContextScaleCTM(c, 2.0, 2.0); r = CGRectMake(1.5, 2.5, 9.5, 6.5); CGContextSetRGBFillColor(c, 0.4, 0.7, 0.2, 1.0); }
                else if (pass == 5) { CGContextClipToRect(c, CGRectMake(7, 8, 12, 7)); CGContextSetRGBFillColor(c, 0.3, 0.5, 0.9, 0.5); }
                else if (pass == 6) { r = CGRectMake(3.00005, 5.75, 18.5, 11.25); CGContextSetRGBFillColor(c, 0.8, 0.3, 0.2, 0.7); }
                else if (pass == 7) { CGContextBeginTransparencyLayer(c, NULL); CGContextSetRGBFillColor(c, 0.2, 0.9, 0.4, 0.5); }
                else if (pass == 8) {
                    if (which == 0) { CGContextClearRect(c, r); continue; }
                    CGContextSaveGState(c); CGContextSetBlendMode(c, kCGBlendModeCopy);
                    CGContextSetRGBFillColor(c, 0, 0, 0, 0); add_fallback_rect(c, r);
                    CGContextFillPath(c); CGContextRestoreGState(c); continue;
                } else if (pass >= 9 && pass <= 13) {
                    const CGBlendMode bms[] = {kCGBlendModeClear, kCGBlendModeSourceIn, kCGBlendModeSourceAtop, kCGBlendModeXOR, kCGBlendModePlusLighter};
                    CGContextSetBlendMode(c, bms[pass - 9]);
                    CGContextSetRGBFillColor(c, 0.3, 0.7, 0.5, 0.6);
                } else {
                    // Non-rectangular clip mask: pass 14 opaque Copy, pass 15 Normal, pass 16 CGContextClipToMask
                    if (pass == 16) {
                        uint8_t maskBytes[40 * 32];
                        for (int m = 0; m < W * H; m++) maskBytes[m] = (uint8_t)((m * 29) & 255);
                        CGDataProviderRef mp = CGDataProviderCreateWithData(NULL, maskBytes, sizeof(maskBytes), NULL);
                        CGColorSpaceRef gs = CGColorSpaceCreateDeviceGray();
                        CGImageRef mi = CGImageCreate(W, H, 8, 8, W, gs, kCGImageAlphaNone, mp, NULL, false, kCGRenderingIntentDefault);
                        CGContextClipToMask(c, CGRectMake(0, 0, W, H), mi);
                        CGImageRelease(mi); CGColorSpaceRelease(gs); CGDataProviderRelease(mp);
                    } else {
                        CGContextAddEllipseInRect(c, CGRectMake(6, 6, 20, 18));
                        CGContextClip(c);
                    }
                    if (pass == 14) CGContextSetBlendMode(c, kCGBlendModeCopy);
                    CGContextSetRGBFillColor(c, 0.7, 0.2, 0.9, pass == 14 ? 0.5 : 1.0);
                }
                if (which == 0) CGContextFillRect(c, r);
                else { add_fallback_rect(c, r); CGContextFillPath(c); }
                if (pass == 7) CGContextEndTransparencyLayer(c);
            }
            if (isBGRX && pass != 8) {
                for (int i = 0; i < W * H; i++) { bufA[i] &= 0x00FFFFFFu; bufB[i] &= 0x00FFFFFFu; }
            }
            char msg[96];
            snprintf(msg, sizeof(msg), "rect fill pass %d fmt %zu matches rasterizer", pass, fi);
            expect(memcmp(bufA, bufB, sizeof(bufA)) == 0, msg);
            if (!isBGRX && pass == 9)
                expect(bufA[16 * W + 15] == 0u && bufA[2 * W + 2] == bufB[2 * W + 2], "kCGBlendModeClear zeros interior pixel");
            else if (!isBGRX && pass == 15)
                expect(bufA[25 * W + 7] == origOut && bufA[16 * W + 15] != origIn,
                       "circular clip preserves outside and paints inside");
            CGContextRelease(cA); CGContextRelease(cB);
        }
    }

    // Overlapping rects under both EO and translucent NonZero fill must fall back cleanly
    for (int nz = 0; nz < 2; nz++) {
        seed_surface(bufA, W * H, (uint32_t)(999 + nz), 0);
        memcpy(bufB, bufA, sizeof(bufA));
        CGContextRef cA = CGBitmapContextCreate(bufA, W, H, 8, W * 4, cs, fmts[0]);
        CGContextRef cB = CGBitmapContextCreate(bufB, W, H, 8, W * 4, cs, fmts[0]);
        for (int w = 0; w < 2; w++) {
            CGContextRef c = w == 0 ? cA : cB;
            CGContextSetRGBFillColor(c, 0.9, 0.4, 0.1, 0.55);
            CGRect r1 = CGRectMake(4, 4, 16, 16), r2 = CGRectMake(10, 10, 16, 16);
            if (w == 0) { CGContextAddRect(c, r1); CGContextAddRect(c, r2); }
            else { add_fallback_rect(c, r1); add_fallback_rect(c, r2); }
            if (nz) CGContextFillPath(c); else CGContextEOFillPath(c);
        }
        expect(memcmp(bufA, bufB, sizeof(bufA)) == 0, nz ? "overlapping NonZero rects match rasterizer" : "overlapping EORects match rasterizer");
        CGContextRelease(cA); CGContextRelease(cB);
    }
}

static uint32_t scalar_draw_pixel(uint32_t src, uint32_t dst, int swap, int opaque, int blend) {
    if (swap)
        src = (src & 0xFF00FF00u) | ((src & 0xFFu) << 16) | ((src >> 16) & 0xFFu);
    if (opaque)
        return src | 0xFF000000u;
    if (!blend)
        return src;
    uint32_t a = src >> 24;
    if (a == 255) return src;
    if (src == 0) return dst;
    uint32_t result = 0;
    for (int shift = 0; shift < 32; shift += 8) {
        uint32_t product = ((dst >> shift) & 255u) * (255u - a) + 0x80u;
        uint32_t sum = ((src >> shift) & 255u) + ((product + (product >> 8)) >> 8);
        result |= (sum < 255u ? sum : 255u) << shift; // a color above its alpha saturates, as on macOS
    }
    return result;
}

static void test_image_blit_differential(CGColorSpaceRef cs) {
    const int widths[] = {1, 3, 4, 5, 17, 37};
    const int H = 9;
    CGBitmapInfo surfFmt = kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little;
    struct {
        CGBitmapInfo fmt;
        int swap, opaque, blend;
    } cases[] = {
        { kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, 0, 0, 1 },
        { kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little, 0, 1, 0 },
        { kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big, 1, 0, 1 },
        { kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big, 1, 1, 0 },
        { kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big, 1, 0, 0 },
    };

    for (size_t wi = 0; wi < sizeof(widths) / sizeof(widths[0]); wi++) {
        int W = widths[wi], dstW = W + 8, dstH = H + 4;
        uint32_t *srcPx = calloc((size_t)(W * H), 4);
        uint32_t *dstA = calloc((size_t)(dstW * dstH), 4);
        uint32_t *dstB = calloc((size_t)(dstW * dstH), 4);
        for (int y = 0; y < H; y++) {
            for (int x = 0; x < W; x++) {
                if (y == 0) srcPx[y * W + x] = 0;
                else if (y == 1) srcPx[y * W + x] = 0xFF804020u;
                else if (y == 2) srcPx[y * W + x] = 0x40FFFFFFu; /* super-luminous r,g,b > a */
                else {
                    uint8_t a = (uint8_t)((x * 37 + y * 53) & 255);
                    uint8_t r = (uint8_t)((x * 19) % (a + 1));
                    uint8_t g = (uint8_t)((y * 29) % (a + 1));
                    uint8_t b = (uint8_t)(((x + y) * 11) % (a + 1));
                    srcPx[y * W + x] = ((uint32_t)a << 24) | ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
                }
            }
        }
        CGDataProviderRef prov = CGDataProviderCreateWithData(NULL, srcPx, (size_t)(W * H * 4), NULL);
        for (size_t ci = 0; ci < sizeof(cases) / sizeof(cases[0]); ci++) {
            CGImageRef img = CGImageCreate(W, H, 8, 32, (size_t)W * 4, cs, cases[ci].fmt, prov, NULL, false, kCGRenderingIntentDefault);
            for (int flipClip = 0; flipClip < 2; flipClip++) {
                seed_surface(dstA, dstW * dstH, (uint32_t)(W * 13 + ci * 71 + flipClip), 0);
                memcpy(dstB, dstA, (size_t)(dstW * dstH * 4));
                CGContextRef ctx = CGBitmapContextCreate(dstA, dstW, dstH, 8, (size_t)dstW * 4, cs, surfFmt);
                if (!cases[ci].blend && !cases[ci].opaque) CGContextSetBlendMode(ctx, kCGBlendModeCopy);
                int clipX = (W > 2) ? 4 : 3;
                int clipW = (W > 2) ? (W - 2) : W;
                if (flipClip) {
                    CGContextClipToRect(ctx, CGRectMake(clipX, 3, clipW, H - 2));
                    CGContextTranslateCTM(ctx, 0, dstH); CGContextScaleCTM(ctx, 1, -1);
                    CGContextDrawImage(ctx, CGRectMake(3, dstH - (2 + H), W, H), img);
                } else {
                    CGContextDrawImage(ctx, CGRectMake(3, 2, W, H), img);
                }
                CGContextRelease(ctx);
                int cx0 = flipClip ? clipX : 3, cx1 = flipClip ? (clipX + clipW) : (3 + W);
                int cy0 = flipClip ? (dstH - (3 + H - 2)) : (dstH - (2 + H));
                int cy1 = flipClip ? (dstH - 3) : (dstH - 2);
                for (int dy = cy0; dy < cy1; dy++) {
                    int imgRow = flipClip ? (H - 1 - (dy - (dstH - (2 + H)))) : (dy - (dstH - (2 + H)));
                    for (int dx = cx0; dx < cx1; dx++) {
                        uint32_t *dp = &dstB[dy * dstW + dx];
                        *dp = scalar_draw_pixel(srcPx[imgRow * W + (dx - 3)], *dp, cases[ci].swap, cases[ci].opaque, cases[ci].blend);
                    }
                }
                expect(memcmp(dstA, dstB, (size_t)(dstW * dstH * 4)) == 0, "drawImagePixelForPixel matches scalar oracle");
            }
            CGImageRelease(img);
        }
        CGDataProviderRelease(prov);
        free(srcPx);
        free(dstA);
        free(dstB);
    }
}

static void run_bench(CGColorSpaceRef cs) {
    const int W = 1440, H = 900;
    CGContextRef ctx = CGBitmapContextCreate(NULL, W, H, 8, W * 4, cs,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    expect(ctx != NULL, "benchmark context creation");
    if (!ctx) return;
    CGContextSetRGBFillColor(ctx, 0.25, 0.5, 0.75, 0.5);
    double t0 = now_ms();
    for (int i = 0; i < 60; i++)
        CGContextFillRect(ctx, CGRectMake(0, 0, W, H));
    double t1 = now_ms();

    CGContextSetRGBFillColor(ctx, 0.25, 0.5, 0.75, 1.0);
    double t2 = now_ms();
    for (int i = 0; i < 60; i++)
        CGContextFillRect(ctx, CGRectMake(0, 0, W, H));
    double t3 = now_ms();

    const int IW = 512, IH = 512;
    uint32_t *imgPx = malloc((size_t)(IW * IH * 4));
    for (int i = 0; i < IW * IH; i++) {
        uint8_t a = (uint8_t)(i & 255);
        uint8_t c = (uint8_t)(a / 2);
        imgPx[i] = ((uint32_t)a << 24) | ((uint32_t)c << 16) | ((uint32_t)c << 8) | c;
    }
    CGDataProviderRef prov = CGDataProviderCreateWithData(NULL, imgPx, (size_t)(IW * IH * 4), NULL);
    CGImageRef img = CGImageCreate(IW, IH, 8, 32, (size_t)IW * 4, cs,
                                   kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big,
                                   prov, NULL, false, kCGRenderingIntentDefault);
    double t4 = now_ms();
    for (int i = 0; i < 200; i++)
        CGContextDrawImage(ctx, CGRectMake(100, 100, IW, IH), img);
    double t5 = now_ms();

    fprintf(stdout, "BENCH fill_60x1440x900_blend=%.2fms fill_60x1440x900_opaque=%.2fms blit_200x512x512_rgba=%.2fms\n",
            t1 - t0, t3 - t2, t5 - t4);

    CGImageRelease(img);
    CGDataProviderRelease(prov);
    free(imgPx);
    CGContextRelease(ctx);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    test_solid_span_blitters();
    test_rect_fills_differential(cs);
    test_image_blit_differential(cs);
    run_bench(cs);
    CGColorSpaceRelease(cs);
    [pool drain];
    if (g_failures != 0) {
        fprintf(stderr, "FAILED: %d check(s)\n", g_failures);
        return 1;
    }
    printf("PASS: all NEON blit and rect fill tests\n");
    return 0;
}
