/* Copyright (C) 2026 Lubos Dolezel */
#import <CoreText/CTFont.h>
#import <CoreText/CTFontDescriptor.h>
#import <CoreText/CTRun.h>

// Exported by CoreText on macOS but not declared in the SDK headers. Not
// installed; for callers inside the tree and tests that declare it themselves.
// The names and signatures are those callers bind to (WebKit's PAL SPI
// declarations, BSD licensed, list them).

// Draws glyphs starting at the context's text position, using the font and
// size of the CTFont (which stay set in the context), and advances the text
// position by the advances.
CORETEXT_EXPORT void CTFontDrawGlyphsWithAdvances(CTFontRef font, const CGGlyph *glyphs,
                                                  const CGSize *advances, size_t count,
                                                  CGContextRef context);

// Whether text in this font is antialiased.
CORETEXT_EXPORT bool CTFontShouldAntiAlias(CTFontRef font);

// Whether the descriptor describes one of the system UI fonts: a font made by
// CTFontCreateUIFontForLanguage() for any UI font type except the user and the
// user fixed-pitch types, or a copy of the descriptor of such a font. A
// descriptor made from a font name or from attributes is not one, whatever the
// name. NULL gives false.
CORETEXT_EXPORT bool CTFontDescriptorIsSystemUIFont(CTFontDescriptorRef descriptor);

// Whether the font may be offered to the user: false when the font that the descriptor gives belongs to a family whose
// name starts with a period, for a system UI font and for NULL.
CORETEXT_EXPORT bool CTFontDescriptorIsVisible(CTFontDescriptorRef descriptor);

// The name, by a key of CTFontCopyName(), of the font that the descriptor gives.
CORETEXT_EXPORT CFStringRef CTFontDescriptorCopyName(CTFontDescriptorRef descriptor, CFStringRef nameKey);

// The ascent of the font. macOS gives a larger value for a few fonts; see CTFont.m.
CORETEXT_EXPORT CGFloat CTFontGetDefaultAscent(CTFontRef font);

// CTFontCopyVariationAxes() with the axis names as the font has them, not localized.
CORETEXT_EXPORT CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef font);

// The character that the font maps to a glyph; empty when there is none.
CORETEXT_EXPORT CFStringRef CTFontCopyStringForGlyph(CTFontRef font, CGGlyph glyph);

// Options of CTFontShapeGlyphs().
typedef CF_OPTIONS(CFOptionFlags, CTFontShapeOptions) {
    kCTFontShapeWithKerning = (1 << 0),
    kCTFontShapeWithClusterComposition = (1 << 1),
    kCTFontShapeRightToLeft = (1 << 2),
};

// Options a descriptor is made with (CTFontDescriptorCreateWithAttributesAndOptions()).
typedef CF_OPTIONS(uint32_t, CTFontDescriptorOptions) {
    kCTFontDescriptorOptionSystemUIFont = 1 << 1,
    kCTFontDescriptorOptionPreferAppleSystemFont = kCTFontOptionsPreferSystemFont,
};

// Which fonts a fallback font may come from.
typedef CF_OPTIONS(CFOptionFlags, CTFontFallbackOption) {
    kCTFontFallbackOptionNone = 0,
    kCTFontFallbackOptionSystem = 1 << 0,
    kCTFontFallbackOptionUserInstalled = 1 << 1,
    kCTFontFallbackOptionDefault = kCTFontFallbackOptionSystem | kCTFontFallbackOptionUserInstalled,
};

// The platform whose text style metrics CTFontDescriptorGetTextStyleSize() reports.
typedef CF_ENUM(uint32_t, CTFontTextStylePlatform) {
    kCTFontTextStylePlatformDefault = (CTFontTextStylePlatform) -1,
    kCTFontTextStylePlatformPhone = 0,
    kCTFontTextStylePlatformWatch = 1,
    kCTFontTextStylePlatformTV = 2,
    kCTFontTextStylePlatformMac = 3,
    kCTFontTextStylePlatformMacTouchBar = 4,
    kCTFontTextStylePlatformVision = 5,
    kCTFontTextStylePlatformVisionLegacy = 6,
};

// Descriptor attributes and traits.
CORETEXT_EXPORT const CFStringRef kCTFontReferenceURLAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontPostScriptNameAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontUserInstalledAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontFallbackOptionAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontCSSWeightAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontCSSWidthAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorTextStyleAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontDescriptorTextStyleRegular;
CORETEXT_EXPORT const CFStringRef kCTFontGradeTrait;
CORETEXT_EXPORT const CFStringRef kCTFontIgnoreLegibilityWeightAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontSizeCategoryAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontTrackAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontUnscaledTrackingAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontPaletteAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontPaletteColorsAttribute;

// The generic CSS families CTFontDescriptorCreateForCSSFamily() takes.
CORETEXT_EXPORT const CFStringRef kCTFontCSSFamilySerif;
CORETEXT_EXPORT const CFStringRef kCTFontCSSFamilySansSerif;
CORETEXT_EXPORT const CFStringRef kCTFontCSSFamilyCursive;
CORETEXT_EXPORT const CFStringRef kCTFontCSSFamilyFantasy;
CORETEXT_EXPORT const CFStringRef kCTFontCSSFamilyMonospace;

// The designs of the system UI font (the values of kCTFontUIFontDesignTrait).
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignTrait;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignDefault;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignMonospaced;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignRounded;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignSerif;

// Text styles.
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleTitle0;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleTitle1;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleTitle2;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleTitle3;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleTitle4;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleHeadline;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleSubhead;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleBody;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleFootnote;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleCaption1;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleCaption2;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleShortHeadline;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleShortBody;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleShortSubhead;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleShortFootnote;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleShortCaption1;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleTallBody;

// Content size categories.
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryL;

// A table of weights, read by Xcode (see constants.c).
CORETEXT_EXPORT const double kCTFontDefaultWeights[23];

// Weights (the scale of kCTFontWeightTrait).
CORETEXT_EXPORT const CGFloat kCTFontWeightUltraLight;
CORETEXT_EXPORT const CGFloat kCTFontWeightThin;
CORETEXT_EXPORT const CGFloat kCTFontWeightLight;
CORETEXT_EXPORT const CGFloat kCTFontWeightRegular;
CORETEXT_EXPORT const CGFloat kCTFontWeightMedium;
CORETEXT_EXPORT const CGFloat kCTFontWeightSemibold;
CORETEXT_EXPORT const CGFloat kCTFontWeightBold;
CORETEXT_EXPORT const CGFloat kCTFontWeightHeavy;
CORETEXT_EXPORT const CGFloat kCTFontWeightBlack;

// Widths (the scale of kCTFontWidthTrait).
CORETEXT_EXPORT const CGFloat kCTFontWidthUltraCompressed;
CORETEXT_EXPORT const CGFloat kCTFontWidthExtraCompressed;
CORETEXT_EXPORT const CGFloat kCTFontWidthCompressed;
CORETEXT_EXPORT const CGFloat kCTFontWidthExtraCondensed;
CORETEXT_EXPORT const CGFloat kCTFontWidthCondensed;
CORETEXT_EXPORT const CGFloat kCTFontWidthSemiCondensed;
CORETEXT_EXPORT const CGFloat kCTFontWidthStandard;
CORETEXT_EXPORT const CGFloat kCTFontWidthSemiExpanded;
CORETEXT_EXPORT const CGFloat kCTFontWidthExpanded;
CORETEXT_EXPORT const CGFloat kCTFontWidthExtraExpanded;

// Descriptors.

// The descriptor of the font CTFontCreateUIFontForLanguage() makes for the
// type, size and language. NULL for a type that has no font.
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateForUIType(CTFontUIFontType uiType,
                                                                    CGFloat size,
                                                                    CFStringRef language);

// The descriptor of the system UI font at the size and weight of a text
// style, which it carries as kCTFontDescriptorTextStyleAttribute. NULL for a
// style that has no metrics.
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateWithTextStyle(CFStringRef style,
                                                                        CFStringRef sizeCategory,
                                                                        CFStringRef language);

// CTFontDescriptorCreateWithTextStyle() with attributes added to the descriptor. NULL for a style that is not one of
// the kCTUIFontTextStyle values. GUESS: see the definition.
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateWithTextStyleAndAttributes(CFStringRef style,
                                                                                    CFStringRef sizeCategory,
                                                                                    CFDictionaryRef attributes);

// The point size of a text style, and optionally its weight (the scale of
// kCTFontWeightTrait) and line spacing (the line height in points). 0 for a
// style that is not known; the outputs are then left alone.
CORETEXT_EXPORT CGFloat CTFontDescriptorGetTextStyleSize(CFStringRef style, CFTypeRef sizeCategory,
                                                         CTFontTextStylePlatform platform,
                                                         CGFloat *weight, CGFloat *lineSpacing);

// The descriptor of the installed face a generic CSS family (one of the
// kCTFontCSSFamily values) resolves to. NULL for any other family name.
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateForCSSFamily(CFStringRef cssFamily,
                                                                       CFStringRef language);

// A descriptor of a face that is always installed, the last font to fall back to.
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateLastResort(void);

// Like CTFontDescriptorCreateWithAttributes(), with options that
// CTFontDescriptorGetOptions() reports back.
CORETEXT_EXPORT CTFontDescriptorRef CTFontDescriptorCreateWithAttributesAndOptions(
        CFDictionaryRef attributes, CTFontDescriptorOptions options);

// The options of a descriptor; 0 for NULL.
CORETEXT_EXPORT CTFontDescriptorOptions CTFontDescriptorGetOptions(CTFontDescriptorRef descriptor);

// Fonts.

// Whether the font is a system UI font, in the sense of
// CTFontDescriptorIsSystemUIFont(). NULL gives false.
CORETEXT_EXPORT bool CTFontIsSystemUIFont(CTFontRef font);

// The UI font type the font was made for by CTFontCreateUIFontForLanguage()
// (directly or through a descriptor of such a font); kCTFontUIFontNone for any
// other font and for NULL.
CORETEXT_EXPORT CTFontUIFontType CTFontGetUIFontType(CTFontRef font);

// Whether the font is Apple Color Emoji.
CORETEXT_EXPORT bool CTFontIsAppleColorEmoji(CTFontRef font);

// The symbolic traits of the face itself (for Darling, every font is a face).
CORETEXT_EXPORT CTFontSymbolicTraits CTFontGetPhysicalSymbolicTraits(CTFontRef font);

// A font for the start of the UTF-16 text: the current font when it covers the
// first character, else a fallback font. *coveredLength (optional) receives how
// many UTF-16 units from the start the result covers.
CORETEXT_EXPORT CTFontRef CTFontCreateForCharactersWithLanguageAndOption(
        CTFontRef currentFont, const UTF16Char *characters, CFIndex length,
        CFStringRef language, CTFontFallbackOption option, CFIndex *coveredLength);

// The glyphs of the characters range.location ..< range.location +
// range.length (UTF-16 code units), one per character. Returns whether every
// character has a glyph.
CORETEXT_EXPORT bool CTFontGetGlyphsForCharacterRange(CTFontRef font, CGGlyph glyphs[], CFRange range);

// Like CTFontGetGlyphsForCharacters(), with the glyphs for vertical text.
CORETEXT_EXPORT bool CTFontGetVerticalGlyphsForCharacters(CTFontRef font, const UniChar characters[],
                                                          CGGlyph glyphs[], CFIndex count);

// The glyphs whose colour form the font has, as a bit vector indexed by glyph;
// NULL when the font has none.
CORETEXT_EXPORT CFBitVectorRef CTFontCopyColorGlyphCoverage(CTFontRef font);

// The glyphs a feature setting (a dictionary of the kind
// kCTFontFeatureSettingsAttribute holds) substitutes, as a bit vector indexed
// by glyph.
CORETEXT_EXPORT CFBitVectorRef CTFontCopyGlyphCoverageForFeature(CTFontRef font, CFDictionaryRef feature);

// The size in points of the sbix (bitmap) image of a glyph at a contents
// scale; 0 when the glyph has none.
CORETEXT_EXPORT CGFloat CTFontGetSbixImageSizeForGlyphAndContentsScale(CTFontRef font, const CGGlyph glyph,
                                                                       CGFloat contentsScale);

// The image of a glyph as a CGImage, for the font's bitmap (sbix, color) glyphs. Darling draws no bitmap glyphs, so
// there is no image: NULL. macOS also returned NULL for a plain outline glyph, for an invalid glyph and for a NULL font
// (probe X58). The dictionary holds options that no caller of Darling's has been seen to pass.
CORETEXT_EXPORT CGImageRef CTFontCopyImageForGlyph(CTFontRef font, CGGlyph glyph, CFDictionaryRef options);

// The weight that text of a weight is drawn in when the Bold Text
// accessibility setting is on.
CORETEXT_EXPORT CGFloat CTFontGetAccessibilityBoldWeightOfWeight(CGFloat weight);

#ifdef __BLOCKS__
// Shapes glyphs in place: count glyphs (with their advances, origins and
// string indexes) for the characters chars. Returns the initial advance, the
// offset of the first glyph's origin from the start of the text. handler lets
// the callee grow or shrink the caller's arrays when shaping changes the
// number of glyphs.
CORETEXT_EXPORT CGSize CTFontShapeGlyphs(CTFontRef font, CGGlyph glyphs[], CGSize advances[],
                                         CGPoint origins[], CFIndex indexes[], const UniChar chars[],
                                         CFIndex count, CTFontShapeOptions options, CFStringRef language,
                                         void (^handler)(CFRange, CGGlyph **, CGSize **, CGPoint **, CFIndex **));
#endif

CORETEXT_EXPORT CGFloat CTFontGetWeight(CTFontRef font);
CORETEXT_EXPORT CFCharacterSetRef CTFontCopySystemUIFontExcessiveLineHeightCharacterSet(void);
// kind: 0 a sample of several lines, 1 a few characters, 2 one character
CORETEXT_EXPORT CFStringRef CTCopySampleStringForLanguage(CFStringRef language, int kind);
CORETEXT_EXPORT CFStringRef CTFontCopySampleStringWithLanguages(CTFontRef font, int kind, CFArrayRef languages, CFStringRef *actualLanguage);
CORETEXT_EXPORT CFArrayRef CTFontCopySampleLettersWithLanguages(CTFontRef font, int kind, CFArrayRef languages);
CORETEXT_EXPORT CFArrayRef CTFontDescriptorCopyDownloadableFontAttributesForRequests(CFArrayRef requests);
// nameID: the ID in the font's name table (1 family, 2 style, 4 full name, ...)
CORETEXT_EXPORT CFStringRef CTFontCopyLocalizedNameByIDWithLanguages(CTFontRef font, CFIndex nameID, CFArrayRef languages, CFStringRef *actualLanguage);
CORETEXT_EXPORT CFStringRef CTFontCopyTallestTextStyleLanguageForString(CFStringRef string);
CORETEXT_EXPORT bool CTFontGetLanguageAwareOutsets(CTFontRef font, CGFloat *left, CGFloat *top, CGFloat *right, CGFloat *bottom);
CORETEXT_EXPORT bool CTFontGetClippingMetrics(CTFontRef font, CGFloat *ascent, CGFloat *descent);

CORETEXT_EXPORT CGFloat CTFontDescriptorGetWeight(CTFontDescriptorRef descriptor);

CORETEXT_EXPORT uint8_t CTParagraphStyleGetCompositionLanguageForLanguage(CFStringRef language);

// Private font attributes and the extra designs, text styles and content size categories of the system UI font.
CORETEXT_EXPORT const CFStringRef kCTFontLegibilityWeightAttribute;
CORETEXT_EXPORT const CFStringRef kCTFontLanguageAwareLineHeightRatioAttribute;
CORETEXT_EXPORT const CFStringRef kCTTextScaleRatioAttributeName;

CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignCompact;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignCompactRounded;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignSoft;
CORETEXT_EXPORT const CFStringRef kCTFontUIFontDesignCompactSoft;

CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleCallout;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleFootnote2;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleExtraLargeTitle;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleExtraLargeTitle2;
CORETEXT_EXPORT const CFStringRef kCTUIFontTextStyleCaption3;

CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryXS;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryS;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryM;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryXL;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryXXL;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryXXXL;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryAccessibilityM;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryAccessibilityL;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryAccessibilityXL;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryAccessibilityXXL;
CORETEXT_EXPORT const CFStringRef kCTFontContentSizeCategoryAccessibilityXXXL;

// Draws the underline and the strikethrough of the run's glyphs in `range` (a zero length means the rest of the run, as
// for CTRunDraw), not the glyphs. The shape is that of CTRunDraw; it was observed as (run, context, {0,0}) in calls made
// by Xcode. The lines come from the run's attributes: kCTUnderlineStyleAttributeName ("NSUnderline"),
// kCTUnderlineColorAttributeName ("CTUnderlineColor") / "NSUnderlineColor",
// "NSStrikethrough" and "NSStrikethroughColor", with the NSUnderlineStyle values (see CTStringAttributes.h).
CORETEXT_EXPORT void CTRunDrawDecorations(CTRunRef run, CGContextRef context, CFRange range);
