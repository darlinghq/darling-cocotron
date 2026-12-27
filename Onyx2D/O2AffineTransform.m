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

#import <Onyx2D/O2AffineTransform.h>
#include <math.h>

const O2AffineTransform O2AffineTransformIdentity = {1, 0, 0, 1, 0, 0};

O2AffineTransform O2AffineTransformMake(O2Float a, O2Float b, O2Float c,
                                        O2Float d, O2Float tx, O2Float ty)
{
    O2AffineTransform xform = {a, b, c, d, tx, ty};
    return xform;
}

O2AffineTransform O2AffineTransformMakeRotation(O2Float radians) {
    O2AffineTransform xform = {
            cos(radians), sin(radians), -sin(radians), cos(radians), 0, 0};
    return xform;
}

O2AffineTransform O2AffineTransformMakeScale(O2Float scalex, O2Float scaley) {
    O2AffineTransform xform = {scalex, 0, 0, scaley, 0, 0};
    return xform;
}

O2AffineTransform O2AffineTransformMakeTranslation(O2Float tx, O2Float ty) {
    O2AffineTransform xform = {1, 0, 0, 1, tx, ty};
    return xform;
}

O2AffineTransform O2AffineTransformConcat(O2AffineTransform xform,
                                          O2AffineTransform append)
{
    O2AffineTransform result;

    result.a = xform.a * append.a + xform.b * append.c;
    result.b = xform.a * append.b + xform.b * append.d;
    result.c = xform.c * append.a + xform.d * append.c;
    result.d = xform.c * append.b + xform.d * append.d;
    result.tx = xform.tx * append.a + xform.ty * append.c + append.tx;
    result.ty = xform.tx * append.b + xform.ty * append.d + append.ty;

    return result;
}

O2AffineTransform O2AffineTransformInvert(O2AffineTransform xform) {
    O2AffineTransform result;
    O2Float determinant;

    determinant = xform.a * xform.d - xform.c * xform.b;
    if (determinant == 0) {
        return xform;
    }

    result.a = xform.d / determinant;
    result.b = -xform.b / determinant;
    result.c = -xform.c / determinant;
    result.d = xform.a / determinant;
    result.tx = (-xform.d * xform.tx + xform.c * xform.ty) / determinant;
    result.ty = (xform.b * xform.tx - xform.a * xform.ty) / determinant;

    return result;
}

O2AffineTransform O2AffineTransformRotate(O2AffineTransform xform,
                                          O2Float radians)
{
    O2AffineTransform rotate = O2AffineTransformMakeRotation(radians);
    return O2AffineTransformConcat(rotate, xform);
}

O2AffineTransform O2AffineTransformScale(O2AffineTransform xform,
                                         O2Float scalex, O2Float scaley)
{
    O2AffineTransform scale = O2AffineTransformMakeScale(scalex, scaley);
    return O2AffineTransformConcat(scale, xform);
}

O2AffineTransform O2AffineTransformTranslate(O2AffineTransform xform,
                                             O2Float tx, O2Float ty)
{
    O2AffineTransform translate = O2AffineTransformMakeTranslation(tx, ty);
    return O2AffineTransformConcat(translate, xform);
}

O2Point O2PointApplyAffineTransform(O2Point point, O2AffineTransform xform) {
    O2Point p;

    p.x = xform.a * point.x + xform.c * point.y + xform.tx;
    p.y = xform.b * point.x + xform.d * point.y + xform.ty;

    return p;
}

O2Size O2SizeApplyAffineTransform(O2Size size, O2AffineTransform xform) {
    O2Size s;

    s.width = xform.a * size.width + xform.c * size.height;
    s.height = xform.b * size.width + xform.d * size.height;

    return s;
}

// The smallest rectangle that holds the rectangle once each of its corners is put through the transform: a rectangle that the
// transform rotates or skews is no rectangle any more, so the box around it is what CGContextConvertRectToDeviceSpace and
// CGContextConvertRectToUserSpace give (as CGRectApplyAffineTransform does). A null rectangle (an origin at infinity) stays null.
O2Rect O2RectApplyAffineTransform(O2Rect rect, O2AffineTransform transform) {
    // So does the infinite rectangle, whose corners would overflow.
    if (isinf(rect.origin.x) || isinf(rect.origin.y) || rect.size.width >= CGFLOAT_MAX || rect.size.height >= CGFLOAT_MAX)
        return rect;
    O2Float minX = O2RectGetMinX(rect), minY = O2RectGetMinY(rect);
    O2Float maxX = O2RectGetMaxX(rect), maxY = O2RectGetMaxY(rect);
    O2Point corners[4] = {
        O2PointApplyAffineTransform(O2PointMake(minX, minY), transform),
        O2PointApplyAffineTransform(O2PointMake(maxX, minY), transform),
        O2PointApplyAffineTransform(O2PointMake(maxX, maxY), transform),
        O2PointApplyAffineTransform(O2PointMake(minX, maxY), transform),
    };
    O2Float x0 = corners[0].x, x1 = x0, y0 = corners[0].y, y1 = y0;

    for (int i = 1; i < 4; i++) {
        x0 = MIN(x0, corners[i].x);
        x1 = MAX(x1, corners[i].x);
        y0 = MIN(y0, corners[i].y);
        y1 = MAX(y1, corners[i].y);
    }
    return O2RectMake(x0, y0, x1 - x0, y1 - y0);
}
