// SPDX-License-Identifier: GPL-3.0-or-later
#define _POSIX_C_SOURCE 200809L
#include "onyx2d-gaussian-blur-mock.h"

#include <stdio.h>
#include <time.h>

#ifdef HAVE_BASELINE
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wsign-compare"
#include BASELINE_INC
#pragma clang diagnostic pop
#endif

#include OPTIMIZED_INC

static int gPass = 0;
static int gFail = 0;

static void check_cond(int cond, const char *name, const char *detail) {
    if (cond) {
        gPass++;
    } else {
        gFail++;
        fprintf(stderr, "FAIL: %s (%s)\n", name, detail);
    }
}

#ifdef HAVE_BASELINE
static double max_rgba_diff(const O2argb32f *a, const O2argb32f *b) {
    double dr = fabs((double) a->r - (double) b->r);
    double dg = fabs((double) a->g - (double) b->g);
    double db = fabs((double) a->b - (double) b->b);
    double da = fabs((double) a->a - (double) b->a);
    double m = dr > dg ? dr : dg;
    if (db > m) m = db;
    if (da > m) m = da;
    return m;
}

static void run_diff_case(const char *name, size_t dstW, size_t dstH,
                          size_t srcW, size_t srcH, O2argb32f *srcPx,
                          O2GaussianKernel *kernel, O2ColorRef color,
                          int returnDirect, int expectChunkCap)
{
    O2Image src = {srcW, srcH, srcPx, returnDirect};
    O2Surface baseS, optS;
    init_surface(&baseS, dstW, dstH, NULL, 0,
                 base_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);
    init_surface(&optS, dstW, dstH, NULL, 0,
                 opt_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);

    base_O2SurfaceGaussianBlur(&baseS, &src, kernel, color);
    opt_O2SurfaceGaussianBlur(&optS, &src, kernel, color);

    size_t w = dstW < srcW ? dstW : srcW;
    size_t h = dstH < srcH ? dstH : srcH;
    int maxLsb = 0;
    double maxFloatDiff = 0.0;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < w; x++) {
            size_t bi = (y * dstW + x) * 4;
            for (int c = 0; c < 4; c++) {
                int d = abs((int) baseS._pixelBytes[bi + c] -
                            (int) optS._pixelBytes[bi + c]);
                if (d > maxLsb) maxLsb = d;
            }
            double df = max_rgba_diff(&baseS.floatOut[y * dstW + x],
                                      &optS.floatOut[y * dstW + x]);
            if (df > maxFloatDiff) maxFloatDiff = df;
        }
    }

    char detail[160];
    snprintf(detail, sizeof(detail),
             "maxLsb=%d maxFloatDiff=%.3e baseCalls=%zu optCalls=%zu maxChunk=%d",
             maxLsb, maxFloatDiff, baseS.writeCallCount, optS.writeCallCount,
             optS.maxChunkSeen);
    check_cond(maxLsb <= 1 && maxFloatDiff < 1e-5, name, detail);
    if (maxLsb > 0) fprintf(stderr, "NOTE: %s (%s)\n", name, detail);
    check_cond(baseS.writeCallCount == w * h && optS.writeCallCount == h,
               name, detail);
    if (expectChunkCap)
        check_cond(optS.maxChunkSeen <= 256, name, detail);

    free_surface(&baseS);
    free_surface(&optS);
}

static void run_inplace_case(const char *name, size_t w, size_t h,
                             O2GaussianKernel *kernel, O2ColorRef color)
{
    O2argb32f *basePx = alloc_pixels(w, h);
    O2argb32f *optPx = alloc_pixels(w, h);
    fill_dense_pattern(basePx, w, h);
    memcpy(optPx, basePx, w * h * sizeof(O2argb32f));

    O2Surface baseS, optS;
    init_surface(&baseS, w, h, basePx, 1,
                 base_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);
    init_surface(&optS, w, h, optPx, 1,
                 opt_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);

    base_O2SurfaceGaussianBlur(&baseS, (O2Image *) &baseS, kernel, color);
    opt_O2SurfaceGaussianBlur(&optS, (O2Image *) &optS, kernel, color);

    int maxLsb = 0;
    double maxFloatDiff = 0.0;
    for (size_t i = 0; i < w * h * 4; i++) {
        int d = abs((int) baseS._pixelBytes[i] - (int) optS._pixelBytes[i]);
        if (d > maxLsb) maxLsb = d;
    }
    for (size_t i = 0; i < w * h; i++) {
        double df = max_rgba_diff(&baseS.floatOut[i], &optS.floatOut[i]);
        if (df > maxFloatDiff) maxFloatDiff = df;
    }

    char detail[128];
    snprintf(detail, sizeof(detail), "maxLsb=%d maxFloatDiff=%.3e", maxLsb,
             maxFloatDiff);
    check_cond(maxLsb <= 1 && maxFloatDiff < 1e-5, name, detail);
    if (maxLsb > 0) fprintf(stderr, "NOTE: %s (%s)\n", name, detail);

    free_surface(&baseS);
    free_surface(&optS);
    free(basePx);
    free(optPx);
}

static void run_edge_cases(void) {
    O2ColorMock black = {4, {0.0, 0.0, 0.0, 1.0}};
    O2argb32f *px = alloc_pixels(16, 20);
    fill_dense_pattern(px, 16, 20);

    O2Float xw[5] = {0.1, 0.2, 0.4, 0.2, 0.1};
    O2Float yw[3] = {0.25, 0.5, 0.25};
    O2GaussianKernel negShift = {1, 3, -2, 1.0, xw, 3, -2, 1.0, yw};
    O2GaussianKernel bigShift = {1, 3, 5, 1.0, xw, 3, 5, 1.0, yw};
    O2GaussianKernel kNoBlur = {1, 1, 0, 1.0, xw, 1, 0, 1.0, yw};
    O2GaussianKernel k1x1Shift = {1, 1, 1, 1.0, xw, 1, -1, 1.0, yw};
    O2GaussianKernel kYEmptyNeg = {1, 3, 1, 1.0, xw, 3, -20, 1.0, yw};
    O2GaussianKernel kYEmptyPos = {1, 3, 1, 1.0, xw, 3, 25, 1.0, yw};
    O2GaussianKernel kXEmptyPos = {1, 3, 25, 1.0, xw, 3, 1, 1.0, yw};
    O2GaussianKernel kSingleAxis = {1, 5, 2, 1.0, xw, 1, 0, 1.0, yw};

    run_diff_case("custom_neg_shift", 16, 16, 16, 16, px, &negShift, &black, 0, 0);
    run_diff_case("custom_shift_gt_size", 16, 16, 16, 16, px, &bigShift, &black, 0, 0);
    run_diff_case("custom_1x1_non_unit", 16, 16, 16, 16, px, &kNoBlur, &black, 0, 0);
    run_diff_case("custom_1x1_nonzero_shift", 16, 16, 16, 16, px, &k1x1Shift, &black, 0, 0);
    run_diff_case("custom_y_empty_neg", 16, 16, 16, 16, px, &kYEmptyNeg, &black, 0, 0);
    run_diff_case("custom_y_empty_pos", 16, 16, 16, 16, px, &kYEmptyPos, &black, 0, 0);
    run_diff_case("custom_x_empty_pos", 16, 16, 16, 16, px, &kXEmptyPos, &black, 0, 0);
    run_diff_case("custom_single_axis", 16, 16, 16, 16, px, &kSingleAxis, &black, 1, 0);
    run_diff_case("mixed_asym_dst_wgt_hlt", 24, 12, 16, 20, px, &kSingleAxis, &black, 0, 0);
    free(px);
}

static void run_correctness_suite(void) {
    O2ColorMock opaqueRgb = {4, {0.15, 0.35, 0.75, 1.0}};
    O2ColorMock semiRgb = {4, {0.8, 0.2, 0.4, 0.35}};
    O2ColorMock zeroAlpha = {4, {1.0, 1.0, 1.0, 0.0}};
    O2ColorMock grayColor = {2, {0.4, 0.85, 0.0, 0.0}};
    O2ColorMock fallbackColor = {3, {0.2, 0.3, 0.4, 0.5}};
    O2Float devs[] = {0.0, 0.5, 1.0, 3.0, 8.0, 20.0};

    O2argb32f *dense64 = alloc_pixels(64, 64);
    fill_dense_pattern(dense64, 64, 64);
    O2argb32f *sparse128 = alloc_pixels(128, 128);
    fill_sparse_rect(sparse128, 128, 128, 54, 54, 20, 20);
    O2argb32f *zeros64 = alloc_pixels(64, 64);
    O2argb32f *onePx = alloc_pixels(1, 1);
    onePx[0] = O2argb32fInit(0.2f, 0.4f, 0.6f, 0.8f);
    O2argb32f *narrow = alloc_pixels(3, 3);
    fill_dense_pattern(narrow, 3, 3);
    O2argb32f *tall = alloc_pixels(3, 64);
    fill_dense_pattern(tall, 3, 64);
    O2argb32f *wideThin = alloc_pixels(64, 3);
    fill_dense_pattern(wideThin, 64, 3);
    O2argb32f *veryWide = alloc_pixels(4096, 2);
    fill_dense_pattern(veryWide, 4096, 2);

    for (size_t di = 0; di < sizeof(devs) / sizeof(devs[0]); di++) {
        O2GaussianKernel *k = opt_O2CreateGaussianKernelWithDeviation(devs[di]);
        char name[96];
        snprintf(name, sizeof(name), "dense64_r%.1f_copy", devs[di]);
        run_diff_case(name, 64, 64, 64, 64, dense64, k, &opaqueRgb, 0, 0);
        snprintf(name, sizeof(name), "dense64_r%.1f_direct", devs[di]);
        run_diff_case(name, 64, 64, 64, 64, dense64, k, &semiRgb, 1, 0);
        snprintf(name, sizeof(name), "sparse128_r%.1f", devs[di]);
        run_diff_case(name, 128, 128, 128, 128, sparse128, k, &opaqueRgb, 1, 0);
        free_kernel(k);
    }

    O2GaussianKernel *k3 = opt_O2CreateGaussianKernelWithDeviation(3.0);
    O2GaussianKernel *k4 = opt_O2CreateGaussianKernelWithDeviation(4.0);
    O2GaussianKernel *k0 = opt_O2CreateGaussianKernelWithDeviation(0.0);

    run_diff_case("color_zero_alpha", 64, 64, 64, 64, dense64, k3, &zeroAlpha, 0, 0);
    run_diff_case("color_gray", 64, 64, 64, 64, dense64, k3, &grayColor, 1, 0);
    run_diff_case("color_fallback", 64, 64, 64, 64, dense64, k3, &fallbackColor, 0, 0);
    run_diff_case("all_zero_64", 64, 64, 64, 64, zeros64, k3, &opaqueRgb, 0, 0);
    run_diff_case("single_pixel", 1, 1, 1, 1, onePx, k3, &semiRgb, 1, 0);
    run_diff_case("narrow_w_lt_shift", 3, 3, 3, 3, narrow, k4, &opaqueRgb, 0, 0);
    run_diff_case("tall_3x64", 3, 64, 3, 64, tall, k4, &opaqueRgb, 0, 0);
    run_diff_case("wide_64x3", 64, 3, 64, 3, wideThin, k4, &opaqueRgb, 0, 0);
    run_diff_case("dst_lt_src", 40, 30, 64, 64, dense64, k3, &opaqueRgb, 1, 0);
    run_diff_case("dst_gt_src", 80, 70, 48, 40, dense64, k3, &opaqueRgb, 0, 0);
    run_diff_case("wide_chunked_4096x2", 4096, 2, 4096, 2, veryWide, k3, &opaqueRgb, 1, 1);

    run_inplace_case("inplace_r0", 32, 32, k0, &semiRgb);
    run_inplace_case("inplace_r3", 32, 32, k3, &opaqueRgb);
    run_edge_cases();

    free_kernel(k3);
    free_kernel(k4);
    free_kernel(k0);
    free(dense64);
    free(sparse128);
    free(zeros64);
    free(onePx);
    free(narrow);
    free(tall);
    free(wideThin);
    free(veryWide);
}

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t) ts.tv_sec * 1000000000ull + (uint64_t) ts.tv_nsec;
}

static void bench_one(const char *name, size_t w, size_t h, O2Float stdDev,
                      int sparse, int iters,
                      void (*fn)(O2Surface *, O2Image *, O2GaussianKernel *,
                                 O2ColorRef),
                      void (*writer)(O2Surface *, int, int, O2argb32f *, int))
{
    O2argb32f *px = alloc_pixels(w, h);
    if (sparse) fill_sparse_rect(px, w, h, w / 2 - 12, h / 2 - 12, 24, 24);
    else fill_dense_pattern(px, w, h);

    O2Image src = {w, h, px, 1};
    O2Surface dst;
    init_surface(&dst, w, h, NULL, 0, writer);
    O2ColorMock color = {4, {0.1, 0.2, 0.3, 0.75}};
    O2GaussianKernel *k = opt_O2CreateGaussianKernelWithDeviation(stdDev);

    fn(&dst, &src, k, &color);
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) fn(&dst, &src, k, &color);
    uint64_t t1 = now_ns();
    printf("BENCH %s %.1f\n", name, (double) (t1 - t0) / (double) iters);

    free_surface(&dst);
    free(px);
    free_kernel(k);
}

static void run_bench_suite(void) {
    static const struct {
        const char *name;
        size_t w, h;
        O2Float dev;
        int sparse, iters;
    } cases[] = {
        {"blur_dense_64x64_r4", 64, 64, 4.0, 0, 5},
        {"blur_dense_128x128_r8", 128, 128, 8.0, 0, 3},
        {"blur_sparse_ui_shadow_128x128_r8", 128, 128, 8.0, 1, 3},
        {"blur_noblur_128x128_r0", 128, 128, 0.0, 0, 10},
    };
    for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        char baseName[64], optName[64];
        snprintf(baseName, sizeof(baseName), "base_%s", cases[i].name);
        snprintf(optName, sizeof(optName), "opt_%s", cases[i].name);
        bench_one(baseName, cases[i].w, cases[i].h, cases[i].dev,
                  cases[i].sparse, cases[i].iters, base_O2SurfaceGaussianBlur,
                  base_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);
        bench_one(optName, cases[i].w, cases[i].h, cases[i].dev,
                  cases[i].sparse, cases[i].iters, opt_O2SurfaceGaussianBlur,
                  opt_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);
    }
}
#endif

static void run_writer_chunk_tests(void) {
    const int lengths[] = {-1, 0, 255, 256, 257, 512, 513};
    O2argb32f *span = alloc_pixels(520, 1);
    fill_dense_pattern(span, 520, 1);

    for (size_t li = 0; li < sizeof(lengths) / sizeof(lengths[0]); li++) {
        int len = lengths[li];
        O2Surface s;
        init_surface(&s, 520, 1, NULL, 0,
                     opt_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);
        opt_O2SurfaceWrite_argb32f_to_argb8u_to_ANY(&s, 3, 0, span, len);
        int ok = s.maxChunkSeen <= 256;
        if (len <= 0) {
            ok = ok && s.maxChunkSeen == 0;
        } else {
            for (int i = 0; i < len; i++) {
                size_t bi = (size_t) (3 + i) * 4;
                if (s._pixelBytes[bi + 0] != O2ByteFromFloat(span[i].b) ||
                    s._pixelBytes[bi + 1] != O2ByteFromFloat(span[i].g) ||
                    s._pixelBytes[bi + 2] != O2ByteFromFloat(span[i].r) ||
                    s._pixelBytes[bi + 3] != O2ByteFromFloat(span[i].a)) {
                    ok = 0;
                    break;
                }
            }
            if (s._pixelBytes[8] != 0 ||
                s._pixelBytes[(size_t) (3 + len) * 4] != 0)
                ok = 0;
        }
        char name[48];
        snprintf(name, sizeof(name), "writer_chunk_len_%d", len);
        check_cond(ok, name, "chunk boundary mismatch");
        free_surface(&s);
    }
    free(span);
}

static void run_standalone_smoke(void) {
    O2ColorMock opaqueRgb = {4, {0.2, 0.5, 0.8, 1.0}};
    O2GaussianKernel *k = opt_O2CreateGaussianKernelWithDeviation(3.0);
    O2argb32f *px = alloc_pixels(32, 32);
    fill_sparse_rect(px, 32, 32, 12, 12, 8, 8);
    O2Image src = {32, 32, px, 1};
    O2Surface s;
    init_surface(&s, 32, 32, NULL, 0,
                 opt_O2SurfaceWrite_argb32f_to_argb8u_to_ANY);

    opt_O2SurfaceGaussianBlur(NULL, &src, k, &opaqueRgb);
    opt_O2SurfaceGaussianBlur(&s, NULL, k, &opaqueRgb);
    opt_O2SurfaceGaussianBlur(&s, &src, NULL, &opaqueRgb);
    opt_O2SurfaceGaussianBlur(&s, &src, k, NULL);
    O2Image emptyH = {32, 0, px, 1};
    O2Surface emptyW = s;
    emptyW._width = 0;
    O2GaussianKernel badSize = {1, 0, 0, 1.0, k->xValues, 3, 1, 1.0, k->yValues};
    O2GaussianKernel badPtr = {1, 3, 1, 1.0, NULL, 3, 1, 1.0, k->yValues};
    opt_O2SurfaceGaussianBlur(&s, &emptyH, k, &opaqueRgb);
    opt_O2SurfaceGaussianBlur(&emptyW, &src, k, &opaqueRgb);
    opt_O2SurfaceGaussianBlur(&s, &src, &badSize, &opaqueRgb);
    opt_O2SurfaceGaussianBlur(&s, &src, &badPtr, &opaqueRgb);
    check_cond(s.writeCallCount == 0 && emptyW.writeCallCount == 0,
               "standalone_invalid_guards", "writes must stay 0");

    opt_O2SurfaceGaussianBlur(&s, &src, k, &opaqueRgb);
    check_cond(s.writeCallCount == 32, "standalone_row_writes",
               "expected 1 span write per row");
    double centerA = s.floatOut[15 * 32 + 15].a;
    double mirrorA = s.floatOut[16 * 32 + 16].a;
    check_cond(centerA > 0.5 && fabs(centerA - mirrorA) < 1e-6 &&
                       s.floatOut[0].a < 1e-4,
               "standalone_blur_shape", "expected symmetric blurred rect");

    O2argb32f *nanPx = alloc_pixels(8, 8);
    nanPx[3 * 8 + 4] = O2argb32fInit(0.0f, 0.0f, 0.0f, NAN);
    O2Image nanSrc = {8, 8, nanPx, 0};
    O2Surface nanS;
    init_surface(&nanS, 8, 8, NULL, 0, NULL);
    opt_O2SurfaceGaussianBlur(&nanS, &nanSrc, k, &opaqueRgb);
    check_cond(isnan(nanS.floatOut[3 * 8 + 4].a), "standalone_nan_propagates",
               "NaN alpha row must not be skipped");

    run_writer_chunk_tests();
    free_surface(&nanS);
    free(nanPx);
    free_surface(&s);
    free(px);
    free_kernel(k);
}

int main(int argc, char **argv) {
#ifdef HAVE_BASELINE
    if (argc > 1 && strcmp(argv[1], "--bench") == 0) {
        run_bench_suite();
        return 0;
    }
#else
    (void) argc;
    (void) argv;
#endif
    run_standalone_smoke();
#ifdef HAVE_BASELINE
    run_correctness_suite();
#endif
    printf("SUMMARY: PASS=%d FAIL=%d\n", gPass, gFail);
    return gFail == 0 ? 0 : 1;
}
