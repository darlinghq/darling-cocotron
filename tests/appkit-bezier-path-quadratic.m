// CFLAGS: -framework AppKit -framework Foundation
// Curves with one control point in an NSBezierPath are elements of their own with two points. TrueType glyphs are made
// of them. The numbers are those of macOS 26.7.3.
// Usage: appkit-bezier-path-quadratic
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", what);
    failures += !ok;
}

static BOOL is(NSPoint p, double x, double y) { return fabs(p.x - x) < 1e-4 && fabs(p.y - y) < 1e-4; }

static BOOL isBox(NSRect r, double x, double y, double w, double h) {
    return is(r.origin, x, y) && fabs(r.size.width - w) < 1e-4 && fabs(r.size.height - h) < 1e-4;
}

static BOOL isCurve(NSBezierPath *b, NSInteger i, double cx, double cy, double x, double y) {
    NSPoint p[3] = { { 0 } };
    return b.elementCount > i && [b elementAtIndex:i associatedPoints:p] == NSBezierPathElementQuadraticCurveTo &&
           is(p[0], cx, cy) && is(p[1], x, y);
}

typedef struct {
    int red, high;
} Ink;

static Ink ink(NSBezierPath *path, BOOL stroke) {
    static unsigned char data[32][32][4];
    memset(data, 0, sizeof(data));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(data, 32, 32, 8, 128, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    CGContextSetRGBFillColor(c, 1, 0, 0, 1);
    CGContextSetRGBStrokeColor(c, 1, 0, 0, 1);
    stroke ? [path stroke] : [path fill];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);
    Ink result = { 0 };
    for (int y = 0; y < 32; y++)
        for (int x = 0; x < 32; x++)
            if (data[y][x][0] > 127) {
                result.red++;
                result.high += y < 28; // the first row is the highest
            }
    return result;
}

int main(void) {
    @autoreleasepool {
        CGMutablePathRef p = CGPathCreateMutable();
        CGPathMoveToPoint(p, NULL, 0, 0);
        CGPathAddQuadCurveToPoint(p, NULL, 6, 12, 12, 0);
        CGPathAddLineToPoint(p, NULL, 20, 3);
        NSBezierPath *b = [NSBezierPath bezierPathWithCGPath:p];
        CGPathRelease(p);
        expect(b.elementCount == 3 && isCurve(b, 1, 6, 12, 12, 0), "from a CGPath");
        expect([b containsPoint:NSMakePoint(6, 5)] && ![b containsPoint:NSMakePoint(6, 7)], "point test");
        NSBezierPath *r = b.bezierPathByReversingPath;
        expect(r.elementCount == 3 && isCurve(r, 2, 6, 12, 0, 0), "reversed");

        b = [NSBezierPath bezierPath];
        [b moveToPoint:NSMakePoint(0, 0)];
        [b curveToPoint:NSMakePoint(12, 0) controlPoint:NSMakePoint(6, 12)];
        expect(isBox(b.bounds, 0, 0, 12, 6) && isBox(b.controlPointBounds, 0, 0, 12, 12), "boxes");
        expect(is(b.currentPoint, 12, 0), "current point");
        r = b.bezierPathByFlatteningPath;
        BOOL lines = r.elementCount > 2 && is(r.currentPoint, 12, 0) && r.bounds.size.height > 5 && r.bounds.size.height < 6.01;
        for (NSInteger i = 1; i < r.elementCount; i++)
            lines = lines && [r elementAtIndex:i] == NSBezierPathElementLineTo;
        expect(lines, "flattened");
        expect(ink(b, NO).red > 40 && ink(b, NO).red < 56, "filled: about 48 pixels");
        expect(ink(b, YES).high > 3, "stroked, up to the top of the curve");
        [b relativeCurveToPoint:NSMakePoint(12, 0) controlPoint:NSMakePoint(6, 12)];
        expect(isCurve(b, 2, 18, 12, 24, 0), "relative");
        NSAffineTransform *t = [NSAffineTransform transform];
        [t scaleBy:2];
        [b transformUsingAffineTransform:t];
        expect(isCurve(b, 1, 12, 24, 24, 0) && isCurve(b, 2, 36, 24, 48, 0), "scaled");

        b = [NSBezierPath bezierPath];
        [b moveToPoint:NSMakePoint(3, 4)];
        [b curveToPoint:NSMakePoint(10, 0) controlPoint1:NSMakePoint(0, -40) controlPoint2:NSMakePoint(10, -40)];
        [b curveToPoint:NSMakePoint(22, 0) controlPoint:NSMakePoint(16, 12)];
        [b closePath];
        expect(is(b.currentPoint, 3, 4), "closed: back at the start");
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:b requiringSecureCoding:YES error:NULL];
        r = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSBezierPath class] fromData:data error:NULL];
        expect(r.elementCount == b.elementCount && isCurve(r, 2, 16, 12, 22, 0) &&
                   [r elementAtIndex:1] == NSBezierPathElementCurveTo, "archived");
        r = [b copy];
        expect(isCurve(r, 2, 16, 12, 22, 0), "copied");
        [r release];

        // the O of any outline font is round
        NSFont *font = [NSFont fontWithName:@"Helvetica" size:20] ?: [NSFont systemFontOfSize:20];
        UniChar letter = 'O';
        CGGlyph glyph = 0;
        CTFontGetGlyphsForCharacters((CTFontRef)font, &letter, &glyph, 1);
        b = [NSBezierPath bezierPath];
        [b moveToPoint:NSMakePoint(5, 5)];
        [b appendBezierPathWithGlyph:glyph inFont:font];
        int curves = 0;
        for (NSInteger i = 0; i < b.elementCount; i++) {
            NSBezierPathElement type = [b elementAtIndex:i];
            curves += type == NSBezierPathElementQuadraticCurveTo || type == NSBezierPathElementCurveTo;
        }
        printf("     %d curves, %.3g high\n", curves, b.bounds.size.height);
        expect(curves >= 8 && b.bounds.size.height > 10, "a glyph keeps its curves");
    }
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
