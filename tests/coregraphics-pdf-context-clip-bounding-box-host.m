// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
/* A PDF context with no clip reports the media box of its page as the clip bounding box, not an empty box, and an
 * image announced as repeated is encoded and named once however often it is drawn. The .sh extracts the real
 * O2ContextGetClipBoundingBox and the PDF context's methods from Onyx2D. */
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
- (void) setRepeatedImage: (id) image;
@end
@implementation O2Context
+ (Class) class { return self; }
- (void) setRepeatedImage: (id) image {} // overridden by the PDF context's, if it has one
- (O2Size) size { return (O2Size) {0, 0}; }
#include BASE_INC
@end
typedef double O2Float;
__attribute__((objc_root_class))
@interface NSString { @public Class isa; const char *c; unsigned length; }
@end
@implementation NSString
@end
static int encoded, named;
__attribute__((objc_root_class))
@interface O2PDFObject { @public Class isa; }
+ (Class) class;
- (id) retain;
- (void) release;
@end
@implementation O2PDFObject
+ (Class) class { return self; }
- (id) retain { return self; }
- (void) release {}
@end
__attribute__((objc_root_class))
@interface O2Image { @public Class isa; }
+ (Class) class;
- (O2PDFObject *) encodeReferenceWithContext: (id) context;
@end
@implementation O2Image
+ (Class) class { return self; }
- (O2PDFObject *) encodeReferenceWithContext: (id) context {
    static O2PDFObject *object;
    encoded++;
    return object ? object : (object = class_createInstance([O2PDFObject class], 0));
}
@end
@interface O2PDFContext : O2Context {
@public
    O2Rect _pageBounds;
    O2Image *_repeatedImage;
    O2PDFObject *_repeatedName;
}
- (void) drawImage: (O2Image *) image inRect: (O2Rect) rect;
- (O2PDFObject *) nameForResource: (O2PDFObject *) object inCategory: (const char *) category;
- (void) emitSaveGState;
- (void) emitRestoreGState;
- (void) emitCurrentGState;
- (void) translateCTM: (O2Float) x : (O2Float) y;
- (void) scaleCTM: (O2Float) x : (O2Float) y;
- (void) contentWithFormat: (id) format, ...;
@end
@implementation O2PDFContext
#include PDF_INC
- (O2PDFObject *) nameForResource: (O2PDFObject *) object inCategory: (const char *) category {
    named++;
    return object;
}
- (void) emitSaveGState {}
- (void) emitRestoreGState {}
- (void) emitCurrentGState {}
- (void) translateCTM: (O2Float) x : (O2Float) y {}
- (void) scaleCTM: (O2Float) x : (O2Float) y {}
- (void) contentWithFormat: (id) format, ... {}
@end
typedef O2Context *O2ContextRef;
#include BOX_INC

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    state = class_createInstance([O2GState class], 0);
    O2PDFContext *context = class_createInstance([O2PDFContext class], 0);
    context->_pageBounds = O2RectMake(-10, -20, 200, 100);
    O2Rect box = O2ContextGetClipBoundingBox(context);
    int bad = box.origin.x != -10 || box.origin.y != -20 || box.size.width != 200 || box.size.height != 100;
    printf("%s: clip bounding box (%g %g %g %g), media box (-10 -20 200 100)\n", bad ? "FAIL" : "PASS",
           box.origin.x, box.origin.y, box.size.width, box.size.height);

    O2Image *image = class_createInstance([O2Image class], 0);
    O2Rect tile = O2RectMake(0, 0, 8, 8);
    [context setRepeatedImage: image];
    for (int i = 0; i < 100; i++)
        [context drawImage: image inRect: tile];
    [context setRepeatedImage: nil];
    int once = encoded == 1 && named == 1;
    [context drawImage: image inRect: tile]; // no longer repeated: encoded again
    printf("%s: repeated image encoded and named once %d, again afterwards %d\n",
           once && encoded == 2 ? "PASS" : "FAIL", once, encoded == 2);
    return bad || !once || encoded != 2;
}
