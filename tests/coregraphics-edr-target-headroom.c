// CFLAGS: -framework CoreGraphics
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

static int failures;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("FAIL line %d: %s\n", __LINE__, #cond);                     \
            failures++;                                                        \
        }                                                                      \
    } while (0)

int main(void) {
    CHECK(!CGContextSetEDRTargetHeadroom(NULL, 2.0f));
    CHECK(CGContextGetEDRTargetHeadroom(NULL) == 0.0f);

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    uint32_t pixels[4] = {0};
    CGContextRef ctx = CGBitmapContextCreate(pixels, 2, 2, 8, 8, cs,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    CHECK(ctx != NULL);
    if (ctx == NULL)
        return 1;

    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 1.0f);

    CHECK(CGContextSetEDRTargetHeadroom(ctx, 2.5f));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 2.5f);

    // GUESS: NaN and +INFINITY are unprobed on macOS; verify rejection while
    // current headroom differs from the 1.0f default.
    CHECK(!CGContextSetEDRTargetHeadroom(ctx, NAN));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 2.5f);

    CHECK(!CGContextSetEDRTargetHeadroom(ctx, INFINITY));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 2.5f);

    CGContextSaveGState(ctx);
    CHECK(CGContextSetEDRTargetHeadroom(ctx, 0.0f));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 0.0f);
    CGContextRestoreGState(ctx);
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 2.5f);

    CHECK(CGContextSetEDRTargetHeadroom(ctx, -3.0f));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 0.0f);

    CHECK(CGContextSetEDRTargetHeadroom(ctx, -INFINITY));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 0.0f);

    CHECK(CGContextSetEDRTargetHeadroom(ctx, -0.0f));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 0.0f);

    CHECK(CGContextSetEDRTargetHeadroom(ctx, 0.5f));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 1.0f);

    CHECK(CGContextSetEDRTargetHeadroom(ctx, 1.0f));
    CHECK(CGContextGetEDRTargetHeadroom(ctx) == 1.0f);

    CGContextRelease(ctx);
    if (failures == 0)
        printf("PASS: CGContext EDR target headroom\n");
    return failures != 0;
}
