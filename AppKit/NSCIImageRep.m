#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSCIImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImageRep.h>
#import <AppKit/NSRaise.h>
#include <limits.h>
#ifndef __ppc__ // AppKit's ppc slice does not link CoreImage
#import <QuartzCore/CIContext.h>
#endif

#ifndef __ppc__ // AppKit's ppc slice does not link CoreImage
// The CIColor keeps the color space of the color's CGColor, as black-box observation of macOS 10.14.4 shows
// (tests/appkit-ci-color-from-ns-color.m).
@implementation CIColor (NSAppKitAdditions)

- (instancetype) initWithColor: (NSColor *) color {
    CGColorRef cgColor = [color CGColor];

    // a pattern color has no components
    if (cgColor == NULL || CGColorGetPattern(cgColor) != NULL) {
        [self release];
        return nil;
    }
    return [self initWithCGColor: cgColor];
}

@end
#endif

@implementation CIImage (CIImageRepAdditions)

- initWithBitmapImageRep: (NSBitmapImageRep *) bitmapImageRep {
    return [self initWithCGImage: [bitmapImageRep CGImage]];
}

#ifndef __ppc__
// fromRect is in the image's own coordinates and goes to rect; the pixels outside the extent are transparent.
- (void) drawInRect: (NSRect) rect
           fromRect: (NSRect) fromRect
          operation: (NSCompositingOperation) operation
           fraction: (CGFloat) fraction
{
    NSGraphicsContext *graphicsContext = [NSGraphicsContext currentContext];
    if (graphicsContext == nil)
        return;

    CGContextRef context = [graphicsContext graphicsPort];
    NSCompositingOperation previousOperation = [graphicsContext compositingOperation];

    CGContextSaveGState(context);
    @try {
        CGContextSetAlpha(context, fraction);
        [graphicsContext setCompositingOperation: operation];
        [[CIContext contextWithCGContext: context options: nil] drawImage: self
                                                                  inRect: NSRectToCGRect(rect)
                                                                fromRect: NSRectToCGRect(fromRect)];
    } @finally {
        CGContextRestoreGState(context);
        [graphicsContext setCompositingOperation: previousOperation];
    }
}

- (void) drawAtPoint: (NSPoint) point
            fromRect: (NSRect) fromRect
           operation: (NSCompositingOperation) operation
            fraction: (CGFloat) fraction
{
    [self drawInRect: NSMakeRect(point.x, point.y, fromRect.size.width, fromRect.size.height)
            fromRect: fromRect
           operation: operation
            fraction: fraction];
}
#endif

@end

// The representation of a CIImage: its size is that of the extent. An infinite image has an infinite size and
// draws nothing by itself.
@implementation NSCIImageRep

+ (instancetype) imageRepWithCIImage: (CIImage *) image {
    return [[[self alloc] initWithCIImage: image] autorelease];
}

- (instancetype) initWithCIImage: (CIImage *) image {
    NSParameterAssert(image != nil);
    if ((self = [super init])) {
        _image = [image retain];
        CGRect extent = [image extent];
        BOOL infinite = CGRectIsInfinite(extent);
        _size = NSMakeSize(extent.size.width, extent.size.height);
        _pixelsWide = infinite ? INT_MAX : (int) extent.size.width;
        _pixelsHigh = infinite ? INT_MAX : (int) extent.size.height;
        _colorSpaceName = [NSCalibratedRGBColorSpace copy];
        _bitsPerSample = 0;
        _hasAlpha = NO;
        _isOpaque = NO;
    }
    return self;
}

- (instancetype) copyWithZone: (NSZone *) zone {
    NSCIImageRep *copy = [super copyWithZone: zone];
    copy->_image = [_image retain];
    return copy;
}

- (void) dealloc {
    [_image release];
    [super dealloc];
}

- (CIImage *) CIImage {
    return _image;
}

- (BOOL) draw {
#ifdef __ppc__
    return NO;
#else
    CGRect extent = [_image extent];
    if (CGRectIsInfinite(extent) || CGRectIsEmpty(extent))
        return NO;
    [[CIContext contextWithCGContext: [[NSGraphicsContext currentContext] graphicsPort] options: nil]
            drawImage: _image
               inRect: CGRectMake(0, 0, extent.size.width, extent.size.height)
             fromRect: extent];
    return YES;
#endif
}

@end
