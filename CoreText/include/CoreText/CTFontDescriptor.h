#import <CoreFoundation/CoreFoundation.h>
#import <CoreGraphics/CGBase.h>
#import <CoreText/CoreTextExport.h>
#import <CoreText/CTFontTraits.h>

CORETEXT_EXPORT const CFStringRef kCTFontURLAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontNameAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontDisplayNameAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontFamilyNameAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontStyleNameAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontTraitsAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontVariationAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontVariationAxesAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontSizeAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontMatrixAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontCascadeListAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontCharacterSetAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontLanguagesAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontBaselineAdjustAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontMacintoshEncodingsAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontFeaturesAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontFeatureSettingsAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontFixedAdvanceAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontOrientationAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontEnabledAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontFormatAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontRegistrationScopeAttribute;
// CFNumber, a CTFontPriority
CORETEXT_EXPORT const CFStringRef kCTFontPriorityAttribute;
// Whether the font can be downloaded, and whether it has been
CORETEXT_EXPORT const CFStringRef kCTFontDownloadableAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontDownloadedAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorLanguageAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontAllowCellularDownloadAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingPercentage;
// CFNumber (the optical size in points) or the CFString "auto" or "none"
CORETEXT_EXPORT const CFStringRef kCTFontOpticalSizeAttribute;
// Keys of the font matching progress dictionary
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingError;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingTotalAssetSize;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingTotalDownloadedSize;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingSourceDescriptor;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingDescriptors;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingResult;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorMatchingCurrentAssetSize;

CF_IMPLICIT_BRIDGING_ENABLED

typedef const struct CF_BRIDGED_TYPE(id) __CTFontDescriptor *CTFontDescriptorRef;

// Where a font comes from: of fonts with the same name, the one with the higher priority is preferred.
typedef uint32_t CTFontPriority;
enum {
  kCTFontPrioritySystem = 10000,
  kCTFontPriorityNetwork = 20000,
  kCTFontPriorityComputer = 30000,
  kCTFontPriorityUser = 40000,
  kCTFontPriorityDynamic = 50000,
  kCTFontPriorityProcess = 60000,
};

typedef enum CTFontOrientation : uint32_t {
  kCTFontOrientationDefault = 0,
  kCTFontDefaultOrientation = 0, // Deprecated
  kCTFontOrientationHorizontal = 1,
  kCTFontHorizontalOrientation = 1, // Deprecated
  kCTFontOrientationVertical = 2,
  kCTFontVerticalOrientation = 2, // Deprecated
} CTFontOrientation;

CORETEXT_EXPORT CFTypeID CTFontDescriptorGetTypeID(void);

CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateWithAttributes(CFDictionaryRef attributes);
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateWithNameAndSize(CFStringRef name, CGFloat size);
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateCopyWithAttributes(CTFontDescriptorRef original, CFDictionaryRef attributes);

CORETEXT_EXPORT CFDictionaryRef CTFontDescriptorCopyAttributes(CTFontDescriptorRef descriptor);
CORETEXT_EXPORT CFTypeRef CTFontDescriptorCopyAttribute(CTFontDescriptorRef descriptor, CFStringRef attribute);
CORETEXT_EXPORT CFTypeRef CTFontDescriptorCopyLocalizedAttribute(CTFontDescriptorRef descriptor, CFStringRef attribute, CFStringRef *language);

CORETEXT_EXPORT CFArrayRef CTFontDescriptorCreateMatchingFontDescriptors(CTFontDescriptorRef descriptor, CFSetRef mandatoryAttributes);
CORETEXT_EXPORT CFArrayRef CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(CTFontDescriptorRef descriptor, CFSetRef mandatoryAttributes, CFDictionaryRef options);
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateMatchingFontDescriptor(CTFontDescriptorRef descriptor, CFSetRef mandatoryAttributes);

typedef enum CTFontDescriptorMatchingState : uint32_t {
  kCTFontDescriptorMatchingDidBegin,
  kCTFontDescriptorMatchingDidFinish,
  kCTFontDescriptorMatchingWillBeginQuerying,
  kCTFontDescriptorMatchingStalled,
  kCTFontDescriptorMatchingWillBeginDownloading,
  kCTFontDescriptorMatchingDownloading,
  kCTFontDescriptorMatchingDidFinishDownloading,
  kCTFontDescriptorMatchingDidMatch,
  kCTFontDescriptorMatchingDidFailWithError,
} CTFontDescriptorMatchingState;

#ifdef __BLOCKS__
typedef bool (^CTFontDescriptorProgressHandler)(CTFontDescriptorMatchingState state, CFDictionaryRef progressParameter);
// Calls the handler on another thread after it has returned. Nothing is downloaded.
CORETEXT_EXPORT bool CTFontDescriptorMatchFontDescriptorsWithProgressHandler(CFArrayRef descriptors, CFSetRef mandatoryAttributes, CTFontDescriptorProgressHandler progressBlock);
#endif

CORETEXT_EXPORT CTFontSymbolicTraits CTFontDescriptorGetSymbolicTraits(CTFontDescriptorRef descriptor);
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorRef descriptor, CTFontSymbolicTraits symTraitValue, CTFontSymbolicTraits symTraitMask);
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateCopyWithFeature(CTFontDescriptorRef descriptor, CFNumberRef featureTypeIdentifier, CFNumberRef featureSelectorIdentifier);
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateCopyWithVariation(CTFontDescriptorRef original, CFNumberRef variationIdentifier, CGFloat variationValue);

CF_IMPLICIT_BRIDGING_DISABLED
