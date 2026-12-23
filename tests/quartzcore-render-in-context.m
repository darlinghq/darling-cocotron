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
// -[CALayer renderInContext:]: background, sublayer placement, contents and hidden layers.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static unsigned char pixels[20 * 20 * 4];

// RGBA of the pixel at a point given in y-up coordinates.
static int isColor(int x, int y, int r, int g, int b) {
    unsigned char *p = pixels + ((19 - y) * 20 + x) * 4;
    return p[0] == r && p[1] == g && p[2] == b;
}

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixels, 20, 20, 8, 80, space, kCGImageAlphaPremultipliedLast);
        CGColorRef red = CGColorCreate(space, (CGFloat[]){ 1, 0, 0, 1 });
        CGColorRef blue = CGColorCreate(space, (CGFloat[]){ 0, 0, 1, 1 });

        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(100, 100, 20, 20); // the position must not apply
        root.backgroundColor = red;
        CALayer *child = [CALayer layer];
        child.frame = CGRectMake(0, 0, 10, 10);
        child.backgroundColor = blue;
        [root addSublayer: child];

        [root renderInContext: context];
        CHECK(isColor(5, 5, 0, 0, 255));
        CHECK(isColor(15, 15, 255, 0, 0));

        child.hidden = YES;
        [root renderInContext: context];
        CHECK(isColor(5, 5, 255, 0, 0));

        CGColorRelease(red);
        CGColorRelease(blue);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
    }
    printf("%s\n", failures ? "FAILED" : "OK");
    return failures != 0;
}
