/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The font features of a font and the settings asked for with kCTFontFeatureSettingsAttribute.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <hb.h>

// The settings a font has after `requested` (the value of kCTFontFeatureSettingsAttribute) is applied on top of
// `current` (nil or an earlier result): what the font does not have is left out, and so is what it does without being
// asked. Returns nil when the default settings apply.
NSArray *KTFontMergedFeatureSettings(CTFontRef font, NSArray *current, NSArray *requested);

// Writes the HarfBuzz features that stand for the settings of a font into `features`, which holds `capacity` of them,
// and returns their number. A font with a metamorphosis table gets none: see KTFontCopyMorphTable.
unsigned int KTFontShapingFeatures(CTFontRef font, NSArray *settings, hb_feature_t *features, unsigned int capacity);

// A copy of a 'morx' or 'mort' table whose default flags are those of the settings.
CFDataRef KTFontCopyMorphTable(CFDataRef table, BOOL extended, NSArray *settings);

// The glyphs of the font that a feature would replace, as CTFontCopyGlyphCoverageForFeature() returns them.
CFBitVectorRef KTFontCopyFeatureCoverage(CTFontRef font, CFDictionaryRef feature);
