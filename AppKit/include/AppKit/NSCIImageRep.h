#import <AppKit/NSImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <QuartzCore/CoreImage.h>

@class NSBitmapImageRep;
@class NSColor;

@interface CIColor (NSAppKitAdditions)
// nil for a color without color components (a pattern)
- (instancetype) initWithColor: (NSColor *) color;
@end

@interface CIImage (CIImageRepAdditions)
- initWithBitmapImageRep: (NSBitmapImageRep *) bitmapImageRep;
- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) fromRect
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction;
- (void) drawAtPoint: (NSPoint) point
            fromRect: (NSRect) fromRect
           operation: (NSCompositingOperation) operation
            fraction: (CGFloat) fraction;
@end

// The representation of a CIImage.
@interface NSCIImageRep : NSImageRep {
    CIImage *_image;
}
+ (instancetype) imageRepWithCIImage: (CIImage *) image;
- (instancetype) initWithCIImage: (CIImage *) image;
- (CIImage *) CIImage;
@end
