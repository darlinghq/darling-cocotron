#include <CoreGraphics/CGColorConversionInfo.h>
#import <Foundation/NSObject.h>
#import <Onyx2D/O2ColorSpace.h>

const CFStringRef kCGColorConversionBlackPointCompensation =
        CFSTR("kCGColorConversionBlackPointCompensation");

@interface CGColorConversionInfoObject : NSObject {
    CGColorSpaceRef _source;
    CGColorSpaceRef _destination;
    Boolean _blackPointCompensation;
}
- (id)initWithSource:(CGColorSpaceRef)source
         destination:(CGColorSpaceRef)destination
               black:(Boolean)black;
@end

@implementation CGColorConversionInfoObject
- (id)initWithSource:(CGColorSpaceRef)source
         destination:(CGColorSpaceRef)destination
               black:(Boolean)black {
    self = [super init];
    if (self != nil) {
        _source = (CGColorSpaceRef)O2ColorSpaceRetain((O2ColorSpaceRef)source);
        _destination = (CGColorSpaceRef)O2ColorSpaceRetain((O2ColorSpaceRef)destination);
        _blackPointCompensation = black;
    }
    return self;
}

- (void)dealloc {
    O2ColorSpaceRelease((O2ColorSpaceRef)_source);
    O2ColorSpaceRelease((O2ColorSpaceRef)_destination);
    [super dealloc];
}
@end

CFTypeID CGColorConversionInfoGetTypeID(void) {
    return (CFTypeID)[CGColorConversionInfoObject self];
}

CGColorConversionInfoRef CGColorConversionInfoCreateWithOptions(
        CGColorSpaceRef src, CGColorSpaceRef dst, CFDictionaryRef options) {
    Boolean black = false;
    if (src == NULL || dst == NULL)
        return NULL;

    if (O2ColorSpaceIsDeviceDependent((O2ColorSpaceRef)src) ||
        O2ColorSpaceIsDeviceDependent((O2ColorSpaceRef)dst))
        return NULL;

    /* These models cannot represent the calibrated spaces accepted here. */
    CGColorSpaceModel sourceModel = CGColorSpaceGetModel(src);
    CGColorSpaceModel destinationModel = CGColorSpaceGetModel(dst);
    if (sourceModel == kCGColorSpaceModelIndexed ||
        sourceModel == kCGColorSpaceModelPattern ||
        sourceModel == kCGColorSpaceModelDeviceN ||
        destinationModel == kCGColorSpaceModelIndexed ||
        destinationModel == kCGColorSpaceModelPattern ||
        destinationModel == kCGColorSpaceModelDeviceN)
        return NULL;

    if (options != NULL) {
        CFTypeRef value = CFDictionaryGetValue(options,
                                               kCGColorConversionBlackPointCompensation);
        if (value != NULL) {
            if (CFGetTypeID(value) != CFBooleanGetTypeID())
                return NULL;
            black = CFBooleanGetValue((CFBooleanRef)value);
        }
    }

    return (CGColorConversionInfoRef)[[CGColorConversionInfoObject alloc]
            initWithSource:src destination:dst black:black];
}

CGColorConversionInfoRef CGColorConversionInfoCreate(CGColorSpaceRef src,
                                                      CGColorSpaceRef dst) {
    return CGColorConversionInfoCreateWithOptions(src, dst, NULL);
}

CGColorConversionInfoRef CGColorConversionInfoRetain(CGColorConversionInfoRef info) {
    return (CGColorConversionInfoRef)[(id)info retain];
}

void CGColorConversionInfoRelease(CGColorConversionInfoRef info) {
    [(id)info release];
}
