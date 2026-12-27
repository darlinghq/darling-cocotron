// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// A move that follows a move takes its place, also when a rectangle or an ellipse brings it; lines and paths that are
// added keep the move before them. The box of an empty path is the null rectangle. Observed on macOS 26.7.3.
// Usage: coregraphics-path-moves
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

static int failures;

typedef struct {
    char types[32], first[32];
    int count;
} Seen;

static void see(void *info, const CGPathElement *e) {
    Seen *s = info;
    if (s->count == 0 && e->type == kCGPathElementMoveToPoint)
        snprintf(s->first, sizeof(s->first), "%g,%g", e->points[0].x, e->points[0].y);
    if (s->count < 31)
        s->types[s->count++] = '0' + e->type;
}

static void expect(CGPathRef path, const char *types, const char *first, const char *what) {
    Seen s = { { 0 }, { 0 }, 0 };
    if (path)
        CGPathApply(path, &s, see);
    int ok = strcmp(s.types, types) == 0 && strcmp(s.first, first) == 0;
    printf("%s %s: %s from %s\n", ok ? "ok  " : "FAIL", what, s.types, s.first);
    failures += !ok;
    CGPathRelease(path);
}

// one less for each element that is a move to (1, 2) or a line to (3, 4)
static void countWrong(void *info, const CGPathElement *e) {
    double x = e->type == kCGPathElementMoveToPoint ? 1 : 3;
    if (e->type <= kCGPathElementAddLineToPoint && e->points[0].x == x && e->points[0].y == x + 1)
        --*(int *)info;
}

static CGMutablePathRef moved(double x, double y) {
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, x, y);
    return p;
}

int main(void) {
    CGMutablePathRef p = moved(1, 2);
    CGPathRef copy = CGPathCreateCopy(p);
    CGPathMoveToPoint(p, NULL, 3, 4);
    expect(copy, "0", "1,2", "a copy taken before the second move");
    CGPathAddLineToPoint(p, NULL, 5, 6);
    CGRect box = CGPathGetBoundingBox(p);
    int ok = CGRectEqualToRect(box, CGRectMake(3, 4, 2, 2));
    printf("%s the box leaves out the first move\n", ok ? "ok  " : "FAIL");
    failures += !ok;
    expect(p, "01", "3,4", "move, move, line");

    p = moved(1, 2);
    CGPathCloseSubpath(p);
    CGPathMoveToPoint(p, NULL, 3, 4);
    expect(p, "040", "1,2", "move, close, move");
    p = moved(1, 2);
    CGPathAddRect(p, NULL, CGRectMake(0, 0, 4, 4));
    expect(p, "01114", "0,0", "move, rectangle");
    p = moved(9, 9);
    CGPathAddEllipseInRect(p, NULL, CGRectMake(0, 0, 4, 4));
    Seen s = { { 0 }, { 0 }, 0 };
    CGPathApply(p, &s, see);
    ok = strcmp(s.types, "033334") == 0 && strcmp(s.first, "9,9") != 0;
    printf("%s move, ellipse: %s\n", ok ? "ok  " : "FAIL", s.types);
    failures += !ok;
    CGPathRelease(p);

    p = moved(1, 2);
    const CGPoint line[2] = { { 3, 3 }, { 4, 4 } };
    CGPathAddLines(p, NULL, line, 2);
    expect(p, "001", "1,2", "move, lines");
    p = moved(1, 2);
    CGMutablePathRef other = moved(7, 7);
    CGPathAddLineToPoint(other, NULL, 8, 8);
    CGPathAddPath(p, NULL, other);
    CGPathRelease(other);
    expect(p, "001", "1,2", "move, path");

    // a path that is added to itself doubles
    p = moved(1, 2);
    CGPathAddLineToPoint(p, NULL, 3, 4);
    for (int i = 0; i < 12; i++) {
        const CGAffineTransform same = { 1, 0, 0, 1, 0, 0 };
        CGPathAddPath(p, i % 2 ? &same : NULL, p);
    }
    int wrong = 0;
    CGPathApply(p, &wrong, countWrong);
    printf("%s a path added to itself: %d elements missing or wrong\n", wrong == -8192 ? "ok  " : "FAIL", wrong + 8192);
    failures += wrong != -8192;
    CGPathRelease(p);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 32, 32, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextMoveToPoint(c, 1, 2);
    CGContextMoveToPoint(c, 3, 4);
    CGContextAddLineToPoint(c, 5, 6);
    expect(CGContextCopyPath(c), "01", "3,4", "context: move, move, line");
    CGContextRelease(c);

    p = CGPathCreateMutable();
    ok = CGRectIsNull(CGPathGetBoundingBox(p)) && CGRectIsNull(CGPathGetBoundingBox(NULL));
    printf("%s the box of no path and of an empty path\n", ok ? "ok  " : "FAIL");
    failures += !ok;
    CGPathRelease(p);

    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
