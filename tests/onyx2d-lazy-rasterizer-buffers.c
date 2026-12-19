/*
 * Copyright (C) 2026 Darling Team
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Guest test: creating a bitmap context without rasterizing paths must not
// eagerly allocate a width * MAX_SAMPLES winding buffer (both memory footprint
// of live wide contexts and best-of-5 creation latency must stay bounded), and
// lazy allocation/growth of _winding, _windingCarry, and _increase must still
// produce exact pixels across growing X extents, clipped right-edge boundaries
// (scanx == xlimit - 1), asymmetric buffer growth, antialias quality changes,
// fill rules, and empty/off-canvas paths.
#include <CoreGraphics/CoreGraphics.h>
#include <mach/mach.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

static int failures = 0;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

static double now_ms(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec * 1000.0 + tv.tv_usec / 1000.0;
}

static void taskMemMB(double *virtMB, double *resMB) {
    struct task_basic_info info;
    mach_msg_type_number_t count = TASK_BASIC_INFO_COUNT;
    memset(&info, 0, sizeof(info));
    task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t) &info, &count);
    *virtMB = info.virtual_size / 1048576.0;
    *resMB = info.resident_size / 1048576.0;
}

static double bestMicrosPerCreate(size_t w, uint8_t *buf, int n, int rounds) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    double best = 1e18;
    for (int r = 0; r < rounds; r++) {
        double t0 = now_ms();
        for (int i = 0; i < n; i++) {
            CGContextRef ctx = CGBitmapContextCreate(
                    buf, w, 1, 8, w * 4, space, kCGImageAlphaPremultipliedLast);
            CGContextRelease(ctx);
        }
        double us = (now_ms() - t0) * 1000.0 / n;
        if (us < best)
            best = us;
    }
    CGColorSpaceRelease(space);
    return best;
}

static uint32_t pixelAt(const uint8_t *buf, size_t w, size_t h, size_t x, size_t y) {
    // CoreGraphics y=0 is bottom row; bitmap row 0 is top row.
    size_t row = (h - 1 - y) * w * 4;
    size_t off = row + x * 4;
    return ((uint32_t) buf[off] << 24) | ((uint32_t) buf[off + 1] << 16) |
           ((uint32_t) buf[off + 2] << 8) | (uint32_t) buf[off + 3];
}

int main(void) {
    // 1. Live memory footprint: holding 64 wide 4096x1 contexts with caller
    //    storage must not eagerly reserve 64 * 4 MB = 256 MB for _winding.
    uint8_t *buf = calloc(4096 * 4, 1);
    CHECK(buf != NULL, "calloc scratch row");

    // Warm up one-time initialization.
    bestMicrosPerCreate(16, buf, 10, 1);

    double virtBefore = 0.0, resBefore = 0.0;
    double virtAfter = 0.0, resAfter = 0.0;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    enum { LIVE_CTXS = 64 };
    CGContextRef live[LIVE_CTXS];
    taskMemMB(&virtBefore, &resBefore);
    for (int i = 0; i < LIVE_CTXS; i++) {
        live[i] = CGBitmapContextCreate(
                buf, 4096, 1, 8, 4096 * 4, space, kCGImageAlphaPremultipliedLast);
        CHECK(live[i] != NULL, "create live 4096x1 context");
    }
    taskMemMB(&virtAfter, &resAfter);
    for (int i = 0; i < LIVE_CTXS; i++)
        CGContextRelease(live[i]);
    double virtDelta = virtAfter - virtBefore;
    double resDelta = resAfter - resBefore;
    printf("BENCH 64 live 4096x1 contexts: virt +%.1f MB, res +%.1f MB\n",
           virtDelta, resDelta);
    CHECK(virtDelta < 64.0, "64 live 4096x1 contexts must reserve < 64 MB virtual");
    CHECK(resDelta < 32.0, "64 live 4096x1 contexts must use < 32 MB resident");

    // 2. Best-of-5 creation latency must not scale linearly with width * MAX_SAMPLES.
    double smallUs = bestMicrosPerCreate(16, buf, 200, 5);
    double wideUs = bestMicrosPerCreate(4096, buf, 200, 5);
    double ratio = (smallUs > 0.0) ? (wideUs / smallUs) : 999.0;
    printf("BENCH create 16x1: %.1f us; 4096x1: %.1f us (ratio %.2f)\n",
           smallUs, wideUs, ratio);
    CHECK(ratio < 4.0, "4096x1 context creation must be < 4x slower than 16x1");
    free(buf);

    // 3. Rasterizer correctness across lazy allocation, asymmetric growth,
    //    clipped right-edge (scanx == xlimit - 1), quality changes, fill rules,
    //    and empty / far-negative paths.
    const size_t W = 1024, H = 32;
    uint8_t *img = calloc(W * H * 4, 1);
    CHECK(img != NULL, "calloc test image");
    CGContextRef ctx = CGBitmapContextCreate(
            img, W, H, 8, W * 4, space, kCGImageAlphaPremultipliedLast);
    CHECK(ctx != NULL, "create 1024x32 context");

    // Empty path, off-left path, and huge negative-X path before any real fill.
    CGContextFillPath(ctx);
    CGContextAddRect(ctx, CGRectMake(-20, 4, 10, 10));
    CGContextFillPath(ctx);
    CGContextAddRect(ctx, CGRectMake(-1e20, 4, 100, 10));
    CGContextFillPath(ctx);
    CHECK(pixelAt(img, W, H, 0, 8) == 0x00000000, "empty/off-left paths paint nothing");

    // Asymmetric growth: first fill narrow with antialiasing ON (small _increase,
    // larger _winding/_windingCarry), then fill wide with antialiasing OFF (grows
    // _increase independently while _winding/_windingCarry stay big enough).
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetRGBFillColor(ctx, 1, 0, 0, 1);
    CGContextAddRect(ctx, CGRectMake(4, 4, 8, 8));
    CGContextFillPath(ctx);
    CHECK(pixelAt(img, W, H, 8, 8) == 0xFF0000FF, "narrow antialiased rect is red");

    CGContextSetShouldAntialias(ctx, false);
    CGContextSetRGBFillColor(ctx, 0, 1, 1, 1);
    CGContextAddRect(ctx, CGRectMake(200, 4, 16, 8));
    CGContextFillPath(ctx);
    CHECK(pixelAt(img, W, H, 208, 8) == 0x00FFFFFF, "wide aliased rect is cyan");
    CHECK(pixelAt(img, W, H, 20, 8) == 0x00000000, "gap between rects is clear");

    // Clipped right-edge fill extending past W: forces xlimit == W and scanx == W - 1.
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetRGBFillColor(ctx, 0, 1, 0, 1);
    CGContextAddRect(ctx, CGRectMake(1000, 4, 40, 16));
    CGContextFillPath(ctx);
    CHECK(pixelAt(img, W, H, 1008, 12) == 0x00FF00FF, "right-edge rect interior is green");
    CHECK(pixelAt(img, W, H, W - 1, 12) == 0x00FF00FF, "rightmost pixel (W-1) is green");
    CHECK(pixelAt(img, W, H, 995, 12) == 0x00000000, "left of right rect is clear");

    // Even-odd nested rects in middle (exercises winding carry + hole).
    CGContextSetRGBFillColor(ctx, 0, 0, 1, 1);
    CGContextAddRect(ctx, CGRectMake(400, 2, 24, 24));
    CGContextAddRect(ctx, CGRectMake(408, 10, 8, 8));
    CGContextEOFillPath(ctx);
    CHECK(pixelAt(img, W, H, 404, 14) == 0x0000FFFF, "even-odd outer ring is blue");
    CHECK(pixelAt(img, W, H, 412, 14) == 0x00000000, "even-odd inner hole is clear");

    // Fractional-edge triangle (exercises partial-row windingCarry).
    CGContextSetRGBFillColor(ctx, 1, 1, 0, 1);
    CGContextMoveToPoint(ctx, 600.25, 4.25);
    CGContextAddLineToPoint(ctx, 620.75, 4.25);
    CGContextAddLineToPoint(ctx, 610.5, 24.75);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CHECK(pixelAt(img, W, H, 610, 10) == 0xFFFF00FF, "triangle interior is yellow");
    CHECK(pixelAt(img, W, H, 625, 10) == 0x00000000, "outside triangle is clear");

    // Prior pixels undisturbed.
    CHECK(pixelAt(img, W, H, 8, 8) == 0xFF0000FF, "left rect still red");
    CHECK(pixelAt(img, W, H, 208, 8) == 0x00FFFFFF, "cyan rect still cyan");
    CHECK(pixelAt(img, W, H, W - 1, 12) == 0x00FF00FF, "rightmost pixel still green");

    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    free(img);

    if (failures != 0) {
        fprintf(stderr, "FAILED: %d check(s) failed\n", failures);
        return 1;
    }
    printf("PASS: onyx2d-lazy-rasterizer-buffers\n");
    return 0;
}
