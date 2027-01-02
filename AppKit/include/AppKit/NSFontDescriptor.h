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

#import <AppKit/AppKitExport.h>
#import <Foundation/NSGeometry.h>
#import <AppKit/AppKitIvarLayout.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSDictionary.h>

@class NSDictionary, NSAffineTransform, NSArray, NSSet, NSFontDescriptor;

typedef NSString *NSFontDescriptorAttributeName NS_STRING_ENUM;

APPKIT_EXPORT NSFontDescriptorAttributeName NSFontFamilyAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontNameAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontFaceAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontSizeAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontVisibleNameAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontMatrixAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontVariationAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontCharacterSetAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontCascadeListAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontTraitsAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontFixedAdvanceAttribute;
APPKIT_EXPORT NSFontDescriptorAttributeName NSFontFeatureSettingsAttribute;

// Keys of the dictionaries that describe a variation axis; their values are those of the kCTFontVariationAxis keys.
typedef NSString *NSFontVariationAxisKey NS_TYPED_ENUM;

APPKIT_EXPORT NSFontVariationAxisKey const NSFontVariationAxisIdentifierKey;
APPKIT_EXPORT NSFontVariationAxisKey const NSFontVariationAxisMinimumValueKey;
APPKIT_EXPORT NSFontVariationAxisKey const NSFontVariationAxisMaximumValueKey;
APPKIT_EXPORT NSFontVariationAxisKey const NSFontVariationAxisDefaultValueKey;
APPKIT_EXPORT NSFontVariationAxisKey const NSFontVariationAxisNameKey;

typedef NSString *NSFontDescriptorFeatureKey NS_STRING_ENUM;

APPKIT_EXPORT NSFontDescriptorFeatureKey NSFontFeatureTypeIdentifierKey;
APPKIT_EXPORT NSFontDescriptorFeatureKey NSFontFeatureSelectorIdentifierKey;

typedef NS_OPTIONS(uint32_t, NSFontDescriptorSymbolicTraits) {
    NSFontDescriptorTraitItalic = 1u << 0,
    NSFontDescriptorTraitBold = 1u << 1,
    NSFontDescriptorTraitExpanded = 1u << 5,
    NSFontDescriptorTraitCondensed = 1u << 6,
    NSFontDescriptorTraitMonoSpace = 1u << 10,
    NSFontDescriptorTraitVertical = 1u << 11,
    NSFontDescriptorTraitUIOptimized = 1u << 12,
    NSFontDescriptorTraitTightLeading = 1u << 15,
    NSFontDescriptorTraitLooseLeading = 1u << 16,

    NSFontDescriptorClassMask = 0xF0000000,

    NSFontDescriptorClassUnknown = 0u << 28,
    NSFontDescriptorClassOldStyleSerifs = 1u << 28,
    NSFontDescriptorClassTransitionalSerifs = 2u << 28,
    NSFontDescriptorClassModernSerifs = 3u << 28,
    NSFontDescriptorClassClarendonSerifs = 4u << 28,
    NSFontDescriptorClassSlabSerifs = 5u << 28,
    NSFontDescriptorClassFreeformSerifs = 7u << 28,
    NSFontDescriptorClassSansSerif = 8u << 28,
    NSFontDescriptorClassOrnamentals = 9u << 28,
    NSFontDescriptorClassScripts = 10u << 28,
    NSFontDescriptorClassSymbolic = 12u << 28,
};

// The older name of the same type.
typedef NSFontDescriptorSymbolicTraits NSFontSymbolicTraits;

enum {
    NSFontUnknownClass = 0 << 28,
    NSFontOldStyleSerifsClass = 1 << 28,
    NSFontTransitionalSerifsClass = 2 << 28,
    NSFontModernSerifsClass = 3 << 28,
    NSFontClarendonSerifsClass = 4 << 28,
    NSFontSlabSerifsClass = 5 << 28,
    NSFontFreeformSerifsClass = 7 << 28,
    NSFontSansSerifClass = 8 << 28,
    NSFontOrnamentalsClass = 9 << 28,
    NSFontScriptsClass = 10 << 28,
    NSFontSymbolicClass = 12 << 28,
    NSFontFamilyClassMask = 0xF0000000
};

enum {
    NSFontItalicTrait = (1 << 0),
    NSFontBoldTrait = (1 << 1),
    NSFontExpandedTrait = (1 << 5),
    NSFontCondensedTrait = (1 << 6),
    NSFontMonoSpaceTrait = (1 << 10),
    NSFontVerticalTrait = (1 << 11),
    NSFontUIOptimizedTrait = (1 << 12)
};

typedef NSString *NSFontDescriptorTraitKey NS_STRING_ENUM;

APPKIT_EXPORT NSFontDescriptorTraitKey NSFontSymbolicTrait;
APPKIT_EXPORT NSFontDescriptorTraitKey NSFontWeightTrait;
APPKIT_EXPORT NSFontDescriptorTraitKey NSFontWidthTrait;
APPKIT_EXPORT NSFontDescriptorTraitKey NSFontSlantTrait;

typedef CGFloat NSFontWeight NS_TYPED_EXTENSIBLE_ENUM;

APPKIT_EXPORT const NSFontWeight NSFontWeightThin;
APPKIT_EXPORT const NSFontWeight NSFontWeightLight;
APPKIT_EXPORT const NSFontWeight NSFontWeightUltraLight;
APPKIT_EXPORT const NSFontWeight NSFontWeightBlack;
APPKIT_EXPORT const NSFontWeight NSFontWeightHeavy;
APPKIT_EXPORT const NSFontWeight NSFontWeightSemibold;
APPKIT_EXPORT const NSFontWeight NSFontWeightBold;
APPKIT_EXPORT const NSFontWeight NSFontWeightMedium;
APPKIT_EXPORT const NSFontWeight NSFontWeightRegular;

typedef CGFloat NSFontWidth NS_TYPED_EXTENSIBLE_ENUM;

APPKIT_EXPORT const NSFontWidth NSFontWidthCompressed API_AVAILABLE(macos(13.0));
APPKIT_EXPORT const NSFontWidth NSFontWidthCondensed API_AVAILABLE(macos(13.0));
APPKIT_EXPORT const NSFontWidth NSFontWidthStandard API_AVAILABLE(macos(13.0));
APPKIT_EXPORT const NSFontWidth NSFontWidthExpanded API_AVAILABLE(macos(13.0));

typedef NSString *NSFontDescriptorSystemDesign NS_TYPED_ENUM
        NS_SWIFT_NAME(NSFontDescriptor.SystemDesign);

APPKIT_EXPORT NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignDefault;
APPKIT_EXPORT NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignSerif;
APPKIT_EXPORT NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignMonospaced;
APPKIT_EXPORT NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignRounded;

typedef NSString *NSFontTextStyle NS_TYPED_ENUM;
typedef NSString *NSFontTextStyleOptionKey NS_TYPED_ENUM;

@interface NSFontDescriptor : NSObject <NSCopying, NSSecureCoding> {
    NSDictionary *_attributes;
    NS_LEGACY_IVAR_PAD(_NSFontDescriptorReserved, 20)
}

- (nonnull instancetype) initWithFontAttributes: (nonnull NSDictionary<NSFontDescriptorAttributeName, id> *) attributes;

+ fontDescriptorWithFontAttributes: (NSDictionary *) attributes;
+ fontDescriptorWithName: (NSString *) name
                  matrix: (NSAffineTransform *) matrix;
+ fontDescriptorWithName: (NSString *) name size: (CGFloat) pointSize;
+ (nonnull NSFontDescriptor *) preferredFontDescriptorForTextStyle: (nonnull NSFontTextStyle) style
                                                           options: (nonnull NSDictionary<NSFontTextStyleOptionKey, id> *) options;

- (NSDictionary *) fontAttributes;

- (nullable id) objectForKey: (NSFontDescriptorAttributeName) attributeKey;

@property(nullable, readonly) NSString *postscriptName;
@property(nonatomic, readonly) BOOL requiresFontAssetRequest API_AVAILABLE(macos(10.13));
@property (readonly) CGFloat pointSize;
- (NSAffineTransform *) matrix;
- (NSFontSymbolicTraits) symbolicTraits;

- (nonnull NSFontDescriptor *) fontDescriptorByAddingAttributes:
        (nonnull NSDictionary<NSFontDescriptorAttributeName, id> *) attributes;
- (NSFontDescriptor *) fontDescriptorWithFace: (NSString *) face;
- (NSFontDescriptor *) fontDescriptorWithFamily: (NSString *) family;
- (NSFontDescriptor *) fontDescriptorWithMatrix: (NSAffineTransform *) matrix;
- (nonnull NSFontDescriptor *) fontDescriptorWithSize: (CGFloat) pointSize;
- (NSFontDescriptor *) fontDescriptorWithSymbolicTraits:
        (NSFontSymbolicTraits) traits;
- (nullable NSFontDescriptor *) fontDescriptorWithDesign:
        (NSFontDescriptorSystemDesign) design;

- (NSArray *) matchingFontDescriptorsWithMandatoryKeys: (NSSet *) keys;
- (NSFontDescriptor *) matchingFontDescriptorWithMandatoryKeys: (NSSet *) keys;

@end

APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleLargeTitle;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleTitle1;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleTitle2;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleTitle3;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleHeadline;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleSubheadline;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleBody;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleCallout;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleFootnote;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleCaption1;
APPKIT_EXPORT NSFontTextStyle const NSFontTextStyleCaption2;
