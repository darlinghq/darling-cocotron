/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#ifndef MIN
#define MIN(a, b)                                                              \
    ({                                                                         \
        __typeof__(a) _a = (a);                                                \
        __typeof__(b) _b = (b);                                                \
        (_a < _b) ? _a : _b;                                                   \
    })
#else
#warning MIN is already defined, MIN(a, b) may not behave as expected.
#endif

#ifndef MAX
#define MAX(a, b)                                                              \
    ({                                                                         \
        __typeof__(a) _a = (a);                                                \
        __typeof__(b) _b = (b);                                                \
        (_a > _b) ? _a : _b;                                                   \
    })
#else
#warning MAX is already defined, MAX(a, b) may not not behave as expected.
#endif

#include <math.h>
#import <CoreGraphics/CGGeometry.h>

const CGRect CGRectZero = {{0, 0}, {0, 0}};
const CGRect CGRectNull = {{INFINITY, INFINITY}, {0, 0}};
const CGPoint CGPointZero = {0, 0};
const CGSize CGSizeZero = {0, 0};
// Centred on the origin and as wide as CGFloat goes, so that intersections, unions and containment work on it like on
// any other rectangle. Values as macOS 10.14.4 and 27 report them (black-box observation).
// Test: tests/coregraphics-rect-infinite.m
const CGRect CGRectInfinite = {{-CGFLOAT_MAX / 2, -CGFLOAT_MAX / 2}, {CGFLOAT_MAX, CGFLOAT_MAX}};

/* CGRectIntersection: the rectangles are standardized, and the result is CGRectNull when either is null or they have no point in common.
   QUIRK: rectangles that only touch, and an empty rectangle on or inside the other one, intersect in an empty rectangle at the
   touching edge or the point, which is not the null rectangle (the documentation says the null rectangle only for rectangles that
   do not intersect). Evidence: black-box observation on macOS 10.14.4 i386 and x86_64 and on macOS 26.7.3 x86_64 (tier 2).
   Test: test_quirk_rect_intersection_touching in tests/src/coregraphics_rect_intersection.c */
CGRect CGRectIntersection(CGRect rect0, CGRect rect1) {
    if (CGRectIsNull(rect0) || CGRectIsNull(rect1))
        return CGRectNull;
    rect0 = CGRectStandardize(rect0);
    rect1 = CGRectStandardize(rect1);

    CGFloat minX = MAX(CGRectGetMinX(rect0), CGRectGetMinX(rect1));
    CGFloat minY = MAX(CGRectGetMinY(rect0), CGRectGetMinY(rect1));
    CGFloat maxX = MIN(CGRectGetMaxX(rect0), CGRectGetMaxX(rect1));
    CGFloat maxY = MIN(CGRectGetMaxY(rect0), CGRectGetMaxY(rect1));

    if (maxX < minX || maxY < minY)
        return CGRectNull;
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

CGRect CGRectIntegral(CGRect rect) {
    rect = CGRectStandardize(rect);
    if (!CGRectIsNull(rect) && (rect.size.width != 0 || rect.size.height != 0)) {
        CGFloat maxX = ceil(CGRectGetMaxX(rect));
        CGFloat maxY = ceil(CGRectGetMaxY(rect));
        rect.origin.x = floor(rect.origin.x);
        rect.origin.y = floor(rect.origin.y);
        rect.size.width = maxX - CGRectGetMinX(rect);
        rect.size.height = maxY - CGRectGetMinY(rect);
    }
    return rect;
}

CGRect CGRectUnion(CGRect a, CGRect b) {
    // make sure we handle null!
    if (CGRectIsNull(a)) {
        return b;
    }

    if (CGRectIsNull(b)) {
        return a;
    }

    CGFloat minX = MIN(CGRectGetMinX(a), CGRectGetMinX(b));
    CGFloat minY = MIN(CGRectGetMinY(a), CGRectGetMinY(b));
    CGFloat maxX = MAX(CGRectGetMaxX(a), CGRectGetMaxX(b));
    CGFloat maxY = MAX(CGRectGetMaxY(a), CGRectGetMaxY(b));
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

CFDictionaryRef CGPointCreateDictionaryRepresentation(CGPoint point) {
    CFDictionaryRef dict;
    CFStringRef keys[] = {CFSTR("X"), CFSTR("Y")};
    CFNumberRef values[2];

    values[0] = CFNumberCreate(NULL, kCFNumberCGFloatType, &point.x);
    values[1] = CFNumberCreate(NULL, kCFNumberCGFloatType, &point.y);

    dict = CFDictionaryCreate(
            NULL, (const void **) keys, (const void **) values, 2,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

    CFRelease(values[0]);
    CFRelease(values[1]);

    return dict;
}

bool CGPointMakeWithDictionaryRepresentation(CFDictionaryRef dict,
                                             CGPoint *point)
{
    if (!dict || !point)
        return NO;

    CFNumberRef num;

    num = (CFNumberRef) CFDictionaryGetValue(dict, CFSTR("X"));
    if (!num || CFGetTypeID(num) != CFNumberGetTypeID())
        return NO;

    if (!CFNumberGetValue(num, kCFNumberCGFloatType, &point->x))
        return NO;

    num = (CFNumberRef) CFDictionaryGetValue(dict, CFSTR("Y"));
    if (!num || CFGetTypeID(num) != CFNumberGetTypeID())
        return NO;

    if (!CFNumberGetValue(num, kCFNumberCGFloatType, &point->y))
        return NO;

    return YES;
}

CFDictionaryRef CGSizeCreateDictionaryRepresentation(CGSize size) {
    CFDictionaryRef dict;
    CFStringRef keys[] = {CFSTR("Width"), CFSTR("Height")};
    CFNumberRef values[2];

    values[0] = CFNumberCreate(NULL, kCFNumberCGFloatType, &size.width);
    values[1] = CFNumberCreate(NULL, kCFNumberCGFloatType, &size.height);

    dict = CFDictionaryCreate(
            NULL, (const void **) keys, (const void **) values, 2,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

    CFRelease(values[0]);
    CFRelease(values[1]);

    return dict;
}

bool CGSizeMakeWithDictionaryRepresentation(CFDictionaryRef dict, CGSize *size)
{
    if (!dict || !size)
        return NO;

    CFNumberRef num;

    num = (CFNumberRef) CFDictionaryGetValue(dict, CFSTR("Width"));
    if (!num || CFGetTypeID(num) != CFNumberGetTypeID())
        return NO;

    if (!CFNumberGetValue(num, kCFNumberCGFloatType, &size->width))
        return NO;

    num = (CFNumberRef) CFDictionaryGetValue(dict, CFSTR("Height"));
    if (!num || CFGetTypeID(num) != CFNumberGetTypeID())
        return NO;

    if (!CFNumberGetValue(num, kCFNumberCGFloatType, &size->height))
        return NO;

    return YES;
}

CFDictionaryRef CGRectCreateDictionaryRepresentation(CGRect rect) {
    CFDictionaryRef dict;
    CFStringRef keys[] = {CFSTR("X"), CFSTR("Y"), CFSTR("Width"),
                          CFSTR("Height")};
    CFNumberRef values[4];

    values[0] = CFNumberCreate(NULL, kCFNumberCGFloatType, &rect.origin.x);
    values[1] = CFNumberCreate(NULL, kCFNumberCGFloatType, &rect.origin.y);
    values[2] = CFNumberCreate(NULL, kCFNumberCGFloatType, &rect.size.width);
    values[3] = CFNumberCreate(NULL, kCFNumberCGFloatType, &rect.size.height);

    dict = CFDictionaryCreate(
            NULL, (const void **) keys, (const void **) values, 4,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

    CFRelease(values[0]);
    CFRelease(values[1]);
    CFRelease(values[2]);
    CFRelease(values[3]);

    return dict;
}

bool CGRectMakeWithDictionaryRepresentation(CFDictionaryRef dict, CGRect *rect)
{
    if (!dict || !rect)
        return NO;

    if (!CGPointMakeWithDictionaryRepresentation(dict, &rect->origin))
        return NO;
    if (!CGSizeMakeWithDictionaryRepresentation(dict, &rect->size))
        return NO;

    return YES;
}

bool CGSizeEqualToSize(CGSize a, CGSize b) {
    return a.width == b.width && a.height == b.height;
}

// The edges, the middle and the size are those of the standardized rectangle.
CGFloat CGRectGetMinX(CGRect rect) {
    return CGRectStandardize(rect).origin.x;
}

CGFloat CGRectGetMaxX(CGRect rect) {
    rect = CGRectStandardize(rect);
    return rect.origin.x + rect.size.width;
}

CGFloat CGRectGetMidX(CGRect rect) {
    return CGRectGetMinX(rect) + CGRectGetWidth(rect) / 2;
}

CGFloat CGRectGetMinY(CGRect rect) {
    return CGRectStandardize(rect).origin.y;
}

CGFloat CGRectGetMaxY(CGRect rect) {
    rect = CGRectStandardize(rect);
    return rect.origin.y + rect.size.height;
}

CGFloat CGRectGetMidY(CGRect rect) {
    return CGRectGetMinY(rect) + CGRectGetHeight(rect) / 2;
}

CGFloat CGRectGetWidth(CGRect rect) {
    return fabs(rect.size.width);
}

CGFloat CGRectGetHeight(CGRect rect) {
    return fabs(rect.size.height);
}

bool CGRectContainsPoint(CGRect rect, CGPoint point) {
    // The rectangle contains the points of its minimum edges and not those of its maximum edges
    if (CGRectIsNull(rect))
        return false;
    rect = CGRectStandardize(rect);
    return (point.x >= CGRectGetMinX(rect) && point.x < CGRectGetMaxX(rect)) &&
           (point.y >= CGRectGetMinY(rect) && point.y < CGRectGetMaxY(rect));
}

bool CGPointEqualToPoint(CGPoint a, CGPoint b) {
    return ((a.x == b.x) && (a.y == b.y)) ? TRUE : FALSE;
}

CGRect CGRectInset(CGRect rect, CGFloat dx, CGFloat dy) {
    rect.origin.x += dx;
    rect.origin.y += dy;
    rect.size.width -= dx * 2;
    rect.size.height -= dy * 2;
    return rect;
}

CGRect CGRectOffset(CGRect rect, CGFloat dx, CGFloat dy) {
    rect.origin.x += dx;
    rect.origin.y += dy;
    return rect;
}

bool CGRectIsEmpty(CGRect rect) {
    // the null rectangle, or one without area
    return CGRectIsNull(rect) || rect.size.width == 0 || rect.size.height == 0;
}

/* CGRectIntersectsRect: the rectangles are standardized, and the null rectangle intersects nothing.
   QUIRK: an edge that ends where the other one starts is not shared, so rectangles that only touch do not intersect, although
   CGRectIntersection gives an empty rectangle there. An empty rectangle intersects one that it is inside of, or whose minimum
   edge it is on. A coordinate that is not a number keeps nothing apart. Evidence: black-box observation on macOS 26.7.3
   x86_64 (tier 2).
   Test: tests/coregraphics-rect-intersects.c */
static bool spansAreApart(CGFloat minA, CGFloat maxA, CGFloat minB, CGFloat maxB) {
    return minA != minB && (minA >= maxB || minB >= maxA);
}

bool CGRectIntersectsRect(CGRect a, CGRect b) {
    if (CGRectIsNull(a) || CGRectIsNull(b))
        return false;
    return !spansAreApart(CGRectGetMinX(a), CGRectGetMaxX(a), CGRectGetMinX(b), CGRectGetMaxX(b)) &&
           !spansAreApart(CGRectGetMinY(a), CGRectGetMaxY(a), CGRectGetMinY(b), CGRectGetMaxY(b));
}

bool CGRectEqualToRect(CGRect a, CGRect b) {
    return CGPointEqualToPoint(a.origin, b.origin) &&
           CGSizeEqualToSize(a.size, b.size);
}

// Only CGRectInfinite itself: a rectangle with an infinite side is not it (black-box observation on macOS 27).
bool CGRectIsInfinite(CGRect rect) {
    return CGRectEqualToRect(rect, CGRectInfinite);
}

bool CGRectIsNull(CGRect rect) {
    return CGRectEqualToRect(rect, CGRectNull);
}

bool CGRectContainsRect(CGRect a, CGRect b) {
    return (CGRectGetMinX(b) >= CGRectGetMinX(a) &&
            CGRectGetMaxX(b) <= CGRectGetMaxX(a) &&
            CGRectGetMinY(b) >= CGRectGetMinY(a) &&
            CGRectGetMaxY(b) <= CGRectGetMaxY(a));
}

// The rectangle is standardized first and the amount is clamped to the
// rectangle's extent along the edge's axis, so the slice never reaches past
// the rectangle and the remainder is never negative. A null rectangle divides
// into two null rectangles.
void CGRectDivide(CGRect rect, CGRect *slice, CGRect *remainder,
                  CGFloat amount, CGRectEdge edge)
{
    if (CGRectIsNull(rect)) {
        *slice = CGRectNull;
        *remainder = CGRectNull;
        return;
    }

    if (rect.size.width < 0) {
        rect.origin.x += rect.size.width;
        rect.size.width = -rect.size.width;
    }
    if (rect.size.height < 0) {
        rect.origin.y += rect.size.height;
        rect.size.height = -rect.size.height;
    }

    CGFloat extent = (edge == CGRectMinXEdge || edge == CGRectMaxXEdge)
                             ? rect.size.width
                             : rect.size.height;
    // Written as comparisons rather than MIN/MAX so that a NaN amount
    // propagates into the results instead of being replaced.
    if (amount < 0)
        amount = 0;
    if (amount > extent)
        amount = extent;

    *slice = rect;
    *remainder = rect;

    switch (edge) {
    case CGRectMinXEdge:
        slice->size.width = amount;
        remainder->origin.x += amount;
        remainder->size.width -= amount;
        break;
    case CGRectMaxXEdge:
        slice->origin.x += rect.size.width - amount;
        slice->size.width = amount;
        remainder->size.width -= amount;
        break;
    case CGRectMinYEdge:
        slice->size.height = amount;
        remainder->origin.y += amount;
        remainder->size.height -= amount;
        break;
    case CGRectMaxYEdge:
        slice->origin.y += rect.size.height - amount;
        slice->size.height = amount;
        remainder->size.height -= amount;
        break;
    }
}

// Private. True for every finite value, false for NaN and the infinities.
// Evidence: black-box calls on macOS 26.7.3 (tier 2) with 0, -0, 1, -1, the
// smallest subnormal, DBL_MAX, 1e39, NaN, -NaN, +inf and -inf.
// Test: coregraphics-private-context-functions.c
bool CGFloatIsValid(CGFloat value) {
    return isfinite(value);
}

// The same rectangle with a non-negative width and height. A negative size
// moves the origin by the size. Observed on macOS 26.7.3: CGRectNull and
// CGRectInfinite come back unchanged, and a size of -0 becomes +0.
CGRect CGRectStandardize(CGRect rect) {
    if (rect.size.width < 0)
        rect.origin.x += rect.size.width;
    if (rect.size.height < 0)
        rect.origin.y += rect.size.height;
    rect.size.width = fabs(rect.size.width);
    rect.size.height = fabs(rect.size.height);
    return rect;
}
