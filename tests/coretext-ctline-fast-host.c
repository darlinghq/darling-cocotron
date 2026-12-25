// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
// Host differential equivalence, call-count, leak, and benchmark driver for CoreText/CTLine.m.
#include "coretext-ctline-fast-mocks.h"
#include "coretext-ctline-fast-dict.h"

// Re-enable allocation tracking for the REAL extracted CTLine.m functions.
#define malloc tracked_malloc
#define calloc tracked_calloc
#define free tracked_free

#include SEP_INC
#include CLIP_INC
#include RUN_FLAGS_INC
#include LINE_INC

#include "coretext-ctline-fast-ref.h"

#ifdef RUN_BENCH
static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}
static int cmp_d(const void *a, const void *b) {
    double da = *(const double *)a, db = *(const double *)b;
    return (da > db) - (da < db);
}
static double median_d(double *xs, int n) {
    qsort(xs, (size_t)n, sizeof(double), cmp_d);
    return (n % 2) ? xs[n / 2] : 0.5 * (xs[n / 2 - 1] + xs[n / 2]);
}
static volatile double g_bench_sink;

static void bench_one(const char *name, const UniChar *chars, CFIndex len, const MockFont *font) {
    enum { RUNS = 15, ITERS = 5000 };
    AttrSpan span = {0, len, {font, false}};
    MockAttrString ms = {{chars, len}, &span, 1};
    double tb[RUNS], ta[RUNS];
    long ab = 0, aa = 0, cb = 0, ca = 0;

    for (int r = 0; r < RUNS; r++) {
        reset_counters();
        uint64_t t0 = now_ns();
        for (int it = 0; it < ITERS; it++) {
            g_run_pool_used = 0;
            g_captured.run_count = 0;
            orig_createLine(&ms, CFRangeMake(0, len));
            g_bench_sink += g_captured.width;
        }
        tb[r] = (double)(now_ns() - t0) / ITERS;
        ab = g_heap_allocs / ITERS;
        cb = g_calls_composed_range / ITERS;

        reset_counters();
        t0 = now_ns();
        for (int it = 0; it < ITERS; it++) {
            g_run_pool_used = 0;
            g_captured.run_count = 0;
            KTCoreTextCreateLineWithRange(&ms, CFRangeMake(0, len));
            g_bench_sink += g_captured.width;
        }
        ta[r] = (double)(now_ns() - t0) / ITERS;
        aa = g_heap_allocs / ITERS;
        ca = g_calls_composed_range / ITERS;
    }
    assert(g_live_allocs == 0);
    printf("%-24s before=%7.1f ns (%ld allocs, %ld comp)  after=%7.1f ns (%ld allocs, %ld comp)  speedup=%5.2fx  (attrs=%ld chars=%ld glyphs=%ld space=%ld kern=%ld)\n",
           name, median_d(tb, RUNS), ab, cb, median_d(ta, RUNS), aa, ca, median_d(tb, RUNS) / median_d(ta, RUNS),
           g_calls_get_attrs / ITERS, g_calls_get_chars / ITERS, g_calls_get_glyphs / ITERS,
           g_calls_get_glyphs_space / ITERS, g_calls_pair_kern / ITERS);
}
#endif

int main(void) {
    MockFont f = { .has_space = true, .enable_kerning = true, .ascent = 10, .descent = 3, .leading = 1 };
    MockFont f_miss = f;
    f_miss.missing_u2028 = true;
    f_miss.missing_fe0f = true;
    f_miss.missing_fe00 = true;

    UniChar ascii40[40];
    for (int i = 0; i < 40; i++) ascii40[i] = (UniChar)('A' + (i % 26));
    ascii40[0] = 'A'; ascii40[1] = 'V'; ascii40[2] = 'T'; ascii40[3] = 'o';
    UniChar ascii200[200];
    for (int i = 0; i < 200; i++) ascii200[i] = (UniChar)(32 + (i % 95));

#ifdef RUN_BENCH
    UniChar ascii_nl[64];
    for (int i = 0; i < 63; i++) ascii_nl[i] = (UniChar)(32 + (i % 95));
    ascii_nl[63] = '\n';
    UniChar uni32[32];
    for (int i = 0; i < 32; i++) uni32[i] = (i % 4 == 3) ? 0x0301 : (UniChar)('a' + (i % 20));
    printf("\n=== CTLine -O2 BENCH (median of 15 runs x 5000 iters) ===\n");
    bench_one("ascii_40", ascii40, 40, &f);
    bench_one("ascii_200", ascii200, 200, &f);
    bench_one("mixed_ascii_nl_64", ascii_nl, 64, &f);
    bench_one("unicode_combining_32", uni32, 32, &f);
    return 0;
#else
    run_case("ascii_40_kern", ascii40, 40, CFRangeMake(0, 40), &f, false, false, true);
    run_case("ascii_40_no_kern", ascii40, 40, CFRangeMake(0, 40), &f, true, false, true);
    run_case("ascii_128_stack", ascii200, 128, CFRangeMake(0, 128), &f, false, false, true);
    run_case("ascii_129_heap", ascii200, 129, CFRangeMake(0, 129), &f, false, false, true);
    run_case("ascii_200_heap", ascii200, 200, CFRangeMake(0, 200), &f, false, false, true);
    run_case("ascii_slice", ascii40, 40, CFRangeMake(5, 20), &f, false, false, true);

    UniChar seps[] = {'A', 'V', '\n', 'T', 'o', '\r', '\n', 0x000B, 0x000C, 0x0085, 0x2028, 0x2029, 'z'};
    run_case("seps_macos26", seps, 13, CFRangeMake(0, 13), &f, false, false, false);
    run_case("seps_mojave", seps, 13, CFRangeMake(0, 13), &f, false, true, false);
    run_case("seps_mojave_missing_2028", seps, 13, CFRangeMake(0, 13), &f_miss, false, true, false);
    MockFont f_no_sp = f; f_no_sp.has_space = false;
    UniChar nl_sp[] = {'a', '\n', 'b'};
    run_case("missing_space_glyph", nl_sp, 3, CFRangeMake(0, 3), &f_no_sp, false, false, false);

    UniChar ign[] = {'A', 0x200B, 'V', 0x034F, 'T', 0x034F, 0x0301, 0x200C, 0x200D, 0x00AD, 0xFEFF};
    run_case("ignorables_mid", ign, 11, CFRangeMake(0, 11), &f, false, false, false);

    UniChar ign_start[] = {0x200B, 'A', 'V', 0x00AD};
    run_case("ignorables_start", ign_start, 4, CFRangeMake(0, 4), &f, false, false, false);

    UniChar cgj_start[] = {0x034F, 'A', 'V'};
    run_case("cgj_start_ascii", cgj_start, 3, CFRangeMake(0, 3), &f, false, false, false);
    UniChar cgj_mark[] = {0x034F, 0x0301, 'A'};
    run_case("cgj_start_mark", cgj_mark, 3, CFRangeMake(0, 3), &f, false, false, false);

    UniChar ascii_bounds[] = {0x00, 0x1F, 0x20, 0x7E, 0x7F};
    run_case("ascii_bounds", ascii_bounds, 5, CFRangeMake(0, 5), &f, false, false, false);

    UniChar flip_comb[] = {'A', 0x7F, 'e', 0x0301, 'B'};
    run_case("prefix_flip_then_combining", flip_comb, 5, CFRangeMake(0, 5), &f, false, false, false);
    UniChar tab_comb[] = {'\t', 'e', 0x0301};
    run_case("tab_then_combining", tab_comb, 3, CFRangeMake(0, 3), &f, false, false, false);

    UniChar comb[] = {'e', 0x0301, ' ', 'a', 0x0301, 'b'};
    run_case("combining_covered", comb, 6, CFRangeMake(0, 6), &f, false, false, false);
    assert(g_calls_get_glyphs_space == 0);
    MockFont f_no_na = f; f_no_na.missing_non_ascii = true;
    run_case("combining_cluster", comb, 6, CFRangeMake(0, 6), &f_no_na, false, false, false);

    UniChar vsel[] = {'A', 0xFE0F, 'B', 0xFE00, 'C'};
    run_case("variation_selectors", vsel, 5, CFRangeMake(0, 5), &f_miss, false, false, false);

    // Transcoding hints strictly before range.location (length-2 and length-4) and inside range.
    UniChar hint_before[] = {0xF860, 'a', 'b', 'c', 'd'};
    run_case("transcoding_hint_before", hint_before, 5, CFRangeMake(2, 3), &f, false, false, true);
    UniChar hint4_before[] = {0xF862, 'a', 'b', 'c', 'd', 'e'};
    run_case("transcoding_hint4_before", hint4_before, 6, CFRangeMake(2, 4), &f, false, false, true);
    UniChar hint_inside[] = {'x', 0xF860, 'a', 'b', 'y'};
    run_case("transcoding_hint_inside", hint_inside, 5, CFRangeMake(0, 5), &f, false, false, false);

    // Non-zero sub.location combined with kRunFlagSeparator and kRunFlagCluster.
    UniChar slice_sc[] = {'x', 'y', 'A', 0x2028, 'B', 0xFE0F, 'C'};
    run_case("slice_sep_and_cluster", slice_sc, 7, CFRangeMake(2, 5), &f_miss, false, true, false);

    // Heap paths (>128 chars) exercising heapGlyphs, scanClusterRunFlags calloc, and free(clusterFlags).
    UniChar heap140_sep[140];
    for (int i = 0; i < 140; i++) heap140_sep[i] = (UniChar)('A' + (i % 26));
    heap140_sep[70] = 0x2028;
    run_case("heap_seps_mojave_missing_2028", heap140_sep, 140, CFRangeMake(0, 140), &f_miss, false, true, false);
    UniChar heap140_clu[140];
    for (int i = 0; i < 140; i++) heap140_clu[i] = (UniChar)('A' + (i % 26));
    heap140_clu[50] = 0xFE0F;
    run_case("heap_cluster_140", heap140_clu, 140, CFRangeMake(0, 140), &f_miss, false, false, false);
    UniChar heap140_del[140];
    for (int i = 0; i < 140; i++) heap140_del[i] = (UniChar)('A' + (i % 26));
    heap140_del[0] = 0x200B;
    run_case("heap_deleted_start_140", heap140_del, 140, CFRangeMake(0, 140), &f, false, false, false);

    // Multiple attribute runs in one line.
    AttrSpan multi_spans[2] = {
        {0, 10, {&f, false}},
        {10, 40, {&f, true}},
    };
    MockAttrString multi = {{ascii40, 40}, multi_spans, 2};
    g_run_pool_used = 0; memset(&g_captured, 0, sizeof(g_captured));
    orig_createLine(&multi, CFRangeMake(0, 40));
    CapturedLine ref_m = g_captured;
    g_run_pool_used = 0; memset(&g_captured, 0, sizeof(g_captured)); reset_counters();
    KTCoreTextCreateLineWithRange(&multi, CFRangeMake(0, 40));
    assert_lines_equal("multi_attr_runs", &ref_m, &g_captured);
    assert(g_calls_composed_range == 0 && g_calls_get_glyphs_space == 0 &&
           g_calls_get_attrs == 2 && g_calls_get_chars == 2 && g_calls_get_glyphs == 2 &&
           g_heap_allocs == 0 && g_live_allocs == 0);
    printf("PASS multi_attr_runs                  runs=%zu allocs=0 composed=0\n", g_captured.run_count);

    // font == NULL returns NULL cleanly (single span and second span after valid first span).
    AttrSpan null_span = {0, 5, {NULL, false}};
    MockAttrString null_ms = {{ascii40, 5}, &null_span, 1};
    assert(KTCoreTextCreateLineWithRange(&null_ms, CFRangeMake(0, 5)) == NULL);
    assert(g_live_allocs == 0);
    AttrSpan second_null[2] = {
        {0, 10, {&f, false}},
        {10, 20, {NULL, false}},
    };
    MockAttrString second_null_ms = {{ascii40, 20}, second_null, 2};
    assert(KTCoreTextCreateLineWithRange(&second_null_ms, CFRangeMake(0, 20)) == NULL);
    assert(g_live_allocs == 0);
    printf("PASS null_font_returns_null\n");

    // NULL attributes returned by CFAttributedStringGetAttributes returns NULL cleanly.
    MockAttrString no_attrs_ms = {{ascii40, 5}, NULL, 0};
    assert(KTCoreTextCreateLineWithRange(&no_attrs_ms, CFRangeMake(0, 5)) == NULL);
    assert(g_live_allocs == 0);
    printf("PASS null_attrs_returns_null\n");

    // Empty line.
    assert(KTCoreTextCreateLineWithRange(&multi, CFRangeMake(0, 0)) != NULL);
    assert(g_live_allocs == 0);
    printf("PASS empty_line\n");

    printf("ALL CTLINE TESTS PASSED (live_allocs=%ld)\n", g_live_allocs);
    return 0;
#endif
}
