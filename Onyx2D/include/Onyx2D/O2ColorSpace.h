/* Copyright (c) 2007 Christopher J. W. Lloyd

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

#import <Foundation/NSObject.h>

@class O2ColorSpace;

typedef O2ColorSpace *O2ColorSpaceRef;

#import <Onyx2D/O2ColorConversion.h>
#import <CoreFoundation/CFData.h>
#import <Onyx2D/O2Function.h>

typedef enum {
    kO2RenderingIntentDefault,
    kO2RenderingIntentAbsoluteColorimetric,
    kO2RenderingIntentRelativeColorimetric,
    kO2RenderingIntentPerceptual,
    kO2RenderingIntentSaturation,
} O2ColorRenderingIntent;

typedef enum {
    kO2ColorSpaceModelMonochrome,
    kO2ColorSpaceModelRGB,
    kO2ColorSpaceModelCMYK,
    kO2ColorSpaceModelLab,
    kO2ColorSpaceModelDeviceN,
    kO2ColorSpaceModelIndexed,
    kO2ColorSpaceModelPattern,
} O2ColorSpaceModel;

@interface O2ColorSpace : NSObject <NSCopying> {
    O2ColorSpaceModel _type;
    BOOL _isPlatformRGB;
    CFStringRef _name;
    O2ColorSpace *_patternBase;
    CFDataRef _iccData;
}

- (O2ColorSpaceModel) type;

O2ColorSpaceRef O2ColorSpaceRetain(O2ColorSpaceRef self);
void O2ColorSpaceRelease(O2ColorSpaceRef self);

O2ColorSpaceRef O2ColorSpaceCreateDeviceGray(void);
O2ColorSpaceRef O2ColorSpaceCreateDeviceRGB(void);
O2ColorSpaceRef O2ColorSpaceCreateDeviceCMYK(void);
O2ColorSpaceRef O2ColorSpaceCreatePattern(O2ColorSpaceRef baseSpace);
O2ColorSpaceRef O2ColorSpaceCreateIndexed(O2ColorSpaceRef baseSpace, size_t lastIndex, const unsigned char *colorTable);
O2ColorSpaceRef O2ColorSpaceCreateDeviceN(const char **names,
                                          O2ColorSpaceRef alternateSpace,
                                          O2FunctionRef tintTransform);

// Calibrated gray, calibrated RGB and Lab spaces (the CalGray, CalRGB and Lab spaces of PDF 1.7, 8.6.5). The parameters are
// kept and tell two such spaces apart; colours of the gray and RGB ones are treated as device colours of the same model, Lab
// colours are not converted. A NULL white point gives NULL; a NULL black point is (0, 0, 0), a NULL gamma is 1 (all three
// components for RGB), a NULL matrix is the identity and a NULL Lab range is (-100, 100, -100, 100): the defaults of PDF.
// QUIRK: black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): a NULL white point gives NULL for calibrated gray and
// RGB (a Lab space with a NULL white point crashes there; NULL here), and NULL for the other parameters still makes a space
// (the values macOS then uses are not observable). Test: tests/coregraphics-colorspace-calibrated-lab.c
O2ColorSpaceRef O2ColorSpaceCreateCalibratedGray(const O2Float *whitePoint, const O2Float *blackPoint, O2Float gamma);
O2ColorSpaceRef O2ColorSpaceCreateCalibratedRGB(const O2Float *whitePoint, const O2Float *blackPoint, const O2Float *gamma,
                                                const O2Float *matrix);
O2ColorSpaceRef O2ColorSpaceCreateLab(const O2Float *whitePoint, const O2Float *blackPoint, const O2Float *range);
// YES for a space made by one of the three functions above (Lab included).
BOOL O2ColorSpaceIsCalibrated(O2ColorSpaceRef self);

O2ColorSpaceRef O2ColorSpaceCreatePlatformRGB(void);
BOOL O2ColorSpaceIsPlatformRGB(O2ColorSpaceRef self);

// The colorimetric profile of a named color space (see O2ColorConversion.h);
// NO for device, indexed, pattern and DeviceN spaces and for names without one.
BOOL O2ColorSpaceGetColorProfile(O2ColorSpaceRef self, O2ColorProfile *profile);

// The ICC profile of a space: the profile it was created from, or a
// synthesized one for the named spaces with a colorimetric profile; NULL for
// every other space.
CFDataRef O2ColorSpaceCopyICCData(O2ColorSpaceRef self);

// A space for an ICC profile (gray, RGB or CMYK data color space). A profile
// that is the one of a named space gives that space; any other is kept as is
// (so it can be copied back) and its colors are treated as device colors of
// the same model. NULL when the data is not a usable ICC profile.
O2ColorSpaceRef O2ColorSpaceCreateWithICCData(CFDataRef profile);

size_t O2ColorSpaceGetNumberOfComponents(O2ColorSpaceRef self);

// The space an indexed space picks its colors from, or the underlying space of a pattern space; NULL for other spaces.
O2ColorSpaceRef O2ColorSpaceGetBaseColorSpace(O2ColorSpaceRef self);
// The number of entries in an indexed space's table; 0 for other spaces.
size_t O2ColorSpaceGetColorTableCount(O2ColorSpaceRef self);
// Copies the table of an indexed space (entries times the base's components bytes); does nothing for other spaces.
void O2ColorSpaceGetColorTable(O2ColorSpaceRef self, unsigned char *table);

O2ColorSpaceModel O2ColorSpaceGetModel(O2ColorSpaceRef self);

- initWithPlatformRGB;

- (BOOL) isEqualToColorSpace: (O2ColorSpaceRef) other;

extern const CFStringRef kO2ColorSpaceSRGB;
extern const CFStringRef kO2ColorSpaceGenericGrayGamma2_2;
extern const CFStringRef kO2ColorSpaceLinearGray;
extern const CFStringRef kO2ColorSpaceGenericCMYK;

O2ColorSpaceRef O2ColorSpaceCreateWithName(CFStringRef name);
CFStringRef O2ColorSpaceGetName(O2ColorSpaceRef colorSpace);

@end

@interface O2ColorSpace_indexed : O2ColorSpace {
    O2ColorSpace *_base;
    size_t _hival;
    unsigned char *_bytes;
}

- initWithColorSpace: (O2ColorSpaceRef) baseColorSpace
               hival: (size_t) hival
               bytes: (const unsigned char *) bytes;
- (O2ColorSpaceRef) baseColorSpace;
- (size_t) hival;
- (const unsigned char *) paletteBytes;

@end

@interface O2ColorSpace_calibrated : O2ColorSpace {
  @public
    O2Float _whitePoint[3];
    O2Float _blackPoint[3];
    O2Float _gamma[3];
    O2Float _matrix[9];
    O2Float _range[4];
}
@end

@interface O2ColorSpace_DeviceN : O2ColorSpace {
  @public
    size_t _numberOfComponents;
  @protected
    char **_names;
    O2ColorSpaceRef _alternateSpace;
    O2FunctionRef _tintTransform;
}

- initWithComponentNames: (const char **) names
          alternateSpace: (O2ColorSpaceRef) altSpace
           tintTransform: (O2FunctionRef) tintTransform;

- (O2ColorSpaceRef) alternateSpace;
- (O2FunctionRef) tintTransform;

@end
