// Copyright (C) 2026 Darling contributors
//
// A shape layer that is drawn while one of its shape properties animates is still deallocated when
// it is removed and released. Documented: path and lineWidth are animatable, and an object is
// deallocated when its last owner releases it. No window: -renderInContext: draws the layer.
// CFLAGS: -fno-objc-arc -framework Foundation -framework CoreGraphics -framework QuartzCore
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

static BOOL deallocated;

@interface ProbeShapeLayer : CAShapeLayer
@end
@implementation ProbeShapeLayer
- (void) dealloc {
    // A presentation copy is of this class too and goes away by itself.
    if ([self modelLayer] == (id) self)
        deallocated = YES;
    [super dealloc];
}
@end

static void expectDeallocated(NSString *key, id from, id to) {
    deallocated = NO;
    @autoreleasepool {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, 40, 40, 8, 0, space,
                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
        CGColorSpaceRelease(space);

        CALayer *root = [CALayer layer];
        root.bounds = CGRectMake(0, 0, 40, 40);
        ProbeShapeLayer *layer = [[ProbeShapeLayer alloc] init];
        [root addSublayer: layer];
        CGPathRef path = CGPathCreateWithRect(CGRectMake(4, 4, 8, 8), NULL);
        layer.path = path;
        CGPathRelease(path);

        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: key];
        animation.fromValue = from;
        animation.toValue = to;
        animation.duration = 1000;
        animation.beginTime = CACurrentMediaTime() - 500;
        [layer addAnimation: animation forKey: key];
        [root renderInContext: context];

        [layer removeAllAnimations];
        [layer removeFromSuperlayer];
        [layer release];
        CGContextRelease(context);
        [CATransaction flush];
    }
    CHECK(deallocated, "%s: the layer is deallocated", [key UTF8String]);
}

int main(void) {
    @autoreleasepool {
        CGPathRef small = CGPathCreateWithRect(CGRectMake(4, 4, 8, 8), NULL);
        CGPathRef large = CGPathCreateWithRect(CGRectMake(4, 4, 24, 24), NULL);
        expectDeallocated(@"path", (id) small, (id) large);
        expectDeallocated(@"lineWidth", @2, @14);
        CGPathRelease(small);
        CGPathRelease(large);
        return failures != 0;
    }
}
