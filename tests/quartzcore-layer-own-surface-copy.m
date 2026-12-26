// Copyright (C) 2026 Lubos Dolezel
//
// A layer that stands for a window of its own (-_setOwnSurface:, which UIKit
// sets on sheets) keeps its contents inside its bounds also in the copies
// that are drawn in its place during animations, and has a window's rounded
// corners unless it sets a corner radius of its own.
//
// clang -o quartzcore-layer-own-surface-copy quartzcore-layer-own-surface-copy.m
//       -framework QuartzCore -framework CoreGraphics -framework Foundation

#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

@interface CALayer (OwnSurface)
- (void) _setOwnSurface: (BOOL) value;
@end

// Alpha of the pixel 5 points above the layer's bounds, where its sublayer is.
static int outsideAlpha(CALayer *layer) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, -5, -25);
    [layer renderInContext: context];
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return pixel[3];
}

// Alpha two points inside the bottom left corner of the layer.
static int cornerAlpha(CALayer *layer) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, -2, -2);
    [layer renderInContext: context];
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return pixel[3];
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        CALayer *layer = [CALayer layer];
        layer.bounds = CGRectMake(0, 0, 20, 20);
        CALayer *child = [CALayer layer];
        child.frame = CGRectMake(0, 0, 20, 40);
        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        child.backgroundColor = red;
        CGColorRelease(red);
        [layer addSublayer: child];
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
        animation.fromValue = @1;
        animation.toValue = @1;
        animation.duration = 60;
        [layer addAnimation: animation forKey: @"opacity"];

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
        CHECK(outsideAlpha(layer) == 255);
        [layer _setOwnSurface: YES];
        CHECK(outsideAlpha(layer) == 0);
        CALayer *presented = [layer presentationLayer];
        [presented addSublayer: child];
        CHECK(presented != nil && outsideAlpha(presented) == 0);

        CALayer *sheet = [CALayer layer];
        sheet.bounds = CGRectMake(0, 0, 100, 100);
        CGColorRef blue = CGColorCreateGenericRGB(0, 0, 1, 1);
        sheet.backgroundColor = blue;
        CGColorRelease(blue);
        CHECK(cornerAlpha(sheet) == 255);
        [sheet _setOwnSurface: YES];
        CHECK(cornerAlpha(sheet) == 0 && sheet.cornerRadius == 0);
        sheet.cornerRadius = 4;
        CHECK(cornerAlpha(sheet) == 255);
    }
    printf("failures %d\n", failures);
    return failures != 0;
}
