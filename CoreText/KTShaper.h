/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <CoreText/CoreText.h>
#include <stdbool.h>

// Whether a code point belongs to a script that is not laid out right with one glyph per character, or takes part in
// an emoji sequence that a font draws as one glyph.
static inline bool KTCodePointNeedsShaping(UTF32Char c) {
    if (c < 0x0590)
        return false;
    return (c <= 0x109F) ||                    // Hebrew points, Arabic and the Indic and south-east Asian scripts, Tibetan, Myanmar
           (c >= 0x1100 && c <= 0x11FF) ||     // Hangul jamo
           (c >= 0x1700 && c <= 0x1CFF) ||     // Philippine scripts, Khmer, Mongolian, Limbu to Vedic extensions
           c == 0x200C || c == 0x200D ||       // joiner and non-joiner
           (c >= 0xA800 && c <= 0xABFF) ||
           (c >= 0xD7B0 && c <= 0xD7FF) ||
           (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFE) ||
           (c >= 0x10A00 && c <= 0x11FFF) ||   // Kharoshthi and the Brahmic scripts beyond the BMP
           (c >= 0x1E900 && c <= 0x1E95F) ||   // Adlam
           (c >= 0x1F1E6 && c <= 0x1F1FF) ||   // regional indicators
           (c >= 0x1F3FB && c <= 0x1F3FF) ||   // skin tones
           (c >= 0xE0020 && c <= 0xE007F);     // tags
}

static inline bool KTNeedsShaping(const UniChar *text, CFIndex length) {
    for (CFIndex i = 0; i < length; i++) {
        UTF32Char c = text[i];
        if (c < 0x0590)
            continue;
        if (c >= 0xD800 && c <= 0xDBFF && i + 1 < length && text[i + 1] >= 0xDC00 && text[i + 1] <= 0xDFFF)
            c = 0x10000 + ((c - 0xD800) << 10) + (text[++i] - 0xDC00);
        if (KTCodePointNeedsShaping(c))
            return true;
    }
    return false;
}

// The glyphs of a stretch of text in one font and script, in the order they are shown from left to right.
typedef struct {
    CTFontRef font;
    CFRange range; // of the string
    CFIndex count;
    CGGlyph *glyphs;
    CGPoint *positions; // from the start of the stretch
    CGSize *advances;
    CFIndex *indices; // of the string
    CGFloat width;
} KTShapedSpan;

// Returns false to stop.
typedef bool (*KTShapedSpanHandler)(void *context, const KTShapedSpan *span);

// Whether the features a font has on by default could change how some of these glyphs are shown.
__attribute__((visibility("hidden")))
bool KTShapingDefaultsApply(CTFontRef font, const CGGlyph *glyphs, CFIndex count);

// Text that is the same for every font object made from one face of a font file, whatever its size.
__attribute__((visibility("hidden")))
CFStringRef KTFontCopyFaceKey(CTFontRef font);

// Releases what KTFontShaperSlot() of a font object holds.
__attribute__((visibility("hidden")))
void KTShapingReleaseFont(void *shapingFont);

// Shapes a range of the string that has one set of attributes and one direction, and hands its stretches of one font and
// script to the handler in the order of the string. Returns false on failure.
bool KTShapeRange(CFStringRef string, CFRange range, CFDictionaryRef attributes, CTFontRef font, bool rightToLeft,
                  KTShapedSpanHandler handler, void *context);
