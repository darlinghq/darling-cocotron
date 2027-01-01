/* SPDX-License-Identifier: GPL-3.0-only */
/* Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence. */
#include "onyx2d-image-resample-mock.h"
#include <time.h>

#define O2ImageReadTileSpanExtendEdge_largb8u_PRE opt_extend_edge
#define O2ImageReadRowSlice_largb8u_PRE opt_read_row_slice
#define O2ImageIsDirectBGRA8888 opt_is_direct_bgra
#define O2ImageBilinear_largb8u_PRE opt_bilinear
#define O2ImagePointSampling_largb8u_PRE opt_point
#define O2ImageBilinearFloatTranslate_largb8u_PRE opt_float_translate
#define O2ImageIntegerTranslate_largb8u_PRE opt_int_translate
#include OPT_INC
#undef O2ImageReadTileSpanExtendEdge_largb8u_PRE
#undef O2ImageReadRowSlice_largb8u_PRE
#undef O2ImageIsDirectBGRA8888
#undef O2ImageBilinear_largb8u_PRE
#undef O2ImagePointSampling_largb8u_PRE
#undef O2ImageBilinearFloatTranslate_largb8u_PRE
#undef O2ImageIntegerTranslate_largb8u_PRE

#define O2ImageReadTileSpanExtendEdge_largb8u_PRE base_extend_edge
#define O2ImageReadRowSlice_largb8u_PRE base_read_row_slice
#define O2ImageIsDirectBGRA8888 base_is_direct_bgra
#define O2ImageBilinear_largb8u_PRE base_bilinear
#define O2ImagePointSampling_largb8u_PRE base_point
#define O2ImageBilinearFloatTranslate_largb8u_PRE base_float_translate
#define O2ImageIntegerTranslate_largb8u_PRE base_int_translate
#include BASE_INC
#undef O2ImageReadTileSpanExtendEdge_largb8u_PRE
#undef O2ImageReadRowSlice_largb8u_PRE
#undef O2ImageIsDirectBGRA8888
#undef O2ImageBilinear_largb8u_PRE
#undef O2ImagePointSampling_largb8u_PRE
#undef O2ImageBilinearFloatTranslate_largb8u_PRE
#undef O2ImageIntegerTranslate_largb8u_PRE

#if !RUN_BENCH
static int g_pass = 0;
static int g_fail = 0;
#endif

static uint8_t *make_pattern(size_t w, size_t h) {
    uint8_t *buf = malloc(w * h * 4u);
    uint32_t s = 0x12345678u;
    for (size_t i = 0; i < w * h * 4u; i++) {
        s = s * 1664525u + 1013904223u;
        buf[i] = (uint8_t) (s >> 24);
    }
    for (size_t p = 0; p < w * h; p++) {
        uint8_t a = buf[p * 4u + 3u];
        if (buf[p * 4u + 0u] > a) buf[p * 4u + 0u] = a;
        if (buf[p * 4u + 1u] > a) buf[p * 4u + 1u] = a;
        if (buf[p * 4u + 2u] > a) buf[p * 4u + 2u] = a;
    }
    return buf;
}

static void init_image(O2Image *im, const uint8_t *bytes, size_t w, size_t h,
                       O2ReadArgb8uFn reader, O2BitmapInfo info)
{
    memset(im, 0, sizeof(*im));
    im->_width = w;
    im->_height = h;
    im->_bytesPerRow = w * 4u;
    im->_bitmapInfo = info;
    im->_directBytes = bytes;
    im->_directLength = w * h * 4u;
    im->_read_argb8u = reader;
}

typedef void (*ResampleFn)(O2Image *, int, int, O2argb8u *, int, O2AffineTransform);

#if !RUN_BENCH
static void check_eq(const char *name, const O2argb8u *got, const O2argb8u *want,
                     int n, int max_opt_calls, int opt_calls, int base_calls)
{
    int diff = -1;
    for (int i = 0; i < n; i++) {
        if (memcmp(&got[i], &want[i], sizeof(O2argb8u)) != 0) {
            diff = i;
            break;
        }
    }
    if (diff >= 0) {
        fprintf(stderr, "FAIL %s at px %d: got=(%u,%u,%u,%u) want=(%u,%u,%u,%u)\n",
                name, diff, got[diff].r, got[diff].g, got[diff].b, got[diff].a,
                want[diff].r, want[diff].g, want[diff].b, want[diff].a);
        g_fail++;
    } else if (max_opt_calls >= 0 && opt_calls > max_opt_calls) {
        fprintf(stderr, "FAIL %s call count: opt=%d > max=%d (base=%d)\n",
                name, opt_calls, max_opt_calls, base_calls);
        g_fail++;
    } else {
        g_pass++;
    }
}

static void test_case(const char *name, O2Image *im, int x, int y, int len,
                      O2AffineTransform t, ResampleFn base_fn, ResampleFn opt_fn,
                      int max_opt_calls)
{
    O2argb8u *want = calloc((size_t) (len > 0 ? len : 1), sizeof(O2argb8u));
    O2argb8u *got = calloc((size_t) (len > 0 ? len : 1), sizeof(O2argb8u));
    im->readCalls = 0;
    base_fn(im, x, y, want, len, t);
    int bc = im->readCalls;
    im->readCalls = 0;
    opt_fn(im, x, y, got, len, t);
    int oc = im->readCalls;
    check_eq(name, got, want, len > 0 ? len : 0, max_opt_calls, oc, bc);
    free(want);
    free(got);
}

static void run_tests(void) {
    uint8_t *px = make_pattern(64, 64);
    uint8_t *bigpx = make_pattern(4600, 4);
    O2Image bgra, rgba, big_rgba, one_x_one, row_img, col_img, trunc_bgra;
    init_image(&bgra, px, 64, 64, O2ImageRead_BGRA8888_to_argb8u, kO2ImageAlphaPremultipliedFirst);
    init_image(&rgba, px, 64, 64, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    init_image(&big_rgba, bigpx, 4600, 4, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    init_image(&one_x_one, px, 1, 1, O2ImageRead_BGRA8888_to_argb8u, kO2ImageAlphaPremultipliedFirst);
    init_image(&row_img, px, 64, 1, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    init_image(&col_img, px, 1, 64, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    init_image(&trunc_bgra, px, 64, 64, O2ImageRead_BGRA8888_to_argb8u, kO2ImageAlphaPremultipliedFirst);
    trunc_bgra._directLength = 0;

    O2AffineTransform up2 = {0.5, 0, 0, 0.5, -2.0, 1.3};
    O2AffineTransform down05 = {2.0, 0, 0, 2.0, -3.5, -1.5};
    O2AffineTransform scale137 = {1.0 / 1.37, 0, 0, 1.0 / 1.37, 0.25, 0.75};
    O2AffineTransform hflip = {-0.75, 0, 0, 0.75, 70.0, 1.25};
    O2AffineTransform vflip = {0.5, 0, 0, -0.5, 0.0, 65.25};
    O2AffineTransform exact_v = {0.5, 0, 0, 1.0, 0.0, 5.0};
    O2AffineTransform oob_top = {0.5, 0, 0, 0.5, -10.0, -10.0};
    O2AffineTransform oob_bot = {0.5, 0, 0, 0.5, 40.0, 80.0};
    O2AffineTransform rot = {0.7, 0.3, -0.3, 0.7, 5.0, 5.0};
    O2AffineTransform extreme = {30.0, 0, 0, 1.0, 0.0, 0.0};
    O2AffineTransform ftrans = {1.0, 0, 0, 1.0, 0.35, 2.65};
    O2AffineTransform ftrans_ev = {1.0, 0, 0, 1.0, 0.35, 2.0};
    O2AffineTransform ftrans_oob = {1.0, 0, 0, 1.0, -5.25, -2.25};
    O2AffineTransform ftrans_r = {1.0, 0, 0, 1.0, 50.75, 63.6};

    test_case("bilin_bgra_up2", &bgra, 0, 4, 128, up2, base_bilinear, opt_bilinear, 2);
    test_case("bilin_bgra_down05", &bgra, 0, 4, 40, down05, base_bilinear, opt_bilinear, 2);
    test_case("bilin_rgba_137", &rgba, 0, 7, 128, scale137, base_bilinear, opt_bilinear, 2);
    test_case("bilin_bgra_hflip", &bgra, 0, 3, 128, hflip, base_bilinear, opt_bilinear, 2);
    test_case("bilin_bgra_vflip", &bgra, 0, 3, 128, vflip, base_bilinear, opt_bilinear, 2);
    test_case("bilin_bgra_exact_v", &bgra, 0, 2, 128, exact_v, base_bilinear, opt_bilinear, 1);
    test_case("bilin_bgra_oob_top", &bgra, 0, 0, 128, oob_top, base_bilinear, opt_bilinear, 1);
    test_case("bilin_bgra_oob_bot", &bgra, 0, 0, 128, oob_bot, base_bilinear, opt_bilinear, 1);
    test_case("bilin_bgra_rot", &bgra, 0, 4, 64, rot, base_bilinear, opt_bilinear, -1);
    test_case("bilin_bgra_len700", &bgra, 0, 4, 700, up2, base_bilinear, opt_bilinear, 2);
    test_case("bilin_rgba_len700", &rgba, 0, 4, 700, up2, base_bilinear, opt_bilinear, 2);
    test_case("bilin_big_rgba_heap", &big_rgba, 0, 0, 600, (O2AffineTransform){1.0, 0, 0, 1.0, 10.25, 0.25}, base_bilinear, opt_bilinear, 2);
    test_case("bilin_big_rgba_single_heap", &big_rgba, 0, 0, 600, (O2AffineTransform){1.0, 0, 0, 1.0, 10.25, 0.0}, base_bilinear, opt_bilinear, 1);
    test_case("bilin_big_rgba_extreme", &big_rgba, 0, 0, 150, extreme, base_bilinear, opt_bilinear, -1);
    test_case("bilin_x_nonzero", &bgra, 17, 4, 64, up2, base_bilinear, opt_bilinear, 2);
    test_case("bilin_len1", &rgba, 3, 2, 1, scale137, base_bilinear, opt_bilinear, 2);
    test_case("bilin_a_zero", &rgba, 0, 2, 64, (O2AffineTransform){0.0, 0, 0, 0.5, 12.25, 3.25}, base_bilinear, opt_bilinear, 2);
    test_case("bilin_1x1", &one_x_one, 0, 0, 32, up2, base_bilinear, opt_bilinear, 1);
    test_case("bilin_64x1", &row_img, 0, 0, 128, up2, base_bilinear, opt_bilinear, 1);
    test_case("bilin_1x64", &col_img, 0, 4, 64, up2, base_bilinear, opt_bilinear, 2);
    test_case("bilin_rgba_wide_heap", &big_rgba, 0, 0, 800, (O2AffineTransform){1.0, 0, 0, 1.0, 5.25, 1.35}, base_bilinear, opt_bilinear, 2);

    /* Unpremultiplied/corrupt RGB > A values must still match bit-for-bit on singleRow and 2-row paths. */
    uint8_t *rawpx = malloc(32 * 32 * 4u);
    memset(rawpx, 0xFF, 32 * 32 * 4u);
    for (size_t p = 0; p < 32 * 32; p++) rawpx[p * 4u + 3u] = (uint8_t) (p & 0x7F);
    O2Image raw_bgra;
    init_image(&raw_bgra, rawpx, 32, 32, O2ImageRead_BGRA8888_to_argb8u, kO2ImageAlphaPremultipliedFirst);
    test_case("bilin_raw_single_row", &raw_bgra, 0, 2, 64, exact_v, base_bilinear, opt_bilinear, 1);
    test_case("bilin_raw_two_row", &raw_bgra, 0, 2, 64, up2, base_bilinear, opt_bilinear, 2);
    free(rawpx);

    /* Truncated backing (direct, non-direct, and partial row truncation) must zero cleanly without UB. */
    O2Image trunc_rgba, partial_rgba;
    init_image(&trunc_rgba, px, 64, 64, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    trunc_rgba._directLength = 0;
    init_image(&partial_rgba, px, 64, 64, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    partial_rgba._directLength = 64 * 4u; /* row 0 valid, row 1 truncated */
    O2argb8u *tbuf = malloc(64 * sizeof(O2argb8u));
    memset(tbuf, 0xAA, 64 * sizeof(O2argb8u));
    opt_bilinear(&trunc_bgra, 0, 0, tbuf, 64, up2);
    int all_zero = 1;
    for (int i = 0; i < 64; i++)
        if (tbuf[i].r || tbuf[i].g || tbuf[i].b || tbuf[i].a) all_zero = 0;
    if (all_zero) g_pass++;
    else { fprintf(stderr, "FAIL trunc_bgra bilinear not zeroed\n"); g_fail++; }
    memset(tbuf, 0xAA, 64 * sizeof(O2argb8u));
    opt_point(&trunc_bgra, 0, 0, tbuf, 64, up2);
    all_zero = 1;
    for (int i = 0; i < 64; i++)
        if (tbuf[i].r || tbuf[i].g || tbuf[i].b || tbuf[i].a) all_zero = 0;
    if (all_zero) g_pass++;
    else { fprintf(stderr, "FAIL trunc_bgra point not zeroed\n"); g_fail++; }
    memset(tbuf, 0xAA, 64 * sizeof(O2argb8u));
    opt_float_translate(&trunc_bgra, 0, 0, tbuf, 64, ftrans);
    all_zero = 1;
    for (int i = 0; i < 64; i++)
        if (tbuf[i].r || tbuf[i].g || tbuf[i].b || tbuf[i].a) all_zero = 0;
    if (all_zero) g_pass++;
    else { fprintf(stderr, "FAIL trunc_bgra float_translate not zeroed\n"); g_fail++; }
    memset(tbuf, 0xAA, 64 * sizeof(O2argb8u));
    opt_bilinear(&trunc_rgba, 0, 0, tbuf, 64, up2);
    all_zero = 1;
    for (int i = 0; i < 64; i++)
        if (tbuf[i].r || tbuf[i].g || tbuf[i].b || tbuf[i].a) all_zero = 0;
    if (all_zero) g_pass++;
    else { fprintf(stderr, "FAIL trunc_rgba not zeroed\n"); g_fail++; }
    memset(tbuf, 0xAA, 64 * sizeof(O2argb8u));
    opt_point(&trunc_rgba, 0, 0, tbuf, 64, up2);
    all_zero = 1;
    for (int i = 0; i < 64; i++)
        if (tbuf[i].r || tbuf[i].g || tbuf[i].b || tbuf[i].a) all_zero = 0;
    if (all_zero) g_pass++;
    else { fprintf(stderr, "FAIL trunc_rgba point not zeroed\n"); g_fail++; }
    O2argb8u *zero_row = calloc(64 * 4u, sizeof(O2argb8u));
    memcpy(zero_row, px, 64 * 4u); /* row 0 matches partial_rgba, row 1 is zero */
    O2Image zref;
    init_image(&zref, (const uint8_t *) zero_row, 64, 4, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    O2argb8u *zwant = malloc(64 * sizeof(O2argb8u));
    opt_bilinear(&zref, 0, 0, zwant, 64, (O2AffineTransform){0.5, 0, 0, 1.0, 0.0, 0.5});
    partial_rgba.readCalls = 0;
    opt_bilinear(&partial_rgba, 0, 0, tbuf, 64, (O2AffineTransform){0.5, 0, 0, 1.0, 0.0, 0.5});
    check_eq("partial_rgba_row1_zero", tbuf, zwant, 64, 1, partial_rgba.readCalls, 0);
    free(zwant);
    free(zero_row);
    free(tbuf);

    /* Zero-length / zero-dimension safety. */
    O2Image empty;
    init_image(&empty, px, 0, 64, O2ImageRead_BGRA8888_to_argb8u, kO2ImageAlphaPremultipliedFirst);
    O2argb8u dummy = {9, 9, 9, 9};
    opt_bilinear(&empty, 0, 0, &dummy, 1, up2);
    opt_point(&empty, 0, 0, &dummy, 1, up2);
    opt_float_translate(&empty, 0, 0, &dummy, 1, ftrans);
    opt_extend_edge(&empty, 0, 0, &dummy, 1);
    opt_bilinear(&bgra, 0, 0, &dummy, 0, up2);
    opt_point(&bgra, 0, 0, &dummy, 0, up2);
    opt_float_translate(&bgra, 0, 0, &dummy, 0, ftrans);
    opt_extend_edge(&bgra, 0, 0, &dummy, 0);
    g_pass++;

    test_case("point_bgra_up2", &bgra, 0, 4, 128, up2, base_point, opt_point, 1);
    test_case("point_rgba_137", &rgba, 0, 5, 128, scale137, base_point, opt_point, 1);
    test_case("point_bgra_hflip", &bgra, 0, 3, 128, hflip, base_point, opt_point, 1);
    test_case("point_bgra_vflip", &bgra, 0, 3, 128, vflip, base_point, opt_point, 1);
    test_case("point_bgra_oob", &bgra, 0, 0, 128, oob_top, base_point, opt_point, 1);
    test_case("point_bgra_rot", &bgra, 0, 4, 64, rot, base_point, opt_point, -1);
    test_case("point_rgba_len700", &rgba, 0, 4, 700, up2, base_point, opt_point, 1);
    test_case("point_rgba_heap", &big_rgba, 0, 1, 600, (O2AffineTransform){1.0, 0, 0, 1.0, 5.25, 0.25}, base_point, opt_point, 1);
    test_case("point_big_rgba_extreme", &big_rgba, 0, 0, 150, extreme, base_point, opt_point, -1);
    test_case("point_1x1", &one_x_one, 0, 0, 32, up2, base_point, opt_point, 1);

    test_case("ftrans_bgra_int", &bgra, 4, 4, 40, ftrans, base_float_translate, opt_float_translate, 2);
    test_case("ftrans_rgba_int", &rgba, 4, 4, 40, ftrans, base_float_translate, opt_float_translate, 2);
    test_case("ftrans_rgba_int_heap", &big_rgba, 4, 0, 600, ftrans, base_float_translate, opt_float_translate, 2);
    test_case("ftrans_rgba_single_heap", &big_rgba, 4, 1, 600, ftrans_ev, base_float_translate, opt_float_translate, 1);
    test_case("ftrans_bgra_ev", &bgra, 4, 4, 40, ftrans_ev, base_float_translate, opt_float_translate, 1);
    test_case("ftrans_bgra_oob_l", &bgra, 0, 0, 40, ftrans_oob, base_float_translate, opt_float_translate, 2);
    test_case("ftrans_bgra_oob_r", &bgra, 0, 0, 40, ftrans_r, base_float_translate, opt_float_translate, 2);
    test_case("ftrans_rgba_len700", &rgba, 0, 4, 700, ftrans, base_float_translate, opt_float_translate, 4);
    test_case("int_translate_rgba", &rgba, 2, 5, 40, (O2AffineTransform){1.0, 0, 0, 1.0, 3.0, 4.0}, base_int_translate, opt_int_translate, 1);

    /* Extend-edge tests including u == INT_MIN overflow safety. */
    O2argb8u ew[256], eg[256];
    int edge_u[] = {0, -20, 40, -300, 100};
    for (size_t k = 0; k < sizeof(edge_u) / sizeof(edge_u[0]); k++) {
        int u = edge_u[k];
        rgba.readCalls = 0;
        base_extend_edge(&rgba, u, 10, ew, 256);
        int bc = rgba.readCalls;
        rgba.readCalls = 0;
        opt_extend_edge(&rgba, u, 10, eg, 256);
        check_eq("extend_edge_rgba", eg, ew, 256, 3, rgba.readCalls, bc);
    }
    rgba.readCalls = 0;
    opt_extend_edge(&rgba, INT_MIN, 0, eg, 32);
    O2argb8u p0;
    O2ImageRead_RGBA8888_to_argb8u(&rgba, 0, 0, &p0, 1);
    int intmin_ok = 1;
    for (int i = 0; i < 32; i++)
        if (memcmp(&eg[i], &p0, sizeof(O2argb8u)) != 0) intmin_ok = 0;
    if (intmin_ok) g_pass++;
    else { fprintf(stderr, "FAIL extend_edge INT_MIN\n"); g_fail++; }

    free(px);
    free(bigpx);
}
#endif

static double now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double) ts.tv_sec * 1e9 + (double) ts.tv_nsec;
}

static int cmp_double(const void *a, const void *b) {
    double x = *(const double *) a, y = *(const double *) b;
    return (x > y) - (x < y);
}

static void bench_one(const char *name, O2Image *im, int w, int h,
                      O2AffineTransform t, ResampleFn base_fn, ResampleFn opt_fn,
                      int iters)
{
    enum { kRuns = 15 };
    O2argb8u *out = malloc((size_t) w * sizeof(O2argb8u));
    double b[kRuns], o[kRuns];
    volatile uint8_t sink = 0;
    for (int r = 0; r < kRuns; r++) {
        double t0 = now_ns();
        for (int it = 0; it < iters; it++) {
            for (int y = 0; y < h; y++)
                base_fn(im, 0, y, out, w, t);
            sink ^= out[w - 1].b;
        }
        b[r] = now_ns() - t0;

        t0 = now_ns();
        for (int it = 0; it < iters; it++) {
            for (int y = 0; y < h; y++)
                opt_fn(im, 0, y, out, w, t);
            sink ^= out[w - 1].b;
        }
        o[r] = now_ns() - t0;
    }
    (void) sink;
    qsort(b, kRuns, sizeof(double), cmp_double);
    qsort(o, kRuns, sizeof(double), cmp_double);
    double mb = b[kRuns / 2] / (double) iters;
    double mo = o[kRuns / 2] / (double) iters;
    printf("%-32s base=%8.1f ns  opt=%8.1f ns  speedup=%.2fx\n",
           name, mb, mo, mo > 0 ? mb / mo : 0.0);
    free(out);
}

static void run_bench(void) {
    uint8_t *px = make_pattern(256, 256);
    O2Image bgra, rgba;
    init_image(&bgra, px, 256, 256, O2ImageRead_BGRA8888_to_argb8u, kO2ImageAlphaPremultipliedFirst);
    init_image(&rgba, px, 256, 256, O2ImageRead_RGBA8888_to_argb8u, kO2ImageAlphaPremultipliedLast);
    bench_one("bilinear_bgra_upscale_2x_128", &bgra, 128, 128, (O2AffineTransform){0.5, 0, 0, 0.5, 0.0, 0.0}, base_bilinear, opt_bilinear, 40);
    bench_one("bilinear_bgra_downscale_05x_128", &bgra, 128, 128, (O2AffineTransform){2.0, 0, 0, 2.0, 0.0, 0.0}, base_bilinear, opt_bilinear, 40);
    bench_one("bilinear_rgba_scale_137x_128", &rgba, 128, 128, (O2AffineTransform){1.0 / 1.37, 0, 0, 1.0 / 1.37, 0.25, 0.75}, base_bilinear, opt_bilinear, 40);
    bench_one("point_bgra_scale_2x_128", &bgra, 128, 128, (O2AffineTransform){0.5, 0, 0, 0.5, 0.0, 0.0}, base_point, opt_point, 40);
    bench_one("float_translate_bgra_128", &bgra, 128, 128, (O2AffineTransform){1.0, 0, 0, 1.0, 0.35, 0.65}, base_float_translate, opt_float_translate, 40);

    enum { kRuns = 15, kIters = 200 };
    O2argb8u out[256];
    double b[kRuns], o[kRuns];
    volatile uint8_t sink = 0;
    for (int r = 0; r < kRuns; r++) {
        double t0 = now_ns();
        for (int it = 0; it < kIters; it++) { base_extend_edge(&rgba, -100, 10, out, 256); sink ^= out[0].r; }
        b[r] = now_ns() - t0;
        t0 = now_ns();
        for (int it = 0; it < kIters; it++) { opt_extend_edge(&rgba, -100, 10, out, 256); sink ^= out[0].r; }
        o[r] = now_ns() - t0;
    }
    (void) sink;
    qsort(b, kRuns, sizeof(double), cmp_double);
    qsort(o, kRuns, sizeof(double), cmp_double);
    printf("%-32s base=%8.1f ns  opt=%8.1f ns  speedup=%.2fx\n",
           "extend_edge_clamp_256", b[kRuns / 2] / kIters, o[kRuns / 2] / kIters,
           b[kRuns / 2] / o[kRuns / 2]);
    free(px);
}

int main(void) {
#if RUN_BENCH
    run_bench();
    return 0;
#else
    run_tests();
    printf("SUMMARY: PASS=%d FAIL=%d\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
#endif
}
