#import <CoreText/CTFontDescriptor.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CTFontManagerErrors.h>

CF_IMPLICIT_BRIDGING_ENABLED

typedef CF_ENUM(uint32_t, CTFontManagerScope)
{
    kCTFontManagerScopeNone = 0,
    kCTFontManagerScopeProcess = 1,
    kCTFontManagerScopePersistent = 2,
    kCTFontManagerScopeSession = 3,
    kCTFontManagerScopeUser = 2,
};

// The bundle identifier of CoreText, whose font manager posts the notification below.
CORETEXT_EXPORT const CFStringRef kCTFontManagerBundleIdentifier;
CORETEXT_EXPORT const CFStringRef kCTFontManagerRegisteredFontsChangedNotification;

CORETEXT_EXPORT bool CTFontManagerRegisterGraphicsFont(CGFontRef font, CFErrorRef* error);
CORETEXT_EXPORT bool CTFontManagerUnregisterGraphicsFont(CGFontRef font, CFErrorRef *error);

CORETEXT_EXPORT CFArrayRef CTFontManagerCopyAvailableFontFamilyNames(void);
CORETEXT_EXPORT CFArrayRef CTFontManagerCopyAvailableFontURLs(void);
CORETEXT_EXPORT CFArrayRef CTFontManagerCopyAvailablePostScriptNames(void);
CORETEXT_EXPORT CFComparisonResult CTFontManagerCompareFontFamilyNames(const void *family1, const void *family2, void *context);

CORETEXT_EXPORT CTFontDescriptorRef CTFontManagerCreateFontDescriptorFromData(CFDataRef data);
CORETEXT_EXPORT CFArrayRef CTFontManagerCreateFontDescriptorsFromData(CFDataRef data);
CORETEXT_EXPORT CFArrayRef CTFontManagerCreateFontDescriptorsFromURL(CFURLRef fileURL);
CORETEXT_EXPORT bool CTFontManagerIsSupportedFont(CFURLRef fontURL);
CORETEXT_EXPORT CTFontManagerScope CTFontManagerGetScopeForURL(CFURLRef fontURL);
CORETEXT_EXPORT void CTFontManagerEnableFontDescriptors(CFArrayRef descriptors, bool enable);

CORETEXT_EXPORT bool CTFontManagerRegisterFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef * error);
CORETEXT_EXPORT bool CTFontManagerUnregisterFontsForURL(CFURLRef fontURL, CTFontManagerScope scope, CFErrorRef * error);
CORETEXT_EXPORT bool CTFontManagerRegisterFontsForURLs(CFArrayRef fontURLs, CTFontManagerScope scope, CFArrayRef * errors);
CORETEXT_EXPORT bool CTFontManagerUnregisterFontsForURLs(CFArrayRef fontURLs, CTFontManagerScope scope, CFArrayRef * errors);
#ifdef __BLOCKS__
// Registers the fonts of the files, then calls the handler with the errors of
// the files that failed. It returns whether to go on; done is true on the last call.
CORETEXT_EXPORT void CTFontManagerRegisterFontURLs(CFArrayRef fontURLs, CTFontManagerScope scope, bool enabled,
                                                   bool (^registrationHandler)(CFArrayRef errors, bool done));
// Unregisters the fonts of the files, then calls the handler with the errors of the files that were not
// registered, and done set.
CORETEXT_EXPORT void CTFontManagerUnregisterFontURLs(CFArrayRef fontURLs, CTFontManagerScope scope,
                                                     bool (^registrationHandler)(CFArrayRef errors, bool done));
#endif

// Not in Apple's public headers: exported because applications import it.
// The signature is a guess.
CORETEXT_EXPORT bool CTFontManagerEnableSystemVisibleFonts(void);
#ifdef __BLOCKS__
// Registers the faces that the descriptors describe (descriptors from CTFontManagerCreateFontDescriptorsFromData
// or URL), then calls the handler with the errors and done set.
CORETEXT_EXPORT void CTFontManagerRegisterFontDescriptors(CFArrayRef fontDescriptors, CTFontManagerScope scope, bool enabled,
                                                          bool (^registrationHandler)(CFArrayRef errors, bool done));
#endif

CF_IMPLICIT_BRIDGING_DISABLED
