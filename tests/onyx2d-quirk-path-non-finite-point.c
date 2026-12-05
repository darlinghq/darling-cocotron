// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test. Not documented, observed on macOS 26.7.3 and 10.14.4 (x86_64 and
// i386, the same on all): building a path with a point that has a coordinate
// that is infinite or not a number.
//  - CGPathMoveToPoint, CGPathAddLineToPoint, and the end point of
//    CGPathAddQuadCurveToPoint and CGPathAddCurveToPoint: the element is
//    ignored, as if it had not been called. The control points of a curve are
//    not looked at and are kept.
//  - CGPathAddLines: the whole call is ignored if one point is.
//  - A transform with such a component: the same as a point that has one
//    (and CGPathCreateCopyByTransformingPath returns NULL).
//  - A line, a curve or a close on a path with no element yet is ignored (so
//    after a first move was ignored, the lines after it are too). The current
//    point of a path whose element was ignored is the one before.
//  - A rectangle or an ellipse is not looked at: it keeps its coordinates.
// A stroke of such a path paints what the finite elements draw.
// Prints PASS or FAIL; exits non-zero on failure.
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char text[2048];

static void collect(void *info, const CGPathElement *e) {
    char piece[160];
    int n = 0, i;

    switch (e->type) {
    case kCGPathElementMoveToPoint: strcpy(piece, "M"); n = 1; break;
    case kCGPathElementAddLineToPoint: strcpy(piece, "L"); n = 1; break;
    case kCGPathElementAddQuadCurveToPoint: strcpy(piece, "Q"); n = 2; break;
    case kCGPathElementAddCurveToPoint: strcpy(piece, "C"); n = 3; break;
    default: strcpy(piece, "Z"); break;
    }
    strcat(text, piece);
    for (i = 0; i < n; i++) {
        sprintf(piece, "(%g,%g)", e->points[i].x, e->points[i].y);
        strcat(text, piece);
    }
}

static const char *elements(CGPathRef path) {
    text[0] = 0;
    CGPathApply(path, NULL, collect);
    return text;
}

static int failures;

static void expect(const char *name, CGPathRef path, const char *expected) {
    const char *got = elements(path);

    if (strcmp(got, expected) != 0) {
        failures++;
        printf("FAIL: %s: elements \"%s\", expected \"%s\"\n", name, got, expected);
    }
}

#define NEW CGMutablePathRef p = CGPathCreateMutable()

static void checkValue(double v, const char *name) {
    char label[160], expected[400];

    {   NEW; // M L(v,20) L
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddLineToPoint(p, NULL, v, 20);
        CGPathAddLineToPoint(p, NULL, 50, 50);
        sprintf(label, "%s: a line to a bad x is ignored", name);
        expect(label, p, "M(10,10)L(50,50)"); }
    {   NEW;
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddLineToPoint(p, NULL, 20, v);
        CGPathAddLineToPoint(p, NULL, 50, 50);
        sprintf(label, "%s: a line to a bad y is ignored", name);
        expect(label, p, "M(10,10)L(50,50)"); }
    {   NEW; // the bad move leaves no current point: the lines after it go
        CGPathMoveToPoint(p, NULL, v, 10);
        CGPathAddLineToPoint(p, NULL, 20, 20);
        CGPathAddLineToPoint(p, NULL, 50, 50);
        sprintf(label, "%s: a bad first move leaves the path empty", name);
        expect(label, p, "");
        if (!CGPathIsEmpty(p)) { failures++; printf("FAIL: %s: not empty\n", label); } }
    {   NEW;
        CGPathAddLineToPoint(p, NULL, 20, 20);
        CGPathAddCurveToPoint(p, NULL, 1, 1, 2, 2, 3, 3);
        CGPathAddQuadCurveToPoint(p, NULL, 1, 1, 3, 3);
        CGPathCloseSubpath(p);
        sprintf(label, "%s: lines, curves and close on an empty path", name);
        expect(label, p, ""); }
    {   NEW;
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddLineToPoint(p, NULL, v, 20);
        CGPathCloseSubpath(p);
        sprintf(label, "%s: move, bad line, close", name);
        expect(label, p, "M(10,10)Z"); }
    {   NEW; // a bad move after a good one leaves the current point where it was
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddLineToPoint(p, NULL, 20, 20);
        CGPathMoveToPoint(p, NULL, v, 5);
        CGPathAddLineToPoint(p, NULL, 30, 30);
        sprintf(label, "%s: a bad second move", name);
        expect(label, p, "M(10,10)L(20,20)L(30,30)"); }
    {   NEW;
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddLineToPoint(p, NULL, 20, 20);
        CGPathCloseSubpath(p);
        CGPathAddLineToPoint(p, NULL, v, 30);
        CGPathAddLineToPoint(p, NULL, 40, 40);
        sprintf(label, "%s: a bad line after a close", name);
        expect(label, p, "M(10,10)L(20,20)ZL(40,40)"); }
    {   NEW; // curves: only the end point counts
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddQuadCurveToPoint(p, NULL, 20, 20, 30, v);
        CGPathAddCurveToPoint(p, NULL, 1, 2, 3, 4, v, 6);
        sprintf(label, "%s: curves to a bad end point are ignored", name);
        expect(label, p, "M(10,10)"); }
    {   NEW;
        CGPathMoveToPoint(p, NULL, 10, 10);
        CGPathAddQuadCurveToPoint(p, NULL, v, 20, 30, 30);
        CGPathAddCurveToPoint(p, NULL, 1, v, 3, 4, 5, 6);
        sprintf(expected, "M(10,10)Q(%g,20)(30,30)C(1,%g)(3,4)(5,6)", v, v);
        sprintf(label, "%s: bad control points are kept", name);
        expect(label, p, expected); }
    {   NEW; // a whole list of lines
        CGPoint points[3] = { { 10, 10 }, { v, 20 }, { 30, 30 } };
        CGPathAddLines(p, NULL, points, 3);
        sprintf(label, "%s: AddLines with a bad point is ignored", name);
        expect(label, p, ""); }
    {   NEW;
        CGPoint points[3] = { { v, 10 }, { 20, 20 }, { 30, 30 } };
        CGPathMoveToPoint(p, NULL, 1, 1);
        CGPathAddLines(p, NULL, points, 3);
        sprintf(label, "%s: AddLines with a bad first point is ignored", name);
        expect(label, p, "M(1,1)"); }
    {   NEW; // rectangles and ellipses keep what they are given
        CGPathAddRect(p, NULL, CGRectMake(10, 10, v, 20));
        sprintf(label, "%s: a rectangle with a bad width is kept", name);
        if (CGPathIsEmpty(p)) { failures++; printf("FAIL: %s: empty\n", label); } }
    {   CGAffineTransform t = CGAffineTransformMake(1, 0, 0, 1, v, 0);
        CGMutablePathRef q = CGPathCreateMutable();
        NEW;
        CGPathMoveToPoint(q, NULL, 10, 10);
        CGPathAddLineToPoint(q, NULL, 20, 20);
        CGPathMoveToPoint(p, &t, 10, 10);
        CGPathAddLineToPoint(p, &t, 20, 20);
        sprintf(label, "%s: a bad transform ignores the move and line", name);
        expect(label, p, "");
        CGPathAddPath(p, &t, q);
        sprintf(label, "%s: a bad transform ignores AddPath", name);
        expect(label, p, "");
        CGPathRef copy = CGPathCreateCopyByTransformingPath(q, &t);
        if (copy != NULL) {
            failures++;
            printf("FAIL: %s: a copy was made with a bad transform\n", name);
            CGPathRelease(copy);
        }
        CGPathRelease(q); }
}

static unsigned char *strokeOf(int withBadPoint) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    unsigned char *data = calloc(64 * 4, 64);
    CGContextRef ctx = CGBitmapContextCreate(data, 64, 64, 8, 64 * 4, space,
                                             kCGImageAlphaPremultipliedLast);

    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    CGContextSetLineWidth(ctx, 3);
    CGContextMoveToPoint(ctx, 10, 10);
    if (withBadPoint)
        CGContextAddLineToPoint(ctx, NAN, 20);
    CGContextAddLineToPoint(ctx, 50, 50);
    CGContextStrokePath(ctx);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return data;
}

int main(void) {
    const double values[3] = { NAN, INFINITY, -INFINITY };
    const char *names[3] = { "nan", "+inf", "-inf" };
    int i;

    for (i = 0; i < 3; i++)
        checkValue(values[i], names[i]);

    // through a context: the path it keeps
    {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, 64, 64, 8, 0, space,
                                                 kCGImageAlphaPremultipliedLast);
        CGPathRef path;

        CGContextMoveToPoint(ctx, 10, 10);
        CGContextAddLineToPoint(ctx, NAN, 20);
        CGContextAddLineToPoint(ctx, 50, 50);
        path = CGContextCopyPath(ctx);
        expect("context: a line to a bad point is ignored", path, "M(10,10)L(50,50)");
        CGPathRelease(path);
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, INFINITY, 10);
        CGContextAddLineToPoint(ctx, 20, 20);
        if (!CGContextIsPathEmpty(ctx)) {
            failures++;
            printf("FAIL: context: a bad first move left a path\n");
        }
        CGContextRelease(ctx);
        CGColorSpaceRelease(space);
    }

    // drawn: the stroke is that of the finite elements
    {
        unsigned char *good = strokeOf(0), *bad = strokeOf(1);

        if (memcmp(good, bad, 64 * 4 * 64) != 0) {
            failures++;
            printf("FAIL: a stroke with an ignored point is not the stroke without it\n");
        }
        free(good);
        free(bad);
    }

    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
