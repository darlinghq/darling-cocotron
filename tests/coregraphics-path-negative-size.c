// Copyright (C) 2026 Lubos Dolezel
//
// A rectangle with a negative width or height adds the same path as the normalized one: the same corners in the same
// order, so that it winds the same way. A second rectangle would otherwise cut a hole into the first one.
// Observed on macOS 26.7.3 for every function below.
// CFLAGS: -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

typedef struct { int count; struct { int type; double c[6]; } e[64]; } Elements;

static int failures;

static void collect(void *info, const CGPathElement *element) {
    static const int points[] = { 1, 1, 2, 3, 0 };
    Elements *all = info;
    if (all->count == 64)
        return;
    all->e[all->count].type = element->type;
    for (int i = 0; i < points[element->type]; i++) {
        all->e[all->count].c[2 * i] = element->points[i].x;
        all->e[all->count].c[2 * i + 1] = element->points[i].y;
    }
    all->count++;
}

enum { RECT, RECTS, ELLIPSE, ROUNDED, CREATE_RECT, CREATE_ELLIPSE, CREATE_ROUNDED, CONTEXT_RECT, CONTEXT_RECTS, CONTEXT_ELLIPSE, KINDS };
static const char *names[] = { "AddRect", "AddRects", "AddEllipseInRect", "AddRoundedRect", "CreateWithRect", "CreateWithEllipseInRect",
                               "CreateWithRoundedRect", "ContextAddRect", "ContextAddRects", "ContextAddEllipseInRect" };

static Elements elements(int kind, CGRect rect, const CGAffineTransform *m) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathRef made = NULL;
    CGContextRef context = NULL;
    if (kind >= CONTEXT_RECT) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        context = CGBitmapContextCreate(NULL, 64, 64, 8, 0, space, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (m)
            CGContextConcatCTM(context, *m);
    }
    switch (kind) {
        case RECT: CGPathAddRect(path, m, rect); break;
        case RECTS: CGPathAddRects(path, m, &rect, 1); break;
        case ELLIPSE: CGPathAddEllipseInRect(path, m, rect); break;
        case ROUNDED: CGPathAddRoundedRect(path, m, rect, 3, 2); break;
        case CREATE_RECT: made = CGPathCreateWithRect(rect, m); break;
        case CREATE_ELLIPSE: made = CGPathCreateWithEllipseInRect(rect, m); break;
        case CREATE_ROUNDED: made = CGPathCreateWithRoundedRect(rect, 3, 2, m); break;
        case CONTEXT_RECT: CGContextAddRect(context, rect); break;
        case CONTEXT_RECTS: CGContextAddRects(context, &rect, 1); break;
        case CONTEXT_ELLIPSE: CGContextAddEllipseInRect(context, rect); break;
    }
    if (context)
        made = CGContextCopyPath(context);
    Elements all = { 0 };
    if (made || kind < CREATE_RECT)
        CGPathApply(made ? made : path, &all, collect);
    CGPathRelease(made);
    CGPathRelease(path);
    CGContextRelease(context);
    return all;
}

static int same(const Elements *a, const Elements *b) {
    if (a->count != b->count)
        return 0;
    for (int i = 0; i < a->count; i++) {
        if (a->e[i].type != b->e[i].type)
            return 0;
        for (int k = 0; k < 6; k++)
            if (!(fabs(a->e[i].c[k] - b->e[i].c[k]) < 1e-6))
                return 0;
    }
    return 1;
}

static void report(int ok, const char *name, const char *what, const Elements *got) {
    printf("%s %s %s: %d elements", ok ? "ok  " : "FAIL", name, what, got->count);
    for (int i = 0; i < got->count && i < 2; i++)
        printf(" %d(%g %g)", got->e[i].type, got->e[i].c[0], got->e[i].c[1]);
    printf("\n");
    failures += !ok;
}

int main(void) {
    const CGAffineTransform moved = { 2, 0, 0, -1, 5, 40 };
    const CGRect plain = { { 10, 8 }, { 20, 12 } };
    const struct { const char *name; CGRect rect; } shapes[] = {
        { "negative width", { { 30, 8 }, { -20, 12 } } },
        { "negative height", { { 10, 20 }, { 20, -12 } } },
        { "both negative", { { 30, 20 }, { -20, -12 } } },
    };
    for (int kind = 0; kind < KINDS; kind++) {
        for (int t = 0; t < 2; t++) {
            const CGAffineTransform *m = t ? &moved : NULL;
            Elements want = elements(kind, plain, m);
            report(want.count >= 5, names[kind], t ? "plain, transformed" : "plain", &want);
            for (int s = 0; s < 3; s++) {
                Elements got = elements(kind, shapes[s].rect, m);
                report(same(&got, &want), names[kind], shapes[s].name, &got);
            }
        }
    }
    // Two overlapping rectangles, one of them with a negative height: the point in both is inside.
    CGMutablePathRef two = CGPathCreateMutable();
    CGPathAddRect(two, NULL, CGRectMake(0, 0, 20, 20));
    CGPathAddRect(two, NULL, CGRectMake(5, 15, 10, -10));
    int inside = CGPathContainsPoint(two, NULL, CGPointMake(10, 10), false);
    printf("%s overlap is filled\n", inside ? "ok  " : "FAIL");
    failures += !inside;
    CGPathRelease(two);
    // A width that is not a number is kept.
    Elements odd = elements(RECT, CGRectMake(10, 8, NAN, 12), NULL);
    report(odd.count == 5 && odd.e[0].c[0] == 10 && isnan(odd.e[1].c[0]) && isnan(odd.e[2].c[0]) && odd.e[3].c[0] == 10, "AddRect", "NaN width", &odd);
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
