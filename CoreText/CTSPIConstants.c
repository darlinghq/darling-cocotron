#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CGBase.h>

// CoreText names that stock apps import and that no public header declares (Books, Font Book, App Store).
// Types and values: observed on a real Mac (rung 4, macOS 26.1, our own probe symbols_d_probe1: each name found with
// dlsym, printed as a CFString), the line of the probe output is in each comment.

// Descriptor attributes, keys and options
const CFStringRef kCTFontDesignLanguagesAttribute = CFSTR("NSCTFontDesignLanguagesAttribute"); // probe1:41
const CFStringRef kCTFontAssetType = CFSTR("com.apple.MobileAsset.Font8"); // probe1:45
const CFStringRef kCTFontAssetFontInfoKey = CFSTR("FontInfo4"); // probe1:46
const CFStringRef kCTFontCollectionIncludeStubFontsOption = CFSTR("NSCTFontCollectionIncludeStubFontsOption"); // probe1:47
const CFStringRef kCTFontManagerAvailableFontURLsAddedKey = CFSTR("CTFontManagerAvailableFontURLsAdded"); // probe1:48
const CFStringRef kCTFontManagerAvailableFontURLsRemovedKey = CFSTR("CTFontManagerAvailableFontURLsRemoved"); // probe1:49
const CFStringRef kCTFontValidationOptionRunDynamic = CFSTR("dynamic"); // probe1:50
const CFStringRef kCTFontValidationResults = CFSTR("results"); // probe1:51

// The font collection names Font Book imports from CoreText. Cocotron declares them nowhere (its AppKit has only a
// stub NSFontCollection class), so they live here, where the import binds. Observed on a real Mac (probe1:64-68).
const CFStringRef NSFontCollectionAllFonts = CFSTR("com.apple.AllFonts");
const CFStringRef NSFontCollectionUser = CFSTR("com.apple.UserFonts");
const CFStringRef NSFontCollectionFavorites = CFSTR("com.apple.Favorites");
const CFStringRef NSFontCollectionRecentlyUsed = CFSTR("com.apple.Recents");
const CFStringRef NSFontCollectionDidChangeNotification = CFSTR("NSFontCollectionDidChange");
