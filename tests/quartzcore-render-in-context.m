/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/
// -[CALayer renderInContext:] draws backgrounds, sublayers at their positions
// and the border, honouring hidden layers.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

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

// Opaque and mostly one colour: generic RGB colours are colour-matched into
// the device space, so the channels are not exact.
enum { RED = 16, GREEN = 8, BLUE = 0 };
static BOOL is(uint32_t pixel, int channel) {
    if ((pixel >> 24) != 0xff)
        return NO;
    for (int shift = 0; shift <= 16; shift += 8) {
        unsigned value = (pixel >> shift) & 0xff;
        if (shift == channel ? value < 0xc0 : value > 0x60)
            return NO;
    }
    return YES;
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
    expect(is(at(2, 2), RED), "the background of the layer");
    expect(is(at(15, 5), BLUE), "a sublayer at its frame");
    expect(is(at(15, 15), RED), "nothing outside the sublayer");

    child.hidden = YES;
    [root renderInContext: context];
    expect(is(at(15, 5), RED), "a hidden sublayer is not drawn");

    // Observed on macOS 27.3: sublayers are drawn in array order whatever
    // their zPosition, and a hidden or fully transparent receiver draws
    // nothing.
    child.hidden = NO;
    CALayer *above = [CALayer layer];
    above.frame = child.frame;
    CGColorRef green = CGColorCreateGenericRGB(0, 1, 0, 1);
    above.backgroundColor = green;
    CGColorRelease(green);
    child.zPosition = 5;
    [root addSublayer: above];
    [root renderInContext: context];
    expect(is(at(15, 5), GREEN), "sublayers in array order, not by zPosition");

    memset(pixels, 0, sizeof(pixels));
    root.hidden = YES;
    [root renderInContext: context];
    expect(at(2, 2) == 0, "a hidden receiver draws nothing");
    root.hidden = NO;
    root.opacity = 0;
    [root renderInContext: context];
    expect(at(2, 2) == 0, "a transparent receiver draws nothing");

    CGColorRelease(red);
    CGColorRelease(blue);
    CGContextRelease(context);
    [pool drain];
    return failures != 0;
}
