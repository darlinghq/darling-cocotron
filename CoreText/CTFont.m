/* Copyright (c) 2008 Christopher J. W. Lloyd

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

#include "KTEmojiPresentation.h"
#import <CoreText/CTFont.h>
#import <CoreText/CoreText.h>
#import <CoreText/KTFont.h>
#import "CTFontSPI.h"
#import "KTCoreTextInternal.h"
#import <CoreGraphics/CGContext.h>
#import <CoreGraphics/CGDataProvider.h>
#import <CoreGraphics/CGFont.h>
#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Font_freetype.h>
#import <Onyx2D/O2ScopedPool.h>
#ifdef DARLING
#define __linux__
#endif
#import FT_MULTIPLE_MASTERS_H
#import FT_SFNT_NAMES_H
#import FT_TRUETYPE_IDS_H
#ifdef DARLING
#undef __linux__
#endif
#import <objc/runtime.h>
#include <math.h>
#include <strings.h>
#include <unicode/uchar.h>
#import "KTFontDescriptor.h"
#import "KTFontFeatures.h"

// CTFontRef and NSFont are toll-free bridged. AppKit's NSFont wraps a
// KTFont, so an NSFont passed to these functions is unwrapped first.
static KTFont *ktFont(CTFontRef font) {
    id object = (id) font;
    if (object != nil && ![object isKindOfClass: [KTFont class]] &&
        [object respondsToSelector: @selector(_coreTextFont)])
        return (KTFont *) [object performSelector: @selector(_coreTextFont)];
    return (KTFont *) object;
}

// The explicit cascade list (kCTFontCascadeListAttribute) a font was created
// with: an array of font descriptors, kept with the font object.
static char fontCascadeKey;

static NSArray *fontCascade(CTFontRef font) {
    return objc_getAssociatedObject(ktFont(font), &fontCascadeKey);
}

static CTFontRef fontWithCascade(CTFontRef font, id cascade) {
    if (font != NULL && [cascade isKindOfClass: [NSArray class]] && [cascade count] > 0)
        objc_setAssociatedObject(ktFont(font), &fontCascadeKey, cascade,
                                 OBJC_ASSOCIATION_COPY);
    return font;
}

// The vertical-orientation trait a copy was asked for by CTFontCreateCopyWithSymbolicTraits. A face
// does not carry it (the traits come from the font tables), so it is kept with the font object.
static char fontVerticalKey;

BOOL KTFontIsVertical(KTFont *font) {
    return objc_getAssociatedObject(font, &fontVerticalKey) != nil;
}

static CTFontRef fontWithVertical(CTFontRef font, BOOL vertical) {
    if (font != NULL && vertical)
        objc_setAssociatedObject(ktFont(font), &fontVerticalKey, (id) kCFBooleanTrue,
                                 OBJC_ASSOCIATION_RETAIN);
    return font;
}

// The feature settings a font has, kept with the font object; see KTFontMergedFeatureSettings().
static char fontFeatureSettingsKey;

static NSArray *fontFeatureSettings(CTFontRef font) {
    return objc_getAssociatedObject(ktFont(font), &fontFeatureSettingsKey);
}

// Applies settings on top of those of a font that is owned by the caller and not yet used.
static CTFontRef fontWithFeatureSettings(CTFontRef font, NSArray *requested) {
    if (font == NULL || requested == nil)
        return font;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSArray *settings = KTFontMergedFeatureSettings(font, fontFeatureSettings(font), requested);
    objc_setAssociatedObject(ktFont(font), &fontFeatureSettingsKey, settings, OBJC_ASSOCIATION_COPY);
    [pool drain];
    return font;
}

static NSArray *featureSettingsOfAttributes(CTFontDescriptorRef attributes) {
    if (attributes == NULL)
        return nil;
    return [(id) CTFontDescriptorCopyAttribute(attributes, kCTFontFeatureSettingsAttribute)
            autorelease];
}

static id cascadeOfAttributes(CTFontDescriptorRef attributes) {
    if (attributes == NULL)
        return nil;
    return [(id) CTFontDescriptorCopyAttribute(attributes, kCTFontCascadeListAttribute)
            autorelease];
}

// The transformation matrix a font was created with, kept with the font object as the bytes of a
// CGAffineTransform. A font made without one has none stored and reads as the identity matrix.
static char fontMatrixKey;

static CGAffineTransform fontMatrix(CTFontRef font) {
    CGAffineTransform matrix = CGAffineTransformIdentity;
    NSData *data = objc_getAssociatedObject(ktFont(font), &fontMatrixKey);
    if ([data length] == sizeof(matrix))
        [data getBytes: &matrix length: sizeof(matrix)];
    return matrix;
}

// Observed on macOS 10.14.4 (x86_64, i386) and 26.7.3 (black-box, tier 2; probe 8 of the cristim
// batch10b evidence): CTFontGetMatrix returns the matrix the font was created with without its
// translation (tx and ty read 0). Test: coretext-font-matrix.
static CTFontRef fontWithMatrix(CTFontRef font, const CGAffineTransform *matrix) {
    if (font != NULL && matrix != NULL) {
        CGAffineTransform linear = *matrix;
        linear.tx = linear.ty = 0;
        if (!CGAffineTransformIsIdentity(linear))
            objc_setAssociatedObject(ktFont(font), &fontMatrixKey,
                                     [NSData dataWithBytes: &linear length: sizeof(linear)],
                                     OBJC_ASSOCIATION_RETAIN);
    }
    return font;
}

static O2Font_freetype *copyFreeTypeFont(CTFontRef font) {
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if ([(id) graphicsFont isKindOfClass: [O2Font_freetype class]])
        return (O2Font_freetype *) graphicsFont;
    if (graphicsFont != NULL)
        CGFontRelease(graphicsFont);
    return nil;
}

static CTFontRef createFont(CGFontRef graphicsFont, CGFloat size);

// Applies the kCTFontVariationAttribute of a descriptor to a font that is
// owned by the caller. Returns the font itself when there is nothing to apply
// (no variation, or a font without variation axes), else a new owned font that
// keeps the size and the cascade list, and releases the old one.
static CTFontRef fontWithVariationOfAttributes(CTFontRef font, CTFontDescriptorRef attributes) {
    if (font == NULL || attributes == NULL)
        return font;
    NSDictionary *variation =
            [(id) CTFontDescriptorCopyAttribute(attributes, kCTFontVariationAttribute) autorelease];
    if (![variation isKindOfClass: [NSDictionary class]] || [variation count] == 0)
        return font;
    O2Font_freetype *freeType = copyFreeTypeFont(font);
    O2Font_freetype *varied = [freeType copyWithVariation: variation];
    [freeType release];
    if (varied == nil)
        return font;
    CTFontRef result = createFont((CGFontRef) varied, CTFontGetSize(font));
    [varied release];
    if (result == NULL)
        return font;
    fontWithCascade(result, fontCascade(font));
    fontWithFeatureSettings(result, fontFeatureSettings(font));
    CGAffineTransform matrix = fontMatrix(font);
    fontWithMatrix(result, &matrix);
    fontWithVertical(result, objc_getAssociatedObject(ktFont(font), &fontVerticalKey) != nil);
    CFRelease(font);
    return result;
}

static CTFontRef createFont(CGFontRef graphicsFont, CGFloat size) {
    // A size of 0 or less means the default size of 12 points; NaN is kept.
    if (size <= 0)
        size = 12;
    // The bundled system font is drawn differently at different sizes (its optical size axis).
    O2Font_freetype *sized = nil;
    if ([(id) graphicsFont isKindOfClass: [O2Font_freetype class]])
        sized = [(O2Font_freetype *) graphicsFont copyForPointSize: size];
    CTFontRef result = (CTFontRef) [[KTFont alloc] initWithFont: sized != nil ? (CGFontRef) sized : graphicsFont
                                                           size: size];
    [sized release];
    return result;
}

// Set on the fonts made for the system UI font types; see CTFontDescriptorIsSystemUIFont().
static char systemUIFontKey;
// The UI font type (an NSNumber) a font was made for; see CTFontGetUIFontType().
static char uiFontTypeKey;
// Records a font made from the legacy regular UI usage descriptor attribute.
static char regularFontUsageKey;

static BOOL sameValue(KTFont *a, KTFont *b, const void *key) {
    id one = objc_getAssociatedObject(a, key), other = objc_getAssociatedObject(b, key);
    return one == other || (one != nil && other != nil && [one isEqual: other]);
}

// Fonts made separately are equal when they are the same face with the same size and settings.
@implementation KTFont (Equality)

- (BOOL) isEqual: (id) object {
    if (object == self)
        return YES;
    if (![object isKindOfClass: [KTFont class]])
        return NO;
    KTFont *other = object;
    if (_size != other->_size)
        return NO;
    if (_font != other->_font && !([(id) _font isKindOfClass: [O2Font_freetype class]] &&
                                   [(O2Font_freetype *) _font isSameFaceAs: (O2Font_freetype *) other->_font]))
        return NO;
    return sameValue(self, other, &fontMatrixKey) && sameValue(self, other, &fontFeatureSettingsKey) &&
           sameValue(self, other, &fontCascadeKey) && sameValue(self, other, &fontVerticalKey) &&
           sameValue(self, other, &systemUIFontKey) && sameValue(self, other, &uiFontTypeKey) &&
           sameValue(self, other, &regularFontUsageKey);
}

- (NSUInteger) hash {
    NSUInteger face = [(id) _font isKindOfClass: [O2Font_freetype class]] ? [(O2Font_freetype *) _font faceHash]
                                                                          : [(id) _font hash];
    return face * 31 + (NSUInteger)(_size > 0 && _size < 1e6 ? _size * 64 : 0);
}

@end

// Marks a font as made for a UI font type, and as a system UI font when it is one.
static CTFontRef fontWithUIFontType(CTFontRef font, id uiFontType, bool systemUIFont)
{
    if (font == NULL)
        return font;
    if (systemUIFont)
        objc_setAssociatedObject(ktFont(font), &systemUIFontKey, (id) kCFBooleanTrue,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([uiFontType isKindOfClass: [NSNumber class]])
        objc_setAssociatedObject(ktFont(font), &uiFontTypeKey, uiFontType,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return font;
}

// A font made from a descriptor of a UI font is that UI font.
static CTFontRef fontWithUIFontTypeOfDescriptor(CTFontRef font, CTFontDescriptorRef descriptor)
{
    id type = [(id) CTFontDescriptorCopyAttribute(descriptor, KTFontUIFontTypeAttribute) autorelease];
    return fontWithUIFontType(font, type, CTFontDescriptorIsSystemUIFont(descriptor));
}

// A copy of a font in the same face keeps what it was made for.
static CTFontRef fontWithUIFontTypeOfFont(CTFontRef font, CTFontRef original)
{
    KTFont *object = ktFont(original);
    if (font != NULL && objc_getAssociatedObject(object, &regularFontUsageKey) != nil)
        objc_setAssociatedObject(ktFont(font), &regularFontUsageKey, (id) kCFBooleanTrue,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return fontWithUIFontType(font, objc_getAssociatedObject(object, &uiFontTypeKey),
                              objc_getAssociatedObject(object, &systemUIFontKey) != nil);
}

uint32_t CTGetCoreTextVersion(void)
{
    return 0x000B0000;
}

const CFStringRef kCTFontCopyrightNameKey = CFSTR("CTFontCopyrightName");
const CFStringRef kCTFontFamilyNameKey = CFSTR("CTFontFamilyName");
const CFStringRef kCTFontSubFamilyNameKey = CFSTR("CTFontSubFamilyName");
const CFStringRef kCTFontStyleNameKey = CFSTR("CTFontSubFamilyName");
const CFStringRef kCTFontUniqueNameKey = CFSTR("CTFontUniqueName");
const CFStringRef kCTFontFullNameKey = CFSTR("CTFontFullName");
const CFStringRef kCTFontVersionNameKey = CFSTR("CTFontVersionName");
const CFStringRef kCTFontPostScriptNameKey = CFSTR("CTFontPostScriptName");
const CFStringRef kCTFontTrademarkNameKey = CFSTR("CTFontTrademarkName");
const CFStringRef kCTFontManufacturerNameKey = CFSTR("CTFontManufacturerName");
const CFStringRef kCTFontDesignerNameKey = CFSTR("CTFontDesignerName");
const CFStringRef kCTFontDescriptionNameKey = CFSTR("CTFontDescriptionName");
const CFStringRef kCTFontVendorURLNameKey = CFSTR("CTFontVendorURLName");
const CFStringRef kCTFontDesignerURLNameKey = CFSTR("CTFontDesignerURLName");
const CFStringRef kCTFontLicenseNameKey = CFSTR("CTFontLicenseNameName");
const CFStringRef kCTFontLicenseURLNameKey = CFSTR("CTFontLicenseURLName");
const CFStringRef kCTFontSampleTextNameKey = CFSTR("CTFontSampleTextName");
const CFStringRef kCTFontPostScriptCIDNameKey = CFSTR("CTFontPostScriptCIDName");
// Not documented. Value printed on macOS 26.7.3, where Helvetica has no such name. Test: tests/coretext-quartzcore-names.m
const CFStringRef kCTFontMarketingNameKey = CFSTR("CTFontMarketingName");

const CFStringRef kCTFontVariationAxisIdentifierKey = CFSTR("NSCTVariationAxisIdentifier");
const CFStringRef kCTFontVariationAxisMinimumValueKey = CFSTR("NSCTVariationAxisMinimumValue");
const CFStringRef kCTFontVariationAxisMaximumValueKey = CFSTR("NSCTVariationAxisMaximumValue");
const CFStringRef kCTFontVariationAxisDefaultValueKey = CFSTR("NSCTVariationAxisDefaultValue");
const CFStringRef kCTFontVariationAxisNameKey = CFSTR("NSCTVariationAxisName");
const CFStringRef kCTFontVariationAxisHiddenKey = CFSTR("NSCTVariationAxisHidden");

const CFStringRef kCTFontFeatureTypeIdentifierKey = CFSTR("CTFeatureTypeIdentifier");
const CFStringRef kCTFontFeatureTypeNameKey = CFSTR("CTFeatureTypeName");
const CFStringRef kCTFontFeatureTypeExclusiveKey = CFSTR("CTFeatureTypeExclusive");
const CFStringRef kCTFontFeatureTypeSelectorsKey = CFSTR("CTFeatureTypeSelectors");
const CFStringRef kCTFontFeatureSelectorIdentifierKey = CFSTR("CTFeatureSelectorIdentifier");
const CFStringRef kCTFontFeatureSelectorNameKey = CFSTR("CTFeatureSelectorName");
const CFStringRef kCTFontFeatureSelectorDefaultKey = CFSTR("CTFeatureSelectorDefault");
const CFStringRef kCTFontFeatureSelectorSettingKey = CFSTR("CTFeatureSelectorSetting");
const CFStringRef kCTFontFeatureSampleTextKey = CFSTR("CTFeatureSampleText");
const CFStringRef kCTFontFeatureTooltipTextKey = CFSTR("CTFeatureTooltipText");

CTFontRef CTFontCreateWithName(CFStringRef name, CGFloat size, const CGAffineTransform *matrix)
{
    if (name == NULL)
        return NULL;
    CGFontRef graphicsFont = CGFontCreateWithFontName(name);
    if (graphicsFont == NULL)
        return NULL;
    CTFontRef result = createFont(graphicsFont, size);
    CGFontRelease(graphicsFont);
    // The documentation gives the identity matrix for NULL and CTFontGetMatrix returns what was given. It
    // does not say that the matrix changes the font's metrics or glyph outlines, so only the matrix is kept.
    return fontWithMatrix(result, matrix);
}

CTFontRef CTFontCreateWithNameAndOptions(CFStringRef name, CGFloat size,
                                         const CGAffineTransform *matrix,
                                         CTFontOptions options)
{
    return CTFontCreateWithName(name, size, matrix);
}

static const CTFontSymbolicTraits sameFamilyStyleTraits =
        kCTFontTraitItalic | kCTFontTraitBold | kCTFontTraitExpanded | kCTFontTraitCondensed |
        kCTFontTraitColorGlyphs;
static const CTFontSymbolicTraits crossFamilyStyleTraits = kCTFontTraitItalic | kCTFontTraitBold;
static const CGFloat weightClassWeights[] = { -0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62 };
static const unsigned int semiboldWeightClassIndex = 5;
static const unsigned int boldWeightClassIndex = 6;

extern BOOL KTFontDescriptorIsMatchedFace(CTFontDescriptorRef descriptor);
static CGFloat weightOfFont(CTFontRef font);
static CFStringRef copyStyleName(CTFontRef font);
static CTFontRef copyFontInFamily(CTFontRef font, CGFloat size, const CGAffineTransform *matrix, BOOL keepMatrix,
                                  CFStringRef family, CTFontSymbolicTraits wanted,
                                  CTFontSymbolicTraits compared, CGFloat targetWeight, BOOL originalWinsTies);

static BOOL isSystemFont(CTFontRef font) {
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    BOOL system = graphicsFont != NULL && O2FontIsBundledSystemFont((O2FontRef) graphicsFont);
    CGFontRelease(graphicsFont);
    return system;
}

// CSS weights are usWeightClass values, so a font file's weight traits follow from them as they do from its OS/2 table.
static CGFloat weightTraitForCSSWeight(CGFloat cssWeight, BOOL system)
{
    if (cssWeight != cssWeight)
        return 0;
    if (!system)
        return O2FontWeightTraitForWeightClass(cssWeight < 100 ? 100 : cssWeight > 900 ? 900 : cssWeight);
    if (cssWeight <= 100)
        return weightClassWeights[0];
    if (cssWeight >= 900)
        return weightClassWeights[8];
    CGFloat position = cssWeight / 100.0 - 1.0;
    unsigned int index = (unsigned int) position;
    if (index >= 8)
        return weightClassWeights[8];
    return weightClassWeights[index] +
           (weightClassWeights[index + 1] - weightClassWeights[index]) * (position - index);
}

static CFArrayRef copyInstalledFaceDescriptorsForFamily(CFStringRef family)
{
    if (family == NULL)
        return NULL;
    const void *keys[] = { kCTFontFamilyNameAttribute };
    const void *values[] = { family };
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 1,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef query = CTFontDescriptorCreateWithAttributes(attributes);
    CFRelease(attributes);
    CFArrayRef faces = CTFontDescriptorCreateMatchingFontDescriptors(query, NULL);
    CFRelease(query);
    return faces;
}

static BOOL familyMatches(CFStringRef actualFamily, CFStringRef requestedFamily)
{
    if (actualFamily == NULL || requestedFamily == NULL)
        return NO;
    if (CFStringCompare(actualFamily, requestedFamily, kCFCompareCaseInsensitive) == kCFCompareEqualTo)
        return YES;
    NSString *standIn = O2FontCopyInstalledFamilyForStandardFamily((NSString *) requestedFamily);
    BOOL matches = standIn != nil &&
            CFStringCompare(actualFamily, (CFStringRef) standIn, kCFCompareCaseInsensitive) == kCFCompareEqualTo;
    [standIn release];
    return matches;
}

// The PostScript name of the font's face, which for a stand-in of the system font is not the font's name.
static CFStringRef copyFaceName(CTFontRef font) {
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    CFStringRef name = graphicsFont != NULL ? O2FontCopyFaceName((O2FontRef) graphicsFont) : NULL;
    CGFontRelease(graphicsFont);
    return name;
}

static BOOL usesSystemLineMetrics(CTFontRef font) {
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    BOOL system = O2FontUsesSystemLineMetrics((O2FontRef) graphicsFont);
    CGFontRelease(graphicsFont);
    return system;
}

static CTFontRef copyFontInFamilyWithStyleName(CFStringRef family, CFStringRef styleName,
                                                CGFloat size, const CGAffineTransform *matrix, BOOL system)
{
    if (family == NULL || styleName == NULL)
        return NULL;
    CFArrayRef faces = copyInstalledFaceDescriptorsForFamily(family);
    if (faces == NULL)
        return NULL;

    CTFontRef result = NULL;
    for (CFIndex i = 0; i < CFArrayGetCount(faces) && result == NULL; i++) {
        CTFontDescriptorRef face = (CTFontDescriptorRef) CFArrayGetValueAtIndex(faces, i);
        CFStringRef candidateStyle = CTFontDescriptorCopyAttribute(face, kCTFontStyleNameAttribute);
        BOOL matches = candidateStyle != NULL &&
                CFStringCompare(candidateStyle, styleName, kCFCompareCaseInsensitive) == kCFCompareEqualTo;
        if (candidateStyle != NULL)
            CFRelease(candidateStyle);
        if (!matches)
            continue;
        CFStringRef faceName = CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute);
        if (faceName != NULL) {
            result = CTFontCreateWithName(
                    system ? (CFStringRef) O2FontSystemNameForFace((NSString *) faceName) : faceName, size, matrix);
            CFRelease(faceName);
        }
    }
    CFRelease(faces);
    return result;
}

static BOOL descriptorRequestsBold(CTFontDescriptorRef descriptor)
{
    CFDictionaryRef traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute);
    if (traits != NULL && CFGetTypeID(traits) != CFDictionaryGetTypeID()) {
        CFRelease(traits);
        traits = NULL;
    }
    BOOL bold = NO;
    BOOL hasWeight = NO;
    if (traits != NULL) {
        CFNumberRef symbolicNum = CFDictionaryGetValue(traits, kCTFontSymbolicTrait);
        if (symbolicNum != NULL && CFGetTypeID(symbolicNum) == CFNumberGetTypeID()) {
            long long value = 0;
            if (CFNumberGetValue(symbolicNum, kCFNumberLongLongType, &value) &&
                ((CTFontSymbolicTraits) value & kCTFontTraitBold))
                bold = YES;
        }
        CFNumberRef weightNum = CFDictionaryGetValue(traits, kCTFontWeightTrait);
        if (weightNum != NULL && CFGetTypeID(weightNum) == CFNumberGetTypeID()) {
            CGFloat weight = 0;
            if (CFNumberGetValue(weightNum, kCFNumberCGFloatType, &weight) && weight == weight) {
                hasWeight = YES;
                bold = weight >= weightClassWeights[semiboldWeightClassIndex];
            }
        }
        CFRelease(traits);
    }
    if (!hasWeight) {
        CFNumberRef cssWeightNum = (CFNumberRef) CTFontDescriptorCopyAttribute(descriptor, kCTFontCSSWeightAttribute);
        if (cssWeightNum != NULL) {
            if (CFGetTypeID(cssWeightNum) == CFNumberGetTypeID()) {
                CGFloat cssWeight = 0;
                if (CFNumberGetValue(cssWeightNum, kCFNumberCGFloatType, &cssWeight) && cssWeight == cssWeight)
                    bold = cssWeight >= 600.0;
            }
            CFRelease(cssWeightNum);
        }
    }
    return bold;
}

static CTFontRef copyBestFontInFamilyWithFallbacks(CTFontRef base, CGFloat size,
                                                   const CGAffineTransform *matrix, CFStringRef family,
                                                   CTFontSymbolicTraits wanted,
                                                   CTFontSymbolicTraits compared, CGFloat targetWeight)
{
    if (family == NULL)
        return NULL;
    CTFontRef result = copyFontInFamily(base, size, matrix, NO, family, wanted, compared, targetWeight, NO);
    if (result == NULL && (compared & (kCTFontTraitCondensed | kCTFontTraitExpanded)))
        result = copyFontInFamily(base, size, matrix, NO, family, wanted,
                                  compared & ~(kCTFontTraitCondensed | kCTFontTraitExpanded),
                                  targetWeight, NO);
    if (result == NULL && (compared & kCTFontTraitBold))
        result = copyFontInFamily(base, size, matrix, NO, family, wanted,
                                  compared & ~kCTFontTraitBold, targetWeight, NO);
    if (result == NULL && compared != 0)
        result = copyFontInFamily(base, size, matrix, NO, family, wanted, 0, targetWeight, NO);
    return result;
}

// Resolves the face within the descriptor's (or base font's) family that best matches
// kCTFontTraitsAttribute, kCTFontCSSWeightAttribute, kCTFontCSSWidthAttribute, and
// kCTFontStyleNameAttribute. Returns an owned font (or CFRetain(base) when nothing
// better is needed or found).
// Reads a trait number that holds a double. CFNumberGetValue() reports a lossy conversion as failure, which a 32-bit CGFloat
// (a float) makes of nearly every fraction, so the value is read as a double and narrowed.
static BOOL CFNumberGetValueAsCGFloat(CFNumberRef number, CGFloat *out)
{
    double value = 0;
    if (!CFNumberGetValue(number, kCFNumberDoubleType, &value) || value != value)
        return NO;
    *out = (CGFloat) value;
    return YES;
}

// QUIRK: asking a family for a slant trait gives its italic face when the requested slant is nearer to the
// italic face's slant than to zero, so the boundary is half of the italic face's slant trait (Helvetica 0.034,
// Times 0.045, Menlo 0.031, Verdana 0.037, Avenir 0.023 on both macOS 26.7.3 and 10.14.4, probed with slant
// requests from 0 to 0.12; black-box observation, evidence tier 2). A family with no slanted face has no
// boundary of its own; 1.5 degrees on the -angle/180 trait scale stands in. Test: tests/appkit-font-italic-angle.m
static CGFloat slantThresholdForFamily(CFStringRef family)
{
    CGFloat italicSlant = 0;
    CFArrayRef faces = copyInstalledFaceDescriptorsForFamily(family);
    for (CFIndex i = 0; faces != NULL && i < CFArrayGetCount(faces); i++) {
        CTFontDescriptorRef face = (CTFontDescriptorRef) CFArrayGetValueAtIndex(faces, i);
        CFStringRef faceName = CTFontDescriptorCopyAttribute(face, kCTFontNameAttribute);
        if (faceName == NULL)
            continue;
        CTFontRef candidate = CTFontCreateWithName(faceName, 12, NULL);
        CFRelease(faceName);
        if (candidate == NULL)
            continue;
        CFDictionaryRef traits = CTFontCopyTraits(candidate);
        CFNumberRef number = traits != NULL ? (CFNumberRef) CFDictionaryGetValue(traits, kCTFontSlantTrait) : NULL;
        double value = 0;
        if (number != NULL && CFNumberGetValue(number, kCFNumberDoubleType, &value) && fabs(value) > italicSlant)
            italicSlant = fabs(value);
        if (traits != NULL)
            CFRelease(traits);
        CFRelease(candidate);
    }
    if (faces != NULL)
        CFRelease(faces);
    return italicSlant > 0 ? italicSlant / 2 : 1.5 / 180.0;
}

static CTFontRef copyFontMatchingDescriptorTraits(CTFontRef base, CTFontDescriptorRef descriptor,
                                                  CFStringRef explicitFamily, CGFloat size,
                                                  const CGAffineTransform *matrix, BOOL hadExplicitName)
{
    if (base == NULL || descriptor == NULL)
        return base != NULL ? (CTFontRef) CFRetain(base) : NULL;

    CFDictionaryRef traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute);
    if (traits != NULL && CFGetTypeID(traits) != CFDictionaryGetTypeID()) {
        CFRelease(traits);
        traits = NULL;
    }
    CFNumberRef cssWeightNum = (CFNumberRef) CTFontDescriptorCopyAttribute(descriptor, kCTFontCSSWeightAttribute);
    if (cssWeightNum != NULL && CFGetTypeID(cssWeightNum) != CFNumberGetTypeID()) {
        CFRelease(cssWeightNum);
        cssWeightNum = NULL;
    }
    CFNumberRef cssWidthNum = (CFNumberRef) CTFontDescriptorCopyAttribute(descriptor, kCTFontCSSWidthAttribute);
    if (cssWidthNum != NULL && CFGetTypeID(cssWidthNum) != CFNumberGetTypeID()) {
        CFRelease(cssWidthNum);
        cssWidthNum = NULL;
    }
    CFStringRef styleName = (CFStringRef) CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute);
    if (styleName != NULL && CFGetTypeID(styleName) != CFStringGetTypeID()) {
        CFRelease(styleName);
        styleName = NULL;
    }

    BOOL hasSymbolic = NO, hasWeight = NO, hasSlant = NO, hasWidth = NO;
    BOOL hasCSSWeight = NO, hasCSSWidth = NO;
    CTFontSymbolicTraits symbolic = 0;
    CGFloat weight = 0, slant = 0, width = 0, cssWeight = 400, cssWidth = 100;

    if (traits != NULL) {
        CFNumberRef num = CFDictionaryGetValue(traits, kCTFontSymbolicTrait);
        if (num != NULL && CFGetTypeID(num) == CFNumberGetTypeID()) {
            long long raw = 0;
            if (CFNumberGetValue(num, kCFNumberLongLongType, &raw)) {
                symbolic = (CTFontSymbolicTraits) raw;
                hasSymbolic = YES;
            }
        }
        num = CFDictionaryGetValue(traits, kCTFontWeightTrait);
        if (num != NULL && CFGetTypeID(num) == CFNumberGetTypeID()) {
            if (CFNumberGetValueAsCGFloat(num, &weight))
                hasWeight = YES;
        }
        num = CFDictionaryGetValue(traits, kCTFontSlantTrait);
        if (num != NULL && CFGetTypeID(num) == CFNumberGetTypeID()) {
            if (CFNumberGetValueAsCGFloat(num, &slant))
                hasSlant = YES;
        }
        num = CFDictionaryGetValue(traits, kCTFontWidthTrait);
        if (num != NULL && CFGetTypeID(num) == CFNumberGetTypeID()) {
            if (CFNumberGetValueAsCGFloat(num, &width))
                hasWidth = YES;
        }
        CFRelease(traits);
    }
    if (!hasWeight && cssWeightNum != NULL) {
        if (CFNumberGetValue(cssWeightNum, kCFNumberCGFloatType, &cssWeight) && cssWeight == cssWeight)
            hasCSSWeight = YES;
    }
    if (!hasWidth && cssWidthNum != NULL) {
        if (CFNumberGetValue(cssWidthNum, kCFNumberCGFloatType, &cssWidth) && cssWidth == cssWidth)
            hasCSSWidth = YES;
    }
    if (cssWeightNum != NULL)
        CFRelease(cssWeightNum);
    if (cssWidthNum != NULL)
        CFRelease(cssWidthNum);

    CFStringRef resolvedFamily = CTFontCopyFamilyName(base);
    BOOL familyOK = explicitFamily == NULL || familyMatches(resolvedFamily, explicitFamily);

    if (!hasSymbolic && !hasWeight && !hasCSSWeight && !hasSlant && !hasWidth && !hasCSSWidth &&
        styleName == NULL && familyOK) {
        if (resolvedFamily != NULL)
            CFRelease(resolvedFamily);
        return (CTFontRef) CFRetain(base);
    }

    CTFontSymbolicTraits baseTraits = CTFontGetSymbolicTraits(base);
    CGFloat baseWeight = weightOfFont(base);
    CGFloat targetWeight = baseWeight;
    BOOL hasTargetWeight = NO;
    if (hasWeight) {
        targetWeight = weight;
        hasTargetWeight = YES;
    } else if (hasCSSWeight) {
        targetWeight = weightTraitForCSSWeight(cssWeight, isSystemFont(base));
        hasTargetWeight = YES;
    }

    CTFontSymbolicTraits wanted = 0;
    CTFontSymbolicTraits compared = 0;
    BOOL wantMono = NO;
    BOOL wantVertical = hasSymbolic && (symbolic & kCTFontTraitVertical) != 0;

    if (hasSymbolic) {
        compared |= kCTFontTraitItalic;
        wanted |= (symbolic & kCTFontTraitItalic);
        if (symbolic & kCTFontTraitBold) {
            compared |= kCTFontTraitBold;
            wanted |= kCTFontTraitBold;
            if (!hasTargetWeight ||
                (!(baseTraits & kCTFontTraitBold) &&
                 targetWeight < weightClassWeights[semiboldWeightClassIndex])) {
                targetWeight = weightClassWeights[boldWeightClassIndex];
                hasTargetWeight = YES;
            }
        } else if (!hasTargetWeight) {
            compared |= kCTFontTraitBold;
            targetWeight = 0;
            hasTargetWeight = YES;
        } else if ((hadExplicitName && (baseTraits & kCTFontTraitBold) &&
                    fabs(baseWeight - targetWeight) < 1e-4) ||
                   (!hadExplicitName &&
                    targetWeight >= weightClassWeights[semiboldWeightClassIndex])) {
            // Clearing bold on an existing bold descriptor leaves the old weight trait behind.
            compared |= kCTFontTraitBold;
            targetWeight = 0;
        }
        // Symbolic traits without condensed or expanded ask for the normal width.
        compared |= (kCTFontTraitCondensed | kCTFontTraitExpanded);
        wanted |= (symbolic & (kCTFontTraitCondensed | kCTFontTraitExpanded));
        if (symbolic & kCTFontTraitMonoSpace)
            wantMono = YES;
    } else {
        if (hasSlant) {
            compared |= kCTFontTraitItalic;
            CFStringRef slantFamily = explicitFamily != NULL ? explicitFamily : resolvedFamily;
            if (fabs(slant) > slantThresholdForFamily(slantFamily))
                wanted |= kCTFontTraitItalic;
        } else {
            compared |= kCTFontTraitItalic;
            wanted |= (baseTraits & kCTFontTraitItalic);
        }
        if (hasWidth) {
            compared |= (kCTFontTraitCondensed | kCTFontTraitExpanded);
            if (width < -0.1)
                wanted |= kCTFontTraitCondensed;
            else if (width > 0.1)
                wanted |= kCTFontTraitExpanded;
        } else if (hasCSSWidth) {
            compared |= (kCTFontTraitCondensed | kCTFontTraitExpanded);
            if (cssWidth < 95)
                wanted |= kCTFontTraitCondensed;
            else if (cssWidth > 105)
                wanted |= kCTFontTraitExpanded;
        } else {
            compared |= (kCTFontTraitCondensed | kCTFontTraitExpanded);
            wanted |= (baseTraits & (kCTFontTraitCondensed | kCTFontTraitExpanded));
        }
    }

    BOOL styleOK = styleName == NULL;
    if (!styleOK) {
        CFStringRef actualStyle = copyStyleName(base);
        styleOK = actualStyle != NULL &&
                CFStringCompare(actualStyle, styleName, kCFCompareCaseInsensitive) == kCFCompareEqualTo;
        if (actualStyle != NULL)
            CFRelease(actualStyle);
    }
    BOOL traitsOK = (baseTraits & compared) == (wanted & compared) &&
            (!wantMono || (baseTraits & kCTFontTraitMonoSpace) != 0) &&
            (!hasTargetWeight || fabs(baseWeight - targetWeight) <= 1e-4);

    // If an explicit face name was given and it already matches the requested family and traits, keep it.
    if (hadExplicitName && familyOK && styleOK && traitsOK) {
        if (styleName != NULL)
            CFRelease(styleName);
        if (resolvedFamily != NULL)
            CFRelease(resolvedFamily);
        CTFontRef kept = (CTFontRef) CFRetain(base);
        return fontWithVertical(kept, wantVertical);
    }

    CFStringRef searchFamily = explicitFamily != NULL ? explicitFamily : resolvedFamily;
    CTFontRef result = NULL;

    if (styleName != NULL &&
        ((!hasSymbolic && !hasTargetWeight && !hasSlant && !hasWidth && !hasCSSWidth) ||
         (hadExplicitName && !styleOK && traitsOK && familyOK))) {
        result = copyFontInFamilyWithStyleName(searchFamily, styleName, size, matrix,
                                               usesSystemLineMetrics(base) && familyOK);
        if (result == NULL && explicitFamily != NULL && resolvedFamily != NULL &&
            !CFEqual(explicitFamily, resolvedFamily))
            result = copyFontInFamilyWithStyleName(resolvedFamily, styleName, size, matrix,
                                                   usesSystemLineMetrics(base));
    }
    if (styleName != NULL)
        CFRelease(styleName);

    if (result == NULL && wantMono) {
        result = copyFontInFamily(base, size, matrix, NO, searchFamily,
                                  wanted | kCTFontTraitMonoSpace,
                                  compared | kCTFontTraitMonoSpace, targetWeight, NO);
        if (result == NULL) {
            CTFontRef monoBase = CTFontCreateWithName(CFSTR("monospace"), size, matrix);
            if (monoBase != NULL) {
                CFStringRef monoFamily = CTFontCopyFamilyName(monoBase);
                if (monoFamily != NULL) {
                    result = copyBestFontInFamilyWithFallbacks(monoBase, size, matrix, monoFamily,
                                                               wanted, compared, targetWeight);
                    CFRelease(monoFamily);
                }
                if (result == NULL)
                    result = monoBase;
                else
                    CFRelease(monoBase);
            }
        }
    }

    if (result == NULL && searchFamily != NULL) {
        result = copyBestFontInFamilyWithFallbacks(base, size, matrix, searchFamily,
                                                   wanted, compared, targetWeight);
        if (result == NULL && explicitFamily != NULL && resolvedFamily != NULL &&
            !CFEqual(explicitFamily, resolvedFamily)) {
            result = copyBestFontInFamilyWithFallbacks(base, size, matrix, resolvedFamily,
                                                       wanted, compared, targetWeight);
        }
    }

    if (resolvedFamily != NULL)
        CFRelease(resolvedFamily);
    if (result == NULL)
        result = (CTFontRef) CFRetain(base);
    return fontWithVertical(result, wantVertical);
}

// The design of the system UI font a descriptor asks for (the kCTFontUIFontDesignTrait of its traits), or NULL.
static CFStringRef copyUIFontDesign(CFDictionaryRef traits)
{
    CFTypeRef design = traits != NULL ? CFDictionaryGetValue(traits, kCTFontUIFontDesignTrait) : NULL;
    if (design == NULL || CFGetTypeID(design) != CFStringGetTypeID())
        return NULL;
    return CFRetain(design);
}

// QUIRK: a descriptor that names no font and no family does not make the same font in every case. Observed on macOS
// 26.7.3, with the descriptor made by CTFontDescriptorCreateWithAttributesAndOptions() (the options value used by
// SwiftUI, and 0) and a size of 0 given to CTFontCreateWithFontDescriptor():
//  - with a kCTFontUIFontDesignTrait in its traits it is the system UI font of that design (default, serif,
//    monospaced or rounded: four different faces), in the size of the descriptor or, when it has none, 12; a
//    kCTFontWeightTrait selects the closest weight face of that design;
//  - without one it is Helvetica, in the size of the descriptor or 12, whatever size, weight or other traits it
//    holds.
// Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2). Darling has one UI family, so the
// default and the rounded designs are its system UI font, the monospaced one its fixed pitch font and the serif one
// the serif face of fontconfig; the faces differ from macOS but the choice of face by design does not.
// Test: tests/coretext-system-font-descriptor.c (testNamelessDescriptorQuirk)
static CTFontRef fontOfNamelessDescriptor(CTFontDescriptorRef descriptor, CGFloat size,
                                          const CGAffineTransform *matrix, BOOL regularUsage)
{
    CFDictionaryRef traits = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute);
    if (traits != NULL && CFGetTypeID(traits) != CFDictionaryGetTypeID()) {
        CFRelease(traits);
        traits = NULL;
    }
    CFStringRef design = copyUIFontDesign(traits);
    if (traits != NULL)
        CFRelease(traits);
    if (design == NULL && !regularUsage)
        return CTFontCreateWithName(CFSTR("Helvetica"), size, matrix);

    CGFloat resolvedSize = (size <= 0 || size != size) ? 12 : size;
    CTFontRef base = NULL;
    BOOL isSystemUI = NO;
    if (design != NULL && CFEqual(design, kCTFontUIFontDesignMonospaced))
        base = CTFontCreateWithName(CFSTR(".AppleSystemUIFontMonospaced"), resolvedSize, matrix);
    else if (design != NULL && CFEqual(design, kCTFontUIFontDesignSerif))
        base = CTFontCreateWithName(CFSTR("serif"), resolvedSize, matrix);
    else {
        isSystemUI = YES;
        base = fontWithMatrix(CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, resolvedSize, NULL), matrix);
    }
    if (design != NULL)
        CFRelease(design);
    if (base == NULL)
        return NULL;

    CTFontRef result = copyFontMatchingDescriptorTraits(base, descriptor, NULL, resolvedSize, matrix, NO);
    CFRelease(base);
    if (isSystemUI && result != NULL) {
        CTFontUIFontType uiType = descriptorRequestsBold(descriptor)
                ? kCTFontUIFontEmphasizedSystem : kCTFontUIFontSystem;
        fontWithUIFontType(result, [NSNumber numberWithUnsignedInt: uiType], true);
    }
    return result;
}

static CTFontRef createWithDescriptor(CTFontDescriptorRef descriptor, CGFloat size,
                                      const CGAffineTransform *matrix)
{
    if (descriptor == NULL)
        return NULL;

    if (size <= 0 || size != size) {
        CFTypeRef value = CTFontDescriptorCopyAttribute(descriptor, kCTFontSizeAttribute);
        if (value != NULL) {
            if (CFGetTypeID(value) == CFNumberGetTypeID()) {
                CGFloat descSize = 0;
                if (CFNumberGetValue((CFNumberRef) value, kCFNumberCGFloatType, &descSize) &&
                    descSize > 0 && descSize == descSize)
                    size = descSize;
            }
            CFRelease(value);
        }
        if (size < 0 || size != size)
            size = 0;
    }

    // A descriptor from CTFontManagerCreateFontDescriptorFromData names a
    // face that is not installed; make the font from its data.
    CFDataRef data = KTFontDescriptorGetFontData(descriptor);
    if (data != NULL) {
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CGFontRef graphicsFont = (CGFontRef) O2FontCreateWithDataProviderAndFaceIndex(
                (O2DataProviderRef) provider, KTFontDescriptorGetFaceIndex(descriptor));
        CGDataProviderRelease(provider);
        if (graphicsFont != NULL) {
            CTFontRef result = fontWithMatrix(createFont(graphicsFont, size), matrix);
            CGFontRelease(graphicsFont);
            result = fontWithVariationOfAttributes(result, descriptor);
            result = fontWithUIFontTypeOfDescriptor(result, descriptor);
            return fontWithCascade(result, cascadeOfAttributes(descriptor));
        }
    }

    // The legacy regular UI usage selects the system design even when a name or family is supplied.
    CFTypeRef style = CTFontDescriptorCopyAttribute(descriptor, kCTFontDescriptorTextStyleAttribute);
    BOOL regularUsage = style != NULL && CFEqual(style, kCTFontDescriptorTextStyleRegular);
    if (style != NULL)
        CFRelease(style);
    CFStringRef name = regularUsage ? NULL : (CFStringRef) CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute);
    if (name != NULL && CFGetTypeID(name) != CFStringGetTypeID()) {
        CFRelease(name);
        name = NULL;
    }
    CFStringRef family = regularUsage ? NULL : (CFStringRef) CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute);
    if (family != NULL && CFGetTypeID(family) != CFStringGetTypeID()) {
        CFRelease(family);
        family = NULL;
    }
    if (name == NULL && family == NULL) {
        CTFontRef result = fontOfNamelessDescriptor(descriptor, size, matrix, regularUsage);
        result = fontWithVariationOfAttributes(result, descriptor);
        result = fontWithUIFontTypeOfDescriptor(result, descriptor);
        if (result != NULL && regularUsage)
            objc_setAssociatedObject(ktFont(result), &regularFontUsageKey, (id) kCFBooleanTrue,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return fontWithCascade(result, cascadeOfAttributes(descriptor));
    }

    CTFontRef base = CTFontCreateWithName(name != NULL ? name : family, size, matrix);
    CTFontRef result = NULL;
    if (base != NULL) {
        if (name != NULL && KTFontDescriptorIsMatchedFace(descriptor))
            result = (CTFontRef) CFRetain(base);
        else
            result = copyFontMatchingDescriptorTraits(base, descriptor, family, size, matrix, name != NULL);
        CFRelease(base);
    }
    if (name != NULL)
        CFRelease(name);
    if (family != NULL)
        CFRelease(family);
    result = fontWithVariationOfAttributes(result, descriptor);
    result = fontWithUIFontTypeOfDescriptor(result, descriptor);
    return fontWithCascade(result, cascadeOfAttributes(descriptor));
}

CTFontRef CTFontCreateWithFontDescriptor(CTFontDescriptorRef descriptor, CGFloat size,
                                         const CGAffineTransform *matrix)
{
    O2_SCOPED_POOL;
    CTFontRef result = createWithDescriptor(descriptor, size, matrix);
    return fontWithFeatureSettings(result, featureSettingsOfAttributes(descriptor));
}

CTFontRef CTFontCreateWithFontDescriptorAndOptions(CTFontDescriptorRef descriptor, CGFloat size,
                                                   const CGAffineTransform *matrix,
                                                   CTFontOptions options)
{
    return CTFontCreateWithFontDescriptor(descriptor, size, matrix);
}

CTFontRef CTFontCreateUIFontForLanguage(CTFontUIFontType uiFontType,
                                        CGFloat size, CFStringRef language)
{
    O2_SCOPED_POOL;
    KTFont *font = [[KTFont alloc] initWithUIFontType: uiFontType
                                         size: size
                                     language: (NSString*)language];
    // The user and the user fixed-pitch fonts are not system UI fonts.
    bool systemUIFont = uiFontType != kCTFontUIFontUser && uiFontType != kCTFontUIFontUserFixedPitch;
    return fontWithUIFontType((CTFontRef) font, [NSNumber numberWithUnsignedInt: uiFontType],
                              systemUIFont);
}

static CTFontRef copyWithAttributes(CTFontRef font, CGFloat size, const CGAffineTransform *matrix,
                                    CTFontDescriptorRef attributes)
{
    KTFont *object = ktFont(font);
    if (object == nil)
        return NULL;
    if (size == 0)
        size = [object pointSize];
    // A NULL matrix keeps the original font's matrix.
    CGAffineTransform originalMatrix = fontMatrix(font);
    if (matrix == NULL)
        matrix = &originalMatrix;

    // The copy keeps the cascade list unless the attributes supply another.
    id cascade = cascadeOfAttributes(attributes) ?: fontCascade(font);

    if (attributes != NULL) {
        CFStringRef name = CTFontDescriptorCopyAttribute(attributes, kCTFontNameAttribute);
        if (name != NULL) {
            CTFontRef result = CTFontCreateWithName(name, size, matrix);
            CFRelease(name);
            if (result != NULL) {
                result = fontWithVariationOfAttributes(result, attributes);
                fontWithFeatureSettings(result, fontFeatureSettings(font));
                fontWithFeatureSettings(result, featureSettingsOfAttributes(attributes));
                return fontWithCascade(result, cascade);
            }
        }
    }

    CGFontRef graphicsFont = [object copyGraphicsFont];
    CTFontRef result = fontWithMatrix(createFont(graphicsFont, size), matrix);
    CGFontRelease(graphicsFont);
    result = fontWithVariationOfAttributes(result, attributes);
    result = fontWithUIFontTypeOfFont(result, font);
    fontWithFeatureSettings(result, fontFeatureSettings(font));
    fontWithFeatureSettings(result, featureSettingsOfAttributes(attributes));
    return fontWithCascade(result, cascade);
}

CTFontRef CTFontCreateCopyWithAttributes(CTFontRef font, CGFloat size,
                                         const CGAffineTransform *matrix,
                                         CTFontDescriptorRef attributes)
{
    O2_SCOPED_POOL;
    CTFontRef result = copyWithAttributes(font, size, matrix, attributes);
    // QUIRK: the copy keeps the vertical trait of the original; see CTFontCreateCopyWithSymbolicTraits.
    if (result != NULL && ktFont(font) != nil)
        fontWithVertical(result, (CTFontGetSymbolicTraits(font) & kCTFontTraitVertical) != 0);
    return result;
}

// Observed on macOS 26.7.3 and Mac OS X 10.14.4 (black-box, through the public API, identical): within one
// family a copy with the italic, bold, expanded, condensed or color-glyph trait set differently from the
// original's is looked up among the faces and gives NULL when there is none (Helvetica has no expanded,
// condensed or color-glyph face); setting the monospace, UI-optimized, composite or class-mask bits leaves the
// font as it is, so they are not compared. The vertical trait is not compared either, but is carried
// into the copy (see CTFontCreateCopyWithSymbolicTraits). Test: coretext-font-copy-with-traits-and-family.
// The static definitions of sameFamilyStyleTraits, crossFamilyStyleTraits, and weightClassWeights
// live earlier in this file for copyFontMatchingDescriptorTraits.

static CGFloat weightOfFont(CTFontRef font) {
    CGFloat weight = 0;
    CFDictionaryRef traits = CTFontCopyTraits(font);
    CFNumberRef number = traits != NULL ? CFDictionaryGetValue(traits, kCTFontWeightTrait) : NULL;
    if (number != NULL)
        CFNumberGetValue(number, kCFNumberCGFloatType, &weight);
    if (traits != NULL)
        CFRelease(traits);
    return weight;
}

static BOOL fontHasPostScriptName(CTFontRef font, CFStringRef name) {
    CFStringRef own = copyFaceName(font);
    BOOL same = own != NULL && name != NULL && CFEqual(own, name);
    if (own != NULL)
        CFRelease(own);
    return same;
}

// A new font of `family` whose style traits, over the bits in `compared`, are those of `wanted`,
// or NULL when the family has no such face. A size of 0 keeps the size of the original and (with keepMatrix) a NULL
// matrix keeps the original's matrix. The cascade list, the feature settings and the variation of the original are not
// carried over.
// GUESS: when several faces have the wanted traits (a family with Light, Regular and Medium
// has three non-bold faces) the one whose weight trait is nearest to `targetWeight` is taken,
// the first listed among equals. The documentation names no rule.
// QUIRK: a request that changes no trait (an empty mask) returns the original face itself, whichever other
// faces are as near in weight. Otherwise the first listed of equally near faces wins.
// Not documented. Evidence: black-box observation of CTFontCreateCopyWithSymbolicTraits with value 0 and
// mask 0 on macOS 26.7.3 and Mac OS X 10.14.4 (x86_64, i386; tier 2): all 66 faces of the probe return
// themselves, among them Avenir-Roman beside the equally weighted Avenir-Book (probe 639.E.nochange). With a
// mask the two versions differ (Avenir-Roman with bold cleared gives Avenir-Roman on 26.7.3 and Avenir-Book on
// 10.14.4), and CTFontCreateCopyWithFamily into the face's own family gives Avenir-Book on both, so neither is
// reproduced. Test: coretext-font-copy-with-traits-and-family (checkEmptyMaskKeepsTheFace).
static CTFontRef copyFontInFamily(CTFontRef font, CGFloat size, const CGAffineTransform *matrix, BOOL keepMatrix,
                                  CFStringRef family, CTFontSymbolicTraits wanted,
                                  CTFontSymbolicTraits compared, CGFloat targetWeight, BOOL originalWinsTies)
{
    if (ktFont(font) == nil || family == NULL)
        return NULL;
    if (size == 0)
        size = CTFontGetSize(font);
    CGAffineTransform originalMatrix = fontMatrix(font);
    if (matrix == NULL && keepMatrix)
        matrix = &originalMatrix;

    CFArrayRef faces = copyInstalledFaceDescriptorsForFamily(family);
    if (faces == NULL)
        return NULL;

    CTFontRef best = NULL;
    CGFloat bestDistance = 0;
    CFStringRef originalName = copyFaceName(font);
    // Another face of the system font's own family is still the system font; a face of another family is not.
    BOOL system = NO;
    if (usesSystemLineMetrics(font)) {
        CFStringRef ownFamily = CTFontCopyFamilyName(font);
        system = familyMatches(ownFamily, family) || O2FontIsSystemName((NSString *) family);
        if (ownFamily != NULL)
            CFRelease(ownFamily);
    }
    for (CFIndex i = 0; i < CFArrayGetCount(faces); i++) {
        CTFontDescriptorRef faceDescriptor = (CTFontDescriptorRef) CFArrayGetValueAtIndex(faces, i);
        CFStringRef faceName = CTFontDescriptorCopyAttribute(faceDescriptor, kCTFontNameAttribute);
        if (faceName == NULL)
            continue;
        CTFontRef candidate = CTFontCreateWithName(
                system ? (CFStringRef) O2FontSystemNameForFace((NSString *) faceName) : faceName, size, matrix);
        CFRelease(faceName);
        if (candidate == NULL)
            continue;
        if ((CTFontGetSymbolicTraits(candidate) & compared) != (wanted & compared)) {
            CFRelease(candidate);
            continue;
        }
        CGFloat distance = fabs(weightOfFont(candidate) - targetWeight);
        BOOL wins = best == NULL || distance < bestDistance - 1e-9;
        if (!wins && originalWinsTies && distance <= bestDistance + 1e-9)
            wins = fontHasPostScriptName(candidate, originalName);
        if (!wins) {
            CFRelease(candidate);
            continue;
        }
        if (best != NULL)
            CFRelease(best);
        best = candidate;
        bestDistance = distance;
    }
    CFRelease(faces);
    if (originalName != NULL)
        CFRelease(originalName);
    return best;
}

CTFontRef CTFontCreateCopyWithSymbolicTraits(CTFontRef font, CGFloat size,
                                             const CGAffineTransform *matrix,
                                             CTFontSymbolicTraits symTraitValue, 
                                             CTFontSymbolicTraits symTraitMask)
{
    O2_SCOPED_POOL;
    if (ktFont(font) == nil)
        return NULL;
    // QUIRK: a negative size keeps the original's size, like the documented 0.0. Evidence:
    // black-box observation of CTFontCreateCopyWithSymbolicTraits on macOS 26.7.3 and Mac OS X 10.14.4
    // (identical, tier 2) and on 26.1 (arm64): Helvetica at 17 with size -5 gives a copy of size 17 (probe
    // 639.B.size). Not probed for CTFontCreateCopyWithFamily, which is left as it is. Test: coretext-font-copy-with-traits-and-family.
    if (size < 0)
        size = 0;
    // QUIRK: a request for a bold .AppleColorEmojiUI gives that font, which has one face, where the same request for
    // AppleColorEmoji gives NULL. Not documented. Evidence: black-box observation on Mac OS X 10.14.4 (tier 2).
    // Test: tests/coretext-emoji-font-identity.m
    if (symTraitValue & symTraitMask & kCTFontTraitBold) {
        CFStringRef name = CTFontCopyPostScriptName(font);
        BOOL ui = name != NULL && CFEqual(name, CFSTR(".AppleColorEmojiUI"));
        if (name != NULL)
            CFRelease(name);
        if (ui)
            return CTFontCreateCopyWithAttributes(font, size, matrix, NULL);
    }
    // GUESS: the documentation gives "the value of the symbolic traits" and "the mask bits"
    // without saying how they combine. The mask is taken to select the bits of the value that
    // replace the original's traits; the original's other bits stay.
    CTFontSymbolicTraits original = CTFontGetSymbolicTraits(font);
    CTFontSymbolicTraits wanted = (original & ~symTraitMask) | (symTraitValue & symTraitMask);
    // The documentation does not say which of several faces with the wanted traits is returned.
    // QUIRK: a request that sets the bold trait on a face without it aims at the weight of the Bold
    // weight class (700, 0.4 in the table above), not at the original's weight, so a regular face
    // goes to Bold even when a Semibold or Demibold face is nearer to 0.0. A request that clears
    // the bold trait aims at the regular weight (0.0), so a Black or Heavy face does not become the
    // heaviest face that is not bold. Otherwise the original's weight is kept. Evidence: black-box
    // observation of CTFontCreateCopyWithSymbolicTraits on macOS 26.1 (arm64): AvenirNext-Regular and
    // GillSans give AvenirNext-Bold and GillSans-Bold (weight 0.4) though a face of weight 0.3 exists
    // (probe 639.E.bold-on), and AvenirNext-Heavy gives AvenirNext-Regular when bold is cleared. The
    // probe does not pin 0.4 itself: any target from about 0.35 to 0.48 gives the same faces there.
    // It needs the faces of weight 0.3 to have the bold trait (see fontTraits). Test:
    // coretext-font-copy-with-traits-and-family.
    CGFloat targetWeight = weightOfFont(font);
    if ((wanted & kCTFontTraitBold) && !(original & kCTFontTraitBold))
        targetWeight = weightClassWeights[boldWeightClassIndex];
    else if ((original & kCTFontTraitBold) && !(wanted & kCTFontTraitBold))
        targetWeight = 0;
    CFStringRef family = CTFontCopyFamilyName(font);
    CTFontRef result = copyFontInFamily(font, size, matrix, YES, family, wanted,
                                        sameFamilyStyleTraits, targetWeight, symTraitMask == 0);
    // The copy keeps the cascade list and the feature settings (observed on macOS 26.7.3 and 10.14.4).
    fontWithFeatureSettings(result, fontFeatureSettings(font));
    fontWithCascade(result, fontCascade(font));
    // QUIRK: the vertical-orientation bit is not compared when looking for a face, but a request
    // that sets it under the mask is carried into the copy's symbolic traits, and once a font has it no
    // copy loses it: a request that clears it, an empty mask, a new size, a changed bold trait and
    // CTFontCreateCopyWithAttributes all keep it (CTFontCreateCopyWithFamily does not). Not documented.
    // Evidence: black-box observation on macOS 26.7.3 and Mac OS X 10.14.4 (x86_64, i386; tier 2):
    // Helvetica with value=mask=0x800 gives traits 0x80000800, and every later copy of that font reads
    // 0x80000800 (probe ctvert.c). Test: coretext-font-copy-with-traits-and-family.
    fontWithVertical(result, ((original | (symTraitValue & symTraitMask)) & kCTFontTraitVertical) != 0);
    if (family != NULL)
        CFRelease(family);
    return result;
}

CTFontRef CTFontCreateCopyWithFamily(CTFontRef font, CGFloat size,
                                     const CGAffineTransform *matrix, CFStringRef family)
{
    O2_SCOPED_POOL;
    if (ktFont(font) == nil)
        return NULL;
    // QUIRK: a NULL matrix gives the identity matrix here, not the original's (unlike
    // CTFontCreateCopyWithSymbolicTraits and CTFontCreateCopyWithAttributes, which keep it).
    // Evidence: black-box observation on macOS 10.14.4 (x86_64, i386) and 26.7.3 (tier 2); the
    // documentation says NULL keeps the original's matrix. Test: coretext-font-matrix.
    // QUIRK: the copy has neither the cascade list nor the feature settings of the original, even in the original's own
    // family; CTFontCreateCopyWithSymbolicTraits keeps both. Not documented. Evidence: black-box observation on macOS 26.7.3
    // and 10.14.4 (tier 2) of the cascade list with every installed family and of a feature setting with three.
    // Test: coretext-font-copy-with-traits-and-family.
    CTFontSymbolicTraits original = CTFontGetSymbolicTraits(font);
    CTFontRef result = copyFontInFamily(font, size, matrix, NO, family, original,
                                        crossFamilyStyleTraits, weightOfFont(font), NO);
    // QUIRK, against the documented return value (a font with the original's traits in the family,
    // or NULL when none is found; flagged for the maintainer): when the family has no face with the
    // original's italic and bold traits (a bold original and a family of one regular face) the
    // family's closest face is returned, not NULL. Evidence: black-box observation of
    // CTFontCreateCopyWithFamily on macOS 26.7.3 and Mac OS X 10.14.4 (identical, tier 2) and on 26.1
    // (arm64): Helvetica-Bold into Zapfino and into Apple
    // Color Emoji gives those families' only face (probe 639.F.family). Only single-face families
    // were probed; for a family of several the order below is what the test's bold-italic case pins (it passes
    // on 26.7.3 and 10.14.4). The fewest mismatches are taken,
    // bold dropped first, then italic, then the nearest weight; the rejected alternative is to
    // ignore both at once. CTFontCreateCopyWithSymbolicTraits does return NULL for a missing trait
    // inside one family (probe 639.D.noface). Test: coretext-font-copy-with-traits-and-family.
    static const CTFontSymbolicTraits relaxed[] = { kCTFontTraitItalic, 0 };
    for (size_t i = 0; result == NULL && i < sizeof(relaxed) / sizeof(relaxed[0]); i++)
        result = copyFontInFamily(font, size, matrix, NO, family, original, relaxed[i], weightOfFont(font), NO);
    return result;
}

CTFontRef CTFontCreateForString(CTFontRef currentFont, CFStringRef string, CFRange range)
{
    return CTFontCreateForStringWithLanguage(currentFont, string, range, NULL);
}

// Whether the font has a glyph for every character of the UTF-16 text.
static bool fontCoversText(CTFontRef font, const UniChar *characters, CFIndex count) {
    CGGlyph *glyphs = calloc((size_t) count, sizeof(*glyphs));
    if (glyphs == NULL)
        return false;
    bool covers = CTFontGetGlyphsForCharacters(font, characters, glyphs, count);
    if (!covers) {
        // A font needs no glyph for a variation selector.
        covers = true;
        for (CFIndex i = 0; i < count && covers; i++) {
            bool lowSurrogate = i > 0 && characters[i] >= 0xDC00 && characters[i] <= 0xDFFF &&
                    characters[i - 1] >= 0xD800 && characters[i - 1] <= 0xDBFF;
            bool selector = i > 0 && (characters[i] == 0xFE0E || characters[i] == 0xFE0F);
            covers = glyphs[i] != 0 || lowSurrogate || selector;
        }
    }
    free(glyphs);
    return covers;
}

static bool isKana(uint32_t c) {
    return (c >= 0x3040 && c <= 0x30FF) || (c >= 0x31F0 && c <= 0x31FF) ||
           (c >= 0xFF66 && c <= 0xFF9F) || (c >= 0x1B000 && c <= 0x1B16F);
}

static bool isHangul(uint32_t c) {
    return (c >= 0x1100 && c <= 0x11FF) || (c >= 0x3130 && c <= 0x318F) ||
           (c >= 0xA960 && c <= 0xA97F) || (c >= 0xAC00 && c <= 0xD7FF) ||
           (c >= 0xFFA0 && c <= 0xFFDC);
}

static bool isHan(uint32_t c) {
    return (c >= 0x2E80 && c <= 0x2FDF) || (c >= 0x3005 && c <= 0x3007) ||
           (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x4E00 && c <= 0x9FFF) ||
           (c >= 0xF900 && c <= 0xFAFF) || (c >= 0x20000 && c <= 0x3134F);
}

static bool isCJKLanguage(const char *language) {
    if (language == NULL)
        return false;
    for (size_t i = 0; i < 3; i++) {
        static const char *prefixes[] = { "zh", "ja", "ko" };
        size_t length = strlen(prefixes[i]);
        if (strncasecmp(language, prefixes[i], length) == 0 &&
            (language[length] == '\0' || language[length] == '-' || language[length] == '_'))
            return true;
    }
    return false;
}

// The language whose faces a substitute for the text is chosen from.
// QUIRK: text with kana is set as Japanese and text with Hangul as Korean, whatever the
// language; Han text is set in the given language if it is Chinese, Japanese or Korean, and as
// Simplified Chinese otherwise (and without one). Not documented. Evidence: black-box
// observation of CTFontCreateForStringWithLanguage on macOS 26.7.3 (tier 2): Han text gets
// PingFang SC with no language and with "en" or "fr", PingFang TC with "zh-Hant", Hiragino Sans
// with "ja" and Apple SD Gothic Neo with "ko"; kana gets Hiragino Sans with "zh-Hans"; Hangul
// gets Apple SD Gothic Neo with "ja". Test: tests/coretext-cjk-fallback-language.c.
static const char *substituteLanguage(const uint32_t *codePoints, size_t count, const char *language) {
    bool han = false;
    for (size_t i = 0; i < count; i++) {
        if (isKana(codePoints[i]))
            return "ja";
        if (isHangul(codePoints[i]))
            return "ko";
        han = han || isHan(codePoints[i]);
    }
    if (han && !isCJKLanguage(language))
        return "zh-Hans";
    return language;
}

// Takes the variation selectors for text (U+FE0E) and emoji (U+FE0F) style out of code points to look for a font for, as
// a font need not have a glyph for them. Returns whether there are pictographs without U+FE0E: from U+1F300 on, macOS 26
// takes also those that are text by default from the emoji font (black-box, CTFontCreateForString for each code point).
// Test: tests/coretext-emoji-sequences.m
static bool takeStyleSelectors(uint32_t *codePoints, size_t *count)
{
    bool pictographs = false, text = false;
    size_t kept = 0;

    for (size_t i = 0; i < *count; i++) {
        uint32_t c = codePoints[i];
        if (i > 0 && (c == 0xFE0E || c == 0xFE0F)) {
            text = text || c == 0xFE0E;
            continue;
        }
        pictographs = pictographs || (c >= 0x1F300 && u_hasBinaryProperty(c, UCHAR_EMOJI));
        codePoints[kept++] = c;
    }
    *count = kept;
    return pictographs && !text;
}

// A font other than the current one that has all of the text, or NULL. It has the current font's
// size and matrix, as the substitute does on macOS 26.7.3 (black-box, tier 2; test
// coretext-font-for-uncovered-text).
static CTFontRef substituteFont(CTFontRef currentFont, const UniChar *characters, CFIndex length,
                                const uint32_t *codePoints, size_t count, CFStringRef language,
                                bool emoji)
{
    // Explicit cascade descriptors are tried in the order given. A candidate
    // must cover the text itself; its own cascade list is not followed.
    for (id descriptor in emoji ? nil : fontCascade(currentFont)) {
        CTFontRef candidate = CTFontCreateWithFontDescriptor(
                (CTFontDescriptorRef) descriptor, CTFontGetSize(currentFont), NULL);
        if (candidate == NULL)
            continue;
        if (fontCoversText(candidate, characters, length)) {
            CGAffineTransform matrix = fontMatrix(currentFont);
            return fontWithMatrix(candidate, &matrix);
        }
        CFRelease(candidate);
    }

    uint32_t *wanted = malloc(count * sizeof(*wanted));
    CGFontRef graphicsFont = [ktFont(currentFont) copyGraphicsFont];
    if (wanted == NULL) {
        CGFontRelease(graphicsFont);
        return NULL;
    }
    memcpy(wanted, codePoints, count * sizeof(*wanted));
    bool color = takeStyleSelectors(wanted, &count) || emoji || KTHasEmojiPresentation(characters, length, 0);

    // Otherwise ask the font system for any face covering the text, ranked by
    // the style of the current font and the language, if one is given.
    FT_Face baseFace = NULL;
    if ([(id) graphicsFont isKindOfClass: [O2Font_freetype class]])
        baseFace = [(O2Font_freetype *) graphicsFont face];
    // QUIRK: the emoji font that stands in for a character the system font does not show is its UI variant,
    // .AppleColorEmojiUI, and AppleColorEmoji for every other font. Not documented. Evidence: black-box observation
    // of CTFontCreateForString and -fixAttributesInRange: on macOS 27 and Mac OS X 10.14.4 (tier 2).
    // Test: tests/coretext-emoji-font-identity.m
    BOOL ui = O2FontUsesSystemLineMetrics((O2FontRef) graphicsFont);
    const char *languageName = NULL;
    if (language != NULL && CFGetTypeID(language) == CFStringGetTypeID())
        languageName = [(NSString *) language UTF8String];
    const char *wantedLanguage = substituteLanguage(wanted, count, languageName);
    // The emoji font comes first for emoji, so that they all get the one font under Apple's names.
    O2FontRef substitute = color ? O2FontCreateEmojiStandInCovering(wanted, count, ui) : nil;
    if (substitute == nil)
        substitute = O2FontCreateWithCodePointCoverage(wanted, count, baseFace, wantedLanguage, color);
    // Of the other kind rather than none.
    if (substitute == nil && !emoji && !color)
        substitute = O2FontCreateEmojiStandInCovering(wanted, count, ui);
    if (substitute == nil && !emoji)
        substitute = O2FontCreateWithCodePointCoverage(wanted, count, baseFace, wantedLanguage, !color);
    free(wanted);
    CGFontRelease(graphicsFont);
    CTFontRef result = NULL;
    if (substitute != nil) {
        CGAffineTransform matrix = fontMatrix(currentFont);
        result = fontWithMatrix(createFont((CGFontRef) substitute, CTFontGetSize(currentFont)), &matrix);
        O2FontRelease(substitute);
    }
    return result;
}

CTFontRef CTFontCreateForStringWithLanguage(CTFontRef currentFont, CFStringRef string,
                                            CFRange range, CFStringRef language)
{
    CFIndex length = string != NULL ? CFStringGetLength(string) : 0;
    if (ktFont(currentFont) == nil || string == NULL || range.location < 0 ||
        range.length < 0 || range.location > length ||
        range.length > length - range.location)
        return NULL;
    if (range.length == 0)
        return (CTFontRef) CFRetain(currentFont);
    if ((size_t) range.length > SIZE_MAX / sizeof(uint32_t))
        return NULL;

    UniChar *characters = calloc((size_t) range.length, sizeof(*characters));
    uint32_t *codePoints = calloc((size_t) range.length, sizeof(*codePoints));
    if (characters == NULL || codePoints == NULL) {
        free(characters);
        free(codePoints);
        return NULL;
    }
    CFStringGetCharacters(string, range, characters);

    // The code points to look for; an unpaired surrogate is none.
    size_t count = 0;
    for (CFIndex i = 0; i < range.length; i++) {
        uint32_t scalar = characters[i];
        if (scalar >= 0xD800 && scalar <= 0xDBFF && i + 1 < range.length &&
            characters[i + 1] >= 0xDC00 && characters[i + 1] <= 0xDFFF) {
            scalar = 0x10000 + ((scalar - 0xD800) << 10) + (characters[++i] - 0xDC00);
        } else if (scalar >= 0xD800 && scalar <= 0xDFFF) {
            continue;
        }
        codePoints[count++] = scalar;
    }

    CTFontRef result = NULL;
    // One character shown as emoji takes a color font even where the current font has a glyph for it (black-box
    // observation on macOS 26.7.3; test: coretext-emoji-fallback). A color font need not map the selectors and
    // joiners of a sequence.
    CFRange first;
    if (count > 0 && KTHasEmojiPresentation(characters, range.length, 0) &&
        (first = CFStringGetRangeOfComposedCharactersAtIndex(string, range.location)).location == range.location &&
        first.length >= range.length &&
        !(CTFontGetSymbolicTraits(currentFont) & kCTFontColorGlyphsTrait)) {
        uint32_t *shown = calloc(count, sizeof(*shown));
        size_t shownCount = 0;
        for (size_t i = 0; shown != NULL && i < count; i++) {
            if (codePoints[i] != 0xFE0E && codePoints[i] != 0xFE0F && codePoints[i] != 0x200D &&
                codePoints[i] != 0x20E3)
                shown[shownCount++] = codePoints[i];
        }
        if (shownCount > 0)
            result = substituteFont(currentFont, characters, range.length, shown, shownCount, language, true);
        free(shown);
    }
    if (result == NULL && fontCoversText(currentFont, characters, range.length))
        result = (CTFontRef) CFRetain(currentFont);
    else if (result == NULL && count > 0)
        result = substituteFont(currentFont, characters, range.length, codePoints, count, language, false);

    // No one font has all of the text: take the font for the first character
    // that the current font lacks and that some font has. What no font has
    // does not count. A variation selector goes with its character.
    for (size_t i = 0; result == NULL && i < count; i++) {
        if (i > 0 && (codePoints[i] == 0xFE0E || codePoints[i] == 0xFE0F))
            continue;
        size_t used = i + 1 < count && (codePoints[i + 1] == 0xFE0E || codePoints[i + 1] == 0xFE0F) ? 2 : 1;
        UniChar units[3];
        CFIndex unitCount = 1;
        if (codePoints[i] >= 0x10000) {
            units[0] = (UniChar) (0xD800 + ((codePoints[i] - 0x10000) >> 10));
            units[1] = (UniChar) (0xDC00 + ((codePoints[i] - 0x10000) & 0x3FF));
            unitCount = 2;
        } else {
            units[0] = (UniChar) codePoints[i];
        }
        if (used == 2)
            units[unitCount++] = (UniChar) codePoints[i + 1];
        if (!fontCoversText(currentFont, units, unitCount))
            result = substituteFont(currentFont, units, unitCount, &codePoints[i], used, language, false);
    }

    // A color font can have a mark and not the letter below it, as with the keycap mark: the letter keeps its font
    // then, and the mark is what goes missing. Test: tests/coretext-emoji-sequences.m
    if (result != NULL && result != currentFont && (CTFontGetSymbolicTraits(result) & kCTFontColorGlyphsTrait)) {
        CFRange sequence = CFStringGetRangeOfComposedCharactersAtIndex(string, range.location);
        CFIndex head = range.length > 1 && CFStringIsSurrogateHighCharacter(characters[0]) ? 2 : 1;
        if (sequence.location == range.location && sequence.length >= range.length &&
            fontCoversText(currentFont, characters, head) && !fontCoversText(result, characters, head)) {
            CFRelease(result);
            result = NULL;
        }
    }

    // Valid text always gets a font: a text engine draws with what it is given
    // without checking for NULL.
    // QUIRK: text that no font has a character of gets the current font, whose
    // missing-glyph box stands for it. macOS answers with its LastResort font
    // (same size and matrix, no traits), which Darling does not have. Not in
    // the documentation; evidence: black-box observation on macOS 26.7.3
    // (tier 2) for unassigned, private-use, noncharacter and unpaired-surrogate
    // input. Test: tests/coretext-font-for-uncovered-text.c.
    if (result == NULL)
        result = (CTFontRef) CFRetain(currentFont);

    free(characters);
    free(codePoints);
    return result;
}

CTFontDescriptorRef CTFontCopyFontDescriptor(CTFontRef font)
{
    KTFont *object = ktFont(font);
    if (object == nil)
        return NULL;

    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    NSString *name = (NSString *) CTFontCopyPostScriptName(font);
    NSString *family = (NSString *) CTFontCopyFamilyName(font);
    NSDictionary *traits = (NSDictionary *) CTFontCopyTraits(font);
    if (name != nil)
        [attributes setObject: name forKey: (NSString *) kCTFontNameAttribute];
    if (family != nil)
        [attributes setObject: family forKey: (NSString *) kCTFontFamilyNameAttribute];
    if (traits != nil)
        [attributes setObject: traits forKey: (NSString *) kCTFontTraitsAttribute];
    [attributes setObject: [NSNumber numberWithDouble: [object pointSize]]
                   forKey: (NSString *) kCTFontSizeAttribute];
    NSArray *cascade = fontCascade(font);
    if (cascade != nil)
        [attributes setObject: cascade forKey: (NSString *) kCTFontCascadeListAttribute];
    NSArray *featureSettings = fontFeatureSettings(font);
    if (featureSettings != nil)
        [attributes setObject: featureSettings forKey: (NSString *) kCTFontFeatureSettingsAttribute];
    if (objc_getAssociatedObject(object, &systemUIFontKey) != nil)
        [attributes setObject: (id) kCFBooleanTrue forKey: (NSString *) KTFontSystemUIAttribute];
    id uiFontType = objc_getAssociatedObject(object, &uiFontTypeKey);
    if (uiFontType != nil)
        [attributes setObject: uiFontType forKey: (NSString *) KTFontUIFontTypeAttribute];
    CFStringRef style = NULL;
    if (objc_getAssociatedObject(object, &regularFontUsageKey) != nil) {
        unsigned int symbolic = [[traits objectForKey: (NSString *) kCTFontSymbolicTrait] unsignedIntValue];
        style = (symbolic & kCTFontTraitBold) != 0 ? CFSTR("CTFontBoldUsage") : kCTFontDescriptorTextStyleRegular;
    } else if (uiFontType != nil) {
        unsigned int type = [uiFontType unsignedIntValue];
        if (type == kCTFontUIFontSystem || type == kCTFontUIFontSmallSystem ||
            type == kCTFontUIFontMiniSystem || type == kCTFontUIFontApplication)
            style = kCTFontDescriptorTextStyleRegular;
    }
    if (style != NULL)
        [attributes setObject: (NSString *) style forKey: (NSString *) kCTFontDescriptorTextStyleAttribute];
    NSNumber *weight = [traits objectForKey: (NSString *) kCTFontWeightTrait];
    NSNumber *width = [traits objectForKey: (NSString *) kCTFontWidthTrait];
    if (weight != nil)
        [attributes setObject: [NSNumber numberWithDouble: KTFontCSSWeightForWeightTrait([weight doubleValue],
                                                                              isSystemFont(font))]
                       forKey: (NSString *) kCTFontCSSWeightAttribute];
    if (width != nil)
        [attributes setObject: [NSNumber numberWithDouble: KTFontCSSWidthForWidthTrait([width doubleValue])]
                       forKey: (NSString *) kCTFontCSSWidthAttribute];
    NSDictionary *variation = (NSDictionary *) CTFontCopyVariation(font);
    if (variation != nil)
        [attributes setObject: variation forKey: (NSString *) kCTFontVariationAttribute];
    [variation release];
    [name release];
    [family release];
    [traits release];
    return CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
}

CFTypeRef CTFontCopyAttribute(CTFontRef font, CFStringRef attribute)
{
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
    if (descriptor == NULL)
        return NULL;
    CFTypeRef value = CTFontDescriptorCopyAttribute(descriptor, attribute);
    CFRelease(descriptor);
    return value;
}

CGFloat CTFontGetSize(CTFontRef self) {
    return [ktFont(self) pointSize];
}

CGAffineTransform CTFontGetMatrix(CTFontRef font)
{
    if (ktFont(font) == nil)
        return CGAffineTransformIdentity;
    return fontMatrix(font);
}

static uint16_t readUInt16(const UInt8 *bytes) {
    return (uint16_t) ((bytes[0] << 8) | bytes[1]);
}

CGFloat KTFontCSSWeightForWeightTrait(CGFloat weight, BOOL system)
{
    // The inverse of the mapping fontTraits() makes from usWeightClass.
    if (!system) {
        for (unsigned cssWeight = 100; cssWeight < 900; cssWeight += 100) {
            CGFloat low = O2FontWeightTraitForWeightClass(cssWeight);
            CGFloat high = O2FontWeightTraitForWeightClass(cssWeight + 100);
            if (!(weight > low))
                return cssWeight;
            if (weight <= high)
                return cssWeight + 100 * (weight - low) / (high - low);
        }
        return 900;
    }
    if (!(weight > weightClassWeights[0]))
        return 100;
    for (unsigned i = 0; i < 8; i++) {
        if (weight <= weightClassWeights[i + 1])
            return 100 * (i + 1) + 100 * (weight - weightClassWeights[i]) /
                   (weightClassWeights[i + 1] - weightClassWeights[i]);
    }
    return 900;
}

CGFloat KTFontCSSWidthForWidthTrait(CGFloat width)
{
    // The widths of the nine OpenType usWidthClass classes, in percent of the
    // normal width (OpenType specification, OS/2 table); fontTraits() maps
    // the class to (class - 5) / 4.
    static const CGFloat percentages[] = { 50, 62.5, 75, 87.5, 100, 112.5, 125, 150, 200 };
    CGFloat position = width * 4 + 4;
    if (!(position > 0))
        return percentages[0];
    if (position >= 8)
        return percentages[8];
    unsigned index = (unsigned) position;
    return percentages[index] + (percentages[index + 1] - percentages[index]) * (position - index);
}

// Traits from the OS/2 table (weight and width class, fsSelection) and the
// post table (italic angle, fixed pitch) of the face, as in the OpenType
// specification.
static CTFontSymbolicTraits fontTraits(CTFontRef font, CGFloat *weight,
                                       CGFloat *width, CGFloat *slant)
{
    unsigned int weightClass = 400, widthClass = 5;
    CTFontSymbolicTraits traits = 0;
    double italicAngle = 0;

    CFDataRef table = CTFontCopyTable(font, 'OS/2', kCTFontTableOptionNoOptions);
    if (table != NULL && CFDataGetLength(table) >= 64) {
        const UInt8 *bytes = CFDataGetBytePtr(table);
        weightClass = readUInt16(bytes + 4);
        widthClass = readUInt16(bytes + 6);
        uint16_t selection = readUInt16(bytes + 62);
        if (selection & 0x0001)
            traits |= kCTFontTraitItalic;
        if (selection & 0x0020)
            traits |= kCTFontTraitBold;
    }
    if (table != NULL)
        CFRelease(table);

    table = CTFontCopyTable(font, 'post', kCTFontTableOptionNoOptions);
    if (table != NULL && CFDataGetLength(table) >= 16) {
        const UInt8 *bytes = CFDataGetBytePtr(table);
        int32_t fixed = (int32_t) (((uint32_t) readUInt16(bytes + 4) << 16) |
                                   readUInt16(bytes + 6));
        italicAngle = fixed / 65536.0;
        if (bytes[12] || bytes[13] || bytes[14] || bytes[15])
            traits |= kCTFontTraitMonoSpace;
    }
    if (table != NULL)
        CFRelease(table);

    O2Font_freetype *freeType = copyFreeTypeFont(font);
    if (freeType != nil) {
        // The stand-in for a fixed-pitch font of macOS has the trait of that font.
        if (!(traits & kCTFontTraitMonoSpace) && O2FontFileIsFixedPitch((O2FontRef) freeType))
            traits |= kCTFontTraitMonoSpace;
        @synchronized(freeType) {
            FT_Face face = [freeType face];
            if (face != NULL && FT_HAS_COLOR(face))
                traits |= kCTFontTraitColorGlyphs;
            // Apple Color Emoji is in the class of symbol fonts.
            if (O2FontIsEmojiStandIn((O2FontRef) freeType))
                traits |= kCTFontClassSymbolic;
            if (face != NULL && FT_HAS_MULTIPLE_MASTERS(face)) {
                BOOL hasWghtAxis = NO;
                FT_MM_Var *master = NULL;
                if (FT_Get_MM_Var(face, &master) == 0 && master != NULL) {
                    FT_Fixed *coords = master->num_axis > 0
                            ? calloc(master->num_axis, sizeof(FT_Fixed)) : NULL;
                    if (coords != NULL &&
                        FT_Get_Var_Design_Coordinates(face, master->num_axis, coords) == 0) {
                        for (FT_UInt i = 0; i < master->num_axis; i++) {
                            double value = coords[i] / 65536.0;
                            if (master->axis[i].tag == FT_MAKE_TAG('w', 'g', 'h', 't')) {
                                hasWghtAxis = YES;
                                double clamped = value < 100.0 ? 100.0 : (value > 900.0 ? 900.0 : value);
                                weightClass = (unsigned int) lround(clamped);
                                if (weightClass < 600)
                                    traits &= ~kCTFontTraitBold;
                            } else if (master->axis[i].tag == FT_MAKE_TAG('s', 'l', 'n', 't')) {
                                if (value != 0)
                                    italicAngle = value;
                            } else if (master->axis[i].tag == FT_MAKE_TAG('i', 't', 'a', 'l')) {
                                if (value >= 0.5)
                                    traits |= kCTFontTraitItalic;
                            }
                        }
                    }
                    free(coords);
                    FT_Done_MM_Var(O2FontSharedFreeTypeLibrary(), master);
                }
                if (face->style_flags & FT_STYLE_FLAG_ITALIC)
                    traits |= kCTFontTraitItalic;
                if (!hasWghtAxis && (face->style_flags & FT_STYLE_FLAG_BOLD))
                    traits |= kCTFontTraitBold;
            }
        }
        [freeType release];
    }

    unsigned int fileWeightClass = weightClass;
    if (weightClass < 100)
        weightClass = 100;
    if (weightClass > 900)
        weightClass = 900;
    if (isSystemFont(font)) {
        unsigned int index = weightClass / 100 - 1;
        *weight = weightClassWeights[index];
        if (index < 8)
            *weight += (weightClassWeights[index + 1] - weightClassWeights[index]) * (weightClass % 100) / 100.0;
    } else {
        *weight = O2FontWeightTraitForWeightClass(fileWeightClass);
    }
    // QUIRK: a face of weight class 550 and above has the bold trait, not only from class 700, and classes 1 to 10
    // count as hundreds. The documentation says only that the trait has more detail in kCTFontWeightTrait. Evidence:
    // black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): copies of one face with 36 classes (500 to 525 are
    // not bold, 550 is), and every installed font of both (class 600 and above bold, class 500 not, except those
    // whose own bold flag is set). A face's own bold flag in the OS/2 table still counts.
    // Test: coretext-font-copy-with-traits-and-family, coretext-font-weight-class.
    if ((fileWeightClass <= 10 ? fileWeightClass * 100 : fileWeightClass) >= 550)
        traits |= kCTFontTraitBold;

    if (widthClass < 1 || widthClass > 9)
        widthClass = 5;
    *width = ((CGFloat) widthClass - 5) / 4;
    if (widthClass < 5)
        traits |= kCTFontTraitCondensed;
    if (widthClass > 5)
        traits |= kCTFontTraitExpanded;

    // QUIRK: kCTFontSlantTrait is -angle/180, not the documented 30-degree scale (macOS 26.1
    // probe p14: Helvetica-Oblique -12 degrees -> 0.066667); a few faces differ.
    *slant = -italicAngle / 180.0;
    if (*slant > 1)
        *slant = 1;
    if (*slant < -1)
        *slant = -1;
    if (italicAngle != 0)
        traits |= kCTFontTraitItalic;
    if (objc_getAssociatedObject(ktFont(font), &fontVerticalKey) != nil)
        traits |= kCTFontTraitVertical;

    return traits;
}

CTFontSymbolicTraits CTFontGetSymbolicTraits(CTFontRef font)
{
    CGFloat weight, width, slant;
    if (ktFont(font) == nil)
        return 0;
    return fontTraits(font, &weight, &width, &slant);
}

CFDictionaryRef CTFontCopyTraits(CTFontRef font)
{
    O2_SCOPED_POOL;
    if (ktFont(font) == nil)
        return NULL;
    CGFloat weight, width, slant;
    CTFontSymbolicTraits symbolic = fontTraits(font, &weight, &width, &slant);
    NSDictionary *traits = [[NSDictionary alloc] initWithObjectsAndKeys:
            [NSNumber numberWithUnsignedInt: symbolic], (NSString *) kCTFontSymbolicTrait,
            [NSNumber numberWithDouble: weight], (NSString *) kCTFontWeightTrait,
            [NSNumber numberWithDouble: width], (NSString *) kCTFontWidthTrait,
            [NSNumber numberWithDouble: slant], (NSString *) kCTFontSlantTrait,
            nil];
    return (CFDictionaryRef) traits;
}

// The fallback cascade: for each language of the preference list and for each script in a fixed
// set, the face fontconfig picks to cover a sample code point of it (ranked by the font's style
// and the language), without repeats and without the font itself. GUESS: the scripts and their
// order are not those of macOS, whose list is the system's own, and it is open whether macOS
// includes the font's own cascade list (Mac probe P19 pending); the list may be empty. Never NULL
// for a valid font, as on macOS.
CFArrayRef CTFontCopyDefaultCascadeListForLanguages(CTFontRef font, CFArrayRef languagePrefList)
{
    if (ktFont(font) == nil)
        return NULL;

    CFArrayRef result = NULL;
    // A plain-C caller (pango) may have no autorelease pool; only the returned copy escapes it.
    // NSAutoreleasePool, not @autoreleasepool: the ppc slice is built with GCC.
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSMutableArray *cascade = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSString *ownName = (NSString *) CTFontCopyPostScriptName(font);
    if (ownName != nil)
        [seen addObject: ownName];
    [ownName release];

    CGFontRef graphicsFont = [ktFont(font) copyGraphicsFont];
    FT_Face baseFace = NULL;
    if ([(id) graphicsFont isKindOfClass: [O2Font_freetype class]])
        baseFace = [(O2Font_freetype *) graphicsFont face];

    // One query per script sample, for each language of the list and then for none.
    static const uint32_t scripts[] = { 0x0627, 0x05D0, 0x0E01, 0x0905, 0x4E2D, 0x3042, 0xAC00 };
    NSMutableArray *languages = [NSMutableArray array];
    for (id language in (NSArray *) languagePrefList) {
        if ([language isKindOfClass: [NSString class]])
            [languages addObject: language];
    }
    [languages addObject: [NSNull null]];

    for (id language in languages) {
        const char *languageName = language == [NSNull null] ? NULL : [language UTF8String];
        for (size_t i = 0; i < sizeof(scripts) / sizeof(*scripts); i++) {
            uint32_t codePoint = scripts[i];
            O2FontRef substitute = O2FontCreateWithCodePointCoverage(
                    &codePoint, 1, baseFace, substituteLanguage(&codePoint, 1, languageName), false);
            if (substitute == nil)
                continue;
            CTFontRef candidate = createFont((CGFontRef) substitute, CTFontGetSize(font));
            O2FontRelease(substitute);
            if (candidate == NULL)
                continue;
            NSString *name = (NSString *) CTFontCopyPostScriptName(candidate);
            if (name != nil && ![seen containsObject: name]) {
                [seen addObject: name];
                CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(candidate);
                if (descriptor != NULL) {
                    [cascade addObject: (id) descriptor];
                    CFRelease(descriptor);
                }
            }
            [name release];
            CFRelease(candidate);
        }
    }
    CGFontRelease(graphicsFont);

    result = (CFArrayRef) [cascade copy];
    [pool drain];
    return result;
}

CFStringRef CTFontCopyPostScriptName(CTFontRef font)
{
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return NULL;
    CFStringRef name = CGFontCopyPostScriptName(graphicsFont);
    CGFontRelease(graphicsFont);
    return name;
}

CFStringRef CTFontCopyFamilyName(CTFontRef font)
{
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return NULL;
    CFStringRef name = O2FontCopyFamilyName((O2FontRef) graphicsFont);
    CGFontRelease(graphicsFont);
    return name;
}

static CFStringRef copyStyleName(CTFontRef font)
{
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return NULL;
    CFStringRef name = O2FontCopyStyleName((O2FontRef) graphicsFont);
    CGFontRelease(graphicsFont);
    return name;
}

CFStringRef CTFontCopyFullName(CTFontRef self) {
    KTFont *object = ktFont(self);
    return object ? [object copyName] : NULL;
}

CFStringRef CTFontCopyDisplayName(CTFontRef font)
{
    return CTFontCopyFullName(font);
}

static NSArray *namesWithLanguages(CTFontRef font, CFIndex nameID, NSArray **fallback);

// The ID in the OpenType name table of the names that are read from it, -1 for any other key.
static CFIndex nameIDOfKey(CFStringRef nameKey)
{
    const struct { CFStringRef key; CFIndex nameID; } names[] = {
        { kCTFontCopyrightNameKey, 0 },     { kCTFontUniqueNameKey, 3 },      { kCTFontVersionNameKey, 5 },
        { kCTFontTrademarkNameKey, 7 },     { kCTFontManufacturerNameKey, 8 }, { kCTFontDesignerNameKey, 9 },
        { kCTFontDescriptionNameKey, 10 },  { kCTFontVendorURLNameKey, 11 },  { kCTFontDesignerURLNameKey, 12 },
        { kCTFontLicenseNameKey, 13 },      { kCTFontLicenseURLNameKey, 14 }, { kCTFontSampleTextNameKey, 19 },
        { kCTFontPostScriptCIDNameKey, 20 },
    };
    for (size_t i = 0; i < sizeof(names) / sizeof(*names); i++)
        if (CFEqual(nameKey, names[i].key))
            return names[i].nameID;
    return -1;
}

// Evidence: black-box observation on macOS 26.7.3 (tier 2) with three fonts made for it, with English, French and Japanese as
// the language of the user, which makes no difference: the English name for Macintosh for the names with an ID up to 7, the
// one for Windows for the others, else the name in the font's only other language. GUESS: the first one of several languages,
// and the English name that there is if a font has it for one platform only. Differences: macOS reads the family, style and
// full name from the table by the same rule; here they are those of the face. Test: tests/coretext-font-book-names.m
CFStringRef _Nullable CTFontCopyName(CTFontRef font, CFStringRef nameKey)
{
    if (ktFont(font) == nil || nameKey == NULL)
        return NULL;
    if (CFEqual(nameKey, kCTFontPostScriptNameKey))
        return CTFontCopyPostScriptName(font);
    if (CFEqual(nameKey, kCTFontFamilyNameKey))
        return CTFontCopyFamilyName(font);
    if (CFEqual(nameKey, kCTFontFullNameKey))
        return CTFontCopyFullName(font);
    // The name table of the emoji stand-in is that of another font.
    if (CFEqual(nameKey, kCTFontUniqueNameKey)) {
        CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
        BOOL standIn = O2FontIsEmojiStandIn((O2FontRef) graphicsFont);
        CGFontRelease(graphicsFont);
        if (standIn)
            return CTFontCopyFullName(font);
    }
    if (CFEqual(nameKey, kCTFontStyleNameKey))
        return copyStyleName(font);

    CFIndex nameID = nameIDOfKey(nameKey);
    if (nameID < 0)
        return NULL;
    NSArray *found = nil;
    NSArray *names = namesWithLanguages(font, nameID, &found);
    if (nameID <= 7) {
        // a name table is sorted, with Macintosh before Windows
        for (NSArray *item in names) {
            if ([[item objectAtIndex: 0] isEqualToString: @"en"]) {
                found = item;
                break;
            }
        }
    }
    return (CFStringRef) [[found objectAtIndex: 1] copy];
}

// Not documented (SPI). Evidence: black-box observation on macOS 15.8.3 (tier 2): the names of the font that the
// descriptor gives, by the keys of CTFontCopyName; NULL for a string that is no such key. On macOS 26.7.3: NULL for a NULL
// descriptor or key. Differences: macOS 26.7.3 gives NULL for a font that is not installed and for a font name with the
// family of another font. Here those give the names of the font that CTFontCreateWithFontDescriptor makes, which may stand in
// for one that every macOS has.
// Test: tests/coretext-font-descriptor-names.m
CFStringRef CTFontDescriptorCopyName(CTFontDescriptorRef descriptor, CFStringRef nameKey)
{
    if (descriptor == NULL)
        return NULL;
    CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
    CFStringRef name = CTFontCopyName(font, nameKey);
    if (font != NULL)
        CFRelease(font);
    return name;
}

CFStringRef CTFontCopyLocalizedNameByIDWithLanguages(CTFontRef font, CFIndex nameID, CFArrayRef languages,
                                                     CFStringRef *actualLanguage);

// Evidence: black-box observation on macOS 26.7.3 (tier 2) with three fonts made for it, for a user of English, French and
// Japanese: the name and language of CTFontCopyLocalizedNameByIDWithLanguages for the languages of the user. Differences:
// macOS also gives the family, style and full name in that language; here they are those of CTFontCopyName, without a
// language. Test: tests/coretext-font-book-names.m
CFStringRef CTFontCopyLocalizedName(CTFontRef font, CFStringRef nameKey,
                                    CFStringRef  _Nullable *actualLanguage)
{
    // callers such as Chromium read *actualLanguage whenever it is non-NULL
    if (actualLanguage) *actualLanguage = NULL;
    if (!font || !nameKey) return NULL;
    CFIndex nameID = nameIDOfKey(nameKey);
    if (nameID < 0)
        return CTFontCopyName(font, nameKey);
    CFArrayRef languages = CFLocaleCopyPreferredLanguages();
    CFStringRef name = CTFontCopyLocalizedNameByIDWithLanguages(font, nameID, languages, actualLanguage);
    CFRelease(languages);
    return name;
}

// The names with an ID in the font's name table, in its order, each as an array of the language (CTLanguageCode) and the name.
// *fallback is the English name for Windows, else the first English one, else the first of all.
static NSArray *namesWithLanguages(CTFontRef font, CFIndex nameID, NSArray **fallback)
{
    NSMutableArray *names = [NSMutableArray array];
    int fallbackRank = 0;
    O2Font_freetype *freeType = copyFreeTypeFont(font);
    @synchronized(freeType) {
        FT_Face face = [freeType face];
        FT_UInt count = face != NULL ? FT_Get_Sfnt_Name_Count(face) : 0;
        for (FT_UInt i = 0; i < count; i++) {
            FT_SfntName entry;
            if (FT_Get_Sfnt_Name(face, i, &entry) != 0 || entry.name_id != nameID || entry.string_len == 0 ||
                entry.language_id >= 0x8000 ||
                (entry.platform_id != TT_PLATFORM_MICROSOFT && entry.platform_id != TT_PLATFORM_MACINTOSH))
                continue;
            BOOL windows = entry.platform_id == TT_PLATFORM_MICROSOFT;
            // Macintosh encoding IDs are script codes, as the CFStringEncodings of these scripts
            CFStringRef locale = windows
                    ? CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(NULL, entry.language_id)
                    : CFLocaleCreateCanonicalLocaleIdentifierFromScriptManagerCodes(NULL, entry.language_id, -1);
            CFStringRef name = CFStringCreateWithBytes(NULL, entry.string, entry.string_len,
                    windows ? kCFStringEncodingUTF16BE : (CFStringEncoding) entry.encoding_id, false);
            NSString *language = locale != NULL ? CTLanguageCode((NSString *) locale) : nil;
            if ([language length] > 0 && name != NULL) {
                NSArray *item = [NSArray arrayWithObjects: language, (NSString *) name, nil];
                [names addObject: item];
                int rank = ![language isEqualToString: @"en"] ? 1 : windows ? 3 : 2;
                if (rank > fallbackRank) {
                    fallbackRank = rank;
                    *fallback = item;
                }
            }
            if (locale != NULL)
                CFRelease(locale);
            if (name != NULL)
                CFRelease(name);
        }
    }
    [freeType release];
    return names;
}

// Not documented (SPI). Evidence: black-box observation on macOS 26.7.3 (tier 2) with five fonts of the system and two made
// for it: the first name in the first of the languages that the font has it in, *actualLanguage being that language without
// its region; Chinese in the other script counts, as "zh". Else the English name for Windows, with "en-US". An empty list
// stands for the languages of the user; NULL without a list and for an ID that the font has no name for. A font without an
// English name gives its first one and leaves *actualLanguage alone. GUESS: the caller owns *actualLanguage.
// Differences: macOS translates common style names ("Regular") itself, and for some fonts it gives "en" as *actualLanguage or
// leaves it alone where this gives "en-US". Test: tests/coretext-font-book-names.m
CFStringRef CTFontCopyLocalizedNameByIDWithLanguages(CTFontRef font, CFIndex nameID, CFArrayRef languages,
                                                     CFStringRef *actualLanguage)
{
    if (font == NULL || languages == NULL)
        return NULL;
    NSArray *found = nil;
    NSArray *names = namesWithLanguages(font, nameID, &found);
    if (found == nil)
        return NULL;
    NSString *language = [[found objectAtIndex: 0] isEqualToString: @"en"] ? @"en-US" : nil;
    NSArray *wanted = [(NSArray *) languages count] > 0 ? (NSArray *) languages : [NSLocale preferredLanguages];
    for (NSString *candidate in wanted) {
        if (![candidate isKindOfClass: [NSString class]])
            continue;
        NSString *code = CTLanguageCode(candidate);
        NSArray *match = nil;
        for (NSArray *item in names) {
            if ([[item objectAtIndex: 0] isEqualToString: code]) {
                match = item;
                break;
            }
            if (match == nil && [code hasPrefix: @"zh-"] && [[item objectAtIndex: 0] hasPrefix: @"zh-"])
                match = item;
        }
        if (match != nil) {
            found = match;
            language = [[match objectAtIndex: 0] isEqualToString: code] ? code : @"zh";
            break;
        }
    }
    if (actualLanguage != NULL && language != nil)
        *actualLanguage = (CFStringRef) [language copy];
    return (CFStringRef) [[found objectAtIndex: 1] copy];
}

// Not documented (SPI). Evidence: black-box observation on macOS 15.8.3 and 26.7.3 (tier 2): the character the font maps
// to the glyph, and an empty string for glyph 0, for one the font does not have and for a NULL font (26.7.3 only).
// Of several characters it is the lowest one that is not a control character (15.8.3, five fonts). Differences: two
// glyphs of Lucida Grande give U+2018 and U+2019 there instead of U+02BB and U+02BC, and one that only U+0009, U+000A and
// U+000D map to gives U+000D; here a glyph with only control characters gives an empty string. GUESS: an empty string for
// a font without a Unicode map. Test: tests/coretext-font-descriptor-names.m
CFStringRef CTFontCopyStringForGlyph(CTFontRef font, CGGlyph glyph)
{
    O2Font_freetype *freeType = font != NULL ? copyFreeTypeFont(font) : nil;
    if (freeType == nil)
        return CFSTR("");
    FT_ULong character = 0;
    @synchronized(freeType) {
        FT_Face face = [freeType face];
        if (face != NULL && face->charmap != NULL && face->charmap->encoding == FT_ENCODING_UNICODE) {
            FT_UInt found = 0;
            character = FT_Get_First_Char(face, &found);
            // ends with character 0 if there is none
            while (found != 0 && (found != glyph || character < ' '))
                character = FT_Get_Next_Char(face, character, &found);
        }
    }
    [freeType release];
    UniChar units[2];
    CFIndex count = character == 0 ? 0 : CFStringGetSurrogatePairForLongCharacter((UTF32Char) character, units) ? 2 : 1;
    return CFStringCreateWithCharacters(kCFAllocatorDefault, units, count);
}

CFCharacterSetRef CTFontCopyCharacterSet(CTFontRef font)
{
    if (font == NULL)
        return NULL;
    return [ktFont(font) copyCharacterSet];
}

CFStringEncoding CTFontGetStringEncoding(CTFontRef font)
{
    printf("STUB %s\n", __PRETTY_FUNCTION__);
    return CFStringGetSystemEncoding();
}

CFArrayRef CTFontCopySupportedLanguages(CTFontRef font)
{
    printf("STUB %s\n", __PRETTY_FUNCTION__);
    return nil;
}

CGFloat CTFontGetAscent(CTFontRef self) {
    return [ktFont(self) ascender];
}

// Not documented (SPI). Evidence: black-box observation on macOS 15.8.3 and 26.7.3 (tier 2): the ascent for 495 of 526
// and 497 of 528 available fonts, 0 for a NULL font (26.7.3 only). Difference: for the others, such as Helvetica and
// Palatino, macOS adds a fifth of ascent plus descent. All of those have a line gap of 0, but so have many fonts without
// the addition; what selects them is not known, so it is left out here. Test: tests/coretext-font-descriptor-names.m
CGFloat CTFontGetDefaultAscent(CTFontRef font) {
    return CTFontGetAscent(font);
}

CGFloat CTFontGetDescent(CTFontRef self) {
    return [ktFont(self) descender];
}

CGFloat CTFontGetLeading(CTFontRef self) {
    return [ktFont(self) leading];
}

unsigned int CTFontGetUnitsPerEm(CTFontRef font)
{
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return 0;
    unsigned int units = CGFontGetUnitsPerEm(graphicsFont);
    CGFontRelease(graphicsFont);
    return units;
}

CFIndex CTFontGetGlyphCount(CTFontRef font) {
    return [ktFont(font) numberOfGlyphs];
}

CGRect CTFontGetBoundingBox(CTFontRef self) {
    return [ktFont(self) boundingRect];
}

// The widest advance of any glyph of the face. Horizontal layout only, so no vertical advance. The signature (a
// font in, a size out) is a GUESS from the name and from the AppKit counterpart -[NSFont maximumAdvancement]
// (rung 6: nothing public declares it).
CGSize CTFontGetMaximumAdvance(CTFontRef font) {
    return [ktFont(font) maximumAdvancement];
}

// No font of this CoreText is vertical: its layout is horizontal only. Signature a GUESS from the name.
bool CTFontIsVertical(CTFontRef font) {
    return false;
}

CGFloat CTFontGetUnderlinePosition(CTFontRef self) {
    return [ktFont(self) underlinePosition];
}

CGFloat CTFontGetUnderlineThickness(CTFontRef self) {
    return [ktFont(self) underlineThickness];
}

CGFloat CTFontGetSlantAngle(CTFontRef self) {
    return [ktFont(self) italicAngle];
}

CGFloat CTFontGetCapHeight(CTFontRef self) {
    return [ktFont(self) capHeight];
}

CGFloat CTFontGetXHeight(CTFontRef self) {
    return [ktFont(self) xHeight];
}

CGPathRef CTFontCreatePathForGlyph(CTFontRef self, CGGlyph glyph,
                                   CGAffineTransform *xform)
{
    return (CGPathRef) [ktFont(self) createPathForGlyph: glyph transform: xform];
}

CFStringRef CTFontCopyNameForGlyph(CTFontRef font, CGGlyph glyph)
{
    if (font == NULL)
        return NULL;
    CGFontRef cgFont = [ktFont(font) copyGraphicsFont];
    if (cgFont == NULL)
        return NULL;
    CFStringRef name = glyph < CGFontGetNumberOfGlyphs(cgFont)
            ? CGFontCopyGlyphNameForGlyph(cgFont, glyph)
            : NULL;
    CGFontRelease(cgFont);
    return name;
}

CGGlyph CTFontGetGlyphWithName(CTFontRef font, CFStringRef glyphName)
{
    if (font == NULL || glyphName == NULL)
        return CGNullGlyph;
    CGFontRef cgFont = [ktFont(font) copyGraphicsFont];
    if (cgFont == NULL)
        return CGNullGlyph;
    CGGlyph glyph = CGFontGetGlyphWithGlyphName(cgFont, glyphName);
    CGFontRelease(cgFont);
    return glyph;
}

CGRect CTFontGetBoundingRectsForGlyphs(CTFontRef font, CTFontOrientation orientation,
                                       const CGGlyph *glyphs, CGRect *boundingRects,
                                       CFIndex count)
{
    if (glyphs == NULL || count <= 0)
        return CGRectZero;
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return CGRectZero;

    int units = CGFontGetUnitsPerEm(graphicsFont);
    CGFloat scale = units > 0 ? CTFontGetSize(font) / units : 0;
    CGRect total = CGRectNull;
    for (CFIndex i = 0; i < count; i++) {
        O2Rect bounds = [(O2Font *) graphicsFont boundingRectForGlyph: glyphs[i]];
        CGRect rect = CGRectMake(bounds.origin.x * scale, bounds.origin.y * scale,
                                 bounds.size.width * scale,
                                 bounds.size.height * scale);
        if (boundingRects != NULL)
            boundingRects[i] = rect;
        total = CGRectUnion(total, rect);
    }
    CGFontRelease(graphicsFont);
    return total;
}

const void **KTFontShapingSlot(CTFontRef font)
{
    KTFont *object = ktFont(font);
    return object != nil ? &object->_shaping : NULL;
}

void **KTFontShaperSlot(CTFontRef font)
{
    KTFont *object = ktFont(font);
    return object != nil ? &object->_shaper : NULL;
}

CGFloat KTFontGetPairKerning(CTFontRef font, CGGlyph first, CGGlyph second)
{
    KTFont *object = ktFont(font);
    return object != nil ? [object kerningBetweenGlyph: first andGlyph: second] : 0;
}

double CTFontGetAdvancesForGlyphs(CTFontRef font, CTFontOrientation orientation,
                                const CGGlyph *glyphs, CGSize *advances,
                                CFIndex count)
{
    KTFont *object = ktFont(font);
    if (object == nil || glyphs == NULL || count <= 0)
        return 0;

    // The advances array is optional; the total is returned either way.
    // Vertical text gets the font's vertical advance as the width, and a height of 0.
    double sum = 0;
    for (CFIndex i = 0; i < count; i++) {
        CGSize advance;
        if (orientation == kCTFontOrientationVertical)
            [object getVerticalAdvancements: &advance forGlyphs: &glyphs[i] count: 1];
        else
            [object _getHorizontalAdvances: &advance forGlyphs: &glyphs[i] count: 1];
        if (advances != NULL)
            advances[i] = advance;
        sum += advance.width;
    }

    return sum;
}

// Signature: rung 1, the open WebKit SPI header (CoreTextSPI.h) and how WebKit calls it (FontCoreText.cpp, where it
// replaces CTFontGetAdvancesForGlyphs for one glyph). Semantics: GUESS (rung 6), inferred from the name and that use:
// every entry of advances gets the advance of its own glyph, not a running sum. Approximation: the rendering style
// (antialiasing, subpixel positioning and quantization flags) is ignored, so advances are those of
// CTFontGetAdvancesForGlyphs. NEEDS-REAL-MAC: whether a style changes the advances.
void CTFontGetUnsummedAdvancesForGlyphsAndStyle(CTFontRef font, CTFontOrientation orientation,
                                                CGFontRenderingStyle style, const CGGlyph *glyphs,
                                                CGSize *advances, CFIndex count)
{
    CTFontGetAdvancesForGlyphs(font, orientation, glyphs, advances, count);
}

static uint32_t readUInt32(const UInt8 *bytes)
{
    return ((uint32_t) bytes[0] << 24) | ((uint32_t) bytes[1] << 16) |
           ((uint32_t) bytes[2] << 8) | (uint32_t) bytes[3];
}

static int16_t readInt16(const UInt8 *bytes)
{
    uint16_t value = readUInt16(bytes);
    return value < 0x8000 ? (int16_t) value : (int16_t) ((int32_t) value - 0x10000);
}

// Parses an AAT 'opbd' table (version 1.0, format 0 distance deltas or format 1
// outline control point indices) with strict bounds checking on every offset.
static bool opbdLookupRecord(const UInt8 *bytes, size_t length, CGGlyph glyph,
                             uint16_t *outFormat, int16_t outValues[4])
{
    const size_t lookupBase = 6;
    if (bytes == NULL || length < lookupBase + 2)
        return false;
    if (readUInt32(bytes) != 0x00010000)
        return false;

    uint16_t opbdFormat = readUInt16(bytes + 4);
    if (opbdFormat != 0 && opbdFormat != 1)
        return false;

    uint16_t lookupFormat = readUInt16(bytes + lookupBase);
    uint16_t recordOffset = 0;
    size_t minRecordOffset = 0;
    bool found = false;

    switch (lookupFormat) {
    case 0: {
        if (length < lookupBase + 4)
            return false;
        minRecordOffset = lookupBase + 4;
        size_t count = (length - (lookupBase + 2)) / 2;
        if ((size_t) glyph >= count)
            return false;
        recordOffset = readUInt16(bytes + lookupBase + 2 + (size_t) glyph * 2);
        found = true;
        break;
    }
    case 2:
    case 4: {
        if (length < lookupBase + 12)
            return false;
        minRecordOffset = lookupBase + 12;
        uint16_t unitSize = readUInt16(bytes + lookupBase + 2);
        uint16_t nUnits = readUInt16(bytes + lookupBase + 4);
        if (unitSize < 6)
            return false;
        size_t headerSize = lookupBase + 12;
        size_t maxUnits = (length - headerSize) / unitSize;
        size_t limit = nUnits < maxUnits ? nUnits : maxUnits;
        for (size_t i = 0; i < limit; i++) {
            size_t off = headerSize + i * unitSize;
            uint16_t lastGlyph = readUInt16(bytes + off);
            uint16_t firstGlyph = readUInt16(bytes + off + 2);
            if (lastGlyph == 0xFFFF)
                break;
            if (firstGlyph <= glyph && glyph <= lastGlyph) {
                if (lookupFormat == 2) {
                    recordOffset = readUInt16(bytes + off + 4);
                    found = true;
                } else {
                    uint16_t valuesOffset = readUInt16(bytes + off + 4);
                    size_t delta = (size_t) (glyph - firstGlyph);
                    size_t tableLen = length - lookupBase;
                    if (valuesOffset >= 12 && valuesOffset <= tableLen &&
                        tableLen - valuesOffset >= 2 &&
                        delta < (tableLen - valuesOffset) / 2) {
                        recordOffset = readUInt16(bytes + lookupBase + valuesOffset + delta * 2);
                        found = true;
                    }
                }
                break;
            }
        }
        break;
    }
    case 6: {
        if (length < lookupBase + 12)
            return false;
        minRecordOffset = lookupBase + 12;
        uint16_t unitSize = readUInt16(bytes + lookupBase + 2);
        uint16_t nUnits = readUInt16(bytes + lookupBase + 4);
        if (unitSize < 4)
            return false;
        size_t headerSize = lookupBase + 12;
        size_t maxUnits = (length - headerSize) / unitSize;
        size_t limit = nUnits < maxUnits ? nUnits : maxUnits;
        for (size_t i = 0; i < limit; i++) {
            size_t off = headerSize + i * unitSize;
            uint16_t entryGlyph = readUInt16(bytes + off);
            if (entryGlyph == 0xFFFF)
                break;
            if (entryGlyph == glyph) {
                recordOffset = readUInt16(bytes + off + 2);
                found = true;
                break;
            }
        }
        break;
    }
    case 8: {
        if (length < lookupBase + 6)
            return false;
        minRecordOffset = lookupBase + 6;
        uint16_t firstGlyph = readUInt16(bytes + lookupBase + 2);
        uint16_t glyphCount = readUInt16(bytes + lookupBase + 4);
        if (glyph < firstGlyph)
            return false;
        size_t delta = (size_t) (glyph - firstGlyph);
        if (delta >= glyphCount || delta >= (length - (lookupBase + 6)) / 2)
            return false;
        recordOffset = readUInt16(bytes + lookupBase + 6 + delta * 2);
        found = true;
        break;
    }
    default:
        return false;
    }

    if (!found || recordOffset < minRecordOffset || recordOffset > length - 8)
        return false;

    for (size_t k = 0; k < 4; k++)
        outValues[k] = readInt16(bytes + recordOffset + k * 2);
    *outFormat = opbdFormat;
    return true;
}

CGRect CTFontGetOpticalBoundsForGlyphs(CTFontRef font, const CGGlyph *glyphs,
                                       CGRect *boundingRects, CFIndex count,
                                       CFOptionFlags options)
{
    (void) options;
    if (font == NULL || glyphs == NULL || count <= 0)
        return CGRectNull;

    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return CGRectNull;

    int units = CGFontGetUnitsPerEm(graphicsFont);
    CGFloat scale = units > 0 ? CTFontGetSize(font) / units : 0;
    if (!isfinite(scale)) {
        if (boundingRects != NULL) {
            for (CFIndex i = 0; i < count; i++)
                boundingRects[i] = CGRectZero;
        }
        CGFontRelease(graphicsFont);
        return CGRectNull;
    }
    CFDataRef opbdData = CTFontCopyTable(font, kCTFontTableOpbd, kCTFontTableOptionNoOptions);
    const UInt8 *opbdBytes = opbdData != NULL ? CFDataGetBytePtr(opbdData) : NULL;
    CFIndex opbdLen = opbdData != NULL ? CFDataGetLength(opbdData) : 0;
    O2Font_freetype *freeType =
            [(id) graphicsFont isKindOfClass: [O2Font_freetype class]]
                    ? (O2Font_freetype *) graphicsFont
                    : nil;

    CGRect total = CGRectNull;
    for (CFIndex i = 0; i < count; i++) {
        O2Rect bounds = [(O2Font *) graphicsFont boundingRectForGlyph: glyphs[i]];
        CGFloat minX = bounds.origin.x;
        CGFloat minY = bounds.origin.y;
        CGFloat maxX = bounds.origin.x + bounds.size.width;
        CGFloat maxY = bounds.origin.y + bounds.size.height;

        uint16_t opbdFormat = 0;
        int16_t values[4] = { 0, 0, 0, 0 };
        if (opbdBytes != NULL && opbdLen > 0 &&
            opbdLookupRecord(opbdBytes, (size_t) opbdLen, glyphs[i], &opbdFormat, values)) {
            if (opbdFormat == 0) {
                // AAT opbd format 0 stores (left, top, right, bottom) FUnit shift deltas.
                minX -= values[0];
                maxY -= values[1];
                maxX -= values[2];
                minY -= values[3];
            } else if (freeType != nil) {
                @synchronized(freeType) {
                    FT_Face face = [freeType face];
                    if (face != NULL &&
                        FT_Load_Glyph(face, (FT_UInt) glyphs[i],
                                      FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING |
                                              FT_LOAD_IGNORE_TRANSFORM) == 0 &&
                        face->glyph != NULL &&
                        face->glyph->format == FT_GLYPH_FORMAT_OUTLINE) {
                        FT_Outline *outline = &face->glyph->outline;
                        if (outline->points != NULL && outline->n_points > 0) {
                            if (values[0] >= 0 && (unsigned int) values[0] < (unsigned int) outline->n_points)
                                minX = outline->points[values[0]].x;
                            if (values[1] >= 0 && (unsigned int) values[1] < (unsigned int) outline->n_points)
                                maxY = outline->points[values[1]].y;
                            if (values[2] >= 0 && (unsigned int) values[2] < (unsigned int) outline->n_points)
                                maxX = outline->points[values[2]].x;
                            if (values[3] >= 0 && (unsigned int) values[3] < (unsigned int) outline->n_points)
                                minY = outline->points[values[3]].y;
                        }
                    }
                }
            }
            if (maxX < minX)
                maxX = minX;
            if (maxY < minY)
                maxY = minY;
        }

        CGRect rect = CGRectMake(minX * scale, minY * scale,
                                 (maxX - minX) * scale, (maxY - minY) * scale);
        if (boundingRects != NULL)
            boundingRects[i] = rect;
        if (!CGRectIsNull(rect) && isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
            isfinite(rect.size.width) && isfinite(rect.size.height))
            total = CGRectUnion(total, rect);
    }

    if (opbdData != NULL)
        CFRelease(opbdData);
    CGFontRelease(graphicsFont);
    return total;
}

void CTFontGetVerticalTranslationsForGlyphs(CTFontRef font, const CGGlyph *glyphs,
                                            CGSize *translations, CFIndex count)
{
    if (font == NULL || glyphs == NULL || translations == NULL || count <= 0)
        return;

    O2Font_freetype *freeType = copyFreeTypeFont(font);
    if (freeType == nil) {
        for (CFIndex i = 0; i < count; i++)
            translations[i] = CGSizeZero;
        return;
    }

    int units = CGFontGetUnitsPerEm((CGFontRef) freeType);
    CGFloat scale = units > 0 ? CTFontGetSize(font) / units : 0;
    if (scale == 0 || !isfinite(scale)) {
        for (CFIndex i = 0; i < count; i++)
            translations[i] = CGSizeZero;
        [freeType release];
        return;
    }

    @synchronized(freeType) {
        FT_Face face = [freeType face];
        if (face == NULL || face->glyph == NULL) {
            for (CFIndex i = 0; i < count; i++)
                translations[i] = CGSizeZero;
        } else {
            BOOL hasVertical = FT_HAS_VERTICAL(face) != 0;
            for (CFIndex i = 0; i < count; i++) {
                if (FT_Load_Glyph(face, (FT_UInt) glyphs[i],
                                  FT_LOAD_NO_SCALE | FT_LOAD_NO_HINTING |
                                          FT_LOAD_IGNORE_TRANSFORM) != 0) {
                    translations[i] = CGSizeZero;
                    continue;
                }
                FT_Glyph_Metrics metrics = face->glyph->metrics;
                CGFloat dx = 0;
                CGFloat dy = 0;
                if (hasVertical) {
                    // FreeType vertBearingY increases downward from the vertical origin,
                    // while horiBearingY increases upward from the horizontal baseline.
                    dx = (CGFloat) (metrics.vertBearingX - metrics.horiBearingX) * scale;
                    dy = -(CGFloat) (metrics.horiBearingY + metrics.vertBearingY) * scale;
                } else {
                    dx = -((CGFloat) metrics.horiAdvance * 0.5) * scale;
                    dy = -((CGFloat) face->ascender) * scale;
                }
                translations[i] = CGSizeMake(dx, dy);
            }
        }
    }
    [freeType release];
}

CFArrayRef CTFontCopyVariationAxes(CTFontRef font)
{
    O2Font_freetype *freeType = copyFreeTypeFont(font);
    NSArray *axes = [freeType copyVariationAxes];
    [freeType release];
    if (axes == nil)
        return NULL;

    NSMutableArray *result = [[NSMutableArray alloc] init];
    for (NSDictionary *axis in axes) {
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        [info setObject: [axis objectForKey: @"tag"]
                 forKey: (NSString *) kCTFontVariationAxisIdentifierKey];
        [info setObject: [axis objectForKey: @"minimum"]
                 forKey: (NSString *) kCTFontVariationAxisMinimumValueKey];
        [info setObject: [axis objectForKey: @"maximum"]
                 forKey: (NSString *) kCTFontVariationAxisMaximumValueKey];
        [info setObject: [axis objectForKey: @"default"]
                 forKey: (NSString *) kCTFontVariationAxisDefaultValueKey];
        NSString *name = [axis objectForKey: @"name"];
        if (name != nil)
            [info setObject: name forKey: (NSString *) kCTFontVariationAxisNameKey];
        // Only the hidden axes carry the key.
        if ([[axis objectForKey: @"hidden"] boolValue])
            [info setObject: (id) kCFBooleanTrue
                     forKey: (NSString *) kCTFontVariationAxisHiddenKey];
        [result addObject: info];
    }
    [axes release];
    return (CFArrayRef) result;
}

// On macOS 26.7.3 the axes equal those of CTFontCopyVariationAxes(), except that the names are not localized (preferred
// language German: "Weight" here, "Gewichte" there). CTFontCopyVariationAxes() does not localize them in Darling.
// Test: tests/coretext-font-variation-axes-internal.m
CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef font)
{
    return CTFontCopyVariationAxes(font);
}

CFDictionaryRef CTFontCopyVariation(CTFontRef font)
{
    O2Font_freetype *freeType = copyFreeTypeFont(font);
    NSDictionary *settings = [freeType copyVariationSettings];
    [freeType release];
    return (CFDictionaryRef) settings;
}

// The documented result is the non-default feature settings applied to the font, or NULL when the default
// settings apply.
CFArrayRef CTFontCopyFeatureSettings(CTFontRef font)
{
    if (ktFont(font) == nil)
        return NULL;
    return (CFArrayRef) [fontFeatureSettings(font) retain];
}

// GUESS: private SPI, signature unverified. Answers from the font's feature settings.
CORETEXT_EXPORT bool CTFontHasFeatureSettingWithTypeAndSelector(CTFontRef font, int type, int selector)
{
    if (ktFont(font) == nil)
        return false;
    for (NSDictionary *setting in fontFeatureSettings(font))
        if ([setting objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey] != nil &&
            [[setting objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey] intValue] == type &&
            [[setting objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey] intValue] == selector)
            return true;
    return false;
}

bool CTFontGetGlyphsForCharacters(CTFontRef font, const UniChar *characters,
                                  CGGlyph *glyphs, CFIndex count)
{
    if (count < 0)
        return false;
    if (count == 0)
        return true;
    if (font == NULL || characters == NULL || glyphs == NULL)
        return false;

    [ktFont(font) getGlyphs: glyphs forCharacters: characters length: count];

    // The result says whether every character has a glyph. The low half of a
    // surrogate pair is reported with glyph 0 (UTF-16 indexing is kept), so it
    // is not a missing glyph.
    bool convertedAll = true;
    for (CFIndex i = 0; i < count; i++) {
        bool paired = characters[i] >= 0xD800 && characters[i] <= 0xDBFF &&
                i + 1 < count && characters[i + 1] >= 0xDC00 &&
                characters[i + 1] <= 0xDFFF;
        if (glyphs[i] == 0)
            convertedAll = false;
        if (paired)
            i++;
    }
    return convertedAll;
}

void CTFontDrawGlyphs(CTFontRef font, const CGGlyph *glyphs, const CGPoint *positions,
                      size_t count, CGContextRef context)
{
    if (context == NULL || glyphs == NULL || positions == NULL || count == 0)
        return;
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return;
    CGContextSaveGState(context);
    CGContextSetFont(context, graphicsFont);
    CGContextSetFontSize(context, CTFontGetSize(font));
    CGContextShowGlyphsAtPositions(context, glyphs, positions, count);
    CGContextRestoreGState(context);
    // QUIRK: the font and size used for drawing stay set in the context
    // afterwards; the text matrix and text position are left as they were.
    // Not documented. Evidence: black-box observation on macOS 26.7.3
    // (tier 2, MC12: a plain CGContextShowGlyphsAtPositions after
    // CTFontDrawGlyphs draws with the CTFont's font and size).
    // Test: coretext-draw-glyphs-state.m (test_quirk_font_and_size_stay_set)
    CGContextSetFont(context, graphicsFont);
    CGContextSetFontSize(context, CTFontGetSize(font));
    CGFontRelease(graphicsFont);
}

void CTFontDrawGlyphsWithAdvances(CTFontRef font, const CGGlyph *glyphs,
                                  const CGSize *advances, size_t count,
                                  CGContextRef context)
{
    if (font == NULL || glyphs == NULL || advances == NULL || count == 0 || context == NULL)
        return;
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return;
    CGContextSetFont(context, graphicsFont);
    CGContextSetFontSize(context, CTFontGetSize(font));
    CGContextShowGlyphsWithAdvances(context, glyphs, advances, count);
    CGFontRelease(graphicsFont);
}

bool CTFontShouldAntiAlias(CTFontRef font)
{
    // macOS answers per font (observed on macOS 26.7.3: true for Menlo up to
    // 200 pt, false for Helvetica); Onyx2D antialiases every outline, so this
    // reports true for any font.
    return true;
}

CFIndex CTFontGetLigatureCaretPositions(CTFontRef font, CGGlyph glyph, CGFloat *positions,
                                        CFIndex maxPositions)
{
    printf("STUB %s\n", __PRETTY_FUNCTION__);
    return -1;
}

CGFontRef CTFontCopyGraphicsFont(CTFontRef font, CTFontDescriptorRef _Nullable *attributes)
{
    if (attributes != NULL)
        *attributes = NULL;
    KTFont *object = ktFont(font);
    if (object == nil)
        return NULL;
    return [object copyGraphicsFont];
}

CTFontRef
CTFontCreateWithGraphicsFont(CGFontRef cgFont, CGFloat size,
                             CGAffineTransform *xform,
                             CTFontDescriptorRef attributes)
{
    if (cgFont == NULL)
        return NULL;
    CTFontRef result = fontWithMatrix(createFont(cgFont, size), xform);
    return fontWithCascade(result, cascadeOfAttributes(attributes));
}

ATSFontRef CTFontGetPlatformFont(CTFontRef font, CTFontDescriptorRef  _Nullable *attributes)
{
    printf("STUB %s\n", __PRETTY_FUNCTION__);
    return 0;
}

CTFontRef CTFontCreateWithPlatformFont(ATSFontRef platformFont, CGFloat size,
                                       const CGAffineTransform *matrix,
                                       CTFontDescriptorRef attributes)
{
    printf("STUB %s\n", __PRETTY_FUNCTION__);
    return nil;
}

CTFontRef CTFontCreateWithQuickdrawInstance(ConstStr255Param name, int16_t identifier,
                                            uint8_t style, CGFloat size)
{
    printf("STUB %s\n", __PRETTY_FUNCTION__);
    return nil;
}

CFArrayRef CTFontCopyAvailableTables(CTFontRef font, CTFontTableOptions options)
{
    // Only native tables exist, so excluding synthetic ones changes nothing.
    if (options & ~kCTFontTableOptionExcludeSynthetic)
        return NULL;
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return NULL;
    CFArrayRef tags = CGFontCopyTableTags(graphicsFont);
    CGFontRelease(graphicsFont);
    return tags;
}

CFDataRef CTFontCopyTable(CTFontRef font, CTFontTableTag table, CTFontTableOptions options)
{
    if (options & ~kCTFontTableOptionExcludeSynthetic)
        return NULL;
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    if (graphicsFont == NULL)
        return NULL;
    CFDataRef data = CGFontCopyTableForTag(graphicsFont, table);
    CGFontRelease(graphicsFont);
    return data;
}

bool CTFontHasTable(CTFontRef font, CTFontTableTag table)
{
    CFDataRef data = CTFontCopyTable(font, table, kCTFontTableOptionNoOptions);
    if (data == NULL)
        return false;
    CFRelease(data);
    return true;
}

CFTypeID CTFontGetTypeID(void)
{
    return (CFTypeID) [KTFont self];
}

bool CTFontIsSystemUIFont(CTFontRef font)
{
    KTFont *object = ktFont(font);
    return object != nil && objc_getAssociatedObject(object, &systemUIFontKey) != nil;
}

CTFontUIFontType CTFontGetUIFontType(CTFontRef font)
{
    KTFont *object = ktFont(font);
    NSNumber *type = object != nil ? objc_getAssociatedObject(object, &uiFontTypeKey) : nil;
    return type != nil ? (CTFontUIFontType) [type unsignedIntValue] : kCTFontUIFontNone;
}

bool CTFontIsAppleColorEmoji(CTFontRef font)
{
    CFStringRef name = CTFontCopyPostScriptName(font);
    if (name == NULL)
        return false;
    bool result = CFEqual(name, CFSTR("AppleColorEmoji")) || CFEqual(name, CFSTR(".AppleColorEmojiUI"));
    CFRelease(name);
    return result;
}

CTFontSymbolicTraits CTFontGetPhysicalSymbolicTraits(CTFontRef font)
{
    // A Darling font is always one face (there are no cascade-only "logical"
    // fonts), so its traits are those of the face.
    return CTFontGetSymbolicTraits(font);
}

CTFontRef CTFontCreateForCharactersWithLanguageAndOption(CTFontRef currentFont,
                                                         const UTF16Char *characters,
                                                         CFIndex length, CFStringRef language,
                                                         CTFontFallbackOption option,
                                                         CFIndex *coveredLength)
{
    if (coveredLength != NULL)
        *coveredLength = 0;
    if (ktFont(currentFont) == nil || characters == NULL || length <= 0)
        return NULL;
    CFStringRef string = CFStringCreateWithCharactersNoCopy(kCFAllocatorDefault, characters, length,
                                                            kCFAllocatorNull);
    if (string == NULL)
        return NULL;

    // The font is the one CTFontCreateForStringWithLanguage() finds for the
    // first composed character sequence; it covers as many of the following
    // sequences as it has glyphs for. Darling cannot tell user-installed fonts
    // from system fonts, so the fallback option does not narrow the search.
    CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(string, 0);
    CTFontRef result = CTFontCreateForStringWithLanguage(currentFont, string, cluster, language);
    if (result == NULL) {
        CFRelease(string);
        return (CTFontRef) CFRetain(currentFont);
    }
    CFIndex covered = 0;
    while (covered < length) {
        cluster = CFStringGetRangeOfComposedCharactersAtIndex(string, covered);
        if (!fontCoversText(result, characters + cluster.location, cluster.length))
            break;
        covered = cluster.location + cluster.length;
    }
    CFRelease(string);
    if (coveredLength != NULL)
        *coveredLength = covered;
    return result;
}

bool CTFontGetGlyphsForCharacterRange(CTFontRef font, CGGlyph glyphs[], CFRange range)
{
    KTFont *object = ktFont(font);
    if (object == nil || glyphs == NULL || range.location < 0 || range.length < 0 ||
        range.location > 0x10000 || range.length > 0x10000 - range.location)
        return false;
    bool all = true;
    for (CFIndex i = 0; i < range.length; i++) {
        UniChar character = (UniChar) (range.location + i);
        // A surrogate code unit on its own is no character.
        if (character >= 0xD800 && character <= 0xDFFF)
            glyphs[i] = 0;
        else
            [object getGlyphs: &glyphs[i] forCharacters: &character length: 1];
        if (glyphs[i] == 0)
            all = false;
    }
    return all;
}

bool CTFontGetVerticalGlyphsForCharacters(CTFontRef font, const UniChar characters[],
                                          CGGlyph glyphs[], CFIndex count)
{
    // Darling applies no vertical substitutions (the OpenType 'vert' and
    // 'vrt2' features), so vertical text uses the nominal glyphs.
    return CTFontGetGlyphsForCharacters(font, characters, glyphs, count);
}

typedef struct {
    const UInt8 *bytes;
    CFIndex length;
    int reads; // how many are left, as the overlapping parts of a broken table can take hours
} LayoutTable;

// 0 beyond the end and when no reads are left.
static unsigned int layoutUInt16(LayoutTable *table, CFIndex offset)
{
    if (offset < 0 || offset > table->length - 2 || table->reads <= 0)
        return 0;
    table->reads--;
    return readUInt16(table->bytes + offset);
}

static int layoutCoverageIndex(LayoutTable *table, CFIndex coverage, CGGlyph glyph)
{
    unsigned int format = layoutUInt16(table, coverage), count = layoutUInt16(table, coverage + 2);
    for (unsigned int i = 0; i < count; i++) {
        CFIndex range = coverage + 4 + 6 * (CFIndex) i;
        if (format == 1 && layoutUInt16(table, coverage + 4 + 2 * (CFIndex) i) == glyph)
            return (int) i;
        if (format == 2 && layoutUInt16(table, range) <= glyph && glyph <= layoutUInt16(table, range + 2))
            return (int) (layoutUInt16(table, range + 4) + glyph - layoutUInt16(table, range));
    }
    return -1;
}

// Replaces the first sequence that starts at glyphs[0] and has a ligature in a subtable of an OpenType 'GSUB' lookup;
// returns the new count.
static CFIndex substituteLigature(LayoutTable *table, CFIndex lookup, CGGlyph *glyphs, CFIndex count)
{
    enum { LIGATURE = 4, EXTENSION = 7 };
    unsigned int subtableCount = layoutUInt16(table, lookup + 4);

    for (unsigned int i = 0; i < subtableCount; i++) {
        unsigned int type = layoutUInt16(table, lookup);
        CFIndex subtable = lookup + layoutUInt16(table, lookup + 6 + 2 * (CFIndex) i);
        if (type == EXTENSION) {
            uint32_t offset = (uint32_t) layoutUInt16(table, subtable + 4) << 16 | layoutUInt16(table, subtable + 6);
            type = layoutUInt16(table, subtable + 2);
            if (offset >= (uint32_t) table->length)
                continue;
            subtable += offset;
        }
        if (type != LIGATURE || layoutUInt16(table, subtable) != 1)
            continue;
        int covered = layoutCoverageIndex(table, subtable + layoutUInt16(table, subtable + 2), glyphs[0]);
        if (covered < 0 || covered >= (int) layoutUInt16(table, subtable + 4))
            continue;
        CFIndex set = subtable + layoutUInt16(table, subtable + 6 + 2 * (CFIndex) covered);
        unsigned int ligatureCount = layoutUInt16(table, set);
        for (unsigned int j = 0; j < ligatureCount; j++) {
            CFIndex ligature = set + layoutUInt16(table, set + 2 + 2 * (CFIndex) j);
            CFIndex parts = layoutUInt16(table, ligature + 2), matching = 1;
            if (parts < 1 || parts > count)
                continue;
            while (matching < parts && layoutUInt16(table, ligature + 2 + 2 * matching) == glyphs[matching])
                matching++;
            if (matching < parts)
                continue;
            glyphs[0] = (CGGlyph) layoutUInt16(table, ligature);
            memmove(glyphs + 1, glyphs + parts, (size_t) (count - parts) * sizeof(*glyphs));
            return count - parts + 1;
        }
    }
    return count;
}

// Applies the ligatures of the 'ccmp' feature, with which emoji fonts of the OpenType kind compose sequences.
static CFIndex composeGlyphs(CTFontRef font, CGGlyph *glyphs, CFIndex count)
{
    CFDataRef data = CTFontCopyTable(font, kCTFontTableGSUB, kCTFontTableOptionNoOptions);
    if (data == NULL)
        return count;
    LayoutTable table = { CFDataGetBytePtr(data), CFDataGetLength(data), 1000000 };
    CFIndex features = layoutUInt16(&table, 6), lookups = layoutUInt16(&table, 8);
    unsigned int featureCount = layoutUInt16(&table, features);

    for (unsigned int i = 0; i < featureCount; i++) {
        CFIndex record = features + 2 + 6 * (CFIndex) i;
        if (layoutUInt16(&table, record) != ('c' << 8 | 'c') || layoutUInt16(&table, record + 2) != ('m' << 8 | 'p'))
            continue;
        CFIndex feature = features + layoutUInt16(&table, record + 4);
        unsigned int lookupCount = layoutUInt16(&table, lookups), usedCount = layoutUInt16(&table, feature + 2);
        // Lookups apply in the order of the table, not of the feature.
        for (unsigned int index = 0; index < lookupCount && table.reads > 0; index++) {
            unsigned int used = 0;
            while (used < usedCount && layoutUInt16(&table, feature + 4 + 2 * (CFIndex) used) != index)
                used++;
            if (used == usedCount)
                continue;
            CFIndex lookup = lookups + layoutUInt16(&table, lookups + 2 + 2 * (CFIndex) index);
            for (CFIndex position = 0; position < count; position++)
                count = position + substituteLigature(&table, lookup, glyphs + position, count - position);
        }
        break; // the feature is listed again for each script
    }
    CFRelease(data);
    return count;
}

CFIndex KTFontGetPictureGlyphs(CTFontRef font, const UniChar *characters, CFIndex count, CGGlyph *glyphs)
{
    O2Font_freetype *freeType = copyFreeTypeFont(font);
    BOOL pictures = [freeType hasColorBitmaps];
    [freeType release];
    if (!pictures)
        return 0;

    CTFontGetGlyphsForCharacters(font, characters, glyphs, count);
    CFIndex kept = 0;
    for (CFIndex i = 0; i < count; i++) {
        bool lowSurrogate = i > 0 && characters[i] >= 0xDC00 && characters[i] <= 0xDFFF;
        bool selector = characters[i] == 0xFE0E || characters[i] == 0xFE0F;
        if (!lowSurrogate && !(selector && glyphs[i] == 0))
            glyphs[kept++] = glyphs[i];
    }
    if (kept > 1)
        kept = composeGlyphs(font, glyphs, kept);

    // A joiner that joined nothing is not seen.
    UniChar joiner = 0x200D;
    CGGlyph joinerGlyph = 0;
    CTFontGetGlyphsForCharacters(font, &joiner, &joinerGlyph, 1);
    CFIndex shown = 0;
    for (CFIndex i = 0; i < kept; i++)
        if (joinerGlyph == 0 || glyphs[i] != joinerGlyph)
            glyphs[shown++] = glyphs[i];
    return shown;
}

CFBitVectorRef CTFontCopyColorGlyphCoverage(CTFontRef font)
{
    // The glyphs that Darling draws in colour: those with a colour bitmap, not layered outlines (COLR) or SVG.
    // As on macOS a font without the colour trait gives NULL.
    O2Font_freetype *freeType = copyFreeTypeFont(font);
    CFIndex count = [freeType hasColorBitmaps] ? CTFontGetGlyphCount(font) : 0;
    CFMutableBitVectorRef coverage = count > 0 ? CFBitVectorCreateMutable(kCFAllocatorDefault, count) : NULL;
    if (coverage != NULL) {
        CFBitVectorSetCount(coverage, count);
        for (CFIndex glyph = 0; glyph < count; glyph++)
            CFBitVectorSetBitAtIndex(coverage, glyph, [freeType hasColorBitmapForGlyph: (O2Glyph) glyph]);
    }
    [freeType release];
    return coverage;
}

CFBitVectorRef CTFontCopyGlyphCoverageForFeature(CTFontRef font, CFDictionaryRef feature)
{
    if (ktFont(font) == nil || feature == NULL)
        return NULL;
    return KTFontCopyFeatureCoverage(font, feature);
}

CGFloat CTFontGetSbixImageSizeForGlyphAndContentsScale(CTFontRef font, const CGGlyph glyph,
                                                       CGFloat contentsScale)
{
    // GUESS: Darling draws sbix images, but what macOS returns here has not been measured.
    return 0;
}

CGImageRef CTFontCopyImageForGlyph(CTFontRef font, CGGlyph glyph, CFDictionaryRef options)
{
    // Test: tests/coretext-copy-image-for-glyph.c
    // macOS returned NULL for an outline glyph (probe X58), and for a colour bitmap it has not been measured.
    return NULL;
}

CGFloat CTFontGetAccessibilityBoldWeightOfWeight(CGFloat weight)
{
    // The weight each named weight becomes, read from this function on macOS
    // 26.7.3 (black-box observation): one step up to Regular, two steps up
    // from Regular to Bold, and Heavy and Black become Black.
    // Test: tests/coretext-spi-fonts.c
    // A weight between two named ones maps as the named weight below it
    // (inferred; only the named weights were observed), and weights outside
    // the named range are kept.
    static const struct { const CGFloat *from, *to; } map[] = {
        { &kCTFontWeightUltraLight, &kCTFontWeightThin },
        { &kCTFontWeightThin, &kCTFontWeightLight },
        { &kCTFontWeightLight, &kCTFontWeightRegular },
        { &kCTFontWeightRegular, &kCTFontWeightSemibold },
        { &kCTFontWeightMedium, &kCTFontWeightBold },
        { &kCTFontWeightSemibold, &kCTFontWeightHeavy },
        { &kCTFontWeightBold, &kCTFontWeightBlack },
        { &kCTFontWeightHeavy, &kCTFontWeightBlack },
        { &kCTFontWeightBlack, &kCTFontWeightBlack },
    };
    const size_t count = sizeof(map) / sizeof(map[0]);
    if (weight != weight || weight < *map[0].from || weight > *map[count - 1].from)
        return weight;
    for (size_t i = count; i-- > 0;) {
        if (weight >= *map[i].from)
            return *map[i].to;
    }
    return weight;
}

#ifdef __BLOCKS__ // takes a Block: not in the ppc slice, as no PPC Mac had Blocks
CGSize CTFontShapeGlyphs(CTFontRef font, CGGlyph glyphs[], CGSize advances[],
                         CGPoint origins[], CFIndex indexes[], const UniChar chars[],
                         CFIndex count, CTFontShapeOptions options, CFStringRef language,
                         void (^handler)(CFRange, CGGlyph **, CGSize **, CGPoint **, CFIndex **))
{
    if (ktFont(font) == nil || count <= 0 || glyphs == NULL || advances == NULL ||
        origins == NULL || indexes == NULL)
        return CGSizeZero;

    // Darling's shaping is the one its line layout does: glyphs stay one per
    // input glyph (no substitution, so the number of glyphs never changes and
    // the handler is not called), each takes its advance from the font, and
    // kerning adds the font's pair kerning. No glyph is offset from its pen
    // position, so the origins and the initial advance are zero.
    CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, glyphs, advances, count);
    for (CFIndex i = 0; i < count; i++)
        origins[i] = CGPointZero;

    bool rightToLeft = (options & kCTFontShapeRightToLeft) != 0;
    if (rightToLeft) {
        // Inferred from how callers use the result: right-to-left text comes
        // back in visual order, the reverse of the logical order it came in.
        for (CFIndex i = 0, j = count - 1; i < j; i++, j--) {
            CGGlyph glyph = glyphs[i]; glyphs[i] = glyphs[j]; glyphs[j] = glyph;
            CGSize advance = advances[i]; advances[i] = advances[j]; advances[j] = advance;
            CFIndex index = indexes[i]; indexes[i] = indexes[j]; indexes[j] = index;
        }
    }
    if (options & kCTFontShapeWithKerning) {
        for (CFIndex i = 0; i + 1 < count; i++)
            advances[i].width += KTFontGetPairKerning(font, glyphs[i], glyphs[i + 1]);
    }
    return CGSizeZero;
}
#endif

CGFloat CTFontGetWeight(CTFontRef font)
{
    if (ktFont(font) == nil)
        return 0.0;
    CGFloat weight = 0.0, width = 0.0, slant = 0.0;
    fontTraits(font, &weight, &width, &slant);
    return weight;
}

// Not computed: the set is empty, i.e. no character is treated as needing extra line height.
CFCharacterSetRef CTFontCopySystemUIFontExcessiveLineHeightCharacterSet(void)
{
    return CFCharacterSetCreateWithCharactersInRange(kCFAllocatorDefault, CFRangeMake(0, 0));
}

// Not computed: no string has a language that needs the taller text style.
CFStringRef CTFontCopyTallestTextStyleLanguageForString(CFStringRef string)
{
    (void) string;
    return NULL;
}

// Not computed: reports no outsets and returns false.
bool CTFontGetLanguageAwareOutsets(CTFontRef font, CGFloat *left, CGFloat *top, CGFloat *right, CGFloat *bottom)
{
    (void) font;
    if (left != NULL)
        *left = 0.0;
    if (top != NULL)
        *top = 0.0;
    if (right != NULL)
        *right = 0.0;
    if (bottom != NULL)
        *bottom = 0.0;
    return false;
}

bool CTFontGetClippingMetrics(CTFontRef font, CGFloat *ascent, CGFloat *descent)
{
    if (ktFont(font) == nil)
        return false;
    if (ascent != NULL)
        *ascent = CTFontGetAscent(font);
    if (descent != NULL)
        *descent = CTFontGetDescent(font);
    // QUIRK: returns true with the ascent and descent of the font. Not documented (SPI). Evidence: black-box
    // observation on macOS 26.7.3 for a system UI font (tier 2). Test: tests/coretext-swiftui-font-spis.m
    return true;
}
