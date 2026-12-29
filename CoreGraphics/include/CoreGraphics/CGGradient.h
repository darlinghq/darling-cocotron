#ifndef CGGRADIENT_H
#define CGGRADIENT_H

#import <CoreGraphics/CGColorSpace.h>
#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CoreGraphicsExport.h>

CF_IMPLICIT_BRIDGING_ENABLED

typedef struct CGGradient *CGGradientRef;

typedef CF_OPTIONS(uint32_t, CGGradientDrawingOptions)
{
    kCGGradientDrawsBeforeStartLocation = 0x01,
    kCGGradientDrawsAfterEndLocation = 0x02
};

CGGradientRef _Nullable CGGradientCreateWithColorComponents(CGColorSpaceRef _Nullable colorSpace,
                                                  const CGFloat components[_Nonnull],
                                                  const CGFloat locations[_Nullable],
                                                  size_t count)
    CF_SWIFT_NAME(CGGradient.init(colorSpace:colorComponents:locations:count:));
CGGradientRef _Nullable CGGradientCreateWithColors(CGColorSpaceRef _Nullable colorSpace,
                                         CFArrayRef _Nonnull colors,
                                         const CGFloat locations[_Nullable])
    CF_SWIFT_NAME(CGGradient.init(colorsSpace:colors:locations:));

void CGGradientRelease(CGGradientRef _Nullable self);
CGGradientRef _Nullable CGGradientRetain(CGGradientRef _Nullable self);

COREGRAPHICS_EXPORT CFTypeID CGGradientGetTypeID(void);

CF_IMPLICIT_BRIDGING_DISABLED

#endif /* CGGRADIENT_H */
