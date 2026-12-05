// Copyright (C) 2026 Lubos Dolezel
//
// A dashed stroke with a huge extent and a small dash pattern draws the dashes
// that reach the bitmap, in bounded memory and time (macOS walks every dash:
// it takes seconds for a line of 1e8 and draws the same visible pattern).
//
// QUIRK part, not documented, observed on macOS 10.14.4 and 26.7.3 (x86_64 and
// i386; same on both): a dash pattern whose repetitions are shorter than one
// device pixel is stroked solid (0.45 on and 0.45 off, 0.5 on and 0.4 off, or
// 1e-9), while one pixel exactly (0.5 on and 0.5 off) still shows as partial
// coverage. The length that counts is the one on the bitmap (a scale of 10
// moves the boundary to 0.05 on and 0.05 off).
//
// Prints PASS or FAIL; exits non-zero on failure.
#include <CoreGraphics/CoreGraphics.h>
#include <mach/mach.h>
#include <pthread.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define W 200
#define H 100

// Gives up when the process grows past 1 GB: a dasher that stores every dash of
// a path that long would use many times that.
static void *watchdog(void *arg) {
    (void) arg;
    for (;;) {
        struct task_basic_info info;
        mach_msg_type_number_t n = TASK_BASIC_INFO_COUNT;
        task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t) &info, &n);
        if (info.resident_size > (1UL << 30)) {
            printf("FAIL: the process grew past 1 GB while dashing\n");
            fflush(stdout);
            _exit(2);
        }
        usleep(20000);
    }
    return NULL;
}

static int failures;

// Draws a horizontal line of the given extent centred on x = 100, 4 wide, with
// the pattern dash on, gap off; the scale is applied to the user space first.
static unsigned char *draw(double dash, double gap, double phase, double length,
                           int antialias, double scale, int cap) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    unsigned char *data = calloc(W * 4, H);
    CGContextRef ctx = CGBitmapContextCreate(data, W, H, 8, W * 4, space,
                                             kCGImageAlphaPremultipliedLast);
    CGFloat pattern[2] = { dash, gap };

    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    CGContextSetLineWidth(ctx, 4);
    CGContextSetShouldAntialias(ctx, antialias);
    CGContextSetLineCap(ctx, cap);
    CGContextScaleCTM(ctx, scale, scale);
    CGContextSetLineDash(ctx, phase, pattern, 2);
    CGContextMoveToPoint(ctx, (100 - length / 2) / scale, 50 / scale);
    CGContextAddLineToPoint(ctx, (100 + length / 2) / scale, 50 / scale);
    CGContextStrokePath(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return data;
}

static int alphaAt(const unsigned char *data, int x, int y) {
    return data[(y * W + x) * 4 + 3];
}

// The row through the middle of the line: the pixel at x is covered when the
// distance along the line, from the start of the path, falls in a dash.
static void checkPattern(const char *name, double dash, double gap,
                         double phase, double length) {
    unsigned char *data = draw(dash, gap, phase, length, 0, 1, kCGLineCapButt);
    double start = 100 - length / 2;
    int x, wrong = 0, row = H - 1 - 50;

    for (x = 0; x < W; x++) {
        double along = x + 0.5 - start + phase; // phase moves the pattern back
        double inPattern = along - (dash + gap) * floor(along / (dash + gap));
        int expected = inPattern < dash;
        int got = alphaAt(data, x, row) != 0;
        // pixels whose centre is within 0.5 of a dash boundary are not checked
        double edge = fabs(inPattern - dash);
        double edge2 = fmin(inPattern, dash + gap - inPattern);

        if (got != expected && edge > 0.51 && edge2 > 0.51)
            wrong++;
    }
    printf("%s: %d pixels of the row differ from the pattern\n", name, wrong);
    if (wrong) {
        failures++;
        printf("FAIL: %s does not follow the dash pattern\n", name);
    }
    free(data);
}

// The whole bitmap is covered where the line is, i.e. the stroke is solid.
static void checkSolid(const char *name, double dash, double gap, double length,
                       double scale) {
    unsigned char *data = draw(dash, gap, 0, length, 1, scale, kCGLineCapButt);
    int x, y, holes = 0;

    for (y = H - 1 - 51; y <= H - 1 - 48; y++)
        for (x = 0; x < W; x++)
            if (alphaAt(data, x, y) != 255)
                holes++;
    printf("%s: %d pixels of the line not fully covered\n", name, holes);
    if (holes) {
        failures++;
        printf("FAIL: %s is not solid\n", name);
    }
    free(data);
}

// The bitmap of a dashed rectangle with a corner on it; its extent is the side.
static unsigned char *drawRect(double side, double phase, int cap, int join,
                               int dots) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    unsigned char *data = calloc(W * 4, H);
    CGContextRef ctx = CGBitmapContextCreate(data, W, H, 8, W * 4, space,
                                             kCGImageAlphaPremultipliedLast);
    CGFloat pattern[2] = { dots ? 0 : 6, dots ? 10 : 4 };

    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    CGContextSetLineWidth(ctx, 5);
    CGContextSetLineCap(ctx, cap);
    CGContextSetLineJoin(ctx, join);
    CGContextSetLineDash(ctx, phase, pattern, 2);
    CGContextAddRect(ctx, CGRectMake(20, 20, side, side));
    CGContextStrokePath(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return data;
}

// The corner of a rectangle is drawn the same whether the rectangle ends in
// the bitmap or far outside it: the dashes, caps and joins that reach the
// bitmap do not depend on the rest of the path. (1e6 across: a float CGFloat
// holds no more.)
static void checkSameCorner(const char *name, double phase, int cap, int join,
                            int dots) {
    unsigned char *near = drawRect(2e3, phase, cap, join, dots);
    unsigned char *far = drawRect(1e6, phase, cap, join, dots);
    int i, wrong = 0, ink = 0;

    for (i = 0; i < W * H; i++) {
        if (near[i * 4 + 3] != far[i * 4 + 3])
            wrong++;
        if (near[i * 4 + 3])
            ink++;
    }
    printf("%s: %d of %d inked pixels differ\n", name, wrong, ink);
    if (wrong || !ink) {
        failures++;
        printf("FAIL: %s differs from the nearby rectangle\n", name);
    }
    free(near);
    free(far);
}

int main(void) {
    pthread_t thread;

    pthread_create(&thread, NULL, watchdog, NULL);

    // a pattern the bitmap shows, over extents from small to far beyond it
    checkPattern("extent 1e3, 5 on 5 off", 5, 5, 0, 1e3);
    checkPattern("extent 1e6, 5 on 5 off", 5, 5, 0, 1e6);
    checkPattern("extent 1e8, 5 on 5 off", 5, 5, 0, 1e8);
    checkPattern("extent 1e8, 5 on 5 off, phase 3", 5, 5, 3, 1e8);
    checkPattern("extent 1e8, 7 on 3 off", 7, 3, 0, 1e8);
    checkPattern("extent 1e7, 1 on 1 off", 1, 1, 0, 1e7);
    checkPattern("extent 2e5, 1.5 on 2.5 off", 1.5, 2.5, 0, 2e5);

    checkSameCorner("rectangle, butt caps, miter joins", 0, kCGLineCapButt,
                    kCGLineJoinMiter, 0);
    checkSameCorner("rectangle, round caps, round joins, phase 3.5", 3.5,
                    kCGLineCapRound, kCGLineJoinRound, 0);
    checkSameCorner("rectangle, square caps, bevel joins, phase 7", 7,
                    kCGLineCapSquare, kCGLineJoinBevel, 0);
    checkSameCorner("rectangle, dots (zero length dashes, round caps)", 0,
                    kCGLineCapRound, kCGLineJoinRound, 1);

    // QUIRK: patterns shorter than a device pixel are solid
    checkSolid("1e-9 on 1e-9 off, extent 1e9", 1e-9, 1e-9, 1e9, 1);
    checkSolid("0.001 on 0.001 off", 0.001, 0.001, 1e5, 1);
    checkSolid("0.45 on 0.45 off", 0.45, 0.45, 1e5, 1);
    checkSolid("0.5 on 0.4 off", 0.5, 0.4, 1e5, 1);
    checkSolid("0.6 on 0.1 off", 0.6, 0.1, 1e5, 1);
    checkSolid("0.04 on 0.04 off at scale 10", 0.04, 0.04, 1e5, 10);

    // a pattern of exactly one pixel is not solid: half coverage for 0.5 and 0.5
    {
        unsigned char *data = draw(0.5, 0.5, 0, 1e5, 1, 1, kCGLineCapButt);
        int a = alphaAt(data, 60, H - 1 - 50);

        printf("0.5 on 0.5 off: alpha %d\n", a);
        if (a < 64 || a > 192) {
            failures++;
            printf("FAIL: a pattern of one pixel is partly covered, not %d\n", a);
        }
        free(data);
        data = draw(0.05, 0.05, 0, 1e5, 1, 10, kCGLineCapButt);
        a = alphaAt(data, 60, H - 1 - 50);
        printf("0.05 on 0.05 off at scale 10: alpha %d\n", a);
        if (a < 64 || a > 192) {
            failures++;
            printf("FAIL: a pattern of one pixel on the bitmap is partly covered, not %d\n", a);
        }
        free(data);
    }

    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
