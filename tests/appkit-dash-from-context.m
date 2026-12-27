// CFLAGS: -framework AppKit -framework QuartzCore -framework CoreGraphics -framework Foundation
// Which dash pattern a bezier path and a shape layer use when the context has one, too. Observed on macOS 26.7.3.
// Not tested: a layer without a pattern takes the one of the context on macOS. Darling draws layers into bitmaps of
// their own, which have none.
// Usage: appkit-dash-from-context
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

static int failures;
static const CGFloat contextDash[] = { 10, 5 };
static const char *solid = "1111111111111111111111111111111111111111", *own = "1111111111000001111111111000001111111111",
                  *fives = "1111100000111110000011111000001111100000";

static CGContextRef context(BOOL dashed) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 100, 20, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (dashed)
        CGContextSetLineDash(c, 0, contextDash, 2);
    return c;
}

// compares the first 40 pixels in the middle of the bitmap: 1 for painted
static void expect(CGContextRef c, const char *want, const char *what) {
    const unsigned char *row = (const unsigned char *)CGBitmapContextGetData(c) + 9 * CGBitmapContextGetBytesPerRow(c);
    char got[41] = { 0 };
    for (int x = 0; x < 40; x++)
        got[x] = row[x * 4 + 3] > 127 ? '1' : '0';
    int ok = strcmp(got, want) == 0;
    printf("%s %s %s\n", ok ? "ok  " : "FAIL", got, what);
    failures += !ok;
    CGContextRelease(c);
}

static void bezier(BOOL dashed, const CGFloat *lengths, int count, const char *want, const char *what) {
    CGContextRef c = context(dashed);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: c flipped: NO]];
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path setLineWidth: 4];
    [path moveToPoint: NSMakePoint(0, 10)];
    [path lineToPoint: NSMakePoint(100, 10)];
    [path setLineDash: lengths count: count phase: 0];
    [[NSColor blackColor] setStroke];
    [path stroke];
    [NSGraphicsContext restoreGraphicsState];
    expect(c, want, what);
}

static void rectangle(void) {
    CGContextRef c = context(YES);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithCGContext: c flipped: NO]];
    CGFloat width = [NSBezierPath defaultLineWidth];
    [NSBezierPath setDefaultLineWidth: 4];
    [[NSColor blackColor] setStroke];
    [NSBezierPath strokeRect: NSMakeRect(0, 10, 90, 50)];
    [NSBezierPath setDefaultLineWidth: width];
    [NSGraphicsContext restoreGraphicsState];
    expect(c, own, "+strokeRect:, context 10 5");
}

static void layer(BOOL dashed, NSArray *lengths, const char *want, const char *what) {
    CGContextRef c = context(dashed);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    const CGFloat black[] = { 0, 0, 0, 1 };
    CGColorRef color = CGColorCreate(space, black);
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 0, 10);
    CGPathAddLineToPoint(path, NULL, 100, 10);
    CAShapeLayer *shape = [CAShapeLayer layer];
    [shape setFrame: CGRectMake(0, 0, 100, 20)];
    [shape setPath: path];
    [shape setLineWidth: 4];
    [shape setStrokeColor: color];
    [shape setLineDashPattern: lengths];
    [shape renderInContext: c];
    CGPathRelease(path);
    CGColorRelease(color);
    CGColorSpaceRelease(space);
    expect(c, want, what);
}

int main(void) {
    @autoreleasepool {
        const CGFloat five[] = { 5 }, zeros[] = { 0, 0 };
        bezier(NO, NULL, 0, solid, "path without a pattern");
        bezier(YES, NULL, 0, own, "path without a pattern, context 10 5");
        bezier(YES, zeros, 2, own, "path with zeros, context 10 5");
        bezier(YES, five, 1, fives, "path with 5, context 10 5");
        rectangle();
        layer(NO, nil, solid, "layer without a pattern");
        layer(YES, [NSArray array], solid, "layer with an empty pattern, context 10 5");
        layer(YES, [NSArray arrayWithObject: [NSNumber numberWithInt: 5]], fives, "layer with 5, context 10 5");
    }
    printf("%s, %d failures\n", failures ? "FAIL" : "PASS", failures);
    return failures != 0;
}
