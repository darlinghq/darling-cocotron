/* Copyright (c) 2007 Christopher J. W. Lloyd
Copyright (C) 2027 Marco Rolappe

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#import <CoreGraphics/CGColor.h>
#import <Onyx2D/O2Color.h>
#import <Onyx2D/O2ColorSpace.h>
#import <objc/runtime.h>
#include <stdint.h>
#import "CGContentHeadroom.h"

// Content headroom is an associated object on the O2Color; none means unspecified.
static const char headroomKey;

// Raw stored value; 0 is unspecified.
static float colorHeadroom(CGColorRef color) {
    NSNumber *n = objc_getAssociatedObject((id) color, &headroomKey);
    return n != nil ? [n floatValue] : 0.0f;
}

static void setColorHeadroom(CGColorRef color, float headroom) {
    if (color != NULL && headroom != 0.0f)
        objc_setAssociatedObject((id) color, &headroomKey,
                                 [NSNumber numberWithFloat: headroom],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static NSUInteger hashNumber(double value) {
    union { double number; uint64_t bits; } raw = { value == 0 ? 0 : value }; // 0 and -0 are equal
    return (NSUInteger)(raw.bits ^ (raw.bits >> 32));
}

// CGColorRef is an O2Color; give it CGColor's type ID for CFGetTypeID, and CGColor's equality for CFEqual.
@implementation O2Color (CGColorType)

- (CFTypeID) _cfTypeID {
    return CGColorGetTypeID();
}

- (BOOL) isEqual: (id) other {
    return other == self || ([other isKindOfClass: [O2Color class]] && CGColorEqualToColor((CGColorRef) self, (CGColorRef) other));
}

- (NSUInteger) hash {
    const O2Float *components = O2ColorGetComponents(self);
    size_t count = O2ColorGetNumberOfComponents(self);
    NSUInteger hash = [O2ColorGetColorSpace(self) hash];
    for (size_t i = 0; i < count; i++)
        hash = hash * 31 + hashNumber(components[i]);
    return hash;
}

@end

CFTypeID CGColorGetTypeID(void) {
    return (CFTypeID) [O2Color self];
}

CGColorRef CGColorRetain(CGColorRef self) {
    return (CGColorRef)O2ColorRetain((O2ColorRef)self);
}

void CGColorRelease(CGColorRef self) {
    O2ColorRelease((O2ColorRef)self);
}

CGColorRef CGColorCreate(CGColorSpaceRef colorSpace, const CGFloat *components)
{
    // QUIRK: without a colour space or without components there is no colour. Not documented. Black-box observation
    // on macOS 15.8.3 (arm64 and x86_64, tier 2).
    // Test: tests/coregraphics-display-color-space.c
    if (colorSpace == NULL || components == NULL)
        return NULL;

    return (CGColorRef)O2ColorCreate((O2ColorSpaceRef)colorSpace, components);
}

CGColorRef CGColorCreateGenericGray(CGFloat gray, CGFloat a) {
    return (CGColorRef)O2ColorCreateGenericGray(gray, a);
}

CGColorRef CGColorCreateGenericRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return (CGColorRef)O2ColorCreateGenericRGB(r, g, b, a);
}

CGColorRef CGColorCreateSRGB(CGFloat red, CGFloat green, CGFloat blue,
                            CGFloat alpha) {
    const CGFloat components[] = { red, green, blue, alpha };
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (space == NULL)
        return NULL;
    CGColorRef color = CGColorCreate(space, components);
    CGColorSpaceRelease(space);
    return color;
}

CGColorRef CGColorCreateGenericCMYK(CGFloat c, CGFloat m, CGFloat y, CGFloat k,
                                    CGFloat a)
{
    return (CGColorRef)O2ColorCreateGenericCMYK(c, m, y, k, a);
}

CGColorRef CGColorCreateWithPattern(CGColorSpaceRef colorSpace,
                                    CGPatternRef pattern,
                                    const CGFloat *components)
{
    return (CGColorRef)O2ColorCreateWithPattern((O2ColorSpaceRef)colorSpace, (O2PatternRef)pattern, components);
}

CGColorRef CGColorCreateCopyByMatchingToColorSpace(CGColorSpaceRef colorSpace,
                                                   CGColorRenderingIntent intent,
                                                   CGColorRef color,
                                                   CFDictionaryRef options)
{
    CGColorRef copy = (CGColorRef)O2ColorCreateCopyByMatchingToColorSpace(
            (O2ColorSpaceRef)colorSpace, (O2ColorRef)color);
    // Black-box probe on macOS 26.7.3 (tier 2): a color matched to sRGB reports the SDR headroom 1 whatever the
    // source had, so the headroom is not carried across a color space change.
    return copy;
}

CGColorRef CGColorCreateCopy(CGColorRef self) {
    return (CGColorRef)O2ColorCreateCopy((O2ColorRef)self);
}

CGColorRef CGColorCreateCopyWithAlpha(CGColorRef self, CGFloat a) {
    CGColorRef copy = (CGColorRef)O2ColorCreateCopyWithAlpha((O2ColorRef)self, a);
    setColorHeadroom(copy, colorHeadroom(self));
    return copy;
}

bool CGColorEqualToColor(CGColorRef self, CGColorRef other) {
    return O2ColorEqualToColor((O2ColorRef)self, (O2ColorRef)other) &&
           colorHeadroom(self) == colorHeadroom(other);
}

// Black-box probes on macOS 26.7.3 (tier 2), public API only: NULL for a NULL space or one without 3 components; NULL
// for NaN, a negative value and 0 < headroom < 1; a space that is not extended range (sRGB) takes 0 or 1 only, an extended
// range one also larger values and infinity. The same rule as CGImage's, which also admits the ITU-R 2100 spaces.
// Test: tests/coregraphics-color-content-headroom.m
CGColorRef CGColorCreateWithContentHeadroom(float headroom, CGColorSpaceRef space,
                                            CGFloat red, CGFloat green,
                                            CGFloat blue, CGFloat alpha) {
    if (space == NULL || CGColorSpaceGetNumberOfComponents(space) != 3)
        return NULL;
    if (!CGContentHeadroomIsAllowed(headroom))
        return NULL;
    if (headroom > 1 && !CGColorSpaceUsesExtendedRange(space) && !CGColorSpaceUsesITUR_2100TF(space))
        return NULL;
    const CGFloat components[] = { red, green, blue, alpha };
    CGColorRef color = CGColorCreate(space, components);
    setColorHeadroom(color, headroom);
    return color;
}

// Probed on macOS 26.7.3: 0 for NULL; an unspecified headroom reads 1 (SDR) for a space that is not extended range and
// 0 for an extended range one.
float CGColorGetContentHeadroom(CGColorRef color) {
    if (color == NULL)
        return 0.0f;
    float headroom = colorHeadroom(color);
    if (headroom > 0.0f)
        return headroom;
    CGColorSpaceRef space = CGColorGetColorSpace(color);
    return space != NULL && CGColorSpaceUsesExtendedRange(space) ? 0.0f : 1.0f;
}

CGColorSpaceRef CGColorGetColorSpace(CGColorRef self) {
    return (CGColorSpaceRef)O2ColorGetColorSpace((O2ColorRef)self);
}

size_t CGColorGetNumberOfComponents(CGColorRef self) {
    return O2ColorGetNumberOfComponents((O2ColorRef)self);
}

const CGFloat *CGColorGetComponents(CGColorRef self) {
    return O2ColorGetComponents((O2ColorRef)self);
}

CGFloat CGColorGetAlpha(CGColorRef self) {
    return O2ColorGetAlpha((O2ColorRef)self);
}

CGPatternRef CGColorGetPattern(CGColorRef self) {
    return (CGPatternRef)O2ColorGetPattern((O2ColorRef)self);
}

CGColorRef CGColorGetConstantColor(CFStringRef colorName) {
    CGColorRef res = NULL;
    if (CFStringCompare(colorName,kCGColorWhite,0) == kCFCompareEqualTo)
        res = CGColorCreateGenericGray(1.0, 1.0);
    if (CFStringCompare(colorName,kCGColorBlack,0) == kCFCompareEqualTo)
        res = CGColorCreateGenericGray(0.0, 1.0);
    if (CFStringCompare(colorName,kCGColorClear,0) == kCFCompareEqualTo)
        res = CGColorCreateGenericGray(0.0, 0.0);

    return CFAutorelease(res);
}

const CFStringRef kCGColorWhite = CFSTR("kCGColorWhite");
const CFStringRef kCGColorBlack = CFSTR("kCGColorBlack");
const CFStringRef kCGColorClear = CFSTR("kCGColorClear");
