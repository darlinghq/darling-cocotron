#include "KTEmojiPresentation.h"
#import "KTFrameInternal.h"
#import <CoreText/CTTextTab.h>
#import <Foundation/NSObjCRuntime.h>
#import <CoreText/CTLine.h>
#import <CoreText/CTRun.h>
#import <CoreText/CTParagraphStyle.h>
#import <CoreText/CTStringAttributes.h>
#import "KTCoreTextInternal.h"
#include "KTDefaultIgnorables.h"
#include "KTBidi.h"
#import "KTShaper.h"
#include <unicode/ubidi.h>
#include <unicode/uchar.h>
#include <unicode/uscript.h>
#include <unicode/utf16.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <CoreFoundation/CFRuntime.h>
#include "darling-ustring.h"
#include <pthread.h>

struct KTCoreTextObject {
    CFRuntimeBase base;
    CFDictionaryRef storage;
};

void KTCoreTextFinalizeObject(CFTypeRef value) {
    const struct KTCoreTextObject *object = value;
    if (object->storage != NULL)
        CFRelease(object->storage);
}

static const CFRuntimeClass lineClass = {
    0, "CTLine", NULL, NULL, KTCoreTextFinalizeObject, NULL, NULL, NULL, NULL,
};
static const CFRuntimeClass runClass = {
    0, "CTRun", NULL, NULL, KTCoreTextFinalizeObject, NULL, NULL, NULL, NULL,
};
static CFTypeID lineTypeID, runTypeID;
static pthread_once_t registerObjectsOnce = PTHREAD_ONCE_INIT;

static void registerCoreTextObjects(void) {
    lineTypeID = _CFRuntimeRegisterClass(&lineClass);
    runTypeID = _CFRuntimeRegisterClass(&runClass);
}

CFTypeID KTCoreTextRunGetTypeID(void) {
    pthread_once(&registerObjectsOnce, registerCoreTextObjects);
    return runTypeID;
}

CFDictionaryRef KTCoreTextObjectDictionary(CFTypeRef value) {
    return value == NULL ? NULL : ((const struct KTCoreTextObject *)value)->storage;
}

CFTypeRef KTCoreTextCreateObject(CFTypeID type, CFDictionaryRef storage) {
    struct KTCoreTextObject *object = (struct KTCoreTextObject *)
            _CFRuntimeCreateInstance(kCFAllocatorDefault, type,
                    sizeof(*object) - sizeof(CFRuntimeBase), NULL);
    if (object == NULL)
        return NULL;
    object->storage = CFRetain(storage);
    return object;
}

const CFStringRef KTLineAttributedStringKey = CFSTR("KTLineAttributedString");
const CFStringRef KTLineRunsKey = CFSTR("KTLineRuns");
const CFStringRef KTLineRangeLocationKey = CFSTR("KTLineRangeLocation");
const CFStringRef KTLineRangeLengthKey = CFSTR("KTLineRangeLength");
const CFStringRef KTLineWidthKey = CFSTR("KTLineWidth");
const CFStringRef KTLineAscentKey = CFSTR("KTLineAscent");
const CFStringRef KTLineDescentKey = CFSTR("KTLineDescent");
const CFStringRef KTLineLeadingKey = CFSTR("KTLineLeading");
// The paragraph level of a line that was ordered by the bidirectional algorithm; other lines have none.
const CFStringRef KTLineBaseLevelKey = CFSTR("KTLineBaseLevel");

const CFStringRef KTRunAttributesKey = CFSTR("KTRunAttributes");
const CFStringRef KTRunGlyphsKey = CFSTR("KTRunGlyphs");
const CFStringRef KTRunPositionsKey = CFSTR("KTRunPositions");
const CFStringRef KTRunAdvancesKey = CFSTR("KTRunAdvances");
const CFStringRef KTRunIndicesKey = CFSTR("KTRunIndices");
const CFStringRef KTRunRangeLocationKey = CFSTR("KTRunRangeLocation");
const CFStringRef KTRunRangeLengthKey = CFSTR("KTRunRangeLength");
const CFStringRef KTRunGlyphCountKey = CFSTR("KTRunGlyphCount");
const CFStringRef KTRunWidthKey = CFSTR("KTRunWidth");
const CFStringRef KTRunAscentKey = CFSTR("KTRunAscent");
const CFStringRef KTRunDescentKey = CFSTR("KTRunDescent");
const CFStringRef KTRunLeadingKey = CFSTR("KTRunLeading");
const CFStringRef KTRunStatusKey = CFSTR("KTRunStatus");

CFIndex KTCoreTextDictionaryGetIndex(CFDictionaryRef dictionary,
                                    CFStringRef key)
{
    CFIndex value = 0;
    CFNumberRef number = CFDictionaryGetValue(dictionary, key);
    if (number != NULL)
        CFNumberGetValue(number, kCFNumberCFIndexType, &value);
    return value;
}

CGFloat KTCoreTextDictionaryGetFloat(CFDictionaryRef dictionary,
                                     CFStringRef key)
{
    CGFloat value = 0;
    CFNumberRef number = CFDictionaryGetValue(dictionary, key);
    if (number != NULL)
        CFNumberGetValue(number, kCFNumberCGFloatType, &value);
    return value;
}

void KTCoreTextDictionarySetIndex(CFMutableDictionaryRef dictionary,
                                  CFStringRef key, CFIndex value)
{
    CFNumberRef number = CFNumberCreate(kCFAllocatorDefault,
                                        kCFNumberCFIndexType, &value);
    CFDictionarySetValue(dictionary, key, number);
    CFRelease(number);
}

void KTCoreTextDictionarySetFloat(CFMutableDictionaryRef dictionary,
                                  CFStringRef key, CGFloat value)
{
    CFNumberRef number = CFNumberCreate(kCFAllocatorDefault,
                                        kCFNumberCGFloatType, &value);
    CFDictionarySetValue(dictionary, key, number);
    CFRelease(number);
}

// Line and paragraph separators end a line. Whatever glyph the font maps them to, they are drawn as its blank space glyph
// (never as the missing glyph box), are never kerned, and do not push their run onto the per-cluster path as a missing glyph
// would. How much room they take is in separatorTakesSpaceAdvance().
static bool isLineSeparator(UniChar character)
{
    return (character >= 0x000A && character <= 0x000D) || character == 0x0085 ||
           character == 0x2028 || character == 0x2029;
}

#if !defined(__ppc__) && !defined(__ppc64__)
extern uint32_t dyld_get_program_sdk_version(void);
#endif

// QUIRK: the room a line separator takes in a CTLine differs between macOS versions.
// - Mac OS X 10.14.4: LF and CR have the advance of the font's space and count as trailing whitespace ("ab\n" in Menlo
//   12 is 21.674 wide with 7.225 of trailing whitespace; CR LF adds two spaces). U+000B, U+000C, U+0085, U+2028 and U+2029
//   take no room. U+2028 and U+2029 get a run of their own when the font has no glyph for them (Menlo) and stay in the run
//   when it has one (Helvetica).
// - macOS 26.7.3: every separator takes no room and stays in its run ("ab\n" is 14.449 wide, no trailing whitespace).
// Evidence: black-box CTLine calls on both systems (tier 2), Menlo and Helvetica 12. Neither system changed its answer
// with the SDK the probe was linked against (10.6, 10.14, 26), so the split by linked SDK is ours: programs linked against
// the 10.14 SDK or older (or recording no SDK at all) get the 10.14 behaviour, later ones that of macOS 26. The cutoff
// between 10.14 and 10.15 is a guess; the macOS version that changed the behaviour was not observed.
// Test: tests/coretext-line-separator-advance.m (built against the 10.14 and the 26 SDK)
static bool lineSeparatorsHaveMojaveMetrics(void)
{
    static int mojave = -1; // computed once; every thread computes the same value

#if defined(__ppc__) || defined(__ppc64__)
    // a PowerPC program was built against an SDK of Mac OS X 10.5 or older
    mojave = 1;
#else
    if (mojave < 0)
        mojave = dyld_get_program_sdk_version() < 0x000a0f00;
#endif
    return mojave != 0;
}

// Whether a separator keeps the advance of the space glyph it is drawn with; the others take no room.
static bool separatorTakesSpaceAdvance(UniChar character)
{
    return (character == 0x000A || character == 0x000D) && lineSeparatorsHaveMojaveMetrics();
}

// Whether a separator the font has no glyph for gets a run of its own (still blank and without advance).
static bool separatorTakesOwnRunWithoutGlyph(UniChar character)
{
    return (character == 0x2028 || character == 0x2029) && lineSeparatorsHaveMojaveMetrics();
}

#define KT_RUN_STACK_CAP 128

static inline bool isPrintableASCII(UniChar c)
{
    return c >= 0x20 && c < 0x7F;
}

// The room that kerning or tracking adds after each glyph. Tracking replaces kerning, also when it is 0.
static CGFloat glyphSpacing(CFDictionaryRef attributes)
{
    bool tracked = CFDictionaryGetValue(attributes, kCTTrackingAttributeName) != NULL;
    return KTCoreTextDictionaryGetFloat(attributes, tracked ? kCTTrackingAttributeName : kCTKernAttributeName);
}

static CFDictionaryRef createRunWithGlyphs(CFAttributedStringRef attributedString,
                                           CFDictionaryRef attributes,
                                           CTFontRef font,
                                           CFRange range,
                                           const UniChar *characters,
                                           const CGGlyph *preGlyphs,
                                           CGFloat *linePosition)
{
    if (attributes == NULL || font == NULL || range.length <= 0 ||
        characters == NULL || preGlyphs == NULL)
        return NULL;

    size_t count = (size_t)range.length;
    if (count > SIZE_MAX / sizeof(CGGlyph) ||
        count > SIZE_MAX / sizeof(CGPoint) ||
        count > SIZE_MAX / sizeof(CGSize) ||
        count > SIZE_MAX / sizeof(CFIndex))
        return NULL;

    bool allPrintableASCII = true;
    bool needsBlank = false;
    bool hasDeleted = false;
    bool hasZeroAdvance = false;
    for (size_t index = 0; index < count; ++index) {
        UniChar c = characters[index];
        if (!isPrintableASCII(c)) {
            allPrintableASCII = false;
            if (c == '\t' || isLineSeparator(c)) {
                needsBlank = true;
                if (!separatorTakesSpaceAdvance(c))
                    hasZeroAdvance = true;
            } else if (KTIsZeroWidthBlankCharacter(c)) {
                needsBlank = true;
                hasZeroAdvance = true;
            } else if (KTIsDeletedCharacter(c)) {
                hasDeleted = true;
                hasZeroAdvance = true;
            }
        }
    }

    CGGlyph stackGlyphs[KT_RUN_STACK_CAP];
    CGPoint stackPositions[KT_RUN_STACK_CAP];
    CGSize stackAdvances[KT_RUN_STACK_CAP];
    CFIndex stackIndices[KT_RUN_STACK_CAP];
    CGGlyph *heapGlyphs = NULL;
    CGPoint *heapPositions = NULL;
    CGSize *heapAdvances = NULL;
    CFIndex *heapIndices = NULL;

    CGPoint *positions = stackPositions;
    CGSize *advances = stackAdvances;
    CFIndex *indices = stackIndices;
    if (count > KT_RUN_STACK_CAP) {
        heapPositions = malloc(count * sizeof(*heapPositions));
        heapAdvances = malloc(count * sizeof(*heapAdvances));
        heapIndices = malloc(count * sizeof(*heapIndices));
        if (heapPositions == NULL || heapAdvances == NULL || heapIndices == NULL) {
            free(heapPositions);
            free(heapAdvances);
            free(heapIndices);
            return NULL;
        }
        positions = heapPositions;
        advances = heapAdvances;
        indices = heapIndices;
    }

    CGGlyph *glyphs = NULL;
    const CGGlyph *activeGlyphs = preGlyphs;
    if (needsBlank || hasDeleted) {
        if (count > KT_RUN_STACK_CAP) {
            heapGlyphs = malloc(count * sizeof(*heapGlyphs));
            if (heapGlyphs == NULL) {
                free(heapPositions);
                free(heapAdvances);
                free(heapIndices);
                return NULL;
            }
            glyphs = heapGlyphs;
        } else {
            glyphs = stackGlyphs;
        }
        memcpy(glyphs, preGlyphs, count * sizeof(*glyphs));
        CGGlyph blank = 0;
        if (needsBlank) {
            // A separator or zero-width blank is drawn as the space glyph (blank, not the missing glyph box).
            UniChar space = ' ';
            CTFontGetGlyphsForCharacters(font, &space, &blank, 1);
        }
        for (size_t index = 0; index < count; ++index) {
            if (characters[index] == '\t' || isLineSeparator(characters[index]) ||
                    KTIsZeroWidthBlankCharacter(characters[index]))
                glyphs[index] = blank;
            else if (KTIsDeletedCharacter(characters[index]))
                glyphs[index] = KT_DELETED_GLYPH;
        }
        activeGlyphs = glyphs;
    }

    CTFontGetAdvancesForGlyphs(font, kCTFontOrientationDefault, activeGlyphs,
                               advances, range.length);
    if (hasZeroAdvance) {
        for (size_t index = 0; index < count; ++index)
            if (characters[index] == '\t' ||
                (isLineSeparator(characters[index]) && !separatorTakesSpaceAdvance(characters[index])) ||
                KTIsDefaultIgnorableCharacter(characters[index]))
                advances[index] = CGSizeZero;
    }

    // A mark gets none: it is reset below, and its base keeps the spacing of the cluster.
    CGFloat spacing = glyphSpacing(attributes);
    if (spacing != 0) {
        for (size_t index = 0; index < count; ++index)
            if (characters[index] != '\t' && !KTIsDefaultIgnorableCharacter(characters[index]))
                advances[index].width += spacing;
    }

    // Pair kerning applies unless the kerning of the run is 0, which switches it off.
    bool pairKerning = CFDictionaryGetValue(attributes, kCTKernAttributeName) == NULL ||
            KTCoreTextDictionaryGetFloat(attributes, kCTKernAttributeName) != 0;
    CFIndex previousBase = -1;
    CGFloat runWidth = 0;
    if (allPrintableASCII) {
        for (CFIndex index = 0; index < range.length; ++index) {
            if (pairKerning && previousBase >= 0) {
                CGFloat kerning = KTFontGetPairKerning(font, activeGlyphs[previousBase], activeGlyphs[index]);
                advances[previousBase].width += kerning;
                runWidth += kerning;
            }
            positions[index] = CGPointMake(*linePosition + runWidth, 0);
            indices[index] = range.location + index;
            runWidth += advances[index].width;
            previousBase = index;
        }
    } else {
        CFStringRef string = CFAttributedStringGetString(attributedString);
        bool prefixPrintableASCII = true;
        for (CFIndex index = 0; index < range.length; ++index) {
            UniChar c = characters[index];
            CFIndex characterIndex = range.location + index;
            bool isCombiningContinuation = false;
            CFIndex baseLocation = characterIndex;
            if (!isPrintableASCII(c))
                prefixPrintableASCII = false;
            if (index > 0 && !prefixPrintableASCII) {
                CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(
                        string, characterIndex);
                // U+034F joins the letters around it into one composed sequence, but CoreText still sets the letter after it
                // beside the one before (tests/coretext-default-ignorables.m).
                bool joined = characters[index - 1] == 0x034F &&
                        !CFCharacterSetIsCharacterMember(CFCharacterSetGetPredefined(kCFCharacterSetNonBase), c);
                if (!joined && cluster.location >= range.location &&
                    cluster.location < characterIndex) {
                    isCombiningContinuation = true;
                    baseLocation = cluster.location;
                }
            }
            if (isCombiningContinuation) {
                CFIndex baseIndex = baseLocation - range.location;
                positions[index] = positions[baseIndex];
                advances[index] = CGSizeZero;
                indices[index] = baseLocation;
            } else {
                bool separator = isLineSeparator(c);
                bool ignorable = KTIsDefaultIgnorableCharacter(c);
                if (pairKerning && previousBase >= 0 && !separator && !ignorable) {
                    CGFloat kerning = KTFontGetPairKerning(font, activeGlyphs[previousBase], activeGlyphs[index]);
                    advances[previousBase].width += kerning;
                    runWidth += kerning;
                }
                positions[index] = CGPointMake(*linePosition + runWidth, 0);
                indices[index] = characterIndex;
                runWidth += advances[index].width;
                // Pairs kern across an ignorable character as if it were not there.
                if (!ignorable)
                    previousBase = separator ? -1 : index;
            }
        }
    }
    *linePosition += runWidth;

    // Deleted characters leave no glyph, except one that starts the run.
    size_t glyphCount = count;
    if (hasDeleted) {
        glyphCount = 0;
        for (size_t index = 0; index < count; ++index) {
            if (glyphCount > 0 && KTIsDeletedCharacter(characters[index]))
                continue;
            glyphs[glyphCount] = glyphs[index];
            positions[glyphCount] = positions[index];
            advances[glyphCount] = advances[index];
            indices[glyphCount] = indices[index];
            ++glyphCount;
        }
    }

    CFMutableDictionaryRef run = CFDictionaryCreateMutable(
            kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef runAttributes = CFDictionaryCreateMutableCopy(
            kCFAllocatorDefault, 0, attributes);
    CFDictionarySetValue(runAttributes, kCTFontAttributeName, font);
    CFDictionarySetValue(run, KTRunAttributesKey, runAttributes);
    CFRelease(runAttributes);

    CFDataRef data = CFDataCreate(kCFAllocatorDefault,
                                  (const UInt8 *)activeGlyphs,
                                  glyphCount * sizeof(*activeGlyphs));
    CFDictionarySetValue(run, KTRunGlyphsKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)positions,
                        glyphCount * sizeof(*positions));
    CFDictionarySetValue(run, KTRunPositionsKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)advances,
                        glyphCount * sizeof(*advances));
    CFDictionarySetValue(run, KTRunAdvancesKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)indices,
                        glyphCount * sizeof(*indices));
    CFDictionarySetValue(run, KTRunIndicesKey, data);
    CFRelease(data);

    KTCoreTextDictionarySetIndex(run, KTRunRangeLocationKey, range.location);
    KTCoreTextDictionarySetIndex(run, KTRunRangeLengthKey, range.length);
    KTCoreTextDictionarySetIndex(run, KTRunGlyphCountKey, glyphCount);
    KTCoreTextDictionarySetFloat(run, KTRunWidthKey, runWidth);
    KTCoreTextDictionarySetFloat(run, KTRunAscentKey, CTFontGetAscent(font));
    KTCoreTextDictionarySetFloat(run, KTRunDescentKey, CTFontGetDescent(font));
    KTCoreTextDictionarySetFloat(run, KTRunLeadingKey, CTFontGetLeading(font));

    free(heapGlyphs);
    free(heapPositions);
    free(heapAdvances);
    free(heapIndices);
    return run;
}

static CTFontRef fontForAttributes(CFDictionaryRef attributes)
{
    CTFontRef font = (CTFontRef)CFDictionaryGetValue(attributes,
                                                     kCTFontAttributeName);
    if (font == NULL)
        font = (CTFontRef)CFDictionaryGetValue(attributes,
                                               CFSTR("NSFontAttributeName"));
    return font;
}

enum {
    kRunFlagNone = 0,
    kRunFlagCluster = 1,   // a composed character sequence the font lacks a glyph for: a cluster run with a fallback font
    kRunFlagSeparator = 2, // a tab or a separator alone in an ordinary run
};

// Marks the characters of `range` that need a run of their own: every unit of a composed character sequence the font has no
// glyph for (the cluster run picks a fallback font; a base with a combining mark the font has stays in the run, as on macOS
// 26.7.3 and 10.14.4), and the separators of separatorTakesOwnRunWithoutGlyph(). Other separators never do, even inside a
// \r\n sequence. Returns NULL when there are none, or on failure. If the returned pointer differs from stackFlags, the
// caller frees it.
static inline unsigned char *allocClusterFlags(unsigned char **flags,
                                               size_t count,
                                               unsigned char *stackFlags,
                                               size_t stackCap)
{
    if (*flags != NULL)
        return *flags;
    if (count <= stackCap) {
        memset(stackFlags, 0, count * sizeof(*stackFlags));
        *flags = stackFlags;
    } else {
        *flags = calloc(count, sizeof(**flags));
    }
    return *flags;
}

static unsigned char *scanClusterRunFlags(CFStringRef string,
                                          CFRange range,
                                          const UniChar *characters,
                                          const CGGlyph *glyphs,
                                          unsigned char *stackFlags,
                                          size_t stackCap)
{
    if (range.length <= 0 || characters == NULL || glyphs == NULL)
        return NULL;

    size_t count = (size_t)range.length;
    unsigned char *flags = NULL;
    for (CFIndex index = 0; index < range.length; ++index) {
        UniChar c = characters[index];
        if (c == '\t' || isLineSeparator(c)) {
            if (c == '\t' || (glyphs[index] == 0 && separatorTakesOwnRunWithoutGlyph(c))) {
                if (allocClusterFlags(&flags, count, stackFlags, stackCap) == NULL)
                    return NULL;
                flags[index] = kRunFlagSeparator;
            }
            continue;
        }
        // A missing glyph for an ignorable character asks for no fallback font. The text and emoji variation selectors
        // do: they can change which font the whole sequence needs (as for U+FE0F on macOS 26.7.3, but not U+FE00).
        bool selector = c == 0xFE0E || c == 0xFE0F;
        // An emoji may take another font than one that has a glyph for it, and so may what U+FE0F makes one, such as U+00A9.
        if ((glyphs[index] == 0 && (selector || !KTIsDefaultIgnorableCharacter(c))) ||
            (c >= 0x2300 && c < 0xD800 && KTHasEmojiPresentation(characters, range.length, index)) ||
            (c == 0xFE0F && index > 0 && KTHasEmojiPresentation(characters, range.length, index - 1))) {
            if (allocClusterFlags(&flags, count, stackFlags, stackCap) == NULL)
                return NULL;
            CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(
                    string, range.location + index);
            CFIndex from = MAX(cluster.location, range.location) - range.location;
            CFIndex to = MIN(cluster.location + cluster.length, range.location + range.length) - range.location;
            for (CFIndex mark = from; mark < to; ++mark)
                flags[mark] = kRunFlagCluster;
        }
    }
    return flags;
}

// Set in the run of a sequence that a font shows as pictures (emoji).
static const CFStringRef kRunPicturesKey = CFSTR("KTRunPictures");

static CFDictionaryRef createClusterRun(
        CFAttributedStringRef attributedString, CFDictionaryRef attributes,
        CFRange sourceRange, CTFontRef baseFont, CGFloat *linePosition)
{
    CFStringRef source = CFAttributedStringGetString(attributedString);
    CFStringRef substring = CFStringCreateWithSubstring(kCFAllocatorDefault,
                                                        source, sourceRange);
    if (substring == NULL)
        return NULL;
    CFMutableStringRef normalized = CFStringCreateMutableCopy(
            kCFAllocatorDefault, 0, substring);
    CFRelease(substring);
    if (normalized == NULL)
        return NULL;
    CFStringNormalize(normalized, kCFStringNormalizationFormC);

    CFIndex characterCount = CFStringGetLength(normalized);
    size_t count = (size_t)characterCount;
    UniChar *characters = calloc(count, sizeof(*characters));
    CGGlyph *mappedGlyphs = calloc(count, sizeof(*mappedGlyphs));
    CGGlyph *glyphs = calloc(count, sizeof(*glyphs));
    CGPoint *positions = calloc(count, sizeof(*positions));
    CGSize *advances = calloc(count, sizeof(*advances));
    CFIndex *indices = calloc(count, sizeof(*indices));
    if (characterCount <= 0 || characters == NULL || mappedGlyphs == NULL ||
        glyphs == NULL || positions == NULL || advances == NULL ||
        indices == NULL) {
        free(characters);
        free(mappedGlyphs);
        free(glyphs);
        free(positions);
        free(advances);
        free(indices);
        CFRelease(normalized);
        return NULL;
    }

    CFStringGetCharacters(normalized, CFRangeMake(0, characterCount),
                          characters);
    bool baseCovers = CTFontGetGlyphsForCharacters(
            baseFont, characters, mappedGlyphs, characterCount);
    CTFontRef selectedFont = baseFont;
    CTFontRef fallbackFont = NULL;
    if (!baseCovers || KTHasEmojiPresentation(characters, characterCount, 0)) {
        fallbackFont = CTFontCreateForString(
                baseFont, normalized, CFRangeMake(0, characterCount));
        if (fallbackFont != NULL) {
            selectedFont = fallbackFont;
            memset(mappedGlyphs, 0, count * sizeof(*mappedGlyphs));
            CTFontGetGlyphsForCharacters(selectedFont, characters,
                                         mappedGlyphs, characterCount);
        }
    }

    CFIndex glyphCount = KTFontGetPictureGlyphs(selectedFont, characters, characterCount, glyphs);
    bool pictures = glyphCount > 0;
    for (CFIndex index = 0; index < glyphCount; ++index)
        indices[index] = sourceRange.location;
    for (CFIndex index = 0; !pictures && index < characterCount; ++index) {
        bool ignorable = KTIsDefaultIgnorableCharacter(characters[index]);
        if (ignorable && glyphCount > 0)
            continue;
        glyphs[glyphCount] = ignorable ? KT_DELETED_GLYPH : mappedGlyphs[index];
        indices[glyphCount] = sourceRange.location;
        if (characters[index] >= 0xD800 && characters[index] <= 0xDBFF &&
            index + 1 < characterCount && characters[index + 1] >= 0xDC00 &&
            characters[index + 1] <= 0xDFFF)
            ++index;
        ++glyphCount;
    }

    CTFontGetAdvancesForGlyphs(selectedFont, kCTFontOrientationDefault,
                               glyphs, advances, glyphCount);
    CGFloat spacing = glyphSpacing(attributes);
    CGFloat runWidth = 0;
    for (CFIndex index = 0; index < glyphCount; ++index) {
        // Pictures without one for the whole sequence stand side by side, not on top of each other as marks do.
        positions[index] = CGPointMake(*linePosition + (pictures ? runWidth : 0), 0);
        if (glyphs[index] == KT_DELETED_GLYPH)
            advances[index] = CGSizeZero;
        else
            advances[index].width += spacing;
        if (index == 0 || pictures)
            runWidth += advances[index].width;
        else
            advances[index] = CGSizeZero;
    }
    *linePosition += runWidth;

    CFMutableDictionaryRef run = CFDictionaryCreateMutable(
            kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef runAttributes = CFDictionaryCreateMutableCopy(
            kCFAllocatorDefault, 0, attributes);
    CFDictionarySetValue(runAttributes, kCTFontAttributeName, selectedFont);
    CFDictionarySetValue(run, KTRunAttributesKey, runAttributes);
    CFRelease(runAttributes);

    CFDataRef data = CFDataCreate(kCFAllocatorDefault,
                                  (const UInt8 *)glyphs,
                                  (CFIndex)(glyphCount * sizeof(*glyphs)));
    CFDictionarySetValue(run, KTRunGlyphsKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)positions,
                        (CFIndex)(glyphCount * sizeof(*positions)));
    CFDictionarySetValue(run, KTRunPositionsKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)advances,
                        (CFIndex)(glyphCount * sizeof(*advances)));
    CFDictionarySetValue(run, KTRunAdvancesKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)indices,
                        (CFIndex)(glyphCount * sizeof(*indices)));
    CFDictionarySetValue(run, KTRunIndicesKey, data);
    CFRelease(data);

    KTCoreTextDictionarySetIndex(run, KTRunRangeLocationKey,
                                 sourceRange.location);
    KTCoreTextDictionarySetIndex(run, KTRunRangeLengthKey,
                                 sourceRange.length);
    KTCoreTextDictionarySetIndex(run, KTRunGlyphCountKey, glyphCount);
    KTCoreTextDictionarySetFloat(run, KTRunWidthKey, runWidth);
    if (pictures)
        CFDictionarySetValue(run, kRunPicturesKey, kCFBooleanTrue);
    KTCoreTextDictionarySetFloat(run, KTRunAscentKey,
                                 CTFontGetAscent(selectedFont));
    KTCoreTextDictionarySetFloat(run, KTRunDescentKey,
                                 CTFontGetDescent(selectedFont));
    KTCoreTextDictionarySetFloat(run, KTRunLeadingKey,
                                 CTFontGetLeading(selectedFont));

    if (fallbackFont != NULL)
        CFRelease(fallbackFont);
    free(characters);
    free(mappedGlyphs);
    free(glyphs);
    free(positions);
    free(advances);
    free(indices);
    CFRelease(normalized);
    return run;
}

static bool appendRun(CFMutableArrayRef runs, CFDictionaryRef run,
                      CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    if (run == NULL)
        return false;
    CFTypeRef object = KTCoreTextCreateObject(KTCoreTextRunGetTypeID(), run);
    if (object == NULL) {
        CFRelease(run);
        return false;
    }
    CFArrayAppendValue(runs, object);
    CFRelease(object);
    *ascent = MAX(*ascent, KTCoreTextDictionaryGetFloat(run,
                                                        KTRunAscentKey));
    *descent = MAX(*descent, KTCoreTextDictionaryGetFloat(run,
                                                          KTRunDescentKey));
    *leading = MAX(*leading, KTCoreTextDictionaryGetFloat(run,
                                                          KTRunLeadingKey));
    CFRelease(run);
    return true;
}

// Set in a run made of several of those: its glyph arrays are mutable and its own, so more can be added.
static const CFStringRef kRunMergedKey = CFSTR("KTRunMerged");

// Replaces the last run by a copy of it that further glyphs can be added to.
static CFMutableDictionaryRef makeLastRunMutable(CFMutableArrayRef runs, CFDictionaryRef last)
{
    CFMutableDictionaryRef copy = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, last);
    const CFStringRef arrays[] = { KTRunGlyphsKey, KTRunPositionsKey, KTRunAdvancesKey, KTRunIndicesKey };
    for (size_t i = 0; i < sizeof(arrays) / sizeof(arrays[0]); i++) {
        CFMutableDataRef data = CFDataCreateMutableCopy(kCFAllocatorDefault, 0, CFDictionaryGetValue(last, arrays[i]));
        CFDictionarySetValue(copy, arrays[i], data);
        CFRelease(data);
    }
    CFDictionarySetValue(copy, kRunMergedKey, kCFBooleanTrue);
    CFTypeRef object = KTCoreTextCreateObject(KTCoreTextRunGetTypeID(), copy);
    CFArraySetValueAtIndex(runs, CFArrayGetCount(runs) - 1, object);
    CFRelease(object);
    CFRelease(copy); // the run object keeps it
    return copy;
}

// As appendRun(), for the run of a cluster. Pictures that follow one another in one font, with the same attributes, are
// one run, as emoji are on macOS (black-box observation of CTLineGetGlyphRuns on macOS 27; test:
// tests/coretext-emoji-font-identity.m).
static bool appendClusterRun(CFMutableArrayRef runs, CFDictionaryRef run,
                             CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    CFIndex count = CFArrayGetCount(runs);
    CFDictionaryRef last = count > 0 ? KTCoreTextObjectDictionary(CFArrayGetValueAtIndex(runs, count - 1)) : NULL;
    if (run == NULL || last == NULL || CFDictionaryGetValue(run, kRunPicturesKey) == NULL ||
        CFDictionaryGetValue(last, kRunPicturesKey) == NULL ||
        KTCoreTextDictionaryGetIndex(last, KTRunRangeLocationKey) +
                        KTCoreTextDictionaryGetIndex(last, KTRunRangeLengthKey) !=
                KTCoreTextDictionaryGetIndex(run, KTRunRangeLocationKey) ||
        !CFEqual(CFDictionaryGetValue(last, KTRunAttributesKey), CFDictionaryGetValue(run, KTRunAttributesKey)))
        return appendRun(runs, run, ascent, descent, leading);

    CFMutableDictionaryRef both = CFDictionaryGetValue(last, kRunMergedKey) != NULL
            ? (CFMutableDictionaryRef) last : makeLastRunMutable(runs, last);
    const CFStringRef arrays[] = { KTRunGlyphsKey, KTRunPositionsKey, KTRunAdvancesKey, KTRunIndicesKey };
    for (size_t i = 0; i < sizeof(arrays) / sizeof(arrays[0]); i++) {
        CFDataRef added = CFDictionaryGetValue(run, arrays[i]);
        CFDataAppendBytes((CFMutableDataRef) CFDictionaryGetValue(both, arrays[i]), CFDataGetBytePtr(added),
                          CFDataGetLength(added));
    }
    const CFStringRef counts[] = { KTRunRangeLengthKey, KTRunGlyphCountKey };
    for (size_t i = 0; i < sizeof(counts) / sizeof(counts[0]); i++)
        KTCoreTextDictionarySetIndex(both, counts[i], KTCoreTextDictionaryGetIndex(both, counts[i]) +
                                                              KTCoreTextDictionaryGetIndex(run, counts[i]));
    KTCoreTextDictionarySetFloat(both, KTRunWidthKey, KTCoreTextDictionaryGetFloat(both, KTRunWidthKey) +
                                                              KTCoreTextDictionaryGetFloat(run, KTRunWidthKey));
    *ascent = MAX(*ascent, KTCoreTextDictionaryGetFloat(run, KTRunAscentKey));
    *descent = MAX(*descent, KTCoreTextDictionaryGetFloat(run, KTRunDescentKey));
    *leading = MAX(*leading, KTCoreTextDictionaryGetFloat(run, KTRunLeadingKey));
    CFRelease(run);
    return true;
}

static int lineBaseLevel(CTLineRef line);

CFTypeID CTLineGetTypeID(void)
{
    pthread_once(&registerObjectsOnce, registerCoreTextObjects);
    return lineTypeID;
}

static CFRange clippedStringRange(CFRange range, CFIndex start, CFIndex end)
{
    if (start < 0 || end < start || range.location < 0 ||
        range.length <= 0 || range.location > end)
        return CFRangeMake(start, 0);
    CFIndex limit = range.length > end - range.location
            ? end : range.location + range.length;
    CFIndex location = MAX(start, range.location);
    return CFRangeMake(location, limit > location ? limit - location : 0);
}

// Wraps already built runs into a line object. The string range is the range of `string` the line stands for.
static CTLineRef createLineObject(CFAttributedStringRef string, CFRange range, CFArrayRef runs,
                                  CGFloat width, CGFloat ascent, CGFloat descent, CGFloat leading)
{
    CFMutableDictionaryRef line = CFDictionaryCreateMutable(
            kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks);
    if (line == NULL)
        return NULL;
    CFDictionarySetValue(line, KTLineAttributedStringKey, string);
    CFDictionarySetValue(line, KTLineRunsKey, runs);
    KTCoreTextDictionarySetIndex(line, KTLineRangeLocationKey, range.location);
    KTCoreTextDictionarySetIndex(line, KTLineRangeLengthKey, range.length);
    KTCoreTextDictionarySetFloat(line, KTLineWidthKey, width);
    KTCoreTextDictionarySetFloat(line, KTLineAscentKey, ascent);
    KTCoreTextDictionarySetFloat(line, KTLineDescentKey, descent);
    KTCoreTextDictionarySetFloat(line, KTLineLeadingKey, leading);
    CTLineRef result = (CTLineRef)KTCoreTextCreateObject(CTLineGetTypeID(), line);
    CFRelease(line);
    return result;
}

// Appends the runs of a range of the string, one after the other in the order of the string. The characters of a
// right-to-left range that have a mirror image are replaced by it.
// Where the pen was when a shaped run was made. Its glyphs are already in the order they are shown in.
static const CFStringRef KTRunShapedOriginKey = CFSTR("KTRunShapedOrigin");

typedef struct {
    CFMutableArrayRef runs;
    CFDictionaryRef attributes;
    bool rightToLeft;
    CGFloat *linePosition, *ascent, *descent, *leading;
} ShapedRunContext;

static bool appendShapedSpan(void *info, const KTShapedSpan *span)
{
    ShapedRunContext *context = info;
    CFIndex count = span->count;
    CGPoint *positions = malloc((size_t) count * sizeof(*positions) + 1);
    CFMutableDictionaryRef run = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
                                                           &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef runAttributes = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, context->attributes);
    if (positions == NULL || run == NULL || runAttributes == NULL) {
        free(positions);
        if (run != NULL)
            CFRelease(run);
        if (runAttributes != NULL)
            CFRelease(runAttributes);
        return false;
    }
    for (CFIndex i = 0; i < count; ++i)
        positions[i] = CGPointMake(*context->linePosition + span->positions[i].x, span->positions[i].y);

    CFDictionarySetValue(runAttributes, kCTFontAttributeName, span->font);
    CFDictionarySetValue(run, KTRunAttributesKey, runAttributes);
    CFRelease(runAttributes);
    const CFStringRef keys[] = { KTRunGlyphsKey, KTRunPositionsKey, KTRunAdvancesKey, KTRunIndicesKey };
    const void *bytes[] = { span->glyphs, positions, span->advances, span->indices };
    const size_t sizes[] = { sizeof(*span->glyphs), sizeof(*positions), sizeof(*span->advances), sizeof(*span->indices) };
    for (int k = 0; k < 4; ++k) {
        CFDataRef data = CFDataCreate(kCFAllocatorDefault, bytes[k], count * sizes[k]);
        CFDictionarySetValue(run, keys[k], data);
        CFRelease(data);
    }
    free(positions);
    KTCoreTextDictionarySetIndex(run, KTRunRangeLocationKey, span->range.location);
    KTCoreTextDictionarySetIndex(run, KTRunRangeLengthKey, span->range.length);
    KTCoreTextDictionarySetIndex(run, KTRunGlyphCountKey, count);
    KTCoreTextDictionarySetFloat(run, KTRunWidthKey, span->width);
    KTCoreTextDictionarySetFloat(run, KTRunAscentKey, CTFontGetAscent(span->font));
    KTCoreTextDictionarySetFloat(run, KTRunDescentKey, CTFontGetDescent(span->font));
    KTCoreTextDictionarySetFloat(run, KTRunLeadingKey, CTFontGetLeading(span->font));
    KTCoreTextDictionarySetFloat(run, KTRunShapedOriginKey, *context->linePosition);
    if (context->rightToLeft)
        KTCoreTextDictionarySetIndex(run, KTRunStatusKey, kCTRunStatusRightToLeft);
    *context->linePosition += span->width;
    return appendRun(context->runs, run, context->ascent, context->descent, context->leading);
}

// How many characters at the start of the range are either all to be shaped or all to be laid out glyph by glyph, so
// that shaping some text does not change how the rest of its line looks. Spaces, digits and punctuation go with the
// letters before them, at the start with those after them.
static CFIndex shapingStretch(CFStringRef string, CFRange range, const UniChar *characters, bool *needsShaping)
{
    int stretch = -1;
    for (CFIndex i = 0; i < range.length;) {
        CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(string, range.location + i);
        CFIndex next = MIN(cluster.location + cluster.length - range.location, range.length);
        int needs = KTNeedsShaping((UniChar *) characters + i, next - i);
        if (!needs) {
            UErrorCode status = U_ZERO_ERROR;
            UChar32 character;
            CFIndex at = 0;
            U16_NEXT(characters + i, at, next - i, character);
            UScriptCode script = uscript_getScript(character, &status);
            if (script == USCRIPT_COMMON || script == USCRIPT_INHERITED)
                needs = -1;
        }
        if (stretch >= 0 && needs >= 0 && needs != stretch) {
            *needsShaping = stretch;
            return i;
        }
        if (needs >= 0)
            stretch = needs;
        i = next;
    }
    *needsShaping = stretch != 0;
    return range.length;
}

// Appends the runs of a range with text that needs shaping. Line separators and tabs are not shaped.
static bool appendShapedRuns(CFMutableArrayRef runs, CFAttributedStringRef copy, CFDictionaryRef attributes,
                             CTFontRef font, CFRange range, const UniChar *characters, bool rightToLeft,
                             CGFloat *linePosition, CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    ShapedRunContext context = { runs, attributes, rightToLeft, linePosition, ascent, descent, leading };
    CFIndex start = 0;
    for (CFIndex i = 0; i <= range.length; ++i) {
        if (i < range.length && characters[i] != '\t' && !isLineSeparator(characters[i]))
            continue;
        if (i > start &&
            !KTShapeRange(CFAttributedStringGetString(copy), CFRangeMake(range.location + start, i - start),
                          attributes, font, rightToLeft, appendShapedSpan, &context))
            return false;
        if (i < range.length) {
            CGGlyph glyph = 0;
            CTFontGetGlyphsForCharacters(font, characters + i, &glyph, 1);
            if (!appendRun(runs, createRunWithGlyphs(copy, attributes, font, CFRangeMake(range.location + i, 1),
                                                     characters + i, &glyph, linePosition),
                           ascent, descent, leading))
                return false;
        }
        start = i + 1;
    }
    return true;
}

// An attribute of Darling's own frameworks: lay the text out one glyph per character, as QuickDraw text and AppKit's
// text system are (NSStringDrawing measures ink with CoreText and draws with that system).
#define KT_NO_DEFAULT_FEATURES CFSTR("KTDefaultFeaturesDisabled")

// Appends a range whose characters the font all has, one glyph each in `glyphs`: shaped when the features that are on
// by default (ligatures, contextual alternates, kerning of the layout tables) or a ligature attribute of 2 could change it.
static bool appendFontRun(CFMutableArrayRef runs, CFAttributedStringRef copy, CFDictionaryRef attributes,
                          CTFontRef font, CFRange range, const UniChar *characters, const CGGlyph *glyphs,
                          bool rightToLeft, CGFloat *linePosition, CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    if (!rightToLeft && !CFDictionaryContainsKey(attributes, KT_NO_DEFAULT_FEATURES) &&
        (KTCoreTextDictionaryGetFloat(attributes, kCTLigatureAttributeName) >= 2 ||
                         KTShapingDefaultsApply(font, glyphs, range.length)))
        return appendShapedRuns(runs, copy, attributes, font, range, characters, false, linePosition, ascent, descent,
                                leading);
    return appendRun(runs, createRunWithGlyphs(copy, attributes, font, range, characters, glyphs, linePosition),
                     ascent, descent, leading);
}

static bool appendLogicalRuns(CFMutableArrayRef runs, CFAttributedStringRef copy, CFIndex cursor, CFIndex length,
                              bool rightToLeft, CGFloat *linePosition, CGFloat *ascent, CGFloat *descent,
                              CGFloat *leading)
{
    CFStringRef string = CFAttributedStringGetString(copy);
    while (cursor < length) {
        CFRange range = CFRangeMake(cursor, 0);
        CFDictionaryRef attributes = CFAttributedStringGetAttributes(
                copy, cursor, &range);
        if (attributes == NULL)
            return false;
        range = clippedStringRange(range, cursor, length);
        if (range.length <= 0)
            return false;
        if (range.location != cursor) {
            attributes = CFAttributedStringGetAttributes(copy, range.location, NULL);
            if (attributes == NULL)
                return false;
        }
        CTFontRef font = fontForAttributes(attributes);
        if (font == NULL)
            return false;

        size_t count = (size_t)range.length;
        if (count > SIZE_MAX / sizeof(UniChar) ||
            count > SIZE_MAX / sizeof(CGGlyph))
            return false;

        UniChar stackChars[KT_RUN_STACK_CAP];
        CGGlyph stackGlyphs[KT_RUN_STACK_CAP];
        unsigned char stackFlags[KT_RUN_STACK_CAP];
        UniChar *heapChars = NULL;
        CGGlyph *heapGlyphs = NULL;
        UniChar *characters = stackChars;
        CGGlyph *glyphs = stackGlyphs;
        if (count > KT_RUN_STACK_CAP) {
            heapChars = malloc(count * sizeof(*heapChars));
            heapGlyphs = malloc(count * sizeof(*heapGlyphs));
            if (heapChars == NULL || heapGlyphs == NULL) {
                free(heapChars);
                free(heapGlyphs);
                return false;
            }
            characters = heapChars;
            glyphs = heapGlyphs;
        }

        CFStringGetCharacters(string, range, characters);
        bool needsShaping = false;
        // Only the shaper applies feature settings, so all text of a font that has some goes through it.
        CFArrayRef settings = CTFontCopyFeatureSettings(font);
        if (settings != NULL) {
            needsShaping = true;
            CFRelease(settings);
        } else if (KTNeedsShaping(characters, range.length)) {
            range.length = shapingStretch(string, range, characters, &needsShaping);
        }
        if (needsShaping) {
            bool shaped = appendShapedRuns(runs, copy, attributes, font, range, characters, rightToLeft, linePosition,
                                           ascent, descent, leading);
            free(heapChars);
            free(heapGlyphs);
            if (!shaped)
                return false;
            cursor = range.location + range.length;
            continue;
        }
        if (rightToLeft) {
            for (CFIndex index = 0; index < range.length; ++index) {
                UChar32 mirrored = u_charMirror(characters[index]);
                if (mirrored <= 0xFFFF)
                    characters[index] = (UniChar) mirrored;
            }
        }
        CTFontGetGlyphsForCharacters(font, characters, glyphs, range.length);
        // Characters that need a cluster run get one each; the plain characters between them stay together in one run.
        unsigned char *clusterFlags = scanClusterRunFlags(
                string, range, characters, glyphs, stackFlags, KT_RUN_STACK_CAP);
        bool ok = true;
        if (clusterFlags != NULL) {
            CFIndex rangeEnd = range.location + range.length;
            CFIndex spanStart = range.location;
            CFIndex position = range.location;
            while (position <= rangeEnd) {
                unsigned char flag = position < rangeEnd ? clusterFlags[position - range.location] : kRunFlagNone;
                if (position == rangeEnd || flag != kRunFlagNone) {
                    if (position > spanStart &&
                        !appendFontRun(runs, copy, attributes, font, CFRangeMake(spanStart, position - spanStart),
                                       characters + (spanStart - range.location),
                                       glyphs + (spanStart - range.location), rightToLeft, linePosition, ascent,
                                       descent, leading)) {
                        ok = false;
                        break;
                    }
                    if (position == rangeEnd)
                        break;
                    if (flag == kRunFlagSeparator) {
                        if (!appendRun(runs, createRunWithGlyphs(copy, attributes, font,
                                                                 CFRangeMake(position, 1),
                                                                 characters + (position - range.location),
                                                                 glyphs + (position - range.location),
                                                                 linePosition),
                                       ascent, descent, leading)) {
                            ok = false;
                            break;
                        }
                        position = spanStart = position + 1;
                        continue;
                    }
                    CFRange sequence = clippedStringRange(
                            CFStringGetRangeOfComposedCharactersAtIndex(string, position), position, rangeEnd);
                    if (sequence.length <= 0 ||
                        !appendClusterRun(runs, createClusterRun(copy, attributes, sequence, font, linePosition),
                                          ascent, descent, leading)) {
                        ok = false;
                        break;
                    }
                    position = spanStart = sequence.location + sequence.length;
                } else {
                    ++position;
                }
            }
            if (clusterFlags != stackFlags)
                free(clusterFlags);
        } else {
            ok = appendFontRun(runs, copy, attributes, font, range, characters, glyphs, rightToLeft, linePosition,
                               ascent, descent, leading);
        }
        free(heapChars);
        free(heapGlyphs);
        if (!ok)
            return false;
        cursor = range.location + range.length;
    }

    return true;
}

static void setBaseLevel(CTLineRef line, int baseLevel)
{
    // The line was just created, so nothing else has its dictionary.
    KTCoreTextDictionarySetIndex((CFMutableDictionaryRef) KTCoreTextObjectDictionary(line), KTLineBaseLevelKey,
                                 baseLevel);
}

static int lineBaseLevel(CTLineRef line)
{
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(line);
    return CFDictionaryContainsKey(dictionary, KTLineBaseLevelKey)
            ? (int) KTCoreTextDictionaryGetIndex(dictionary, KTLineBaseLevelKey) : -1;
}

// The base writing direction the paragraph style at index asks for. The attribute is a CTParagraphStyle or, in a
// string made for AppKit or UIKit, an NSParagraphStyle.
static CTWritingDirection writingDirection(CFAttributedStringRef string, CFIndex index)
{
    CFTypeRef style = CFAttributedStringGetAttribute(string, index, kCTParagraphStyleAttributeName, NULL);
    CTWritingDirection direction = kCTWritingDirectionNatural;
    if (style == NULL)
        return direction;
    if (CFGetTypeID(style) == CTParagraphStyleGetTypeID()) {
        CTParagraphStyleGetValueForSpecifier(style, kCTParagraphStyleSpecifierBaseWritingDirection,
                                             sizeof(direction), &direction);
    } else if ([(id) style respondsToSelector: @selector(baseWritingDirection)]) {
        direction = (CTWritingDirection) [(id) style baseWritingDirection];
    }
    return direction;
}

static CFDictionaryRef createShiftedRun(CTRunRef run, CGFloat dx, CFIndex forcedIndex, CFRange forcedRange);

// A copy of a run for display from right to left in a stretch of `width` that starts at `origin`: its glyphs, and their
// place in the stretch, in the reverse order. A glyph without advance (a mark) stays with the glyph before it.
static CFDictionaryRef createReversedRun(CTRunRef run, CGFloat origin, CGFloat width)
{
    CFDictionaryRef source = KTCoreTextObjectDictionary(run);
    if (CFDictionaryContainsKey(source, KTRunShapedOriginKey)) {
        // only the place of the run in the stretch changes
        CGFloat start = KTCoreTextDictionaryGetFloat(source, KTRunShapedOriginKey);
        CGFloat runWidth = KTCoreTextDictionaryGetFloat(source, KTRunWidthKey);
        return createShiftedRun(run, 2 * origin + width - 2 * start - runWidth, kCFNotFound, CFRangeMake(0, 0));
    }
    CFMutableDictionaryRef copy = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, source);
    CFIndex count = CTRunGetGlyphCount(run);
    const CGGlyph *glyphs = CTRunGetGlyphsPtr(run);
    const CGPoint *positions = CTRunGetPositionsPtr(run);
    const CGSize *advances = CTRunGetAdvancesPtr(run);
    const CFIndex *indices = CTRunGetStringIndicesPtr(run);
    CGGlyph *newGlyphs = malloc((size_t) count * sizeof(*newGlyphs) + 1);
    CGPoint *newPositions = malloc((size_t) count * sizeof(*newPositions) + 1);
    CGSize *newAdvances = malloc((size_t) count * sizeof(*newAdvances) + 1);
    CFIndex *newIndices = malloc((size_t) count * sizeof(*newIndices) + 1);
    if (copy != NULL && newGlyphs != NULL && newPositions != NULL && newAdvances != NULL && newIndices != NULL) {
        CFIndex to = 0;
        for (CFIndex end = count; end > 0;) {
            CFIndex start = end - 1;
            while (start > 0 && advances[start].width == 0)
                --start;
            CGFloat x = 2 * origin + width - positions[start].x - advances[start].width;
            for (CFIndex from = start; from < end; ++from, ++to) {
                newGlyphs[to] = glyphs[from];
                newAdvances[to] = advances[from];
                newIndices[to] = indices[from];
                newPositions[to] = positions[from];
                newPositions[to].x = x + positions[from].x - positions[start].x;
            }
            end = start;
        }
        const CFStringRef keys[] = { KTRunGlyphsKey, KTRunPositionsKey, KTRunAdvancesKey, KTRunIndicesKey };
        const void *bytes[] = { newGlyphs, newPositions, newAdvances, newIndices };
        const size_t sizes[] = { sizeof(*newGlyphs), sizeof(*newPositions), sizeof(*newAdvances), sizeof(*newIndices) };
        for (int k = 0; k < 4; ++k) {
            CFDataRef data = CFDataCreate(kCFAllocatorDefault, bytes[k], count * sizes[k]);
            CFDictionarySetValue(copy, keys[k], data);
            CFRelease(data);
        }
        KTCoreTextDictionarySetIndex(copy, KTRunStatusKey, kCTRunStatusRightToLeft);
    } else if (copy != NULL) {
        CFRelease(copy);
        copy = NULL;
    }
    free(newGlyphs);
    free(newPositions);
    free(newAdvances);
    free(newIndices);
    return copy;
}

// Appends the runs of a right-to-left stretch of the line.
static bool appendRightToLeftRuns(CFMutableArrayRef runs, CFAttributedStringRef string, CFIndex from, CFIndex to,
                                  CGFloat *linePosition, CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    CFMutableArrayRef logical = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    CGFloat origin = *linePosition, end = *linePosition;
    bool ok = logical != NULL && appendLogicalRuns(logical, string, from, to, true, &end, ascent, descent, leading);
    for (CFIndex i = ok ? CFArrayGetCount(logical) - 1 : -1; ok && i >= 0; --i)
        ok = appendRun(runs, createReversedRun((CTRunRef) CFArrayGetValueAtIndex(logical, i), origin, end - origin),
                       ascent, descent, leading);
    if (logical != NULL)
        CFRelease(logical);
    *linePosition = end;
    return ok;
}

// Where the whitespace at the end of a range of the string starts.
static CFIndex trailingWhitespaceStart(CFStringRef string, CFRange range)
{
    CFCharacterSetRef space = CFCharacterSetGetPredefined(kCFCharacterSetWhitespaceAndNewline);
    CFIndex start = range.location + range.length;
    while (start > range.location &&
           CFCharacterSetIsCharacterMember(space, CFStringGetCharacterAtIndex(string, start - 1)))
        --start;
    return start;
}

static CFDictionaryRef createShiftedRun(CTRunRef run, CGFloat dx, CFIndex forcedIndex, CFRange forcedRange);

// The whitespace that ends a line of a right-to-left paragraph is at its left, outside of it: the line starts at the
// pen position with what is before that whitespace (black-box observation on macOS 26.7.3; test: coretext-line-bidi).
static bool hangTrailingWhitespace(CFMutableArrayRef runs, CFStringRef string, CFRange range)
{
    CFIndex start = trailingWhitespaceStart(string, range);
    CGFloat width = 0;
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, r);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        for (CFIndex i = 0; i < CTRunGetGlyphCount(run); ++i)
            if (indices[i] >= start)
                width += advances[i].width;
    }
    if (width == 0)
        return true;
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r) {
        CFDictionaryRef shifted = createShiftedRun((CTRunRef) CFArrayGetValueAtIndex(runs, r), -width, kCFNotFound,
                                                   CFRangeMake(0, 0));
        if (shifted == NULL)
            return false;
        CTRunRef run = (CTRunRef) KTCoreTextCreateObject(KTCoreTextRunGetTypeID(), shifted);
        CFRelease(shifted);
        if (run == NULL)
            return false;
        CFArraySetValueAtIndex(runs, r, run);
        CFRelease(run);
    }
    return true;
}

bool KTCoreTextStringNeedsBidi(CFAttributedStringRef string)
{
    CFStringRef characters = CFAttributedStringGetString(string);
    CFIndex length = CFAttributedStringGetLength(string);
    UniChar buffer[512];
    for (CFIndex at = 0; at < length; at += 512) {
        CFIndex count = MIN(512, length - at);
        CFStringGetCharacters(characters, CFRangeMake(at, count), buffer);
        if (KTNeedsBidi(buffer, count))
            return true;
    }
    for (CFIndex at = 0; at < length;) {
        CFRange styled = CFRangeMake(at, 1);
        CFAttributedStringGetAttribute(string, at, kCTParagraphStyleAttributeName, &styled);
        if (writingDirection(string, at) == kCTWritingDirectionRightToLeft)
            return true;
        at = MAX(at + 1, styled.location + styled.length);
    }
    return false;
}

void KTCoreTextClearBidiParagraph(KTBidiParagraph *paragraph)
{
    if (paragraph->bidi != NULL)
        ubidi_close(paragraph->bidi);
    free(paragraph->text);
    memset(paragraph, 0, sizeof(*paragraph));
}

// Makes the paragraph that holds the range the current one, unless it already is. A paragraph that is plain
// left-to-right has no UBiDi.
static bool setBidiParagraph(KTBidiParagraph *paragraph, CFAttributedStringRef string, CFRange range)
{
    if (range.location >= paragraph->start && range.location + range.length <= paragraph->end)
        return true;
    KTCoreTextClearBidiParagraph(paragraph);
    CFStringRef characters = CFAttributedStringGetString(string);
    CFIndex start = 0, end = 0;
    CFStringGetParagraphBounds(characters, CFRangeMake(range.location, 0), &start, &end, NULL);
    end = MAX(end, range.location + range.length);
    CTWritingDirection direction = writingDirection(string, start);
    UniChar *text = malloc((size_t) (end - start) * sizeof(*text));
    if (text == NULL)
        return false;
    CFStringGetCharacters(characters, CFRangeMake(start, end - start), text);
    paragraph->start = start;
    paragraph->end = end;
    if (direction != kCTWritingDirectionRightToLeft && !KTNeedsBidi(text, end - start)) {
        free(text);
        return true;
    }

    paragraph->level = direction == kCTWritingDirectionRightToLeft ? 1
            : direction == kCTWritingDirectionLeftToRight ? 0
            : ubidi_getBaseDirection((const UChar *) text, (int32_t) (end - start)) == UBIDI_RTL ? 1 : 0;
    paragraph->text = text;
    paragraph->bidi = ubidi_open();
    UErrorCode status = U_ZERO_ERROR;
    ubidi_setPara(paragraph->bidi, (const UChar *) text, (int32_t) (end - start), paragraph->level, NULL, &status);
    return U_SUCCESS(status);
}

// Appends the runs of the line in display order as the Unicode Bidirectional Algorithm (UAX #9, done by ICU) gives it,
// and sets the paragraph level. Appends nothing and leaves the level alone for a line that is plain left-to-right.
static bool appendBidiRuns(CFMutableArrayRef runs, CFAttributedStringRef string, CFRange range,
                           KTBidiParagraph *paragraph, int *baseLevel, CGFloat *linePosition, CGFloat *ascent,
                           CGFloat *descent, CGFloat *leading)
{
    if (range.length == 0)
        return true;
    if (!setBidiParagraph(paragraph, string, range))
        return false;
    if (paragraph->bidi == NULL)
        return true;

    UErrorCode status = U_ZERO_ERROR;
    UBiDi *line = ubidi_open();
    ubidi_setLine(paragraph->bidi, (int32_t) (range.location - paragraph->start),
                  (int32_t) (range.location + range.length - paragraph->start), line, &status);
    int32_t count = ubidi_countRuns(line, &status);
    bool ok = U_SUCCESS(status);
    for (int32_t i = 0; ok && i < count; ++i) {
        int32_t from = 0, length = 0;
        UBiDiDirection runDirection = ubidi_getVisualRun(line, i, &from, &length);
        CFIndex location = range.location + from;
        ok = runDirection == UBIDI_RTL
                ? appendRightToLeftRuns(runs, string, location, location + length, linePosition, ascent, descent,
                                        leading)
                : appendLogicalRuns(runs, string, location, location + length, false, linePosition, ascent, descent,
                                    leading);
    }
    ubidi_close(line);
    if (ok)
        *baseLevel = paragraph->level;
    return ok;
}

static bool placeTabs(CFMutableArrayRef runs, CFStringRef characters, const KTParagraphLayout *style,
                      bool rightToLeft, double offset, CGFloat *width);

CTLineRef KTCoreTextCreateLineWithRange(CFAttributedStringRef attrString, CFRange stringRange)
{
    if (attrString == NULL)
        return NULL;
    return KTCoreTextCreateLine(attrString, stringRange, KTCoreTextStringNeedsBidi(attrString), NULL, true, 0, NULL);
}

CTLineRef KTCoreTextCreateLine(CFAttributedStringRef attrString, CFRange stringRange, bool needsBidi,
                               KTBidiParagraph *paragraph, bool hasTabs, double offset,
                               const KTParagraphLayout *style)
{
    if (attrString == NULL || stringRange.location < 0 || stringRange.length < 0)
        return NULL;
    CFIndex total = CFAttributedStringGetLength(attrString);
    if (stringRange.location > total || stringRange.length > total - stringRange.location)
        return NULL;

    CFAttributedStringRef copy = CFAttributedStringCreateCopy(
            kCFAllocatorDefault, attrString);
    if (copy == NULL)
        return NULL;
    CFMutableArrayRef runs = CFArrayCreateMutable(
            kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    if (runs == NULL) {
        CFRelease(copy);
        return NULL;
    }
    CGFloat width = 0;
    CGFloat ascent = 0;
    CGFloat descent = 0;
    CGFloat leading = 0;
    int baseLevel = -1;
    KTBidiParagraph local = { 0 };
    bool ok = !needsBidi || appendBidiRuns(runs, copy, stringRange, paragraph != NULL ? paragraph : &local,
                                           &baseLevel, &width, &ascent, &descent, &leading);
    KTCoreTextClearBidiParagraph(&local);
    if (ok && baseLevel < 0)
        ok = appendLogicalRuns(runs, copy, stringRange.location, stringRange.location + stringRange.length, false,
                               &width, &ascent, &descent, &leading);
    if (!ok)
        goto failed;

    CFStringRef characters = CFAttributedStringGetString(copy);
    if (hasTabs && CFStringFindWithOptions(characters, CFSTR("\t"), stringRange, 0, NULL)) {
        if (!placeTabs(runs, characters, style, baseLevel == 1, isfinite(offset) ? offset : 0, &width))
            goto failed;
    }
    if (baseLevel == 1 && !hangTrailingWhitespace(runs, characters, stringRange))
        goto failed;

    CTLineRef result = createLineObject(copy, stringRange, runs, width, ascent,
                                        descent, leading);
    if (result != NULL && baseLevel >= 0)
        setBaseLevel(result, baseLevel);
    CFRelease(copy);
    CFRelease(runs);
    return result;

failed:
    CFRelease(copy);
    CFRelease(runs);
    return NULL;
}

CTLineRef CTLineCreateWithUniCharProvider(CTUniCharProviderCallback provider,
                                          CTUniCharDisposeCallback dispose, void *refCon)
{
    CFAttributedStringRef text = KTCoreTextCreateAttributedStringWithProvider(provider, dispose, refCon);
    if (text == NULL)
        return NULL;
    CTLineRef line = CTLineCreateWithAttributedString(text);
    CFRelease(text);
    return line;
}

CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef attrString)
{
    if (attrString == NULL)
        return NULL;
    return KTCoreTextCreateLineWithRange(attrString,
            CFRangeMake(0, CFAttributedStringGetLength(attrString)));
}

// A copy of a run moved right by dx, with every glyph attributed to forcedIndex unless that is kCFNotFound.
static CFDictionaryRef createShiftedRun(CTRunRef run, CGFloat dx, CFIndex forcedIndex, CFRange forcedRange)
{
    CFDictionaryRef source = KTCoreTextObjectDictionary(run);
    CFMutableDictionaryRef copy = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, source);
    CFIndex count = CTRunGetGlyphCount(run);
    CGPoint *positions = malloc((size_t)count * sizeof(*positions) + 1);
    CFIndex *indices = malloc((size_t)count * sizeof(*indices) + 1);
    if (copy == NULL || positions == NULL || indices == NULL) {
        free(positions);
        free(indices);
        if (copy != NULL)
            CFRelease(copy);
        return NULL;
    }
    CTRunGetPositions(run, CFRangeMake(0, 0), positions);
    CTRunGetStringIndices(run, CFRangeMake(0, 0), indices);
    for (CFIndex index = 0; index < count; ++index) {
        positions[index].x += dx;
        if (forcedIndex != kCFNotFound)
            indices[index] = forcedIndex;
    }
    CFDataRef data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)positions, count * sizeof(*positions));
    CFDictionarySetValue(copy, KTRunPositionsKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)indices, count * sizeof(*indices));
    CFDictionarySetValue(copy, KTRunIndicesKey, data);
    CFRelease(data);
    if (forcedIndex != kCFNotFound) {
        KTCoreTextDictionarySetIndex(copy, KTRunRangeLocationKey, forcedRange.location);
        KTCoreTextDictionarySetIndex(copy, KTRunRangeLengthKey, forcedRange.length);
    }
    free(positions);
    free(indices);
    return copy;
}

@protocol KTTextTabProperties
- (NSUInteger)alignment;
- (CGFloat)location;
@end

// How far a tab at pen moves what follows it, its field, which is fieldWidth wide up to the next tab.
static double tabAdvance(const KTParagraphLayout *style, bool rightToLeft, double pen, double fieldWidth)
{
    // Without stops of its own a style has twelve, 28 points apart, as kCTParagraphStyleSpecifierTabStops documents.
    CFIndex count = style->tabs ? CFArrayGetCount(style->tabs) : 12;
    double last = 0;
    for (CFIndex i = 0; i < count; ++i) {
        CTTextAlignment alignment = kCTTextAlignmentNatural;
        CGFloat location = 28 * (i + 1);
        if (style->tabs) {
            CFTypeRef tab = CFArrayGetValueAtIndex(style->tabs, i);
            if (CFGetTypeID(tab) == CTTextTabGetTypeID()) {
                alignment = CTTextTabGetAlignment(tab);
                location = CTTextTabGetLocation(tab);
            } else {
                id<KTTextTabProperties> textTab = (id<KTTextTabProperties>)tab;
                alignment = KTTextAlignmentFromNS([textTab alignment]);
                location = [textTab location];
            }
        }
        if (!isfinite(location))
            continue;
        last = MAX(last, location);
        if (location <= pen)
            continue;
        double start = location;
        if (alignment == (rightToLeft ? kCTTextAlignmentLeft : kCTTextAlignmentRight))
            start -= fieldWidth;
        else if (alignment == kCTTextAlignmentCenter)
            start -= fieldWidth / 2;
        // QUIRK: a field too wide for its stop follows the text before the tab, it does not go on to another stop.
        // Not documented. Evidence: black-box observation on macOS 27.3 (tier 2). Test: tests/coretext-tab-stops.m
        return MAX(0, start - pen);
    }
    // QUIRK: the default interval counts from the last stop. Without one, a tab after the last stop has no width.
    // Not documented. Evidence: black-box observation on macOS 27.3 (tier 2). Test: tests/coretext-tab-stops.m
    double interval = style->tabInterval;
    if (interval > 0) {
        double next = last + (floor((pen - last) / interval) + 1) * interval;
        if (isfinite(next) && next > pen)
            return next - pen;
    }
    return 0;
}

static bool isTabRun(CTRunRef run, CFStringRef characters)
{
    CFRange range = CTRunGetStringRange(run);
    return range.length == 1 && CFStringGetCharacterAtIndex(characters, range.location) == '\t';
}

static CGFloat runWidth(CTRunRef run)
{
    return KTCoreTextDictionaryGetFloat(KTCoreTextObjectDictionary(run), KTRunWidthKey);
}

// Gives the tabs of a line their widths. The runs are in display order and a tab is a run of its own. Tabs separate the
// fields of a line, which follow one another in the direction of the paragraph.
static bool placeTabs(CFMutableArrayRef runs, CFStringRef characters, const KTParagraphLayout *style,
                      bool rightToLeft, double offset, CGFloat *width)
{
    CFIndex count = CFArrayGetCount(runs);
    CGFloat *advances = calloc((size_t) count + 1, sizeof(*advances));
    if (advances == NULL)
        return false;
    CFIndex first = rightToLeft ? count - 1 : 0, step = rightToLeft ? -1 : 1;
    double pen = offset;
    for (CFIndex i = first; i >= 0 && i < count; i += step) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, i);
        if (!isTabRun(run, characters)) {
            pen += runWidth(run);
            continue;
        }
        double field = 0;
        for (CFIndex j = i + step; j >= 0 && j < count; j += step) {
            CTRunRef next = (CTRunRef) CFArrayGetValueAtIndex(runs, j);
            if (isTabRun(next, characters))
                break;
            field += runWidth(next);
        }
        // QUIRK: the tab character supplies its own stops and interval, even within a differently styled line.
        // Not documented. Evidence: black-box observation on macOS 27.3 (tier 2), for lines of a frame, of a typesetter
        // and of CTLineCreateWithAttributedString(). Test: tests/coretext-tab-stops.m
        CFTypeRef attribute = CFDictionaryGetValue(CTRunGetAttributes(run), kCTParagraphStyleAttributeName);
        KTParagraphLayout local;
        const KTParagraphLayout *tabStyle = style;
        if (style == NULL || attribute != style->attribute) {
            KTGetParagraphLayout(attribute, &local);
            tabStyle = &local;
        }
        advances[i] = tabAdvance(tabStyle, rightToLeft, pen, field);
        pen += advances[i];
    }

    CGFloat shift = 0;
    bool ok = true;
    for (CFIndex i = 0; ok && i < count; ++i) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, i);
        bool tab = isTabRun(run, characters);
        if (!tab && shift == 0)
            continue;
        CFMutableDictionaryRef changed = (CFMutableDictionaryRef) createShiftedRun(run, shift, kCFNotFound,
                                                                                    CFRangeMake(0, 0));
        ok = changed != NULL;
        if (ok && tab) {
            CGSize size = CGSizeMake(advances[i], 0);
            CFDataRef data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *) &size, sizeof(size));
            CFDictionarySetValue(changed, KTRunAdvancesKey, data);
            CFRelease(data);
            shift += advances[i] - runWidth(run);
            KTCoreTextDictionarySetFloat(changed, KTRunWidthKey, advances[i]);
        }
        CTRunRef object = ok ? (CTRunRef) KTCoreTextCreateObject(KTCoreTextRunGetTypeID(), changed) : NULL;
        if (changed != NULL)
            CFRelease(changed);
        ok = object != NULL;
        if (ok) {
            CFArraySetValueAtIndex(runs, i, object);
            CFRelease(object);
        }
    }
    free(advances);
    *width += shift;
    return ok;
}

CTLineRef KTLineCopyWithMetrics(CTLineRef line, CGFloat ascent, CGFloat descent, CGFloat leading)
{
    CFDictionaryRef data = KTCoreTextObjectDictionary(line);
    CTLineRef copy = createLineObject(CFDictionaryGetValue(data, KTLineAttributedStringKey), CTLineGetStringRange(line),
                                    CTLineGetGlyphRuns(line), KTCoreTextDictionaryGetFloat(data, KTLineWidthKey),
                                    ascent, descent, leading);
    int level = lineBaseLevel(line);
    if (copy && level >= 0) setBaseLevel(copy, level);
    return copy;
}

// Appends the runs of `piece` to `runs`, moved right by dx. Accumulates the line metrics.
static bool appendShiftedRuns(CFMutableArrayRef runs, CTLineRef piece, CGFloat dx, CFIndex forcedIndex,
                              CFRange forcedRange, CGFloat *ascent, CGFloat *descent, CGFloat *leading)
{
    CFArrayRef source = CTLineGetGlyphRuns(piece);
    for (CFIndex index = 0; index < CFArrayGetCount(source); ++index) {
        CFDictionaryRef run = createShiftedRun((CTRunRef)CFArrayGetValueAtIndex(source, index), dx,
                                               forcedIndex, forcedRange);
        if (!appendRun(runs, run, ascent, descent, leading))
            return false;
    }
    return true;
}

static CTLineRef createPiece(CFAttributedStringRef string, CFIndex from, CFIndex to)
{
    return from < to ? KTCoreTextCreateLineWithRange(string, CFRangeMake(from, to - from)) : NULL;
}

// The width of the characters of the line before index.
static double widthBefore(CTLineRef line, CFIndex index)
{
    if (lineBaseLevel(line) < 0)
        return CTLineGetOffsetForStringIndex(line, index, NULL);
    double width = 0;
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, r);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        for (CFIndex i = 0; i < CTRunGetGlyphCount(run); ++i)
            if (indices[i] < index)
                width += advances[i].width;
    }
    return width;
}

typedef struct {
    CFDictionaryRef attributes;
    CTLineRef line;
    double width;
} KTEllipsis;

static bool setEllipsis(KTEllipsis *ellipsis, CFAttributedStringRef string, CFIndex index)
{
    CFDictionaryRef attributes = CFAttributedStringGetAttributes(string, index, NULL);
    if (ellipsis->line != NULL && attributes == ellipsis->attributes) return true;
    CFAttributedStringRef text = CFAttributedStringCreate(kCFAllocatorDefault, DARLING_CFSTR("\u2026"), attributes);
    if (!text) return false;
    CTLineRef line = CTLineCreateWithAttributedString(text);
    CFRelease(text);
    if (!line) return false;
    if (ellipsis->line) CFRelease(ellipsis->line);
    ellipsis->attributes = attributes;
    ellipsis->line = line;
    ellipsis->width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    return true;
}

static CFIndex ellipsisIndex(CFStringRef text, CFIndex from, CFIndex end, CFIndex head, CFIndex tail,
                            CTLineTruncationType type)
{
    CFCharacterSetRef whitespace = CFCharacterSetGetPredefined(kCFCharacterSetWhitespaceAndNewline);
    while (head > from && CFCharacterSetIsCharacterMember(whitespace, CFStringGetCharacterAtIndex(text, head - 1)))
        --head;
    while (tail < end && CFCharacterSetIsCharacterMember(whitespace, CFStringGetCharacterAtIndex(text, tail)))
        ++tail;
    if (type != kCTLineTruncationStart && head > from) return head - 1;
    if (tail < end) return tail;
    return type == kCTLineTruncationStart ? end - 1 : from;
}

static CTLineRef truncateLine(CTLineRef line, double width, CTLineTruncationType truncationType,
                             CTLineRef truncationToken, bool automatic)
{
    if (line == NULL || width < 0)
        return NULL;
    double lineWidth = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    if (lineWidth <= width)
        return (CTLineRef)CFRetain(line);

    CFAttributedStringRef string = (CFAttributedStringRef)CFDictionaryGetValue(
            KTCoreTextObjectDictionary(line), KTLineAttributedStringKey);
    CFStringRef characters = CFAttributedStringGetString(string);
    CFRange range = CTLineGetStringRange(line);
    CFIndex end = range.location + range.length;
    KTEllipsis ellipsis = { 0 };
    if (automatic) {
        // QUIRK: the separator is consumed by the frame but has no glyph in a truncated line.
        // Black-box, macOS 27.3 (tier 2). Test: tests/coretext-line-break-modes.m
        while (end > range.location && isLineSeparator(CFStringGetCharacterAtIndex(characters, end - 1)))
            --end;
        lineWidth = widthBefore(line, end);
        if (lineWidth <= width)
            return (CTLineRef)CFRetain(line);
    }

    // A public NULL token means a cut without a token.
    CTLineRef token = truncationToken != NULL ? (CTLineRef)CFRetain(truncationToken) : NULL;
    double tokenWidth = token != NULL ? CTLineGetTypographicBounds(token, NULL, NULL, NULL) : 0;
    if (tokenWidth > width) {
        CFRelease(token);
        return NULL;
    }

    // Keep [range.location, keepEnd) and [resume, end). The cut points are cluster boundaries.
    CFIndex keepEnd = range.location, resume = end;
    bool prefixOpen = truncationType != kCTLineTruncationStart;
    bool suffixOpen = truncationType != kCTLineTruncationEnd;
    while (prefixOpen || suffixOpen) {
        if (keepEnd >= resume) break;
        if (prefixOpen) {
            CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(characters, keepEnd);
            CFIndex next = cluster.location + cluster.length;
            double used = widthBefore(line, next) + (lineWidth - widthBefore(line, resume));
            if (automatic && next < resume && !setEllipsis(&ellipsis, string,
                    ellipsisIndex(characters, range.location, end, next, resume, truncationType)))
                break;
            if (next < resume && used + (automatic ? ellipsis.width : tokenWidth) <= width)
                keepEnd = next;
            else
                prefixOpen = false;
        }
        if (suffixOpen) {
            CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(characters, resume - 1);
            double used = widthBefore(line, keepEnd) + (lineWidth - widthBefore(line, cluster.location));
            if (automatic && cluster.location > keepEnd && !setEllipsis(&ellipsis, string,
                    ellipsisIndex(characters, range.location, end, keepEnd, cluster.location, truncationType)))
                break;
            if (cluster.location > keepEnd && used + (automatic ? ellipsis.width : tokenWidth) <= width)
                resume = cluster.location;
            else
                suffixOpen = false;
        }
    }

    // QUIRK: whitespace next to the truncation point is dropped as well: the kept head does not end in
    // whitespace and the kept tail does not start with any, even where it would still fit. Not documented.
    // Evidence: black-box calls on macOS 26.7.3 (tier 2): "The quick brown fox" in a 20 pt font cut at a width that
    // admits "The quick " plus the token keeps "The quick" for end truncation, and a width that admits " brown fox"
    // plus the token keeps "brown fox" for start truncation.
    // Test: tests/coretext-line-truncation.m (QUIRK checks)
    CFCharacterSetRef whitespace = CFCharacterSetGetPredefined(kCFCharacterSetWhitespaceAndNewline);
    while (keepEnd > range.location &&
           CFCharacterSetIsCharacterMember(whitespace, CFStringGetCharacterAtIndex(characters, keepEnd - 1)))
        --keepEnd;
    while (resume < end &&
           CFCharacterSetIsCharacterMember(whitespace, CFStringGetCharacterAtIndex(characters, resume)))
        ++resume;
    if (automatic) {
        CFIndex index = ellipsisIndex(characters, range.location, end, keepEnd, resume, truncationType);
        if (end <= range.location || !setEllipsis(&ellipsis, string, index) || ellipsis.width > width) {
            if (ellipsis.line) CFRelease(ellipsis.line);
            return NULL;
        }
        token = ellipsis.line;
        tokenWidth = ellipsis.width;
    }
    CTLineRef head = createPiece(string, range.location, keepEnd);
    CTLineRef tail = createPiece(string, resume, end);
    CFMutableArrayRef runs = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    CGFloat ascent = 0, descent = 0, leading = 0, x = 0;
    bool ok = runs != NULL;
    if (ok && head != NULL) {
        ok = appendShiftedRuns(runs, head, 0, kCFNotFound, CFRangeMake(0, 0), &ascent, &descent, &leading);
        x = CTLineGetTypographicBounds(head, NULL, NULL, NULL);
    }
    if (ok && token != NULL)
        ok = appendShiftedRuns(runs, token, x, keepEnd, CFRangeMake(keepEnd, resume - keepEnd),
                               &ascent, &descent, &leading);
    x += tokenWidth;
    if (ok && tail != NULL)
        ok = appendShiftedRuns(runs, tail, x, kCFNotFound, CFRangeMake(0, 0), &ascent, &descent, &leading);
    if (tail != NULL)
        x += CTLineGetTypographicBounds(tail, NULL, NULL, NULL);
    CTLineRef result = ok ? createLineObject(string, range, runs, x, ascent, descent, leading) : NULL;
    if (automatic && result && lineBaseLevel(line) >= 0) setBaseLevel(result, lineBaseLevel(line));
    if (runs != NULL)
        CFRelease(runs);
    if (head != NULL)
        CFRelease(head);
    if (tail != NULL)
        CFRelease(tail);
    if (token != NULL)
        CFRelease(token);
    return result;
}

CTLineRef CTLineCreateTruncatedLine(CTLineRef line, double width, CTLineTruncationType truncationType,
                                    CTLineRef truncationToken)
{
    return truncateLine(line, width, truncationType, truncationToken, false);
}

CTLineRef KTLineCreateTruncatedWithEllipsis(CTLineRef line, double width, CTLineTruncationType type)
{
    return truncateLine(line, width, type, NULL, true);
}

static bool isJustificationSpace(UniChar c)
{
    return c == 0x0020 || c == 0x00A0 || c == 0x3000;
}

// A copy of a run with extra[i] added to the advance of glyph i, and every glyph moved right by the extras of the
// glyphs before it. A glyph at the same x as its predecessor (a combining mark) is not moved by that predecessor's extra.
static CFDictionaryRef createWidenedRun(CTRunRef run, const CGFloat *extra, CGFloat *carried, CGFloat *pending,
                                        CGFloat *pendingX)
{
    CFDictionaryRef source = KTCoreTextObjectDictionary(run);
    CFMutableDictionaryRef copy = CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, source);
    CFIndex count = CTRunGetGlyphCount(run);
    CGPoint *positions = malloc((size_t)count * sizeof(*positions) + 1);
    CGSize *advances = malloc((size_t)count * sizeof(*advances) + 1);
    if (copy == NULL || positions == NULL || advances == NULL) {
        free(positions);
        free(advances);
        if (copy != NULL)
            CFRelease(copy);
        return NULL;
    }
    CTRunGetPositions(run, CFRangeMake(0, 0), positions);
    CTRunGetAdvances(run, CFRangeMake(0, 0), advances);
    CGFloat width = 0;
    for (CFIndex index = 0; index < count; ++index) {
        if (positions[index].x > *pendingX) {
            *carried += *pending;
            *pending = 0;
        }
        positions[index].x += *carried;
        if (extra[index] != 0) {
            advances[index].width += extra[index];
            *pending = extra[index];
            *pendingX = positions[index].x - *carried;
        }
        width += advances[index].width;
    }
    CFDataRef data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)positions, count * sizeof(*positions));
    CFDictionarySetValue(copy, KTRunPositionsKey, data);
    CFRelease(data);
    data = CFDataCreate(kCFAllocatorDefault, (const UInt8 *)advances, count * sizeof(*advances));
    CFDictionarySetValue(copy, KTRunAdvancesKey, data);
    CFRelease(data);
    KTCoreTextDictionarySetFloat(copy, KTRunWidthKey, width);
    free(positions);
    free(advances);
    return copy;
}

CTLineRef CTLineCreateJustifiedLine(CTLineRef line,
                                    CGFloat justificationFactor,
                                    double justificationWidth)
{
    if (line == NULL)
        return NULL;
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(line);
    CFAttributedStringRef string = (CFAttributedStringRef)CFDictionaryGetValue(dictionary, KTLineAttributedStringKey);
    CFStringRef characters = CFAttributedStringGetString(string);
    CFArrayRef source = CTLineGetGlyphRuns(line);
    CFRange range = CTLineGetStringRange(line);
    double lineWidth = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    double trailing = CTLineGetTrailingWhitespaceWidth(line);

    // Spaces are the places that stretch. A line without any stretches between its glyphs instead. The whitespace at
    // the end of the line neither stretches nor counts towards the width that is justified.
    CFIndex trailingStart = range.location + range.length;
    CFCharacterSetRef whitespace = CFCharacterSetGetPredefined(kCFCharacterSetWhitespaceAndNewline);
    while (trailingStart > range.location &&
           CFCharacterSetIsCharacterMember(whitespace, CFStringGetCharacterAtIndex(characters, trailingStart - 1)))
        --trailingStart;
    CFIndex runCount = CFArrayGetCount(source), spaces = 0, gaps = 0, lastAdvancing = kCFNotFound, glyphTotal = 0;
    for (CFIndex r = 0; r < runCount; ++r) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(source, r);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        for (CFIndex i = 0; i < CTRunGetGlyphCount(run); ++i, ++glyphTotal) {
            if (indices[i] >= trailingStart || advances[i].width <= 0)
                continue;
            if (isJustificationSpace(CFStringGetCharacterAtIndex(characters, indices[i])))
                ++spaces;
            ++gaps;
            lastAdvancing = glyphTotal;
        }
    }
    CFIndex opportunities = spaces > 0 ? spaces : gaps - 1;
    // 1.0 and above is full justification, 0 and below none.
    justificationFactor = justificationFactor > 1 ? 1 : justificationFactor < 0 ? 0 : justificationFactor;
    double contentWidth = lineWidth - trailing;
    // QUIRK: a partial justification (a factor between 0 and 1) of a line that is already wider than the requested
    // width gives NULL, while a factor of 1 squeezes the line and a factor of 0 or less returns it unchanged.
    // Not documented. Evidence: black-box calls on macOS 26.7.3 (tier 2): a 60.04 pt line with factors 0.1, 0.5 and 0.9
    // and widths 0, 30, 40, 55 and 59 gives NULL; factor 1 with widths 0, 40 and 59 gives lines of that width;
    // factor 0.5 with a width equal to the line's gives the line unchanged.
    // Test: tests/coretext-line-justification.m (QUIRK checks)
    if (justificationFactor > 0 && justificationFactor < 1 && justificationWidth < contentWidth)
        return NULL;
    double delta = (justificationWidth - contentWidth) * justificationFactor;
    if (opportunities <= 0 || delta == 0)
        return (CTLineRef)CFRetain(line);
    CGFloat each = (CGFloat)(delta / opportunities);

    CFMutableArrayRef runs = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    CGFloat ascent = 0, descent = 0, leading = 0, carried = 0, pending = 0, pendingX = -INFINITY, width = 0;
    bool ok = runs != NULL;
    glyphTotal = 0;
    for (CFIndex r = 0; ok && r < runCount; ++r) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(source, r);
        CFIndex count = CTRunGetGlyphCount(run);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        CGFloat *extra = calloc((size_t)count + 1, sizeof(*extra));
        if (extra == NULL) {
            ok = false;
            break;
        }
        for (CFIndex i = 0; i < count; ++i, ++glyphTotal) {
            if (indices[i] >= trailingStart) {
                // QUIRK: the justified line has no advance for its trailing whitespace, so the line is exactly
                // as wide as requested. Evidence: black-box calls on macOS 26.7.3 (tier 2): "a b  " justified to 100 pt
                // has two trailing spaces of advance 0 at x = 100, and its trailing whitespace width reads 0.
                // Test: tests/coretext-line-justification.m (QUIRK checks)
                extra[i] = -advances[i].width;
                continue;
            }
            if (advances[i].width <= 0)
                continue;
            bool space = isJustificationSpace(CFStringGetCharacterAtIndex(characters, indices[i]));
            if (spaces > 0 ? space : glyphTotal != lastAdvancing)
                extra[i] = each;
        }
        ok = appendRun(runs, createWidenedRun(run, extra, &carried, &pending, &pendingX), &ascent, &descent, &leading);
        free(extra);
    }
    if (ok)
        width = (CGFloat)(contentWidth + delta);
    CTLineRef result = ok ? createLineObject(string, range, runs, width, ascent, descent, leading) : NULL;
    int level = lineBaseLevel(line);
    if (result && level >= 0) setBaseLevel(result, level);
    if (runs != NULL)
        CFRelease(runs);
    return result;
}

CFIndex CTLineGetGlyphCount(CTLineRef line)
{
    if (line == NULL)
        return 0;
    CFArrayRef runs = CFDictionaryGetValue(KTCoreTextObjectDictionary(line),
                                           KTLineRunsKey);
    CFIndex count = 0;
    for (CFIndex index = 0; index < CFArrayGetCount(runs); ++index)
        count += CTRunGetGlyphCount((CTRunRef)CFArrayGetValueAtIndex(
                runs, index));
    return count;
}

CFArrayRef CTLineGetGlyphRuns(CTLineRef line)
{
    if (line == NULL)
        return NULL;
    return CFDictionaryGetValue(KTCoreTextObjectDictionary(line), KTLineRunsKey);
}

CFRange CTLineGetStringRange(CTLineRef line)
{
    if (line == NULL)
        return CFRangeMake(kCFNotFound, 0);
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(line);
    return CFRangeMake(KTCoreTextDictionaryGetIndex(dictionary, KTLineRangeLocationKey),
            KTCoreTextDictionaryGetIndex(dictionary, KTLineRangeLengthKey));
}

bool KTLineIsRightToLeft(CTLineRef line)
{
    return lineBaseLevel(line) == 1;
}

double CTLineGetPenOffsetForFlush(CTLineRef line, CGFloat flushFactor,
                                  double flushWidth)
{
    if (line == NULL)
        return 0;
    CGFloat width = KTCoreTextDictionaryGetFloat(KTCoreTextObjectDictionary(line),
                                                  KTLineWidthKey);
    // What hangs out of a right-to-left line does not take part in its alignment.
    if (lineBaseLevel(line) == 1)
        width -= CTLineGetTrailingWhitespaceWidth(line);
    return (flushWidth - width) * flushFactor;
}

void CTLineDraw(CTLineRef line, CGContextRef context)
{
    if (line == NULL || context == NULL)
        return;
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    CGPoint origin = CGContextGetTextPosition(context);
    for (CFIndex index = 0; index < CFArrayGetCount(runs); ++index) {
        CGContextSetTextPosition(context, origin.x, origin.y);
        CTRunDraw((CTRunRef)CFArrayGetValueAtIndex(runs, index), context,
                  CFRangeMake(0, 0));
    }
}

double CTLineGetTypographicBounds(CTLineRef line, CGFloat *ascent,
                                  CGFloat *descent, CGFloat *leading)
{
    if (line == NULL)
        return 0;
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(line);
    if (ascent != NULL)
        *ascent = KTCoreTextDictionaryGetFloat(dictionary, KTLineAscentKey);
    if (descent != NULL)
        *descent = KTCoreTextDictionaryGetFloat(dictionary, KTLineDescentKey);
    if (leading != NULL)
        *leading = KTCoreTextDictionaryGetFloat(dictionary, KTLineLeadingKey);
    return KTCoreTextDictionaryGetFloat(dictionary, KTLineWidthKey);
}

CGRect CTLineGetBoundsWithOptions(CTLineRef line, CTLineBoundsOptions options)
{
    if (line == NULL)
        return CGRectNull;
    if (options & kCTLineBoundsUseGlyphPathBounds)
        return CTLineGetImageBounds(line, NULL);

    CGFloat ascent = 0;
    CGFloat descent = 0;
    CGFloat leading = 0;
    CGFloat width = CTLineGetTypographicBounds(line, &ascent, &descent,
                                                &leading);
    CGFloat effectiveLeading = leading > 0 ? leading : 0;
    CGFloat height = (options & kCTLineBoundsExcludeTypographicLeading)
            ? (ascent + descent)
            : (ascent + descent + effectiveLeading);
    return CGRectMake(0, -descent, width, height);
}

double CTLineGetTrailingWhitespaceWidth(CTLineRef line)
{
    if (line == NULL)
        return 0;
    CFDictionaryRef dictionary = KTCoreTextObjectDictionary(line);
    CFStringRef string = CFAttributedStringGetString(
            (CFAttributedStringRef)CFDictionaryGetValue(dictionary, KTLineAttributedStringKey));
    CFRange range = CTLineGetStringRange(line);
    CFIndex start = trailingWhitespaceStart(string, range);
    double width = 0;
    CGFloat tracking = 0; // of the last glyph before the whitespace
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex runIndex = 0; runIndex < CFArrayGetCount(runs); ++runIndex) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, runIndex);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        if (CTRunGetStringRange(run).location < start)
            tracking = KTCoreTextDictionaryGetFloat(CTRunGetAttributes(run), kCTTrackingAttributeName);
        for (CFIndex index = 0; index < CTRunGetGlyphCount(run); ++index)
            if (indices[index] >= start)
                width += advances[index].width;
    }
    // QUIRK: the tracking after the last glyph that is no whitespace counts as whitespace too, unlike kerning, and unless
    // it is negative. Not documented. Evidence: black-box calls on macOS 26.7.3 (tier 2): "AVAT" with a tracking of 3 has 3
    // points of trailing whitespace, with a kerning of 3 or a tracking of -2 it has none.
    // Test: tests/coretext-line-kerning.m (QUIRK check)
    return width + MAX(tracking, 0);
}

CGRect CTLineGetImageBounds(CTLineRef line, CGContextRef context)
{
    if (line == NULL)
        return CGRectNull;
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    if (runs == NULL)
        return CGRectNull;
    CGAffineTransform textMatrix;
    const CGAffineTransform *matrixPtr = NULL;
    if (context != NULL) {
        textMatrix = CGContextGetTextMatrix(context);
        if (!KTCoreTextIsFiniteTransform(textMatrix))
            return CGRectNull;
        matrixPtr = &textMatrix;
    }
    CGRect total = CGRectNull;
    CFIndex runCount = CFArrayGetCount(runs);
    for (CFIndex index = 0; index < runCount; ++index) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, index);
        bool valid = false;
        CGRect runBounds = KTCoreTextRunImageBounds(run, matrixPtr, CFRangeMake(0, 0), &valid);
        if (!valid)
            return CGRectNull;
        if (CGRectIsNull(runBounds))
            continue;
        CGRect merged = CGRectUnion(total, runBounds);
        if (KTCoreTextIsFiniteRect(merged))
            total = merged;
    }
    return CGRectIsNull(total) ? CGRectZero : total;
}

// The glyph that stands for the character at index: that of the composed sequence it is part of.
static bool lineHasShapedRuns(CTLineRef line)
{
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r)
        if (CFDictionaryContainsKey(KTCoreTextObjectDictionary(CFArrayGetValueAtIndex(runs, r)), KTRunShapedOriginKey))
            return true;
    return false;
}

// The composed character sequence at index, divided after a virama that joins two letters: each of those has its own
// caret position on macOS (black-box observation on macOS 26.7.3; test: coretext-line-shaping).
static CFRange caretRange(CFStringRef string, CFIndex index)
{
    CFRange composed = CFStringGetRangeOfComposedCharactersAtIndex(string, index);
    CFIndex start = composed.location, end = composed.location + composed.length;
    for (CFIndex i = start + 1; i < end; ++i) {
        if (u_getCombiningClass(CFStringGetCharacterAtIndex(string, i - 1)) != 9 ||
            !u_isalpha(CFStringGetCharacterAtIndex(string, i)))
            continue;
        if (i <= index)
            start = i;
        else
            end = i;
    }
    return CFRangeMake(start, end - start);
}

// The number of composed character sequences of a range of the string.
static CFIndex composedCount(CFStringRef string, CFIndex from, CFIndex to)
{
    CFIndex count = 0;
    for (CFIndex i = from; i < to; ++count) {
        CFRange composed = caretRange(string, i);
        i = composed.location + composed.length;
    }
    return count;
}

// Where the composed character sequence at index is in a shaped run: what its glyphs cover, or, where one glyph stands
// for several (a ligature), its share of that glyph.
static bool shapedExtent(CFStringRef string, CTRunRef run, CFIndex index, CGFloat *left, CGFloat *right)
{
    CFRange range = CTRunGetStringRange(run);
    if (index < range.location || index >= range.location + range.length)
        return false;
    CFRange composed = caretRange(string, index);
    CFIndex start = composed.location, end = composed.location + composed.length;
    CFIndex count = CTRunGetGlyphCount(run);
    const CGPoint *positions = CTRunGetPositionsPtr(run);
    const CGSize *advances = CTRunGetAdvancesPtr(run);
    const CFIndex *indices = CTRunGetStringIndicesPtr(run);

    // the glyphs that begin in the sequence, or else the one that begins before it
    bool found = false;
    CFIndex first = -1;
    for (CFIndex i = 0; i < count; ++i) {
        if (advances[i].width == 0 || indices[i] < start || indices[i] >= end)
            continue;
        CGFloat x = positions[i].x, to = x + advances[i].width;
        *left = found ? MIN(*left, x) : x;
        *right = found ? MAX(*right, to) : to;
        first = found ? MIN(first, indices[i]) : indices[i];
        found = true;
    }
    if (!found) {
        for (CFIndex i = 0; i < count; ++i) {
            if (advances[i].width != 0 && indices[i] < start && indices[i] > first) {
                first = indices[i];
                *left = positions[i].x;
                *right = positions[i].x + advances[i].width;
                found = true;
            }
        }
    }
    if (!found)
        return false;

    // what follows the glyphs in the string, up to the next glyph, belongs to them
    CFIndex next = range.location + range.length;
    for (CFIndex i = 0; i < count; ++i)
        if (advances[i].width != 0 && indices[i] >= end && indices[i] < next)
            next = indices[i];
    CFIndex parts = composedCount(string, first, next);
    if (parts > 1) {
        CGFloat share = (*right - *left) / parts;
        CFIndex part = composedCount(string, first, start);
        if (CTRunGetStatus(run) & kCTRunStatusRightToLeft)
            part = parts - 1 - part;
        *left += part * share;
        *right = *left + share;
    }
    return true;
}

static bool glyphForCharacter(CTLineRef line, CFIndex index, CGFloat *left, CGFloat *right, bool *rightToLeft)
{
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    CFStringRef string = CFAttributedStringGetString((CFAttributedStringRef) CFDictionaryGetValue(
            KTCoreTextObjectDictionary(line), KTLineAttributedStringKey));
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, r);
        if (CFDictionaryContainsKey(KTCoreTextObjectDictionary(run), KTRunShapedOriginKey) &&
            shapedExtent(string, run, index, left, right)) {
            *rightToLeft = (CTRunGetStatus(run) & kCTRunStatusRightToLeft) != 0;
            return true;
        }
    }
    CFIndex best = -1;
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, r);
        const CGPoint *positions = CTRunGetPositionsPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        for (CFIndex i = 0; i < CTRunGetGlyphCount(run); ++i) {
            if (indices[i] <= index && indices[i] > best) {
                best = indices[i];
                *left = positions[i].x;
                *right = positions[i].x + advances[i].width;
                *rightToLeft = (CTRunGetStatus(run) & kCTRunStatusRightToLeft) != 0;
            }
        }
    }
    return best >= 0;
}

// Combining marks, joiners and the second half of a surrogate pair.
static bool continuesCharacter(UniChar character)
{
    int8_t category = u_charType(character);
    return category == U_NON_SPACING_MARK || category == U_COMBINING_SPACING_MARK || category == U_ENCLOSING_MARK ||
           character == 0x200C || character == 0x200D || (character >= 0xDC00 && character <= 0xDFFF);
}

static bool lineHasShapedRuns(CTLineRef line);

// The caret of an ordered line: before the first character of the line at its leading edge; further on, in a
// left-to-right paragraph at the trailing edge of the character before, in a right-to-left one at the leading edge of
// the character after (black-box observation on macOS 26.7.3; test: coretext-line-bidi).
static CGFloat orderedCaretOffset(CTLineRef line, CFIndex index)
{
    CFRange range = CTLineGetStringRange(line);
    CFIndex end = range.location + range.length;
    index = MAX(range.location, MIN(index, end));
    if (index > range.location && index < end && lineHasShapedRuns(line)) {
        // the caret is never before a combining mark: it is at the end of the marks (black-box observation on macOS
        // 26.7.3; test: coretext-line-shaping)
        CFStringRef string = CFAttributedStringGetString((CFAttributedStringRef) CFDictionaryGetValue(
                KTCoreTextObjectDictionary(line), KTLineAttributedStringKey));
        while (index < end && continuesCharacter(CFStringGetCharacterAtIndex(string, index)))
            index++;
    }
    if (lineBaseLevel(line) == 1 && index == end && index > range.location)
        return -CTLineGetTrailingWhitespaceWidth(line);
    bool leading = index == range.location || lineBaseLevel(line) == 1;
    CGFloat left = 0, right = 0;
    bool rightToLeft = false;
    if (!glyphForCharacter(line, leading ? index : index - 1, &left, &right, &rightToLeft))
        return 0;
    return leading != rightToLeft ? left : right;
}

static CFIndex orderedStringIndex(CTLineRef line, CGFloat x)
{
    CFRange range = CTLineGetStringRange(line);
    CFStringRef string = CFAttributedStringGetString((CFAttributedStringRef) CFDictionaryGetValue(
            KTCoreTextObjectDictionary(line), KTLineAttributedStringKey));
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex r = 0; r < CFArrayGetCount(runs); ++r) {
        CTRunRef run = (CTRunRef) CFArrayGetValueAtIndex(runs, r);
        const CGPoint *positions = CTRunGetPositionsPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        bool rightToLeft = (CTRunGetStatus(run) & kCTRunStatusRightToLeft) != 0;
        for (CFIndex i = 0; i < CTRunGetGlyphCount(run); ++i) {
            if (advances[i].width == 0 || x >= positions[i].x + advances[i].width)
                continue;
            // Where one glyph stands for several characters (a ligature), each has its share of it, as for carets.
            CFRange covered = CTRunGetStringRange(run);
            CFIndex next = covered.location + covered.length;
            for (CFIndex j = 0; j < CTRunGetGlyphCount(run); ++j)
                if (advances[j].width != 0 && indices[j] > indices[i] && indices[j] < next)
                    next = indices[j];
            CFIndex character = indices[i];
            CGFloat left = positions[i].x, share = advances[i].width;
            CFIndex parts = composedCount(string, indices[i], next);
            if (parts > 1) {
                share /= parts;
                CFIndex part = (CFIndex) ((x - left) / share);
                part = MAX(0, MIN(part, parts - 1));
                left += part * share;
                for (CFIndex skip = rightToLeft ? parts - 1 - part : part; skip > 0; --skip) {
                    CFRange composed = caretRange(string, character);
                    character = composed.location + composed.length;
                }
            }
            if ((x < left + share / 2) != rightToLeft)
                return character;
            CFRange composed = CFStringGetRangeOfComposedCharactersAtIndex(string, character);
            return composed.location + composed.length;
        }
    }
    return lineBaseLevel(line) == 1 ? range.location : range.location + range.length;
}

CFIndex CTLineGetStringIndexForPosition(CTLineRef line, CGPoint position)
{
    if (line == NULL)
        return kCFNotFound;
    // QUIRK: a line that stands for no characters answers kCFNotFound whatever the
    // position; the documentation does not cover this case. Evidence: black-box
    // observation on macOS 10.14.4 and 26.7.3 (tier 2): empty string lines, lines
    // from a typesetter and truncated empty lines. Test: tests/coretext-line-index-empty.m
    if (CTLineGetStringRange(line).length == 0)
        return kCFNotFound;
    if (lineBaseLevel(line) >= 0 || lineHasShapedRuns(line))
        return orderedStringIndex(line, position.x);
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex runIndex = 0; runIndex < CFArrayGetCount(runs); ++runIndex) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, runIndex);
        const CGPoint *positions = CTRunGetPositionsPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        CFIndex count = CTRunGetGlyphCount(run);
        for (CFIndex index = 0; index < count; ++index) {
            if (position.x < positions[index].x + advances[index].width / 2)
                return indices[index];
        }
    }
    CFRange range = CTLineGetStringRange(line);
    return range.location + range.length;
}

CGFloat CTLineGetOffsetForStringIndex(CTLineRef line, CFIndex charIndex,
                                      CGFloat *secondaryOffset)
{
    if (secondaryOffset != NULL)
        *secondaryOffset = 0;
    if (line == NULL)
        return 0;
    if (lineBaseLevel(line) >= 0 || lineHasShapedRuns(line)) {
        CGFloat offset = orderedCaretOffset(line, charIndex);
        if (secondaryOffset != NULL)
            *secondaryOffset = offset;
        return offset;
    }
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex runIndex = 0; runIndex < CFArrayGetCount(runs); ++runIndex) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, runIndex);
        const CGPoint *positions = CTRunGetPositionsPtr(run);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        CFIndex count = CTRunGetGlyphCount(run);
        for (CFIndex index = 0; index < count; ++index) {
            if (indices[index] >= charIndex)
                return positions[index].x;
        }
    }
    return KTCoreTextDictionaryGetFloat(KTCoreTextObjectDictionary(line),
                                         KTLineWidthKey);
}

#ifdef __BLOCKS__ // takes a Block: not in the ppc slice, as no PPC Mac had Blocks
// The advance of the space glyph of a run's font.
static double spaceAdvanceOfRun(CTRunRef run)
{
    CTFontRef font = (CTFontRef)CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
    UniChar space = ' ';
    CGGlyph glyph = 0;
    CGSize advance = CGSizeZero;

    if (font == NULL || !CTFontGetGlyphsForCharacters(font, &space, &glyph, 1))
        return 0;
    CTFontGetAdvancesForGlyphs(font, kCTFontOrientationDefault, &glyph, &advance, 1);
    return advance.width;
}

void CTLineEnumerateCaretOffsets(CTLineRef line, void (^block)(double offset, CFIndex charIndex, bool leadingEdge, bool *stop))
{
    if (line == NULL || block == NULL)
        return;
    CFStringRef characters = CFAttributedStringGetString((CFAttributedStringRef)CFDictionaryGetValue(
            KTCoreTextObjectDictionary(line), KTLineAttributedStringKey));
    bool stop = false;
    CFArrayRef runs = CTLineGetGlyphRuns(line);
    for (CFIndex runIndex = 0; !stop && runIndex < CFArrayGetCount(runs); ++runIndex) {
        CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, runIndex);
        const CGPoint *positions = CTRunGetPositionsPtr(run);
        const CGSize *advances = CTRunGetAdvancesPtr(run);
        const CFIndex *indices = CTRunGetStringIndicesPtr(run);
        CFIndex count = CTRunGetGlyphCount(run);
        for (CFIndex index = 0; !stop && index < count; ++index) {
            // A line separator is a character of the line with carets of its own: a leading and a trailing edge, the
            // trailing one after its advance (none, or a space for LF and CR in programs that get the Mac OS X 10.14
            // metrics). Each unit of CR LF is a separator with both edges. An empty line ("\n") has its two carets at 0.
            // Observed on macOS 26.7.3 and Mac OS X 10.14.4 (black-box CTLineEnumerateCaretOffsets calls, tier 2).
            // QUIRK: with the Mac OS X 10.14 metrics (lineSeparatorsHaveMojaveMetrics), the trailing edge of U+000B,
            // U+000C and U+0085, which take no room, is a space advance of the run's font after the leading edge, past
            // the end of the line ("a" U+0085 in Menlo 12: leading 7.225, trailing 14.449). Observed on Mac OS X 10.14.4
            // (tier 2); macOS 26.7.3 puts both edges at the same offset.
            // Test: tests/coretext-line-separator-caret.m
            CFIndex at = indices[index];
            UniChar character = CFStringGetCharacterAtIndex(characters, at);
            if (isLineSeparator(character)) {
                double trailing = positions[index].x + advances[index].width;
                if ((character == 0x000B || character == 0x000C || character == 0x0085) && lineSeparatorsHaveMojaveMetrics())
                    trailing += spaceAdvanceOfRun(run);
                block(positions[index].x, at, true, &stop);
                if (!stop)
                    block(trailing, at, false, &stop);
                continue;
            }
            // Any other glyph without advance is a mark of the cluster before it and has no caret of its own.
            if (advances[index].width <= 0)
                continue;
            // QUIRK: the trailing edge reports the index of the last UTF-16 unit of the character cluster
            // (the combining mark of "e" + U+0301), the leading edge the first. Not documented.
            // Evidence: black-box calls on macOS 26.7.3 (tier 2): "ab e" + U+0301 + "f" reports index 3 for the
            // leading and 4 for the trailing edge of the accented letter.
            // Test: tests/coretext-line-caret-offsets.m (QUIRK check)
            CFRange cluster = CFStringGetRangeOfComposedCharactersAtIndex(characters, indices[index]);
            block(positions[index].x, indices[index], true, &stop);
            if (!stop)
                block(positions[index].x + advances[index].width, cluster.location + cluster.length - 1, false, &stop);
        }
    }
}
#endif
