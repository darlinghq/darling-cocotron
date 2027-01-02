/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#include <CoreFoundation/CoreFoundation.h>
#include <CoreFoundation/CFString.h>
#include <CoreGraphics/CGBase.h>

const CFStringRef kCTFontAttributeName = CFSTR("NSFont");
const CFStringRef kCTFontSymbolicTrait = CFSTR("NSCTFontSymbolicTrait");
const CFStringRef kCTForegroundColorFromContextAttributeName = CFSTR("CTForegroundColorFromContext");
const CFStringRef kCTStrokeWidthAttributeName = CFSTR("NSStrokeWidth");
const CFStringRef kCTForegroundColorAttributeName = CFSTR("CTForegroundColor");
const CFStringRef kCTParagraphStyleAttributeName = CFSTR("NSParagraphStyle");
const CFStringRef kCTGlyphInfoAttributeName = CFSTR("NSGlyphInfo");
const CFStringRef kCTKernAttributeName = CFSTR("NSKern");
// The string of AppKit's NSBaselineOffsetAttributeName, read from the exported constant on macOS 10.14.4.
const CFStringRef kCTBaselineOffsetAttributeName = CFSTR("NSBaselineOffset");
// Values printed from the constants of macOS's own CoreText; names from the public SDK headers.
const CFStringRef kCTBackgroundColorAttributeName = CFSTR("CTBackgroundColor");
const CFStringRef kCTUnderlineColorAttributeName = CFSTR("CTUnderlineColor");
// the string values of the next two are those of macOS 10.14.4 and 26.7.3 (printed from the constants)
const CFStringRef kCTLanguageAttributeName = CFSTR("NSLanguage");
const CFStringRef kCTTypesetterOptionForcedEmbeddingLevel = CFSTR("CTTypesetterOptionForcedEmbeddingLevel");
// Accepted and without effect: the typesetter reads no option.
const CFStringRef kCTTypesetterOptionAllowUnboundedLayout = CFSTR("CTTypesetterOptionAllowUnboundedLayout");
// The same attribute as AppKit's NSVerticalGlyphFormAttributeName (so documented), whose string,
// "CTVerticalForms", was read on macOS 26.7.3 and 10.14 (see appkit-attribute-name-constants.m).
const CFStringRef kCTVerticalFormsAttributeName = CFSTR("CTVerticalForms");

// Documented attribute names (CTStringAttributes.h, CTTextTab.h) that were missing. The SDK headers give the names
// and types but not the strings; the strings were read from the exported constants on macOS 26.7.3 and on 10.14.4
// (black-box observation; see the test that pins them).
const CFStringRef kCTTrackingAttributeName = CFSTR("CTTracking");
const CFStringRef kCTHorizontalInVerticalFormsAttributeName = CFSTR("CTHorizontalInVerticalForms");
const CFStringRef kCTStrokeColorAttributeName = CFSTR("CTStrokeColor");
const CFStringRef kCTWritingDirectionAttributeName = CFSTR("NSWritingDirection");
const CFStringRef kCTTabColumnTerminatorsAttributeName = CFSTR("NSTabColumnTerminatorsAttributeName");
const CFStringRef kCTFontWeightTrait = CFSTR("NSCTFontWeightTrait");
const CFStringRef kCTFontWidthTrait = CFSTR("NSCTFontProportionTrait");
const CFStringRef kCTFontSlantTrait = CFSTR("NSCTFontSlantTrait");
const CFStringRef kCTFontOpenTypeFeatureTag = CFSTR("CTFeatureOpenTypeTag");
const CFStringRef kCTFontOpenTypeFeatureValue = CFSTR("CTFeatureOpenTypeValue");

// Not declared in the public SDK headers, but exported by macOS's CoreText (as an NSString attribute name) and bound by
// applications. The string was read from the exported constant on macOS 26.7.3 (black-box observation; absent on macOS 10.14).
const CFStringRef NSTextEncapsulationAttributeName = CFSTR("NSTextEncapsulation");

// Keys of the font matching progress dictionary. Nothing is downloaded, so there is no error, percentage or
// downloaded size to report. The strings were compared with the exported constants on macOS 26.7.3.
const CFStringRef kCTFontDescriptorMatchingSourceDescriptor = CFSTR("CTFontDescriptorMatchingSourceDescriptor");
const CFStringRef kCTFontDescriptorMatchingDescriptors = CFSTR("CTFontDescriptorMatchingDescriptors");
const CFStringRef kCTFontDescriptorMatchingResult = CFSTR("CTFontDescriptorMatchingResult");
const CFStringRef kCTFontDescriptorMatchingCurrentAssetSize = CFSTR("CTFontDescriptorMatchingCurrentAssetSize");
const CFStringRef kCTFontDescriptorMatchingError = CFSTR("CTFontDescriptorMatchingError");
const CFStringRef kCTFontDescriptorMatchingTotalAssetSize = CFSTR("CTFontDescriptorMatchingTotalAssetSize");
const CFStringRef kCTFontDescriptorMatchingTotalDownloadedSize = CFSTR("CTFontDescriptorMatchingTotalDownloadedSize");

// Constants exported by macOS's CoreText but not declared in the SDK headers (CTFontSPI.h and
// CTLineSPI.h declare them), and kCTFontOpticalSizeAttribute, which CTFontDescriptor.h declares.
// Every value was read from the exported constant on macOS 26.7.3, and agrees on macOS 10.14.4 for
// the constants that release exports (black-box observation). Not on 10.14.4: kCTFontGradeTrait,
// kCTFontIgnoreLegibilityWeightAttribute, kCTFontSizeCategoryAttribute,
// kCTFontUIFontDesignMonospaced, kCTFontUIFontDesignSerif, kCTFontUnscaledTrackingAttribute and the
// widths other than Condensed, Standard and Expanded (which 10.14.4 holds as single-precision values).
// Test: tests/coretext-spi-constants.c
const CFStringRef kCTFontDescriptorTextStyleAttribute = CFSTR("NSCTFontUIUsageAttribute");
const CFStringRef kCTFontDescriptorTextStyleRegular = CFSTR("CTFontRegularUsage");
const CFStringRef kCTFontUIFontDesignTrait = CFSTR("NSCTFontUIFontDesignTrait");
const CFStringRef kCTFontUIFontDesignDefault = CFSTR("NSCTFontUIFontDesignDefault");
const CFStringRef kCTFontUIFontDesignMonospaced = CFSTR("NSCTFontUIFontDesignMonospaced");
const CFStringRef kCTFontUIFontDesignRounded = CFSTR("NSCTFontUIFontDesignRounded");
const CFStringRef kCTFontUIFontDesignSerif = CFSTR("NSCTFontUIFontDesignSerif");

const CFStringRef kCTUIFontTextStyleTitle0 = CFSTR("UICTFontTextStyleTitle0");
const CFStringRef kCTUIFontTextStyleTitle1 = CFSTR("UICTFontTextStyleTitle1");
const CFStringRef kCTUIFontTextStyleTitle2 = CFSTR("UICTFontTextStyleTitle2");
const CFStringRef kCTUIFontTextStyleTitle3 = CFSTR("UICTFontTextStyleTitle3");
const CFStringRef kCTUIFontTextStyleHeadline = CFSTR("UICTFontTextStyleHeadline");
const CFStringRef kCTUIFontTextStyleSubhead = CFSTR("UICTFontTextStyleSubhead");
const CFStringRef kCTUIFontTextStyleBody = CFSTR("UICTFontTextStyleBody");
const CFStringRef kCTUIFontTextStyleFootnote = CFSTR("UICTFontTextStyleFootnote");
const CFStringRef kCTUIFontTextStyleCaption1 = CFSTR("UICTFontTextStyleCaption1");
const CFStringRef kCTUIFontTextStyleCaption2 = CFSTR("UICTFontTextStyleCaption2");
const CFStringRef kCTUIFontTextStyleTitle4 = CFSTR("UICTFontTextStyleTitle4");
const CFStringRef kCTUIFontTextStyleShortHeadline = CFSTR("UICTFontTextStyleShortHeadline");
const CFStringRef kCTUIFontTextStyleShortBody = CFSTR("UICTFontTextStyleShortBody");
const CFStringRef kCTUIFontTextStyleShortSubhead = CFSTR("UICTFontTextStyleShortSubhead");
const CFStringRef kCTUIFontTextStyleShortFootnote = CFSTR("UICTFontTextStyleShortFootnote");
const CFStringRef kCTUIFontTextStyleShortCaption1 = CFSTR("UICTFontTextStyleShortCaption1");
const CFStringRef kCTUIFontTextStyleTallBody = CFSTR("UICTFontTextStyleTallBody");
const CFStringRef kCTFontContentSizeCategoryL = CFSTR("UICTContentSizeCategoryL");

const CFStringRef kCTFontCSSFamilySerif = CFSTR("serif");
const CFStringRef kCTFontCSSFamilySansSerif = CFSTR("sans-serif");
const CFStringRef kCTFontCSSFamilyCursive = CFSTR("cursive");
const CFStringRef kCTFontCSSFamilyFantasy = CFSTR("fantasy");
const CFStringRef kCTFontCSSFamilyMonospace = CFSTR("monospace");

const CFStringRef kCTFontOpticalSizeAttribute = CFSTR("NSCTFontOpticalSizeAttribute");
const CFStringRef kCTFontReferenceURLAttribute = CFSTR("NSCTFontReferenceURLAttribute");
const CFStringRef kCTFontPostScriptNameAttribute = CFSTR("NSCTFontPostScriptNameAttribute");
const CFStringRef kCTFontUserInstalledAttribute = CFSTR("NSCTFontUserInstalledAttribute");
const CFStringRef kCTFontFallbackOptionAttribute = CFSTR("NSCTFontFallbackOptionAttribute");
const CFStringRef kCTFontCSSWeightAttribute = CFSTR("CTFontCSSWeightAttribute");
const CFStringRef kCTFontCSSWidthAttribute = CFSTR("CTFontCSSWidthAttribute");
const CFStringRef kCTFontGradeTrait = CFSTR("NSCTFontGradeTrait");
const CFStringRef kCTFontIgnoreLegibilityWeightAttribute = CFSTR("CTFontIgnoreLegibilityWeightAttribute");
const CFStringRef kCTFontSizeCategoryAttribute = CFSTR("NSCTFontSizeCategoryAttribute");
const CFStringRef kCTFontTrackAttribute = CFSTR("NSCTFontTrackAttribute");
const CFStringRef kCTFontUnscaledTrackingAttribute = CFSTR("NSCTFontUnscaledTrackingAttribute");
const CFStringRef kCTFontPaletteAttribute = CFSTR("CTFontPaletteAttribute");
const CFStringRef kCTFontPaletteColorsAttribute = CFSTR("CTFontPaletteColorsAttribute");
const CFStringRef kCTFrameMaximumNumberOfLinesAttributeName = CFSTR("CTFrameMaximumNumberOfLines");

// The names of CTFrame.h and kCTSuperscriptAttributeName, printed from the constants of macOS 26.7.3. Frames do not use
// these attributes yet. The superscript does not change a line there: bounds and glyphs are the same for -2 to 2.
const CFStringRef kCTFrameProgressionAttributeName = CFSTR("CTFrameProgression");
const CFStringRef kCTFramePathFillRuleAttributeName = CFSTR("CTFramePathFillRule");
const CFStringRef kCTFramePathWidthAttributeName = CFSTR("CTFramePathWidth");
const CFStringRef kCTFrameClippingPathsAttributeName = CFSTR("CTFrameClippingPaths");
const CFStringRef kCTFramePathClippingPathAttributeName = CFSTR("CTFramePathClippingPath");
const CFStringRef kCTSuperscriptAttributeName = CFSTR("CTSuperscript");

const CGFloat kCTFontWeightUltraLight = -0.8f;
const CGFloat kCTFontWeightThin = -0.6f;
const CGFloat kCTFontWeightLight = -0.4f;
const CGFloat kCTFontWeightRegular = 0;
const CGFloat kCTFontWeightMedium = 0.23f;
const CGFloat kCTFontWeightSemibold = 0.3f;
const CGFloat kCTFontWeightBold = 0.4f;
const CGFloat kCTFontWeightHeavy = 0.56f;
const CGFloat kCTFontWeightBlack = 0.62f;

// Private data symbol that Xcode imports: a table of doubles. Probe X82 read, from the start of it on macOS 26.1: the
// nine weights from kCTFontWeightUltraLight to kCTFontWeightBlack, 0, -0.2, then -0.8 -0.6 -0.4 0.23 0.3 0.56 0.62
// 0.4 0, then 0.707107 (read as 0.707107 with %g; GUESS: 1/sqrt(2)) and two zeros. How long the table is and what the
// rows mean is not known: GUESS, it ends with the two zeros read (macOS 26.7.3 holds other values, 14 and 21, there, so
// the last two entries are not pinned by the test). The weights are the float constants widened, as
// above, and -0.2 is a double (bit patterns in X82). GUESS for the rows from index 11 on: X82's %g output cannot tell a
// float widened to a double from a double, so the float suffixes there are inferred from the named weights.
const double kCTFontDefaultWeights[23] = {
    -0.8f, -0.6f, -0.4f, 0, 0.23f, 0.3f, 0.4f, 0.56f, 0.62f, 0,
    -0.2, -0.8f, -0.6f, -0.4f, 0.23f, 0.3f, 0.56f, 0.62f, 0.4f, 0,
    0.70710678118654752, 0, 0,
};

const CGFloat kCTFontWidthUltraCompressed = -0.5;
const CGFloat kCTFontWidthExtraCompressed = -0.4;
// Observed on macOS 26.7.3 (black-box, tier 2): -0.3, the same value as kCTFontWidthExtraCondensed.
// Test: tests/coretext-swiftui-text-style-width-constants.m
const CGFloat kCTFontWidthCompressed = -0.3;
const CGFloat kCTFontWidthExtraCondensed = -0.3;
const CGFloat kCTFontWidthCondensed = -0.2;
const CGFloat kCTFontWidthSemiCondensed = -0.1;
const CGFloat kCTFontWidthStandard = 0;
const CGFloat kCTFontWidthSemiExpanded = 0.1;
const CGFloat kCTFontWidthExpanded = 0.2;
const CGFloat kCTFontWidthExtraExpanded = 0.3;

// QUIRK: the string values of these private constants are the ones macOS 26.7.3 has (black-box: dlsym and
// printing them, tier 2); they are not documented. Test: tests/coretext-swiftui-font-spis.m
const CFStringRef kCTFontLegibilityWeightAttribute = CFSTR("CTFontLegibilityWeightAttribute");
const CFStringRef kCTFontLanguageAwareLineHeightRatioAttribute = CFSTR("CTFontLanguageAwareLineHeightRatioAttribute");
const CFStringRef kCTTextScaleRatioAttributeName = CFSTR("NSTextScaleRatio");

const CFStringRef kCTFontUIFontDesignCompact = CFSTR("NSCTFontUIFontDesignCompact");
const CFStringRef kCTFontUIFontDesignCompactRounded = CFSTR("NSCTFontUIFontDesignCompactRounded");
const CFStringRef kCTFontUIFontDesignSoft = CFSTR("NSCTFontUIFontDesignSoft");
const CFStringRef kCTFontUIFontDesignCompactSoft = CFSTR("NSCTFontUIFontDesignCompactSoft");

const CFStringRef kCTUIFontTextStyleCallout = CFSTR("UICTFontTextStyleCallout");
const CFStringRef kCTUIFontTextStyleFootnote2 = CFSTR("UICTFontTextStyleFootnote2");

// The strings were read from the symbols on macOS 26.7.3 (black-box, tier 2); the metrics of the three styles are in
// CTFontDescriptor.m.
// Test: tests/coretext-swiftui-text-style-width-constants.m
const CFStringRef kCTUIFontTextStyleExtraLargeTitle = CFSTR("UICTFontTextStyleExtraLargeTitle");
const CFStringRef kCTUIFontTextStyleExtraLargeTitle2 = CFSTR("UICTFontTextStyleExtraLargeTitle2");
const CFStringRef kCTUIFontTextStyleCaption3 = CFSTR("UICTFontTextStyleCaption3");

const CFStringRef kCTFontContentSizeCategoryXS = CFSTR("UICTContentSizeCategoryXS");
const CFStringRef kCTFontContentSizeCategoryS = CFSTR("UICTContentSizeCategoryS");
const CFStringRef kCTFontContentSizeCategoryM = CFSTR("UICTContentSizeCategoryM");
const CFStringRef kCTFontContentSizeCategoryXL = CFSTR("UICTContentSizeCategoryXL");
const CFStringRef kCTFontContentSizeCategoryXXL = CFSTR("UICTContentSizeCategoryXXL");
const CFStringRef kCTFontContentSizeCategoryXXXL = CFSTR("UICTContentSizeCategoryXXXL");
const CFStringRef kCTFontContentSizeCategoryAccessibilityM = CFSTR("UICTContentSizeCategoryAccessibilityM");
const CFStringRef kCTFontContentSizeCategoryAccessibilityL = CFSTR("UICTContentSizeCategoryAccessibilityL");
const CFStringRef kCTFontContentSizeCategoryAccessibilityXL = CFSTR("UICTContentSizeCategoryAccessibilityXL");
const CFStringRef kCTFontContentSizeCategoryAccessibilityXXL = CFSTR("UICTContentSizeCategoryAccessibilityXXL");
const CFStringRef kCTFontContentSizeCategoryAccessibilityXXXL = CFSTR("UICTContentSizeCategoryAccessibilityXXXL");

// The key for the progress of a font download. Nothing is downloaded here, so no progress is reported under it.
const CFStringRef kCTFontDescriptorMatchingPercentage = CFSTR("CTFontDescriptorMatchingPercentage");
