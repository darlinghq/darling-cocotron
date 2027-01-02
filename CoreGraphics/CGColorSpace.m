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

#import <CoreGraphics/CGColorSpace.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2ColorICC.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Onyx2D/O2DataProvider.h>
#include <stdio.h>
#include <stdlib.h>

const CFStringRef kCGColorSpaceDisplayP3 = CFSTR("kCGColorSpaceDisplayP3");
const CFStringRef kCGColorSpaceExtendedDisplayP3 =
        CFSTR("kCGColorSpaceExtendedDisplayP3");
const CFStringRef kCGColorSpaceLinearDisplayP3 =
        CFSTR("kCGColorSpaceLinearDisplayP3");
const CFStringRef kCGColorSpaceExtendedLinearDisplayP3 =
        CFSTR("kCGColorSpaceExtendedLinearDisplayP3");
const CFStringRef kCGColorSpaceDisplayP3_HLG =
        CFSTR("kCGColorSpaceDisplayP3_HLG");
const CFStringRef kCGColorSpaceDisplayP3_PQ =
        CFSTR("kCGColorSpaceDisplayP3_PQ");
const CFStringRef kCGColorSpaceGenericGray = CFSTR("kCGColorSpaceGenericGray");
const CFStringRef kCGColorSpaceGenericRGB = CFSTR("kCGColorSpaceGenericRGB");
const CFStringRef kCGColorSpaceGenericCMYK = CFSTR("kCGColorSpaceGenericCMYK");
const CFStringRef kCGColorSpaceGenericRGBLinear =
        CFSTR("kCGColorSpaceGenericRGBLinear");
const CFStringRef kCGColorSpaceAdobeRGB1998 =
        CFSTR("kCGColorSpaceAdobeRGB1998");
const CFStringRef kCGColorSpaceSRGB = CFSTR("kCGColorSpaceSRGB");
const CFStringRef kCGColorSpaceGenericGrayGamma2_2 =
        CFSTR("kCGColorSpaceGenericGrayGamma2_2");
const CFStringRef kCGColorSpaceGenericXYZ = CFSTR("kCGColorSpaceGenericXYZ");
const CFStringRef kCGColorSpaceGenericLab = CFSTR("kCGColorSpaceGenericLab");
const CFStringRef kCGColorSpaceACESCGLinear =
        CFSTR("kCGColorSpaceACESCGLinear");
const CFStringRef kCGColorSpaceITUR_709 = CFSTR("kCGColorSpaceITUR_709");
const CFStringRef kCGColorSpaceCoreMedia709 = CFSTR("kCGColorSpaceCoreMedia709");
const CFStringRef kCGColorSpaceITUR_709_PQ = CFSTR("kCGColorSpaceITUR_709_PQ");
const CFStringRef kCGColorSpaceITUR_709_HLG = CFSTR("kCGColorSpaceITUR_709_HLG");
const CFStringRef kCGColorSpaceITUR_2020 = CFSTR("kCGColorSpaceITUR_2020");
const CFStringRef kCGColorSpaceITUR_2020_sRGBGamma =
        CFSTR("kCGColorSpaceITUR_2020_sRGBGamma");
const CFStringRef kCGColorSpaceITUR_2100_PQ = CFSTR("kCGColorSpaceITUR_2100_PQ");
const CFStringRef kCGColorSpaceITUR_2100_HLG = CFSTR("kCGColorSpaceITUR_2100_HLG");
// Deprecated names, with the values of macOS 26.7.3: those of the spaces that
// replaced them. Test: tests/coregraphics-colorspace-alias-names.c
const CFStringRef kCGColorSpaceDisplayP3_PQ_EOTF =
        CFSTR("kCGColorSpaceDisplayP3_PQ");
const CFStringRef kCGColorSpaceITUR_2020_HLG =
        CFSTR("kCGColorSpaceITUR_2100_HLG");
const CFStringRef kCGColorSpaceITUR_2020_PQ =
        CFSTR("kCGColorSpaceITUR_2100_PQ");
const CFStringRef kCGColorSpaceITUR_2020_PQ_EOTF =
        CFSTR("kCGColorSpaceITUR_2100_PQ");
const CFStringRef kCGColorSpaceROMMRGB = CFSTR("kCGColorSpaceROMMRGB");
const CFStringRef kCGColorSpaceDCIP3 = CFSTR("kCGColorSpaceDCIP3");
const CFStringRef kCGColorSpaceExtendedSRGB =
        CFSTR("kCGColorSpaceExtendedSRGB");
const CFStringRef kCGColorSpaceLinearSRGB = CFSTR("kCGColorSpaceLinearSRGB");
const CFStringRef kCGColorSpaceExtendedLinearSRGB =
        CFSTR("kCGColorSpaceExtendedLinearSRGB");
const CFStringRef kCGColorSpaceExtendedGray =
        CFSTR("kCGColorSpaceExtendedGray");
const CFStringRef kCGColorSpaceLinearGray = CFSTR("kCGColorSpaceLinearGray");
const CFStringRef kCGColorSpaceExtendedLinearGray =
        CFSTR("kCGColorSpaceExtendedLinearGray");
const CFStringRef kCGColorSpaceExtendedLinearITUR_2020 =
        CFSTR("kCGColorSpaceExtendedLinearITUR_2020");
const CFStringRef kCGColorSpaceExtendedITUR_2020 =
        CFSTR("kCGColorSpaceExtendedITUR_2020");
const CFStringRef kCGColorSpaceLinearITUR_2020 =
        CFSTR("kCGColorSpaceLinearITUR_2020");

// The key, in the options of color-space creation, that asks for an extended-range space.
const CFStringRef kCGColorSpaceExtendedRange = CFSTR("kCGColorSpaceExtendedRange");

// CGColorSpaceRef is an O2ColorSpace; give it CGColorSpace's type ID for
// CFGetTypeID.
@implementation O2ColorSpace (CGColorSpaceTypeID)

- (CFTypeID) _cfTypeID {
    return CGColorSpaceGetTypeID();
}

@end

CFTypeID CGColorSpaceGetTypeID(void) {
    return (CFTypeID) [O2ColorSpace self];
}

CGColorSpaceRef CGColorSpaceRetain(CGColorSpaceRef colorSpace) {
    return (CGColorSpaceRef)O2ColorSpaceRetain((O2ColorSpaceRef)colorSpace);
}

void CGColorSpaceRelease(CGColorSpaceRef colorSpace) {
    O2ColorSpaceRelease((O2ColorSpaceRef)colorSpace);
}

CGColorSpaceRef CGColorSpaceCreateDeviceRGB() {
    return (CGColorSpaceRef)O2ColorSpaceCreateDeviceRGB();
}

CGColorSpaceRef CGColorSpaceCreateDeviceGray() {
    return (CGColorSpaceRef)O2ColorSpaceCreateDeviceGray();
}

CGColorSpaceRef CGColorSpaceCreateDeviceCMYK() {
    return (CGColorSpaceRef)O2ColorSpaceCreateDeviceCMYK();
}

CGColorSpaceRef CGColorSpaceCreatePattern(CGColorSpaceRef baseSpace) {
    return (CGColorSpaceRef)O2ColorSpaceCreatePattern((O2ColorSpaceRef)baseSpace);
}

CGColorSpaceRef CGColorSpaceCreateIndexed(CGColorSpaceRef baseSpace, size_t lastIndex, const unsigned char *colorTable) {
    return (CGColorSpaceRef)O2ColorSpaceCreateIndexed((O2ColorSpaceRef)baseSpace, lastIndex, colorTable);
}

CGColorSpaceRef CGColorSpaceCreateCalibratedGray(const CGFloat whitePoint[3], const CGFloat blackPoint[3], CGFloat gamma) {
    return (CGColorSpaceRef)O2ColorSpaceCreateCalibratedGray(whitePoint, blackPoint, gamma);
}

CGColorSpaceRef CGColorSpaceCreateCalibratedRGB(const CGFloat whitePoint[3], const CGFloat blackPoint[3], const CGFloat gamma[3],
                                                const CGFloat matrix[9]) {
    return (CGColorSpaceRef)O2ColorSpaceCreateCalibratedRGB(whitePoint, blackPoint, gamma, matrix);
}

CGColorSpaceRef CGColorSpaceCreateLab(const CGFloat whitePoint[3], const CGFloat blackPoint[3], const CGFloat range[4]) {
    return (CGColorSpaceRef)O2ColorSpaceCreateLab(whitePoint, blackPoint, range);
}

CGColorSpaceRef CGColorSpaceGetBaseColorSpace(CGColorSpaceRef self) {
    return (CGColorSpaceRef)O2ColorSpaceGetBaseColorSpace((O2ColorSpaceRef)self);
}

size_t CGColorSpaceGetColorTableCount(CGColorSpaceRef self) {
    return O2ColorSpaceGetColorTableCount((O2ColorSpaceRef)self);
}

void CGColorSpaceGetColorTable(CGColorSpaceRef self, uint8_t *table) {
    O2ColorSpaceGetColorTable((O2ColorSpaceRef)self, table);
}

CGColorSpaceModel CGColorSpaceGetModel(CGColorSpaceRef self) {
    return (CGColorSpaceModel)O2ColorSpaceGetModel((O2ColorSpaceRef)self);
}

size_t CGColorSpaceGetNumberOfComponents(CGColorSpaceRef self) {
    return O2ColorSpaceGetNumberOfComponents((O2ColorSpaceRef)self);
}

CGColorSpaceRef CGColorSpaceCreateWithName(CFStringRef name) {
    return (CGColorSpaceRef) O2ColorSpaceCreateWithName(name);
}

CFStringRef CGColorSpaceGetName(CGColorSpaceRef colorSpace) {
    return O2ColorSpaceGetName((O2ColorSpaceRef)colorSpace);
}

CFStringRef CGColorSpaceCopyName(CGColorSpaceRef colorSpace) {
    CFStringRef name = CGColorSpaceGetName(colorSpace);
    if (name != NULL)
        CFRetain(name);
    return name;
}

CFDataRef CGColorSpaceCopyICCData(CGColorSpaceRef colorSpace) {
    // Only the named spaces with a colorimetric profile have ICC data
    // (synthesized from that profile); device and other spaces report NULL.
    return O2ColorSpaceCopyICCData((O2ColorSpaceRef)colorSpace);
}

// A property list that CGColorSpaceCreateWithPropertyList makes the space again
// from. Apple does not document what the list holds, so this is Darling's own:
// the name of a named space, or else the ICC data; a space that has neither has
// no property list. A list written on macOS may not be read back here.
CFPropertyListRef CGColorSpaceCopyPropertyList(CGColorSpaceRef space) {
    if (space == NULL)
        return NULL;
    CFStringRef name = CGColorSpaceCopyName(space);
    if (name != NULL)
        return name;
    return CGColorSpaceCopyICCData(space);
}

CGColorSpaceRef CGColorSpaceCreateWithPropertyList(CFPropertyListRef plist) {
    if (plist == NULL)
        return NULL;
    if (CFGetTypeID(plist) == CFStringGetTypeID())
        return CGColorSpaceCreateWithName((CFStringRef) plist);
    if (CFGetTypeID(plist) == CFDataGetTypeID())
        return CGColorSpaceCreateWithICCData(plist);
    return NULL;
}

CFDataRef CGColorSpaceCopyICCProfile(CGColorSpaceRef colorSpace) {
    return CGColorSpaceCopyICCData(colorSpace);
}

// The platform colour space of macOS is a ColorSync profile: the legacy profile reference of ColorSync
// (CMProfileRef) is one. The profile is turned into a colour space through its ICC data.
extern CFTypeID ColorSyncProfileGetTypeID(void);
extern CFDataRef ColorSyncProfileCopyData(CFTypeRef profile, CFErrorRef *error);

CGColorSpaceRef CGColorSpaceCreateWithPlatformColorSpace(const void *ref) {
    if (ref == NULL || CFGetTypeID(ref) != ColorSyncProfileGetTypeID())
        return NULL;

    CFDataRef data = ColorSyncProfileCopyData((CFTypeRef) ref, NULL);
    CGColorSpaceRef space = data != NULL ? CGColorSpaceCreateWithICCProfile(data) : NULL;

    if (data != NULL)
        CFRelease(data);
    return space;
}

// QUIRK: Apple documents no option keys for this function. Black-box observation of macOS 26.7.3 (tier 2):
// kCGColorSpaceExtendedRange with kCFBooleanTrue gives the extended form of the space (NULL for a CMYK profile); any
// other value, another key and an empty dictionary change nothing; NULL and an object that is no profile give NULL.
// Only the named spaces with an extended form have one here; any other space keeps its standard range, and the
// first such call says so.
// Test: tests/coregraphics-colorspace-colorsync-profile.c
CGColorSpaceRef CGColorSpaceCreateWithColorSyncProfile(CFTypeRef profile, CFDictionaryRef options) {
    CGColorSpaceRef space = CGColorSpaceCreateWithPlatformColorSpace(profile);
    if (space == NULL || options == NULL || CFGetTypeID(options) != CFDictionaryGetTypeID() ||
        CFDictionaryGetValue(options, kCGColorSpaceExtendedRange) != kCFBooleanTrue)
        return space;

    if (CGColorSpaceGetModel(space) == kCGColorSpaceModelCMYK) {
        CGColorSpaceRelease(space);
        return NULL;
    }
    CGColorSpaceRef extended = CGColorSpaceCreateExtended(space);
    if (extended != NULL) {
        CGColorSpaceRelease(space);
        return extended;
    }
    static bool said;
    if (!said) {
        said = true;
        fprintf(stderr, "CoreGraphics: CGColorSpaceCreateWithColorSyncProfile: no extended range for this profile, "
                        "the color space has the standard range\n");
    }
    return space;
}

CGColorSpaceRef CGColorSpaceCreateWithICCProfile(CFDataRef data) {
    return (CGColorSpaceRef) O2ColorSpaceCreateWithICCData(data);
}

// QUIRK: the documentation types the parameter CFTypeRef without saying which
// types it takes. Black-box observation of macOS 26.7.3 (tier 2): a CFData
// holding an ICC profile and a CGDataProvider over the same data both give a
// colour space; NULL, an object of another type (a CFString) and data that is no
// profile give NULL.
// Test: the provider case of tests/coregraphics-colorspace-create-with-icc-data.c
CGColorSpaceRef CGColorSpaceCreateWithICCData(CFTypeRef data) {
    if (data == NULL)
        return NULL;
    if (CFGetTypeID(data) == CFDataGetTypeID())
        return CGColorSpaceCreateWithICCProfile((CFDataRef) data);
    if ([(id) data isKindOfClass: [O2DataProvider class]]) {
        CFDataRef copied = CGDataProviderCopyData((CGDataProviderRef) data);
        CGColorSpaceRef space = copied != NULL ? CGColorSpaceCreateWithICCProfile(copied) : NULL;

        if (copied != NULL)
            CFRelease(copied);
        return space;
    }
    return NULL;
}

// Whether the provider's data has the header of an ICC profile (ICC.1: the profile size in the first four bytes and
// the 'acsp' signature at offset 36), whatever its data colour space.
static bool hasICCProfileHeader(CGDataProviderRef provider) {
    CFDataRef data = CGDataProviderCopyData(provider);
    if (data == NULL)
        return false;
    const UInt8 *p = CFDataGetBytePtr(data);
    CFIndex length = CFDataGetLength(data);
    bool header = length >= 128 &&
                  (CFIndex) (((uint32_t) p[0] << 24) | ((uint32_t) p[1] << 16) | ((uint32_t) p[2] << 8) | p[3]) == length &&
                  memcmp(p + 36, "acsp", 4) == 0;
    CFRelease(data);
    return header;
}

// QUIRK: the documentation says the profile gives the colour space and the alternate space is used when the profile
// cannot be used. Black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): a profile whose data colour space does
// not have nComponents components, and data that is no ICC profile, give the alternate space when it has
// nComponents components, and NULL otherwise (no alternate, or one of another component count).
// A valid profile of a data colour space Onyx2D does not model (not gray, RGB or CMYK) gives a space on macOS; here
// it gives the alternate, or the device space of nComponents components rather than NULL. The range is not used.
// Test: tests/coregraphics-colorspace-icc-based.c
CGColorSpaceRef CGColorSpaceCreateICCBased(size_t nComponents, const CGFloat *range,
                                           CGDataProviderRef profile,
                                           CGColorSpaceRef alternate)
{
    if (profile == NULL)
        return NULL;
    if (nComponents != 1 && nComponents != 3 && nComponents != 4)
        return NULL;

    CGColorSpaceRef space = CGColorSpaceCreateWithICCData(profile);
    bool modelled = space != NULL;
    if (space != NULL) {
        if (CGColorSpaceGetNumberOfComponents(space) == nComponents)
            return space;
        CGColorSpaceRelease(space);
    }

    if (alternate != NULL &&
        CGColorSpaceGetNumberOfComponents(alternate) == nComponents)
        return CGColorSpaceRetain(alternate);

    if (modelled || !hasICCProfileHeader(profile))
        return NULL;

    switch (nComponents) {
    case 1:
        return CGColorSpaceCreateDeviceGray();
    case 3:
        return CGColorSpaceCreateDeviceRGB();
    default:
        return CGColorSpaceCreateDeviceCMYK();
    }
}

typedef struct {
    const CFStringRef *name;
    const CFStringRef *standard;
    const CFStringRef *extended;
    const CFStringRef *extendedLinear;
} CGColorSpaceRangeForms;

// each named space with the forms of it that use the standard range, the
// extended range, and the extended range with a linear transfer function
static const CGColorSpaceRangeForms rangeForms[] = {
    {&kCGColorSpaceSRGB, &kCGColorSpaceSRGB, &kCGColorSpaceExtendedSRGB, &kCGColorSpaceExtendedLinearSRGB},
    {&kCGColorSpaceExtendedSRGB, &kCGColorSpaceSRGB, &kCGColorSpaceExtendedSRGB, &kCGColorSpaceExtendedLinearSRGB},
    {&kCGColorSpaceLinearSRGB, &kCGColorSpaceLinearSRGB, &kCGColorSpaceExtendedLinearSRGB, &kCGColorSpaceExtendedLinearSRGB},
    {&kCGColorSpaceExtendedLinearSRGB, &kCGColorSpaceLinearSRGB, &kCGColorSpaceExtendedLinearSRGB, &kCGColorSpaceExtendedLinearSRGB},
    {&kCGColorSpaceDisplayP3, &kCGColorSpaceDisplayP3, &kCGColorSpaceExtendedDisplayP3, &kCGColorSpaceExtendedLinearDisplayP3},
    {&kCGColorSpaceExtendedDisplayP3, &kCGColorSpaceDisplayP3, &kCGColorSpaceExtendedDisplayP3, &kCGColorSpaceExtendedLinearDisplayP3},
    {&kCGColorSpaceLinearDisplayP3, &kCGColorSpaceLinearDisplayP3, &kCGColorSpaceExtendedLinearDisplayP3, &kCGColorSpaceExtendedLinearDisplayP3},
    {&kCGColorSpaceExtendedLinearDisplayP3, &kCGColorSpaceLinearDisplayP3, &kCGColorSpaceExtendedLinearDisplayP3, &kCGColorSpaceExtendedLinearDisplayP3},
    {&kCGColorSpaceITUR_2020, &kCGColorSpaceITUR_2020, &kCGColorSpaceExtendedITUR_2020, &kCGColorSpaceExtendedLinearITUR_2020},
    {&kCGColorSpaceExtendedITUR_2020, &kCGColorSpaceITUR_2020, &kCGColorSpaceExtendedITUR_2020, &kCGColorSpaceExtendedLinearITUR_2020},
    {&kCGColorSpaceLinearITUR_2020, &kCGColorSpaceLinearITUR_2020, &kCGColorSpaceExtendedLinearITUR_2020, &kCGColorSpaceExtendedLinearITUR_2020},
    {&kCGColorSpaceExtendedLinearITUR_2020, &kCGColorSpaceLinearITUR_2020, &kCGColorSpaceExtendedLinearITUR_2020, &kCGColorSpaceExtendedLinearITUR_2020},
    {&kCGColorSpaceGenericGrayGamma2_2, &kCGColorSpaceGenericGrayGamma2_2, &kCGColorSpaceExtendedGray, &kCGColorSpaceExtendedLinearGray},
    {&kCGColorSpaceExtendedGray, &kCGColorSpaceGenericGrayGamma2_2, &kCGColorSpaceExtendedGray, &kCGColorSpaceExtendedLinearGray},
    {&kCGColorSpaceLinearGray, &kCGColorSpaceLinearGray, &kCGColorSpaceExtendedLinearGray, &kCGColorSpaceExtendedLinearGray},
    {&kCGColorSpaceExtendedLinearGray, &kCGColorSpaceLinearGray, &kCGColorSpaceExtendedLinearGray, &kCGColorSpaceExtendedLinearGray},
};

static const CGColorSpaceRangeForms *rangeFormsForSpace(CGColorSpaceRef space) {
    CFStringRef name = CGColorSpaceGetName(space);
    if (name == NULL)
        return NULL;
    for (size_t i = 0; i < sizeof(rangeForms) / sizeof(rangeForms[0]); i++) {
        if (CFEqual(name, *rangeForms[i].name))
            return &rangeForms[i];
    }
    return NULL;
}

CGColorSpaceRef CGColorSpaceCreateExtended(CGColorSpaceRef space) {
    const CGColorSpaceRangeForms *forms = rangeFormsForSpace(space);
    return forms ? CGColorSpaceCreateWithName(*forms->extended) : NULL;
}

CGColorSpaceRef CGColorSpaceCreateExtendedLinearized(CGColorSpaceRef space) {
    const CGColorSpaceRangeForms *forms = rangeFormsForSpace(space);
    return forms ? CGColorSpaceCreateWithName(*forms->extendedLinear) : NULL;
}

// a space that already uses the standard range, or that has no other form,
// is returned as it is
CGColorSpaceRef CGColorSpaceCreateCopyWithStandardRange(CGColorSpaceRef space) {
    if (space == NULL)
        return NULL;
    const CGColorSpaceRangeForms *forms = rangeFormsForSpace(space);
    if (forms == NULL || forms->name == forms->standard)
        return CGColorSpaceRetain(space);
    return CGColorSpaceCreateWithName(*forms->standard);
}

bool CGColorSpaceUsesExtendedRange(CGColorSpaceRef space) {
    const CGColorSpaceRangeForms *forms = rangeFormsForSpace(space);
    return forms != NULL && forms->name == forms->extended;
}

bool CGColorSpaceUsesITUR_2100TF(CGColorSpaceRef space) {
    CFStringRef name = space != NULL ? CGColorSpaceGetName(space) : NULL;
    if (name == NULL)
        return false;
    return CFEqual(name, kCGColorSpaceITUR_2100_PQ) ||
           CFEqual(name, kCGColorSpaceITUR_2100_HLG) ||
           CFEqual(name, kCGColorSpaceDisplayP3_PQ) ||
           CFEqual(name, kCGColorSpaceDisplayP3_HLG) ||
           CFEqual(name, kCGColorSpaceITUR_709_PQ) ||
           CFEqual(name, kCGColorSpaceITUR_709_HLG);
}

bool CGColorSpaceIsHLGBased(CGColorSpaceRef space) {
    CFStringRef name = space != NULL ? CGColorSpaceGetName(space) : NULL;
    if (name == NULL)
        return false;
    return CFEqual(name, kCGColorSpaceITUR_2100_HLG) ||
           CFEqual(name, kCGColorSpaceDisplayP3_HLG) ||
           CFEqual(name, kCGColorSpaceITUR_709_HLG);
}

bool CGColorSpaceIsPQBased(CGColorSpaceRef space) {
    CFStringRef name = space != NULL ? CGColorSpaceGetName(space) : NULL;
    if (name == NULL)
        return false;
    return CFEqual(name, kCGColorSpaceITUR_2100_PQ) ||
           CFEqual(name, kCGColorSpaceDisplayP3_PQ) ||
           CFEqual(name, kCGColorSpaceITUR_709_PQ);
}

// Documented: true if the gamut is greater than 85% of the NTSC gamut. NULL, device, indexed and pattern spaces
// give false, as on macOS 10.14.4.
// QUIRK: a calibrated RGB space gives false whatever its matrix is (identity, Display P3 and BT.2020 matrices were
// asked), and an extended-range RGB space gives true whatever its primaries are (extended sRGB and extended linear
// sRGB included). Not documented. Evidence: black-box observation on macOS 10.14.4 (tier 2).
// Test: tests/coregraphics-colorspace-wide-gamut.c
bool CGColorSpaceIsWideGamutRGB(CGColorSpaceRef space) {
    if (space != NULL && CGColorSpaceGetModel(space) == kCGColorSpaceModelRGB) {
        if (O2ColorSpaceIsCalibrated((O2ColorSpaceRef) space))
            return false;
        if (CGColorSpaceUsesExtendedRange(space))
            return true;
    }

    // The PQ, HLG and sRGB-gamma names have no ICC data here. BT.2100 takes its primaries, which alone give the gamut,
    // from BT.2020, and the Display P3 names have those of Display P3; they are measured as these. ITUR_709_PQ and _HLG
    // have the narrow BT.709 primaries, so the false that a space without ICC data gives is right for them.
    CFStringRef name = CGColorSpaceGetName(space);
    CFStringRef samePrimaries = NULL;
    if (name != NULL) {
        if (CFEqual(name, kCGColorSpaceITUR_2100_PQ) || CFEqual(name, kCGColorSpaceITUR_2100_HLG) ||
            CFEqual(name, kCGColorSpaceITUR_2020_sRGBGamma))
            samePrimaries = kCGColorSpaceITUR_2020;
        else if (CFEqual(name, kCGColorSpaceDisplayP3_PQ) || CFEqual(name, kCGColorSpaceDisplayP3_HLG))
            samePrimaries = kCGColorSpaceDisplayP3;
    }

    CGColorSpaceRef standIn = samePrimaries != NULL ? CGColorSpaceCreateWithName(samePrimaries) : NULL;
    CFDataRef data = CGColorSpaceCopyICCData(standIn != NULL ? standIn : space);
    bool wide = O2ICCProfileIsWideGamutRGB(data);
    if (data != NULL)
        CFRelease(data);
    CGColorSpaceRelease(standIn);
    return wide;
}

// QUIRK: which spaces count as HDR is not documented. Observed on macOS 26.7.3
// (tier 2, one query per named space): true for kCGColorSpaceITUR_2100_PQ,
// kCGColorSpaceITUR_2100_HLG and kCGColorSpaceDisplayP3_PQ, false for sRGB,
// linear and extended sRGB, Display P3, ITU-R 709 and 2020, DCI-P3, ROMM, ACEScg,
// the generic gray, RGB, CMYK, Lab and XYZ spaces and a device RGB space. That is
// the BT.2100 transfer function test. A NULL space is not observed and gives false.
// Test: tests/coregraphics-colorspace-hdr-output.c
bool CGColorSpaceIsHDR(CGColorSpaceRef space) {
    return space != NULL && CGColorSpaceUsesITUR_2100TF(space);
}

// QUIRK: observed on macOS 26.7.3 (tier 2): true for every RGB, gray, CMYK, Lab
// and XYZ space queried, false for an indexed space (and a pattern space, which
// cannot be created here). A NULL space is not observed and gives false.
// Test: tests/coregraphics-colorspace-hdr-output.c
bool CGColorSpaceSupportsOutput(CGColorSpaceRef space) {
    if (space == NULL)
        return false;
    CGColorSpaceModel model = CGColorSpaceGetModel(space);
    return model != kCGColorSpaceModelIndexed && model != kCGColorSpaceModelPattern;
}

// QUIRK: values observed black-box on macOS 26.1 (probe p16); see CoreGraphicsPrivate.h.
// Evidence tier: black-box observation of the integer result, one query per space.
// Test: tests/coregraphics-colorspace-get-type.c
int32_t CGColorSpaceGetType(CGColorSpaceRef space) {
    enum {
        typeDeviceGray = 0,
        typeDeviceRGB = 1,
        typeDeviceCMYK = 2,
        typeCalibratedGray = 3,
        typeCalibratedRGB = 4,
        typeLab = 5,
        typeProfile = 6,
        typeIndexed = 7,
        typePattern = 9,
    };
    // QUIRK: a NULL space gives -1. Black-box observation on macOS 26.7.3 and 10.14.4 (tier 2).
    // Test: tests/coregraphics-colorspace-get-type.c
    if (space == NULL)
        return -1;

    CGColorSpaceModel model = CGColorSpaceGetModel(space);
    switch (model) {
    case kCGColorSpaceModelLab:
        return typeLab;
    case kCGColorSpaceModelIndexed:
        return typeIndexed;
    case kCGColorSpaceModelPattern:
        return typePattern;
    case kCGColorSpaceModelMonochrome:
    case kCGColorSpaceModelRGB:
    case kCGColorSpaceModelCMYK: {
        if (O2ColorSpaceIsCalibrated((O2ColorSpaceRef) space))
            return model == kCGColorSpaceModelMonochrome ? typeCalibratedGray : typeCalibratedRGB;
        // A named space or one made from an ICC profile; a device space has neither. A space without
        // a name has ICC data only when it was made from it, so named spaces skip the profile copy.
        if (CGColorSpaceGetName(space) != NULL)
            return typeProfile;
        CFDataRef profile = CGColorSpaceCopyICCData(space);
        if (profile != NULL) {
            CFRelease(profile);
            return typeProfile;
        }
        return model == kCGColorSpaceModelMonochrome ? typeDeviceGray
               : model == kCGColorSpaceModelRGB      ? typeDeviceRGB
                                                     : typeDeviceCMYK;
    }
    default:
        fprintf(stderr, "CoreGraphics: CGColorSpaceGetType of a colour space of model %d is not implemented\n",
                (int) model);
        abort();
    }
}

bool CGColorSpaceEqualToColorSpace(CGColorSpaceRef space1, CGColorSpaceRef space2) {
    if (space1 == space2)
        return true;
    if (space1 == NULL || space2 == NULL)
        return false;
    if (CFEqual(space1, space2))
        return true;
    if (CGColorSpaceGetModel(space1) != CGColorSpaceGetModel(space2))
        return false;

    // A profile does not hold the range, and an extended-range space has the profile of its standard form.
    if (CGColorSpaceUsesExtendedRange(space1) != CGColorSpaceUsesExtendedRange(space2))
        return false;

    // Spaces made in different ways (by name, from ICC data) are the same
    // space when their profiles are the same.
    CFDataRef data1 = CGColorSpaceCopyICCData(space1);
    CFDataRef data2 = data1 != NULL ? CGColorSpaceCopyICCData(space2) : NULL;
    bool equal = data1 != NULL && data2 != NULL && CFEqual(data1, data2);
    if (data1 != NULL)
        CFRelease(data1);
    if (data2 != NULL)
        CFRelease(data2);
    return equal;
}

// QUIRK: spaces that differ only in range (standard or extended) are equal; the primaries and the transfer function
// still count. Two NULL spaces are equal, a NULL space and another one are not. Not documented. Evidence: black-box
// observation on macOS 15.8.4, arm64 and x86_64 (tier 2).
// Test: tests/coregraphics-colorspace-equal-ignoring-range.c
bool CGColorSpaceEqualToColorSpaceIgnoringRange(CGColorSpaceRef space1, CGColorSpaceRef space2) {
    if (space1 == space2)
        return true;
    if (space1 == NULL || space2 == NULL)
        return false;

    CGColorSpaceRef standard1 = CGColorSpaceCreateCopyWithStandardRange(space1);
    CGColorSpaceRef standard2 = CGColorSpaceCreateCopyWithStandardRange(space2);
    bool equal = CGColorSpaceEqualToColorSpace(standard1, standard2);
    CGColorSpaceRelease(standard1);
    CGColorSpaceRelease(standard2);
    return equal;
}

CFStringRef CGColorSpaceCopyICCProfileDescription(CGColorSpaceRef space) {
    if (space == NULL)
        return NULL;
    CFDataRef data = CGColorSpaceCopyICCData(space);
    if (data == NULL)
        return NULL;
    CFStringRef description = O2ICCProfileCopyDescription(data);
    CFRelease(data);
    return description;
}


// Not public. GUESS: whether an ICC profile can describe colours of the space, which the gray, RGB, CMYK, Lab and XYZ
// models allow and indexed and pattern spaces do not.
bool CGColorSpaceIsICCCompatible(CGColorSpaceRef space) {
    if (space == NULL)
        return false;
    switch (CGColorSpaceGetModel(space)) {
    case kCGColorSpaceModelMonochrome:
    case kCGColorSpaceModelRGB:
    case kCGColorSpaceModelCMYK:
    case kCGColorSpaceModelLab:
    case kCGColorSpaceModelXYZ:
        return true;
    default:
        return false;
    }
}
