#ifndef CGCOLORSPACE_H
#define CGCOLORSPACE_H

/* Copyright (c) 2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */

#include <CoreFoundation/CoreFoundation.h>

#import <CoreGraphics/CGGeometry.h>
#import <CoreGraphics/CGDataProvider.h>

typedef struct CF_BRIDGED_TYPE(id) CGColorSpace *CGColorSpaceRef;

CF_IMPLICIT_BRIDGING_ENABLED

COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericGray;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericRGB;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericCMYK;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceDisplayP3;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedDisplayP3;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceLinearDisplayP3;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedLinearDisplayP3;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceDisplayP3_HLG;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceDisplayP3_PQ;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericRGBLinear;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceAdobeRGB1998;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceSRGB;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericGrayGamma2_2;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericXYZ;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceGenericLab;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceACESCGLinear;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_709;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_709_PQ;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_709_HLG;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceCoreMedia709;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2020;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2020_sRGBGamma;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2100_PQ;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2100_HLG;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceDisplayP3_PQ_EOTF;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2020_HLG;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2020_PQ;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceITUR_2020_PQ_EOTF;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceROMMRGB;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceDCIP3;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedSRGB;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceLinearSRGB;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedLinearSRGB;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedGray;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceLinearGray;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedLinearGray;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedLinearITUR_2020;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedITUR_2020;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceLinearITUR_2020;
COREGRAPHICS_EXPORT const CFStringRef kCGColorSpaceExtendedRange;

typedef CF_ENUM(int32_t, CGColorRenderingIntent) {
    kCGRenderingIntentDefault CF_SWIFT_NAME(defaultIntent),
    kCGRenderingIntentAbsoluteColorimetric CF_SWIFT_NAME(absoluteColorimetric),
    kCGRenderingIntentRelativeColorimetric CF_SWIFT_NAME(relativeColorimetric),
    kCGRenderingIntentPerceptual CF_SWIFT_NAME(perceptual),
    kCGRenderingIntentSaturation CF_SWIFT_NAME(saturation),
};

typedef CF_ENUM(int32_t, CGColorSpaceModel) {
    kCGColorSpaceModelUnknown = -1,
    kCGColorSpaceModelMonochrome,
    kCGColorSpaceModelRGB CF_SWIFT_NAME(rgb),
    kCGColorSpaceModelCMYK CF_SWIFT_NAME(cmyk),
    kCGColorSpaceModelLab,
    kCGColorSpaceModelDeviceN,
    kCGColorSpaceModelIndexed,
    kCGColorSpaceModelPattern,
    kCGColorSpaceModelXYZ,
};

COREGRAPHICS_EXPORT CFTypeID CGColorSpaceGetTypeID(void);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceRetain(CGColorSpaceRef colorSpace);
COREGRAPHICS_EXPORT void CGColorSpaceRelease(CGColorSpaceRef colorSpace);

// macOS 12.0: the profile is a ColorSyncProfileRef (a CFType; Cocotron has no ColorSync headers, so CFTypeRef).
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateWithColorSyncProfile(CFTypeRef profile, CFDictionaryRef options);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateDeviceRGB();
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateDeviceGray();
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateDeviceCMYK();
// whitePoint and blackPoint are CIE 1931 XYZ tristimulus values; a NULL whitePoint gives NULL (observed on macOS 26.7.3 and 10.14.4 for calibrated gray and RGB), the other NULL parameters their PDF defaults (macOS makes a space for them too; its values are not observed).
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateCalibratedGray(const CGFloat whitePoint[3], const CGFloat blackPoint[3], CGFloat gamma);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateCalibratedRGB(const CGFloat whitePoint[3], const CGFloat blackPoint[3], const CGFloat gamma[3], const CGFloat matrix[9]);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateLab(const CGFloat whitePoint[3], const CGFloat blackPoint[3], const CGFloat range[4]);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreatePattern(CGColorSpaceRef baseSpace);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateIndexed(CGColorSpaceRef baseSpace, size_t lastIndex, const unsigned char *colorTable);

COREGRAPHICS_EXPORT CGColorSpaceModel CGColorSpaceGetModel(CGColorSpaceRef self);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceGetBaseColorSpace(CGColorSpaceRef self);
COREGRAPHICS_EXPORT size_t CGColorSpaceGetColorTableCount(CGColorSpaceRef self);
COREGRAPHICS_EXPORT void CGColorSpaceGetColorTable(CGColorSpaceRef self, uint8_t *table);
COREGRAPHICS_EXPORT size_t CGColorSpaceGetNumberOfComponents(CGColorSpaceRef self);

COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateWithName(CFStringRef name)
    CF_SWIFT_NAME(CGColorSpace.init(name:));
COREGRAPHICS_EXPORT CFStringRef CGColorSpaceGetName(CGColorSpaceRef colorSpace);
COREGRAPHICS_EXPORT CFStringRef CGColorSpaceCopyName(CGColorSpaceRef colorSpace);
COREGRAPHICS_EXPORT CFDataRef CGColorSpaceCopyICCData(CGColorSpaceRef colorSpace);
COREGRAPHICS_EXPORT CFDataRef CGColorSpaceCopyICCProfile(CGColorSpaceRef colorSpace);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateWithICCProfile(CFDataRef data);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateWithICCData(CFTypeRef data);
COREGRAPHICS_EXPORT CFPropertyListRef CGColorSpaceCopyPropertyList(CGColorSpaceRef space);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateWithPropertyList(CFPropertyListRef plist);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateWithPlatformColorSpace(const void *ref);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateICCBased(
    size_t nComponents, const CGFloat *range, CGDataProviderRef profile,
    CGColorSpaceRef alternate);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateExtended(CGColorSpaceRef space);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateExtendedLinearized(CGColorSpaceRef space);
COREGRAPHICS_EXPORT CGColorSpaceRef CGColorSpaceCreateCopyWithStandardRange(CGColorSpaceRef space);
COREGRAPHICS_EXPORT bool CGColorSpaceUsesExtendedRange(CGColorSpaceRef space);

// True if the space is RGB and covers more than 85% of the NTSC gamut (macOS 10.12, iOS 10).
COREGRAPHICS_EXPORT bool CGColorSpaceIsWideGamutRGB(CGColorSpaceRef space);

// True if the space uses a transfer function defined in ITU-R BT.2100 (PQ or HLG).
COREGRAPHICS_EXPORT bool CGColorSpaceUsesITUR_2100TF(CGColorSpaceRef space);
COREGRAPHICS_EXPORT bool CGColorSpaceIsHLGBased(CGColorSpaceRef space);
COREGRAPHICS_EXPORT bool CGColorSpaceIsPQBased(CGColorSpaceRef space);
COREGRAPHICS_EXPORT bool CGColorSpaceIsHDR(CGColorSpaceRef space);
COREGRAPHICS_EXPORT bool CGColorSpaceSupportsOutput(CGColorSpaceRef space);
// Not public
COREGRAPHICS_EXPORT bool CGColorSpaceIsICCCompatible(CGColorSpaceRef space);

CF_IMPLICIT_BRIDGING_DISABLED

#endif /* CGCOLORSPACE_H */
