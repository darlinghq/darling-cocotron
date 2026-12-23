// -[CALayer renderInContext:] draws backgrounds, sublayers at their positions
// and the border, honouring hidden layers.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static uint32_t pixels[20 * 20];

// The pixel at (x, y) with y counted upwards, as the context's coordinates are.
static uint32_t at(int x, int y) {
    return pixels[(19 - y) * 20 + x];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(
            pixels, 20, 20, 8, 80, space,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);

    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    CGColorRef blue = CGColorCreateGenericRGB(0, 0, 1, 1);
    CALayer *root = [CALayer layer];
    root.bounds = CGRectMake(0, 0, 20, 20);
    root.backgroundColor = red;
    CALayer *child = [CALayer layer];
    child.frame = CGRectMake(10, 0, 10, 10);
    child.backgroundColor = blue;
    [root addSublayer: child];

    [root renderInContext: context];
    expect(at(2, 2) == 0xffff0000, "the background of the layer");
    expect(at(15, 5) == 0xff0000ff, "a sublayer at its frame");
    expect(at(15, 15) == 0xffff0000, "nothing outside the sublayer");

    child.hidden = YES;
    [root renderInContext: context];
    expect(at(15, 5) == 0xffff0000, "a hidden sublayer is not drawn");

    CGColorRelease(red);
    CGColorRelease(blue);
    CGContextRelease(context);
    [pool drain];
    return failures != 0;
}
