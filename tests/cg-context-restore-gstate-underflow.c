// Copyright (C) 2026 Darling Developers
//
// CGContextRestoreGState must never pop the bottom graphics state on an
// unbalanced restore: the current state (CTM, drawing) stays intact and
// subsequent save/restore pairs continue to work.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;

static int near(CGFloat a, CGFloat b) {
    return fabs(a - b) < 1e-6;
}

static void expectCTM(const char *what, CGContextRef ctx, CGFloat a, CGFloat d, CGFloat tx, CGFloat ty) {
    CGAffineTransform m = CGContextGetCTM(ctx);
    if (!near(m.a, a) || !near(m.b, 0) || !near(m.c, 0) || !near(m.d, d) || !near(m.tx, tx) || !near(m.ty, ty)) {
        failures++;
        printf("FAIL %s: CTM = {%g, %g, %g, %g, %g, %g}, expected {%g, 0, 0, %g, %g, %g}\n",
               what, m.a, m.b, m.c, m.d, m.tx, m.ty, a, d, tx, ty);
    }
}

int main(void) {
    CGContextRestoreGState(NULL);

    unsigned char pixels[4 * 4 * 4];
    memset(pixels, 0, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, 4, 4, 8, 16, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (ctx == NULL) {
        printf("FAIL no bitmap context\n");
        return 1;
    }

    // 1. Unmatched restore on initial state must not pop it or crash.
    CGContextTranslateCTM(ctx, 10, 20);
    expectCTM("initial translate", ctx, 1, 1, 10, 20);
    CGContextRestoreGState(ctx);
    expectCTM("after unmatched restore on initial state", ctx, 1, 1, 10, 20);

    // 2. Balanced save/restore followed by extra unmatched restores.
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, 30, 40);
    expectCTM("inside save", ctx, 1, 1, 40, 60);
    CGContextRestoreGState(ctx);
    expectCTM("after matching restore", ctx, 1, 1, 10, 20);
    CGContextRestoreGState(ctx);
    CGContextRestoreGState(ctx);
    expectCTM("after two extra unmatched restores", ctx, 1, 1, 10, 20);

    // 3. Subsequent save/restore cycle and drawing remain functional.
    CGContextSaveGState(ctx);
    CGContextScaleCTM(ctx, 2, 2);
    expectCTM("after subsequent save+scale", ctx, 2, 2, 10, 20);
    CGContextRestoreGState(ctx);
    expectCTM("after subsequent restore", ctx, 1, 1, 10, 20);

    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, -10, -20);
    CGContextSetRGBFillColor(ctx, 1, 0, 0, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 4, 4));
    CGContextRestoreGState(ctx);

    if (pixels[0] < 200 || pixels[1] > 50 || pixels[2] > 50 || pixels[3] < 200) {
        failures++;
        printf("FAIL pixel (0,0) = {%u, %u, %u, %u}, expected opaque red\n",
               pixels[0], pixels[1], pixels[2], pixels[3]);
    }

    CGContextRelease(ctx);
    if (failures) {
        printf("FAILED (%d)\n", failures);
        return 1;
    }
    printf("PASS cg-context-restore-gstate-underflow\n");
    return 0;
}
