// Copyright (C) 2026 Darling contributors
//
// A layer that draws itself gets a bitmap with contentsScale pixels for each point, and a context that is scaled to match, so
// that drawing code goes on in points (documentation of -[CALayer contentsScale]). Passes on macOS 26.7.3.
// Build: clang -fno-objc-arc -framework QuartzCore -framework CoreGraphics -framework Foundation

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures, draws;
static size_t width, height;
static CGAffineTransform matrix;

static void expect(BOOL ok, const char *what) {
    failures += !ok;
    if (!ok)
        printf("FAIL: %s (%zux%zu, %d drawn, matrix %g %g %g %g %g %g)\n", what, width, height, draws, matrix.a, matrix.b,
               matrix.c, matrix.d, matrix.tx, matrix.ty);
}

// Half a point of black at each whole point, from the bounds' left edge
static void drawLines(CALayer *layer, CGContextRef context) {
    CGRect bounds = [layer bounds];
    draws++;
    width = CGBitmapContextGetWidth(context);
    height = CGBitmapContextGetHeight(context);
    matrix = CGContextGetCTM(context);
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    for (int i = 0; i < bounds.size.width; i++)
        CGContextFillRect(context, CGRectMake(bounds.origin.x + i, bounds.origin.y, 0.5, bounds.size.height));
}

@interface Lines : CALayer
@end
@implementation Lines
- (void) drawInContext: (CGContextRef) context {
    drawLines(self, context);
}
@end

@interface Text : CATextLayer
@end
@implementation Text
- (void) drawInContext: (CGContextRef) context {
    drawLines(self, context);
    [super drawInContext: context];
}
@end

@interface Delegate : NSObject
@end
@implementation Delegate
- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) context {
    drawLines(layer, context);
}
@end

static CALayer *layerWithBounds(Class class, CGRect bounds, CGFloat scale) {
    CALayer *layer = [class layer];
    [layer setBounds: bounds];
    [layer setContentsScale: scale];
    return layer;
}

static void show(CALayer *layer) {
    draws = 0;
    width = height = 0;
    matrix = CGAffineTransformIdentity;
    [layer setNeedsDisplay];
    [layer displayIfNeeded];
}

static BOOL has(size_t w, size_t h, CGFloat a, CGFloat d, CGFloat tx, CGFloat ty) {
    return draws == 1 && width == w && height == h && fabs(matrix.a - a) < 1e-6 && fabs(matrix.d - d) < 1e-6 && matrix.b == 0 &&
           matrix.c == 0 && fabs(matrix.tx - tx) < 1e-6 && fabs(matrix.ty - ty) < 1e-6;
}

// The alpha of the pixels of the layer in a bitmap with two pixels for a point
static void render(CALayer *layer, uint8_t *alpha, size_t count) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, count, 20, 8, count * 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextClearRect(context, CGRectMake(0, 0, count, 20));
    CGContextScaleCTM(context, 2, 2);
    [layer renderInContext: context];
    const uint8_t *row = (const uint8_t *) CGBitmapContextGetData(context) + 10 * count * 4;
    for (size_t i = 0; i < count; i++)
        alpha[i] = row[i * 4 + 3];
    CGContextRelease(context);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGRect bounds = CGRectMake(0, 0, 10, 5);
    char what[60];

    for (int i = 0; i < 3; i++) {
        CGFloat scale = i + 1;
        show(layerWithBounds([Lines class], bounds, scale));
        snprintf(what, sizeof(what), "scale %d", i + 1);
        expect(has(10 * (i + 1), 5 * (i + 1), scale, scale, 0, 0), what);
    }
    show(layerWithBounds([Lines class], CGRectMake(0, 0, 10, 4), 1.5));
    expect(has(15, 6, 1.5, 1.5, 0, 0), "scale 1.5");
    show(layerWithBounds([Lines class], CGRectMake(3, 4, 10, 5), 2));
    expect(has(20, 10, 2, 2, -6, -8), "bounds that do not begin at zero");
    show(layerWithBounds([Lines class], CGRectMake(0, 0, 100.0 / 3, 10.0 / 3), 3));
    expect(has(100, 10, 3, 3, 0, 0), "thirds of a point");
    show(layerWithBounds([Lines class], CGRectMake(0, 0, 10.3, 5), 2));
    expect(draws == 1 && (width == 20 || width == 21) && height == 10 && matrix.a == 2, "a part of a pixel");
    show(layerWithBounds([Text class], bounds, 2));
    expect(has(20, 10, 2, 2, 0, 0), "a text layer");

    CALayer *flipped = layerWithBounds([Lines class], bounds, 2);
    [flipped setGeometryFlipped: YES];
    show(flipped);
    expect(has(20, 10, 2, -2, 0, 10), "a flipped layer");

    Delegate *delegate = [[Delegate new] autorelease];
    CALayer *drawn = layerWithBounds([CALayer class], bounds, 2);
    [drawn setDelegate: (id) delegate];
    show(drawn);
    expect(has(20, 10, 2, 2, 0, 0), "a delegate that draws");
    [drawn setDelegate: nil];

    CALayer *none = layerWithBounds([Lines class], bounds, 0);
    show(none);
    expect(draws == 0 && [none contents] == nil, "scale 0 has no pixels");

    // Another scale does not draw the layer again. That is up to its owner.
    CALayer *layer = layerWithBounds([Lines class], bounds, 1);
    show(layer);
    draws = 0;
    [layer setContentsScale: 2];
    expect(![layer needsDisplay], "another scale does not ask for drawing");
    [layer displayIfNeeded];
    expect(draws == 0, "another scale does not draw");

    // A text layer shows its string, so it is drawn at the new scale.
    CALayer *text = layerWithBounds([Text class], bounds, 1);
    [(CATextLayer *) text setString: @"a"];
    [text displayIfNeeded];
    [CATransaction flush];
    draws = 0;
    width = height = 0;
    [text setContentsScale: 2];
    [text displayIfNeeded];
    [CATransaction flush];
    expect(draws == 1 && width == 20 && height == 10, "a text layer is not drawn at the old scale");

    // The picture has the size of the bounds, and every line is there.
    uint8_t alpha[24];
    show(layer);
    render(layer, alpha, 24);
    BOOL lines = YES;
    for (int i = 0; i < 24; i++)
        lines &= i < 20 && i % 2 == 0 ? alpha[i] > 200 : alpha[i] < 55;
    expect(lines, "half a point is a pixel at scale 2");
    [layer setContentsGravity: kCAGravityBottomLeft];
    render(layer, alpha, 24);
    lines = YES;
    for (int i = 0; i < 24; i++)
        lines &= i < 20 && i % 2 == 0 ? alpha[i] > 200 : alpha[i] < 55;
    expect(lines, "the contents have their size in points");

    // A very large layer may get fewer pixels, but it keeps its size.
    CALayer *large = layerWithBounds([Lines class], CGRectMake(0, 0, 9000, 5), 2);
    [large setContentsGravity: kCAGravityBottomLeft];
    show(large);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 20, 5, 8, 80, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextClearRect(context, CGRectMake(0, 0, 20, 5));
    CGContextTranslateCTM(context, -8990, 0);
    [large renderInContext: context];
    const uint8_t *end = (const uint8_t *) CGBitmapContextGetData(context) + 2 * 80;
    expect(end[2 * 4 + 3] > 50 && end[8 * 4 + 3] > 50 && end[12 * 4 + 3] == 0, "a very large layer ends where its bounds end");
    CGContextRelease(context);

    printf("%s\n", failures ? "FAIL" : "PASS");
    [pool drain];
    return failures != 0;
}
