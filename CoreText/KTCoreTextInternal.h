#import <CoreText/CTFont.h>
#import <CoreText/CTLine.h>
#import <CoreText/CTRun.h>
#import <CoreText/CTStringAttributes.h>
#import "CTLineSPI.h"
#include <math.h>
#include <stdbool.h>

@class NSString;

// The code of a language or locale identifier without region and script, except "zh-Hans" and "zh-Hant".
NSString *CTLanguageCode(NSString *language);

CTLineRef KTCoreTextCreateLineWithRange(CFAttributedStringRef string, CFRange range);

// Whether lines of the string can need the bidirectional algorithm: it has right-to-left characters or a paragraph
// written from right to left.
__attribute__((visibility("hidden"))) bool KTCoreTextStringNeedsBidi(CFAttributedStringRef string);

// The paragraph last ordered by the bidirectional algorithm, kept so that laying out its lines one after another does
// not run it anew for each. Zeroed before first use; bidi is a UBiDi and text its characters.
typedef struct {
    CFIndex start, end;
    uint8_t level;
    UniChar *text;
    void *bidi;
} KTBidiParagraph;

__attribute__((visibility("hidden"))) void KTCoreTextClearBidiParagraph(KTBidiParagraph *paragraph);

typedef struct KTParagraphLayout KTParagraphLayout;

// A line of a string that KTCoreTextStringNeedsBidi answered needsBidi for.
__attribute__((visibility("hidden"))) CTLineRef KTCoreTextCreateLine(CFAttributedStringRef string, CFRange range,
                                                                   bool needsBidi, KTBidiParagraph *paragraph,
                                                                   bool hasTabs, double offset,
                                                                   const KTParagraphLayout *style);
void KTCoreTextFinalizeObject(CFTypeRef object);
CFTypeRef KTCoreTextCreateObject(CFTypeID type, CFDictionaryRef storage);
CFTypeID KTCoreTextRunGetTypeID(void);
CFDictionaryRef KTCoreTextObjectDictionary(CFTypeRef object);

extern const CFStringRef KTLineAttributedStringKey;
extern const CFStringRef KTLineRunsKey;
extern const CFStringRef KTLineWidthKey;
extern const CFStringRef KTLineAscentKey;
extern const CFStringRef KTLineDescentKey;
extern const CFStringRef KTLineLeadingKey;

extern const CFStringRef KTRunAttributesKey;
extern const CFStringRef KTRunGlyphsKey;
extern const CFStringRef KTRunPositionsKey;
extern const CFStringRef KTRunAdvancesKey;
extern const CFStringRef KTRunIndicesKey;
extern const CFStringRef KTRunRangeLocationKey;
extern const CFStringRef KTRunRangeLengthKey;
extern const CFStringRef KTRunGlyphCountKey;
extern const CFStringRef KTRunWidthKey;
extern const CFStringRef KTRunAscentKey;
extern const CFStringRef KTRunDescentKey;
extern const CFStringRef KTRunLeadingKey;
extern const CFStringRef KTRunStatusKey;

// The pair kerning adjustment in points between two glyphs of a font, to be added to the advance of the first.
CGFloat KTFontGetPairKerning(CTFontRef font, CGGlyph first, CGGlyph second);

// Where a font object keeps what the shaper found out about it (one pointer, NULL at first).
__attribute__((visibility("hidden")))
const void **KTFontShapingSlot(CTFontRef font);

// Where a font object keeps its shaping font (NULL at first; see KTShapingReleaseFont).
__attribute__((visibility("hidden")))
void **KTFontShaperSlot(CTFontRef font);

// The glyphs of a composed character sequence (a flag, a keycap, joined emoji) in a font with colour bitmaps: one when
// the font has a picture for the whole sequence. There must be room for count glyphs. Returns how many there are, 0 for
// a font without colour bitmaps.
__attribute__((visibility("hidden")))
CFIndex KTFontGetPictureGlyphs(CTFontRef font, const UniChar *characters, CFIndex count, CGGlyph *glyphs);

static inline bool KTCoreTextIsFiniteRect(CGRect rect)
{
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
           isfinite(rect.size.width) && isfinite(rect.size.height);
}

static inline bool KTCoreTextIsFiniteTransform(CGAffineTransform t)
{
    return isfinite(t.a) && isfinite(t.b) && isfinite(t.c) &&
           isfinite(t.d) && isfinite(t.tx) && isfinite(t.ty);
}

// Returns CGRectNull when a valid run has no visible ink glyphs (so callers
// unioning multiple runs do not pull origin toward zero). Sets *outValid to
// false on invalid arguments or non-finite transforms.
__attribute__((visibility("hidden")))
CGRect KTCoreTextRunImageBounds(CTRunRef run, const CGAffineTransform *textMatrix,
                                CFRange range, bool *outValid);

CFIndex KTCoreTextDictionaryGetIndex(CFDictionaryRef dictionary,
                                    CFStringRef key);
CGFloat KTCoreTextDictionaryGetFloat(CFDictionaryRef dictionary,
                                     CFStringRef key);
void KTCoreTextDictionarySetIndex(CFMutableDictionaryRef dictionary,
                                  CFStringRef key, CFIndex value);
void KTCoreTextDictionarySetFloat(CFMutableDictionaryRef dictionary,
                                  CFStringRef key, CGFloat value);

// The text a CTUniCharProviderCallback supplies, with the attributes of each
// piece, as an immutable attributed string; every piece is handed to dispose
// (when given) once it has been copied. NULL without a provider.
__attribute__((visibility("hidden")))
CFAttributedStringRef KTCoreTextCreateAttributedStringWithProvider(CTUniCharProviderCallback provider,
                                                                  CTUniCharDisposeCallback dispose,
                                                                  void *refCon);

// Private CoreText interface, not installed with the SDK headers. The signature is that of the open WebKit CoreTextSPI.h;
// the semantics are a GUESS (rung 6): one advance per glyph, unsummed.
typedef uint32_t CGFontRenderingStyle;
void CTFontGetUnsummedAdvancesForGlyphsAndStyle(CTFontRef font, CTFontOrientation orientation, CGFontRenderingStyle style,
                                                const CGGlyph *glyphs, CGSize *advances, CFIndex count);
