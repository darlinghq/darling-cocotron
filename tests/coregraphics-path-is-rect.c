// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// Which paths CGPathIsRect() takes for a rectangle, and the rectangle that it reports. Observed on macOS 26.7.3.
// Usage: coregraphics-path-is-rect
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;

// M x,y moves, L x,y adds a line, Z closes
static CGPathRef make(const char *text) {
    CGMutablePathRef path = CGPathCreateMutable();
    double x, y;
    char kind;
    int used;
    while (sscanf(text, " %c%n", &kind, &used) == 1) {
        text += used;
        if (kind == 'Z') {
            CGPathCloseSubpath(path);
            continue;
        }
        if (sscanf(text, "%lf,%lf%n", &x, &y, &used) != 2) {
            printf("FAIL cannot read %s\n", text);
            exit(1);
        }
        text += used;
        if (kind == 'M')
            CGPathMoveToPoint(path, NULL, x, y);
        else
            CGPathAddLineToPoint(path, NULL, x, y);
    }
    return path;
}

static void expect(CGPathRef path, bool want, CGRect frame, const char *what) {
    CGRect got = CGRectMake(-7, -7, -7, -7);
    bool answer = CGPathIsRect(path, &got);
    // compared by member: CGRectEqualToRect() ignores the sign of a size
    CGRect expected = want ? frame : CGRectMake(-7, -7, -7, -7);
    bool ok = answer == want && CGPathIsRect(path, NULL) == want && got.origin.x == expected.origin.x &&
              got.origin.y == expected.origin.y && got.size.width == expected.size.width &&
              got.size.height == expected.size.height;
    printf("%s %s: %d, %g %g %g %g\n", ok ? "ok  " : "FAIL", what, answer, got.origin.x, got.origin.y, got.size.width,
           got.size.height);
    failures += !ok;
    CGPathRelease(path);
}

int main(void) {
    const CGRect frame = CGRectMake(1, 2, 10, 20);
    static const char *yes[] = {
        "M1,2 L11,2 L11,22 L1,22 Z",      "M1,2 L1,22 L11,22 L11,2 Z", "M11,22 L1,22 L1,2 L11,2 Z",
        "M11,2 L1,2 L1,22 L11,22 Z",      "M1,22 L11,22 L11,2 L1,2 Z", "M1,2 L11,2 L11,22 L1,22 L1,2 Z",
        "M5,5 M1,2 L11,2 L11,22 L1,22 Z", "M1,2 L11,2 L11,22 L1,22 Z Z",
    };
    static const char *no[] = {
        "M1,2 L11,2 L11,22 L1,22",           "M1,2 L11,2 L11,22 L1,22 L1,2",
        "M1,2 L11,2 L11,22 L1,22 L1,3 Z",    "M1,2 L11,2 L11,22 Z",
        "M1,2 L6,2 L11,2 L11,22 L1,22 Z",    "M1,2 L11,2 L11,22 L1,22 Z M5,5",
        "M1,2 L11,2 L11,22 L1,22 L1,22 Z",   "M1,2 L11,2 L11,22 L2,22 Z",
        "M1,2 L11,2 L1,22 L11,22 Z",         "M6,1 L11,6 L6,11 L1,6 Z",
        "M1,2 L11,2 L11,22 L1,22 L1,2 L11,2", "M1,2",
    };
    for (size_t i = 0; i < sizeof(yes) / sizeof(yes[0]); i++)
        expect(make(yes[i]), true, frame, yes[i]);
    for (size_t i = 0; i < sizeof(no) / sizeof(no[0]); i++)
        expect(make(no[i]), false, frame, no[i]);
    expect(CGPathCreateMutable(), false, frame, "empty path");
    expect(CGPathCreateWithRect(frame, NULL), true, frame, "CGPathCreateWithRect");
    expect(CGPathCreateWithRect(CGRectMake(11, 22, -10, -20), NULL), true, frame, "the same with a negative size");
    expect(CGPathCreateWithRect(CGRectMake(1, 2, 10, 0), NULL), true, CGRectMake(1, 2, 10, 0), "no height");
    CGMutablePathRef null = CGPathCreateMutable();
    CGPathAddRect(null, NULL, CGRectNull);
    expect(null, true, CGRectMake(INFINITY, INFINITY, 0, 0), "CGRectNull");
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
