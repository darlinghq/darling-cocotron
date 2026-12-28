#import <CoreGraphics/CGContext.h>

// Not in the SDK: a display list records drawing and plays it into other contexts. The
// signatures were found by calling macOS 26.
#ifdef DARLING
typedef struct CGDisplayList *CGDisplayListRef;

COREGRAPHICS_EXPORT CGDisplayListRef CGDisplayListCreateWithRect(CGRect rect);
COREGRAPHICS_EXPORT CGContextRef CGDisplayListContextCreate(CGDisplayListRef list);
COREGRAPHICS_EXPORT void CGDisplayListDrawInContext(CGDisplayListRef list, CGContextRef context);
COREGRAPHICS_EXPORT void CGDisplayListRelease(CGDisplayListRef list);
COREGRAPHICS_EXPORT void CGDisplayListSetBoundingBox(CGDisplayListRef list, CGRect box);
#endif
