// SPDX-License-Identifier: GPL-3.0-or-later
#define _POSIX_C_SOURCE 200809L
#include "onyx2d-vgpath-fill-mock.h"

#include <stdio.h>
#include <time.h>

#ifdef HAVE_BASELINE
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wsign-compare"
#pragma clang diagnostic ignored "-Wunused-variable"
#pragma clang diagnostic ignored "-Wunused-function"
#pragma clang diagnostic ignored "-Wunused-but-set-variable"
#include BASELINE_INC
#pragma clang diagnostic pop
#endif

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-function"
#pragma clang diagnostic ignored "-Wsign-compare"
#pragma clang diagnostic ignored "-Wunused-but-set-variable"
#include OPTIMIZED_INC
#pragma clang diagnostic pop

static int gPass = 0;
static int gFail = 0;

static void check_cond(int cond, const char *name, const char *detail) {
    if (cond) gPass++;
    else { gFail++; fprintf(stderr, "FAIL: %s (%s)\n", name, detail); }
}

static void build_polyline(O2Path *p, int n) {
    path_move(p, 50.0, 10.0);
    for (int i = 1; i < n; i++) {
        double a = (2.0 * 3.14159265358979323846 * i) / n;
        path_line(p, 50.0 + 40.0 * cos(a), 50.0 + 40.0 * sin(a));
    }
    path_close(p);
}

#ifdef HAVE_BASELINE
static int float_same_bits_or_nan(O2Float a, O2Float b) {
    if (isnan(a) && isnan(b)) return 1;
    return memcmp(&a, &b, sizeof(O2Float)) == 0;
}

static void build_glyph_cubics(O2Path *p, int n) {
    for (int sub = 0; sub < 2; sub++) {
        O2Float rad = sub == 0 ? 40.0 : 22.0;
        int cnt = n / 2;
        path_move(p, 50.0 + rad, 50.0);
        for (int i = 0; i < cnt; i++) {
            double a0 = (2.0 * 3.14159265358979323846 * i) / cnt;
            double a1 = (2.0 * 3.14159265358979323846 * (i + 1)) / cnt;
            double am = 0.5 * (a0 + a1), c = rad * 1.15;
            path_cubic(p, 50.0 + c * cos(a0 + 0.15), 50.0 + c * sin(a0 + 0.15),
                       50.0 + c * cos(am), 50.0 + c * sin(am),
                       50.0 + rad * cos(a1), 50.0 + rad * sin(a1));
        }
        path_close(p);
    }
}

static void build_quad_glyph(O2Path *p, int n) {
    path_move(p, 80.0, 40.0);
    for (int i = 0; i < n; i++) {
        double a1 = (2.0 * 3.14159265358979323846 * (i + 1)) / n;
        double am = (2.0 * 3.14159265358979323846 * (i + 0.5)) / n;
        path_quad(p, 40.0 + 48.0 * cos(am), 40.0 + 48.0 * sin(am),
                  40.0 + 40.0 * cos(a1), 40.0 + 40.0 * sin(a1));
    }
    path_close(p);
}

static void run_diff(const char *name, O2Path *p, O2AffineTransform xf,
                     int pretessellate)
{
    VGPath bv, ov;
    O2Context_builtin bc = {NULL, 0, 0, 1}, oc = {NULL, 0, 0, 1};
    mock_vgpath_init_base(&bv, p);
    mock_vgpath_init_opt(&ov, p);
    if (pretessellate) {
        base_VGPathTessellateIfNeededForTransform(&bv, xf);
        opt_VGPathTessellateIfNeededForTransform(&ov, xf);
    }
    reset_alloc_counts();
    base_VGPathFill(&bv, xf, &bc);
    size_t baseAllocs = gMockMallocs + gMockReallocs;
    reset_alloc_counts();
    opt_VGPathFill(&ov, xf, &oc);
    size_t optAllocs = gMockMallocs + gMockReallocs;

    int match = (bc.count == oc.count);
    size_t badIdx = 0;
    if (match) {
        for (size_t i = 0; i < bc.count; i++) {
            if (!float_same_bits_or_nan(bc.edges[i].v0.x, oc.edges[i].v0.x) ||
                !float_same_bits_or_nan(bc.edges[i].v0.y, oc.edges[i].v0.y) ||
                !float_same_bits_or_nan(bc.edges[i].v1.x, oc.edges[i].v1.x) ||
                !float_same_bits_or_nan(bc.edges[i].v1.y, oc.edges[i].v1.y)) {
                match = 0; badIdx = i; break;
            }
        }
    }
    char detail[160];
    snprintf(detail, sizeof(detail),
             "base=%zu opt=%zu bad=%zu baseAlloc=%zu optAlloc=%zu",
             bc.count, oc.count, badIdx, baseAllocs, optAllocs);
    check_cond(match && optAllocs == 0, name, detail);

    if (!pretessellate) {
        check_cond(ov._vertexCount == 0 && ov._vertices == NULL, name,
                   "fill must leave VGPath untessellated");
        base_VGPathTessellateIfNeededForTransform(&bv, xf);
        opt_VGPathTessellateIfNeededForTransform(&ov, xf);
        int postOk = (bv._vertexCount == ov._vertexCount &&
                      float_same_bits_or_nan(bv.m_userMinx, ov.m_userMinx) &&
                      float_same_bits_or_nan(bv.m_userMiny, ov.m_userMiny) &&
                      float_same_bits_or_nan(bv.m_userMaxx, ov.m_userMaxx) &&
                      float_same_bits_or_nan(bv.m_userMaxy, ov.m_userMaxy));
        for (int i = 0; postOk && i < bv._vertexCount; i++) {
            if (!float_same_bits_or_nan(bv._vertices[i].userPosition.x,
                                        ov._vertices[i].userPosition.x) ||
                !float_same_bits_or_nan(bv._vertices[i].userPosition.y,
                                        ov._vertices[i].userPosition.y) ||
                bv._vertices[i].flags != ov._vertices[i].flags)
                postOk = 0;
        }
        for (unsigned i = 0; postOk && i < p->elementCount; i++) {
            if (bv._segmentToVertex[i].start != ov._segmentToVertex[i].start ||
                bv._segmentToVertex[i].end != ov._segmentToVertex[i].end)
                postOk = 0;
        }
        check_cond(postOk, name, "post-fill tessellation mismatch");
    }
    mock_vgpath_free(&bv);
    mock_vgpath_free(&ov);
    free(bc.edges);
    free(oc.edges);
}

static void run_differential_suite(void) {
    O2AffineTransform id = {1, 0, 0, 1, 0, 0};
    O2AffineTransform scale2 = {2, 0, 0, 2, 10, 20};
    O2AffineTransform rot = {0.8, 0.6, -0.6, 0.8, 5, -3};
    O2AffineTransform huge = {10, 0, 0, 10, 0, 0};
    O2AffineTransform tiny = {0.05, 0, 0, 0.05, 0, 0};
    O2AffineTransform sing = {0, 0, 0, 0, 10, 10};
    O2Path p;

    path_init(&p); run_diff("empty", &p, id, 0);
    path_move(&p, 10, 20); run_diff("single_move", &p, id, 0);
    path_line(&p, 10, 20); path_close(&p); run_diff("move_zero_line_close", &p, id, 0);
    path_free(&p);

    path_init(&p); path_line(&p, 10, 20); path_line(&p, 30, 40);
    run_diff("leading_lineto_no_move", &p, id, 0); path_free(&p);

    path_init(&p); path_quad(&p, 10, 20, 30, 5);
    run_diff("leading_quad_no_move", &p, scale2, 0); path_free(&p);

    path_init(&p); path_cubic(&p, 5, 15, 25, 20, 30, 5);
    run_diff("leading_cubic_no_move", &p, scale2, 0); path_free(&p);

    path_init(&p); path_close(&p); path_line(&p, 12, 34);
    run_diff("leading_close_then_line", &p, id, 0); path_free(&p);

    path_init(&p);
    path_move(&p, 1, 2); path_move(&p, 5, 6); path_line(&p, 15, 20);
    path_close(&p); path_line(&p, 25, 30);
    run_diff("consec_moves_and_close_then_line", &p, id, 0); path_free(&p);

    path_init(&p);
    path_move(&p, 5, 5); path_line(&p, 50, 5);
    path_line(&p, 50, 30); path_line(&p, 5, 30); path_close(&p);
    run_diff("rect_id", &p, id, 0);
    run_diff("rect_rot", &p, rot, 0);
    run_diff("rect_pretess", &p, rot, 1);
    path_free(&p);

    path_init(&p);
    path_move(&p, 0, 0); path_line(&p, 20, 0); path_line(&p, 10, 15);
    path_move(&p, 30, 5); path_line(&p, 40, 25); path_line(&p, 25, 20);
    run_diff("multi_subpath_implicit_close", &p, scale2, 0); path_free(&p);

    path_init(&p); build_rounded_rect(&p, 10, 10, 120, 36, 8);
    run_diff("rounded_rect_2x", &p, scale2, 0);
    run_diff("rounded_rect_huge", &p, huge, 0);
    run_diff("rounded_rect_tiny", &p, tiny, 0);
    run_diff("rounded_rect_singular", &p, sing, 0);
    run_diff("rounded_rect_pretess", &p, scale2, 1);
    path_free(&p);

    path_init(&p); build_glyph_cubics(&p, 32);
    run_diff("glyph_cubic_32_2x", &p, scale2, 0);
    run_diff("glyph_cubic_32_rot", &p, rot, 0); path_free(&p);

    path_init(&p); build_quad_glyph(&p, 24);
    run_diff("quad_glyph_24_2x", &p, scale2, 0);
    run_diff("quad_glyph_24_huge", &p, huge, 0); path_free(&p);

    path_init(&p);
    path_move(&p, 10, 10);
    path_quad(&p, 10, 10, 10, 10);
    path_cubic(&p, 10, 10, 10, 10, 10, 10);
    path_quad(&p, 20, 20, 30, 30);
    path_cubic(&p, 40, 40, 50, 50, 60, 60);
    path_close(&p);
    run_diff("degen_and_collinear_curves", &p, scale2, 0); path_free(&p);

    path_init(&p);
    path_move(&p, -0.0, 0.0); path_line(&p, 10.0, 20.0);
    path_line(&p, INFINITY, 5.0); path_close(&p);
    run_diff("inf_and_neg_zero", &p, id, 0); path_free(&p);

    path_init(&p);
    path_move(&p, 0, 0); path_line(&p, NAN, 10);
    path_cubic(&p, 1, 2, NAN, 4, 5, 6); path_close(&p);
    run_diff("nan_coords", &p, id, 0); path_free(&p);

    // Two VGPathFill calls with different transforms on same VGPath.
    path_init(&p); build_rounded_rect(&p, 0, 0, 40, 20, 5);
    VGPath ov;
    O2Context_builtin c1 = {NULL, 0, 0, 1}, c2 = {NULL, 0, 0, 1};
    O2Context_builtin bc2 = {NULL, 0, 0, 1};
    VGPath bv2;
    mock_vgpath_init_opt(&ov, &p);
    mock_vgpath_init_base(&bv2, &p);
    opt_VGPathFill(&ov, scale2, &c1);
    opt_VGPathFill(&ov, rot, &c2);
    base_VGPathFill(&bv2, rot, &bc2);
    int twoOk = (c2.count == bc2.count && ov._vertexCount == 0);
    check_cond(twoOk, "two_fills_diff_xform", "second fill must use new xform");
    mock_vgpath_free(&ov); mock_vgpath_free(&bv2);
    free(c1.edges); free(c2.edges); free(bc2.edges);

    // Pre-size proof on 32-line polyline.
    path_free(&p); path_init(&p); build_polyline(&p, 32);
    VGPath bv;
    mock_vgpath_init_base(&bv, &p);
    reset_alloc_counts();
    base_VGPathTessellateIfNeeded(&bv);
    size_t baseReallocs = gMockReallocs;
    mock_vgpath_free(&bv);
    mock_vgpath_init_opt(&ov, &p);
    reset_alloc_counts();
    opt_VGPathTessellateIfNeeded(&ov);
    size_t optReallocs = gMockReallocs;
    mock_vgpath_free(&ov);
    char det[128];
    snprintf(det, sizeof(det), "baseReallocs=%zu optReallocs=%zu",
             baseReallocs, optReallocs);
    check_cond(optReallocs <= 2 && optReallocs < baseReallocs,
               "presize_polyline_32", det);
    path_free(&p);
}

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t) ts.tv_sec * 1000000000ull + (uint64_t) ts.tv_nsec;
}

static void bench_fill(const char *name, O2Path *p, O2AffineTransform xf,
                       int iters, int isBase)
{
    O2Context_builtin ctx = {NULL, 0, 0, 0};
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        VGPath vp;
        if (isBase) { mock_vgpath_init_base(&vp, p); base_VGPathFill(&vp, xf, &ctx); }
        else { mock_vgpath_init_opt(&vp, p); opt_VGPathFill(&vp, xf, &ctx); }
        mock_vgpath_free(&vp);
    }
    uint64_t t1 = now_ns();
    printf("BENCH %s %.1f\n", name, (double) (t1 - t0) / (double) iters);
}

static void bench_tess(const char *name, O2Path *p, int iters, int isBase) {
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        VGPath vp;
        if (isBase) { mock_vgpath_init_base(&vp, p); base_VGPathTessellateIfNeeded(&vp); }
        else { mock_vgpath_init_opt(&vp, p); opt_VGPathTessellateIfNeeded(&vp); }
        mock_vgpath_free(&vp);
    }
    uint64_t t1 = now_ns();
    printf("BENCH %s %.1f\n", name, (double) (t1 - t0) / (double) iters);
}

static void run_bench_suite(void) {
    O2AffineTransform scale2 = {2, 0, 0, 2, 10, 20};
    O2Path rr, gc, qg, pl;
    path_init(&rr); build_rounded_rect(&rr, 10, 10, 120, 36, 8);
    path_init(&gc); build_glyph_cubics(&gc, 32);
    path_init(&qg); build_quad_glyph(&qg, 24);
    path_init(&pl); build_polyline(&pl, 64);

    bench_fill("base_fill_rounded_rect_2x", &rr, scale2, 200, 1);
    bench_fill("opt_fill_rounded_rect_2x", &rr, scale2, 200, 0);
    bench_fill("base_fill_glyph_cubic_32curves_2x", &gc, scale2, 50, 1);
    bench_fill("opt_fill_glyph_cubic_32curves_2x", &gc, scale2, 50, 0);
    bench_fill("base_fill_quad_curves_24_2x", &qg, scale2, 80, 1);
    bench_fill("opt_fill_quad_curves_24_2x", &qg, scale2, 80, 0);
    bench_fill("base_fill_polyline_64_edges", &pl, scale2, 200, 1);
    bench_fill("opt_fill_polyline_64_edges", &pl, scale2, 200, 0);
    bench_tess("base_tessellate_polyline_64_for_stroke", &pl, 200, 1);
    bench_tess("opt_tessellate_polyline_64_for_stroke", &pl, 200, 0);
    path_free(&rr); path_free(&gc); path_free(&qg); path_free(&pl);
}
#endif

static void run_oom_tests(void) {
    O2Path rr;
    path_init(&rr);
    build_rounded_rect(&rr, 0, 0, 80, 24, 6);
    for (int failAt = 0; failAt <= 3; failAt++) {
        VGPath vp;
        O2Point pt, tan;
        mock_vgpath_init_opt(&vp, &rr);
        reset_alloc_counts();
        gFailReallocAt = failAt;
        opt_VGPathTessellateIfNeeded(&vp);
        int midOk = (vp._vertexCount == 0);
        gFailReallocAt = 0;
        O2Float len = opt_VGPathGetLength(&vp, 0, 1);
        gFailReallocAt = 0;
        opt_VGPathGetPointAlong(&vp, 0, 1, 0.0, &pt, &tan);
        gFailReallocAt = -1;
        int ok = (midOk && vp._vertexCount == 0 && len == 0.0 && pt.x == 0.0 &&
                  tan.x == 1.0);
        char name[48];
        snprintf(name, sizeof(name), "oom_realloc_fail_at_%d", failAt);
        check_cond(ok, name, "OOM must leave _vertexCount == 0 safely");
        mock_vgpath_free(&vp);
    }
    path_free(&rr);
}

static void run_standalone_smoke(void) {
    O2AffineTransform scale2 = {2, 0, 0, 2, 0, 0};
    O2Path rr, pl;
    path_init(&rr); build_rounded_rect(&rr, 0, 0, 80, 24, 6);
    VGPath vp;
    O2Context_builtin ctx = {NULL, 0, 0, 1};
    mock_vgpath_init_opt(&vp, &rr);
    reset_alloc_counts();
    opt_VGPathFill(&vp, scale2, &ctx);
    check_cond(ctx.count > 0 && gMockMallocs == 0 && gMockReallocs == 0 &&
                       vp._vertexCount == 0,
               "standalone_zero_alloc_fill", "expected 0 allocs and edges > 0");
    opt_VGPathFill(NULL, scale2, &ctx);
    opt_VGPathTessellateIfNeeded(NULL);
    mock_vgpath_free(&vp);
    free(ctx.edges);
    path_free(&rr);

    path_init(&pl); build_polyline(&pl, 32);
    mock_vgpath_init_opt(&vp, &pl);
    reset_alloc_counts();
    opt_VGPathTessellateIfNeeded(&vp);
    check_cond(vp._vertexCount > 0 && gMockReallocs <= 2,
               "standalone_presize_tess", "expected <= 2 reallocs");
    mock_vgpath_free(&vp);
    path_free(&pl);
    run_oom_tests();
}

int main(int argc, char **argv) {
#ifdef HAVE_BASELINE
    if (argc > 1 && strcmp(argv[1], "--bench") == 0) { run_bench_suite(); return 0; }
#else
    (void) argc; (void) argv;
#endif
    run_standalone_smoke();
#ifdef HAVE_BASELINE
    run_differential_suite();
#endif
    printf("SUMMARY: PASS=%d FAIL=%d\n", gPass, gFail);
    return gFail == 0 ? 0 : 1;
}
