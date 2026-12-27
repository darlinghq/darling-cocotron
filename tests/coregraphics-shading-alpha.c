// The alpha of the graphics state (CGContextSetAlpha) applies to gradients and shadings as it does to fills.
// Passes on macOS 26.7.3 (arm64).
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define W 40
#define H 10

static unsigned char pixels[W * H * 4];
static int failures;

static void check(const char *name, int x, int r, int g, int b, int a) {
    const unsigned char *p = pixels + (H / 2 * W + x) * 4;
    int ok = abs(p[0] - r) <= 8 && abs(p[1] - g) <= 8 && abs(p[2] - b) <= 8 && abs(p[3] - a) <= 8;

    printf("%s: %s at x=%d: %d,%d,%d,%d, expected %d,%d,%d,%d\n", ok ? "ok" : "FAIL", name, x, p[0], p[1], p[2], p[3],
           r, g, b, a);
    failures += !ok;
}

static void redToBlue(void *info, const CGFloat *in, CGFloat *out) {
    out[0] = 1 - in[0];
    out[1] = 0;
    out[2] = in[0];
    out[3] = 1;
}

static CGContextRef createContext(CGColorSpaceRef space, CGFloat alpha) {
    memset(pixels, 0, sizeof(pixels));
    CGContextRef context = CGBitmapContextCreate(pixels, W, H, 8, W * 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextSetAlpha(context, alpha);
    return context;
}

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat components[] = {1, 0, 0, 1, 0, 0, 1, 1}, locations[] = {0, 1};
    const CGFloat domain[] = {0, 1}, range[] = {0, 1, 0, 1, 0, 1, 0, 1};
    const CGFunctionCallbacks callbacks = {0, redToBlue, NULL};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 2);
    CGFunctionRef function = CGFunctionCreate(NULL, 1, domain, 4, range, &callbacks);
    CGShadingRef shading = CGShadingCreateAxial(space, CGPointMake(0, 0), CGPointMake(W, 0), function, true, true);
    CGContextRef context;

    context = createContext(space, 0.5);
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, 0), CGPointMake(W, 0), 0);
    check("linear gradient, alpha 0.5", 0, 128, 0, 0, 128);
    check("linear gradient, alpha 0.5", W / 2, 64, 0, 64, 128);
    check("linear gradient, alpha 0.5", W - 1, 0, 0, 128, 128);
    CGContextRelease(context);

    context = createContext(space, 0.5);
    CGContextDrawRadialGradient(context, gradient, CGPointMake(0, H / 2), 0, CGPointMake(0, H / 2), W, 0);
    check("radial gradient, alpha 0.5", 0, 128, 0, 0, 128);
    check("radial gradient, alpha 0.5", W / 2, 64, 0, 64, 128);
    CGContextRelease(context);

    context = createContext(space, 0.5);
    CGContextDrawShading(context, shading);
    check("shading, alpha 0.5", W / 2, 64, 0, 64, 128);
    CGContextRelease(context);

    context = createContext(space, 1);
    CGContextDrawShading(context, shading);
    check("shading, alpha 1", W / 2, 128, 0, 128, 255);
    CGContextRelease(context);

    context = createContext(space, 0);
    CGContextDrawShading(context, shading);
    check("shading, alpha 0", W / 2, 0, 0, 0, 0);
    CGContextRelease(context);

    CGShadingRelease(shading);
    CGFunctionRelease(function);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
