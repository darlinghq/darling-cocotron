// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// CGContextReplacePathWithStrokedPath replaces the current path with the outline of its stroke: a fill of the
// result covers what a stroke of the original path covers.
// https://developer.apple.com/documentation/coregraphics/cgcontext/replacepathwithstrokedpath()
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SIDE = 100 };
static int failures;

static void check(int ok, const char *label) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", label);
    failures += !ok;
}

static CGContextRef create(unsigned char *pixels) {
    memset(pixels, 0, SIDE * SIDE * 4);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(pixels, SIDE, SIDE, 8, SIDE * 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextSetRGBStrokeColor(c, 1, 0, 0, 1);
    return c;
}

typedef void (*Setup)(CGContextRef c);

static void corner(CGContextRef c) {
    CGContextMoveToPoint(c, 20, 20);
    CGContextAddLineToPoint(c, 70, 25);
    CGContextAddLineToPoint(c, 60, 75);
}
static void plain(CGContextRef c) { CGContextSetLineWidth(c, 10); corner(c); }
static void rounded(CGContextRef c) {
    CGContextSetLineWidth(c, 14);
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    corner(c);
}
static void dashed(CGContextRef c) {
    const CGFloat lengths[] = {12, 6};
    CGContextSetLineWidth(c, 8);
    CGContextSetLineDash(c, 4, lengths, 2);
    corner(c);
}
static void scaled(CGContextRef c) {
    CGContextTranslateCTM(c, 10, 90);
    CGContextScaleCTM(c, 2, -0.8);
    CGContextSetLineWidth(c, 8);
    CGContextMoveToPoint(c, 5, 10);
    CGContextAddLineToPoint(c, 35, 10);
    CGContextAddLineToPoint(c, 35, 80);
}
static void curved(CGContextRef c) {
    CGContextSetLineWidth(c, 9);
    CGContextAddEllipseInRect(c, CGRectMake(20, 25, 60, 50));
}

static void small_miter_limit(CGContextRef c) {
    CGContextSetMiterLimit(c, 0.5);
    plain(c);
}

static void compare(Setup setup, const char *label) {
    static unsigned char stroked[SIDE * SIDE * 4], filled[SIDE * SIDE * 4];
    CGContextRef c = create(stroked);
    setup(c);
    CGContextStrokePath(c);
    CGContextRelease(c);
    c = create(filled);
    setup(c);
    CGContextReplacePathWithStrokedPath(c);
    CGContextFillPath(c);
    CGContextRelease(c);
    int covered = 0, different = 0;
    for (int i = 3; i < SIDE * SIDE * 4; i += 4) {
        covered += stroked[i] > 127;
        // The edges are smoothed in slightly different ways; a pixel that is wrong is off by more.
        different += abs(stroked[i] - filled[i]) > 64;
    }
    char text[160];
    snprintf(text, sizeof(text), "%s: %d pixels covered, %d different", label, covered, different);
    check(covered > 200 && different <= covered / 50, text);
}

int main(void) {
    compare(plain, "a line with a corner");
    compare(rounded, "round caps and joins");
    compare(dashed, "dashes");
    compare(scaled, "a line in a scaled and flipped space");
    compare(curved, "an ellipse");
    compare(small_miter_limit, "a miter limit below 1");

    static unsigned char pixels[SIDE * SIDE * 4];
    CGContextRef c = create(pixels);
    CGContextSetLineWidth(c, 10);
    CGContextMoveToPoint(c, 10, 50);
    CGContextAddLineToPoint(c, 90, 50);
    CGContextReplacePathWithStrokedPath(c);
    CGContextClip(c);
    CGContextFillRect(c, CGRectMake(0, 0, SIDE, SIDE));
    check(pixels[(50 * SIDE + 50) * 4 + 3] == 255 && pixels[(20 * SIDE + 50) * 4 + 3] == 0, "the outline as a clip");
    CGContextRelease(c);

    c = create(pixels);
    CGContextReplacePathWithStrokedPath(c);
    check(CGContextIsPathEmpty(c), "without a path there is nothing to replace");
    CGContextRelease(c);

    printf(failures ? "FAILED: %d\n" : "PASS: coregraphics-context-stroked-path\n", failures);
    return failures != 0;
}
