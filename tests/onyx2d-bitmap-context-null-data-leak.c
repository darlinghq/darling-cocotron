// Copyright (C) 2026 Lubos Dolezel
//
// A bitmap context made with no data of the caller's owns its pixels, and gives
// them back when it is released: making and releasing many of them, with and
// without drawing, must not grow the process (a 300x200 context holds 240 kB).
// Prints PASS or FAIL; exits non-zero on failure.
#include <CoreGraphics/CoreGraphics.h>
#include <mach/mach.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static long resident(void) {
    struct task_basic_info info;
    mach_msg_type_number_t n = TASK_BASIC_INFO_COUNT;

    task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t) &info, &n);
    return (long) info.resident_size;
}

// Makes rounds contexts; returns how much the process grew over the second
// half of them (the first half warms up the allocator).
static double growthMB(int rounds, int draw, int bytesPerRow) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    long mid = 0;
    int i;

    for (i = 0; i < rounds; i++) {
        CGContextRef ctx = CGBitmapContextCreate(
                NULL, 300, 200, 8, bytesPerRow, space,
                kCGImageAlphaPremultipliedLast);

        if (ctx == NULL) {
            printf("FAIL: no context\n");
            exit(1);
        }
        if (draw) {
            CGContextSetRGBFillColor(ctx, 1, 0, 0, 1);
            CGContextFillRect(ctx, CGRectMake(10, 10, 100, 100));
            CGContextSetRGBStrokeColor(ctx, 0, 0, 1, 1);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(20, 20, 150, 100));
            CGImageRef image = CGBitmapContextCreateImage(ctx);
            CGImageRelease(image);
        }
        CGContextRelease(ctx);
        if (i == rounds / 2)
            mid = resident();
    }
    CGColorSpaceRelease(space);
    return (resident() - mid) / 1048576.0;
}

int main(void) {
    int failures = 0;
    // 1500 rounds leave 170 MB behind when the pixels leak; the limit allows
    // for the allocator's own movements
    struct { const char *name; int draw, bytesPerRow; } cases[] = {
        { "no drawing", 0, 0 },
        { "drawing and an image from the context", 1, 0 },
        { "no drawing, a row of 1280 bytes", 0, 1280 },
    };
    int i;

    for (i = 0; i < 3; i++) {
        double growth = growthMB(1500, cases[i].draw, cases[i].bytesPerRow);

        printf("%s: grew %.1f MB over the second half\n", cases[i].name, growth);
        if (growth > 24) {
            failures++;
            printf("FAIL: %s: the pixels of released contexts are not given back\n",
                   cases[i].name);
        }
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
