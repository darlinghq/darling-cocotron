// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* A PDF context with no clip reports the media box of its page as the clip bounding box, not an empty box.
 * The .sh extracts the real O2ContextGetClipBoundingBox and -deviceBounds methods from Onyx2D. */
#include <stddef.h>
#include <stdio.h>

typedef struct { double x, y; } O2Point;
typedef struct { double width, height; } O2Size;
typedef struct { O2Point origin; O2Size size; } O2Rect;
static O2Rect O2RectMake(double x, double y, double w, double h) { return (O2Rect) {{x, y}, {w, h}}; }
static const O2Rect O2RectZero;
#define nil ((void *) 0)
// declared here: not every host runtime package ships objc/runtime.h
id class_createInstance(Class cls, size_t extraBytes);

// An unclipped graphics state under the identity transform: the clip is the bounds, or nothing without bounds.
__attribute__((objc_root_class))
@interface O2GState { @public Class isa; }
+ (Class) class;
@end
@implementation O2GState
+ (Class) class { return self; }
- (O2Rect) clipBoundingBoxWithinDeviceBounds: (O2Rect) bounds {
    return bounds.size.width > 0 && bounds.size.height > 0 ? bounds : O2RectZero;
}
@end
static O2GState *state;
#define O2ContextCurrentGState(context) state

__attribute__((objc_root_class))
@interface O2Context { @public Class isa; }
+ (Class) class;
- (O2Size) size;
- (O2Rect) deviceBounds;
@end
@implementation O2Context
+ (Class) class { return self; }
- (O2Size) size { return (O2Size) {0, 0}; }
#include BASE_INC
@end
@interface O2PDFContext : O2Context {
@public
    O2Rect _pageBounds;
}
@end
@implementation O2PDFContext
#include PDF_INC
@end
typedef O2Context *O2ContextRef;
#include BOX_INC

int main(void) {
    state = class_createInstance([O2GState class], 0);
    O2PDFContext *context = class_createInstance([O2PDFContext class], 0);
    context->_pageBounds = O2RectMake(-10, -20, 200, 100);
    O2Rect box = O2ContextGetClipBoundingBox(context);
    int bad = box.origin.x != -10 || box.origin.y != -20 || box.size.width != 200 || box.size.height != 100;
    printf("%s: clip bounding box (%g %g %g %g), media box (-10 -20 200 100)\n", bad ? "FAIL" : "PASS",
           box.origin.x, box.origin.y, box.size.width, box.size.height);
    return bad;
}
