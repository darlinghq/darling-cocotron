#import <CoreGraphics/CGBitmapContext.h>
#import <CoreGraphics/CGDisplayList.h>
#import <Foundation/Foundation.h>
#include <objc/runtime.h>

// The recording is kept as pixels, two to a unit of the list's space, not as drawing
// operations as on macOS: a list played at a larger scale is blurred, and the context of a
// list has that transform instead of the identity. A list whose rectangle is infinite, or longer
// than DarlingDisplayListMaxSide on a side, has no context and plays back nothing.
static const CGFloat DarlingDisplayListScale = 2;
static const CGFloat DarlingDisplayListMaxSide = 8192;

@interface _DarlingDisplayList : NSObject
{
@public
    CGRect _rect;
    NSMutableData *_pixels; // shared by the list's contexts
    CGContextRef _recording; // the first of them, which playback reads
}
@end

@implementation _DarlingDisplayList

- (void)dealloc
{
    CGContextRelease(_recording);
    [_pixels release];
    [super dealloc];
}

@end

#define LIST(list) ((_DarlingDisplayList *)(list))

// The second argument of macOS's function, if it has more than the rectangle, is unknown.
CGDisplayListRef CGDisplayListCreateWithRect(CGRect rect)
{
    _DarlingDisplayList *list = [[_DarlingDisplayList alloc] init];
    list->_rect = CGRectIsNull(rect) ? CGRectZero : CGRectStandardize(rect);
    return (CGDisplayListRef)list;
}

// A context over the list's pixels in its initial state. It keeps them, as it may outlive the list.
static CGContextRef newRecordingContext(_DarlingDisplayList *list)
{
    CGRect rect = list->_rect;
    if (!(rect.size.width <= DarlingDisplayListMaxSide && rect.size.height <= DarlingDisplayListMaxSide))
        return NULL;
    size_t width = MAX(1, ceil(rect.size.width * DarlingDisplayListScale));
    size_t height = MAX(1, ceil(rect.size.height * DarlingDisplayListScale));
    if (list->_pixels == nil)
        list->_pixels = [[NSMutableData alloc] initWithLength:width * height * 4];
    if (list->_pixels == nil)
        return NULL;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate([list->_pixels mutableBytes], width, height, 8, width * 4,
        space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (context == NULL)
        return NULL;
    static char pixelsKey;
    objc_setAssociatedObject((id)context, &pixelsKey, list->_pixels, OBJC_ASSOCIATION_RETAIN);
    CGContextScaleCTM(context, DarlingDisplayListScale, DarlingDisplayListScale);
    CGContextTranslateCTM(context, -rect.origin.x, -rect.origin.y);
    CGContextClipToRect(context, rect);
    return context;
}

// QUIRK: every context of a list starts in the initial state and adds to the same recording,
// which is clipped to the list's rectangle. Tier 2 (black-box), macOS 26,
// tests/src/coregraphics_display_list.m.
CGContextRef CGDisplayListContextCreate(CGDisplayListRef list)
{
    if (list == NULL)
        return NULL;
    CGContextRef context = newRecordingContext(LIST(list));
    if (context != NULL && LIST(list)->_recording == NULL)
        LIST(list)->_recording = CGContextRetain(context);
    return context;
}

void CGDisplayListDrawInContext(CGDisplayListRef list, CGContextRef context)
{
    if (list == NULL || context == NULL || LIST(list)->_recording == NULL)
        return;
    CGContextRef recording = LIST(list)->_recording;
    CGImageRef image = CGBitmapContextCreateImage(recording);
    CGRect rect = LIST(list)->_rect;
    rect.size.width = CGBitmapContextGetWidth(recording) / DarlingDisplayListScale;
    rect.size.height = CGBitmapContextGetHeight(recording) / DarlingDisplayListScale;
    CGContextDrawImage(context, rect, image);
    CGImageRelease(image);
}

void CGDisplayListRelease(CGDisplayListRef list)
{
    [LIST(list) release];
}

// On macOS playback then skips the operations that lie wholly outside the box, and draws the
// others whole (observed on macOS 26). One image cannot do that, so all of it is drawn.
void CGDisplayListSetBoundingBox(CGDisplayListRef list, CGRect box)
{
}
