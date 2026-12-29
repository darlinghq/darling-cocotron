/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Text shaping with HarfBuzz. Glyphs and advances are those CoreText gives for the font, so that a shaped and an
// unshaped stretch of the same font agree; the rest (substitutions, positions) comes from the font's OpenType tables.
#import "KTShaper.h"
#import "KTCoreTextInternal.h"
#import "KTFontFeatures.h"
#import <Foundation/Foundation.h>
#include <hb.h>
#include <hb-ot.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unicode/uscript.h>

// Positions of HarfBuzz are integers: this many of its units make a point.
#define KT_UNITS_PER_POINT 1024.0

static hb_blob_t *referenceTable(hb_face_t *face, hb_tag_t tag, void *userData) {
    CFDataRef data = CTFontCopyTable((CTFontRef) userData, (CTFontTableTag) tag, kCTFontTableOptionNoOptions);
    if (data == NULL)
        return NULL;
    return hb_blob_create((const char *) CFDataGetBytePtr(data), (unsigned int) CFDataGetLength(data),
                          HB_MEMORY_MODE_READONLY, (void *) data, (hb_destroy_func_t) CFRelease);
}

static hb_bool_t nominalGlyph(hb_font_t *font, void *fontData, hb_codepoint_t code, hb_codepoint_t *glyph,
                              void *userData) {
    UniChar units[2] = {(UniChar) code, 0};
    CGGlyph glyphs[2] = {0, 0};
    CFIndex length = 1;
    if (code > 0xFFFF) {
        units[0] = (UniChar) (0xD800 + ((code - 0x10000) >> 10));
        units[1] = (UniChar) (0xDC00 + (code & 0x3FF));
        length = 2;
    }
    CTFontGetGlyphsForCharacters((CTFontRef) fontData, units, glyphs, length);
    *glyph = glyphs[0];
    return glyphs[0] != 0;
}

static hb_position_t glyphAdvance(hb_font_t *font, void *fontData, hb_codepoint_t glyph, void *userData) {
    CGGlyph cgGlyph = (CGGlyph) glyph;
    CGSize advance = CGSizeZero;
    CTFontGetAdvancesForGlyphs((CTFontRef) fontData, kCTFontOrientationHorizontal, &cgGlyph, &advance, 1);
    return (hb_position_t) lround(advance.width * KT_UNITS_PER_POINT);
}

static hb_font_funcs_t *fontFuncs;

static void createFontFuncs(void) {
    fontFuncs = hb_font_funcs_create();
    hb_font_funcs_set_nominal_glyph_func(fontFuncs, nominalGlyph, NULL, NULL);
    hb_font_funcs_set_glyph_h_advance_func(fontFuncs, glyphAdvance, NULL, NULL);
    hb_font_funcs_make_immutable(fontFuncs);
}

// The tables of a font with feature settings: the settings of a font with a metamorphosis table are its default flags.
static hb_blob_t *referenceShapingTable(hb_face_t *face, hb_tag_t tag, void *userData) {
    if (tag != HB_TAG('m', 'o', 'r', 'x') && tag != HB_TAG('m', 'o', 'r', 't'))
        return referenceTable(face, tag, userData);
    NSArray *settings = (NSArray *) CTFontCopyFeatureSettings((CTFontRef) userData);
    if (settings == nil)
        return referenceTable(face, tag, userData);
    CFDataRef data = CTFontCopyTable((CTFontRef) userData, (CTFontTableTag) tag, kCTFontTableOptionNoOptions);
    CFDataRef set = data != NULL ? KTFontCopyMorphTable(data, tag == HB_TAG('m', 'o', 'r', 'x'), settings) : NULL;
    if (data != NULL)
        CFRelease(data);
    [settings release];
    if (set == NULL)
        return NULL;
    return hb_blob_create((const char *) CFDataGetBytePtr(set), (unsigned int) CFDataGetLength(set),
                          HB_MEMORY_MODE_READONLY, (void *) set, (hb_destroy_func_t) CFRelease);
}

static hb_font_t *createFont(CTFontRef font) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, createFontFuncs);

    hb_face_t *face = hb_face_create_for_tables(referenceShapingTable, (void *) CFRetain(font), (hb_destroy_func_t) CFRelease);
    hb_face_set_upem(face, CTFontGetUnitsPerEm(font));
    hb_font_t *tables = hb_font_create(face);
    hb_face_destroy(face);
    int scale = (int) lround(CTFontGetSize(font) * KT_UNITS_PER_POINT);
    hb_font_set_scale(tables, scale, scale);

    CFDictionaryRef variation = CTFontCopyVariation(font);
    if (variation != NULL) {
        for (NSNumber *axis in (NSDictionary *) variation)
            hb_font_set_variation(tables, (hb_tag_t) [axis unsignedIntValue],
                                  [[(NSDictionary *) variation objectForKey: axis] floatValue]);
        CFRelease(variation);
    }

    hb_font_t *result = hb_font_create_sub_font(tables);
    hb_font_destroy(tables);
    hb_font_set_funcs(result, fontFuncs, (void *) CFRetain(font), (hb_destroy_func_t) CFRelease);
    hb_font_make_immutable(result);
    return result;
}

// The fonts used last, the latest first.
#define KT_FONT_CACHE_SIZE 16
static struct {
    CTFontRef font;
    hb_font_t *shapingFont;
} fontCache[KT_FONT_CACHE_SIZE];
static pthread_mutex_t fontCacheLock = PTHREAD_MUTEX_INITIALIZER;

// The caller destroys the result.
static hb_font_t *copyShapingFont(CTFontRef font) {
    pthread_mutex_lock(&fontCacheLock);
    int found = 0;
    while (found < KT_FONT_CACHE_SIZE - 1 && fontCache[found].font != font && fontCache[found].font != NULL)
        found++;
    CTFontRef key = fontCache[found].font;
    hb_font_t *shapingFont = fontCache[found].shapingFont;
    if (key != font) {
        if (key != NULL) {
            CFRelease(key);
            hb_font_destroy(shapingFont);
        }
        key = (CTFontRef) CFRetain(font);
        shapingFont = createFont(font);
    }
    for (; found > 0; found--)
        fontCache[found] = fontCache[found - 1];
    fontCache[0].font = key;
    fontCache[0].shapingFont = shapingFont;
    hb_font_reference(shapingFont);
    pthread_mutex_unlock(&fontCacheLock);
    return shapingFont;
}

// The glyphs of a font that a feature on by default could replace or move: text without any of them is laid out glyph
// by glyph, which is much faster. One set for all sizes of a font, never freed.
typedef struct {
    bool all; // a metamorphosis table: whatever it does
    uint8_t glyphs[65536 / 8];
} KTTriggerSet;

static void addInputGlyphs(hb_face_t *face, hb_tag_t table, const hb_tag_t *featureTags, hb_set_t *input) {
    hb_set_t *lookups = hb_set_create();
    hb_ot_layout_collect_lookups(face, table, NULL, NULL, featureTags, lookups);
    for (hb_codepoint_t lookup = HB_SET_VALUE_INVALID; hb_set_next(lookups, &lookup);)
        hb_ot_layout_lookup_collect_glyphs(face, table, lookup, NULL, input, NULL, NULL);
    hb_set_destroy(lookups);
}

static KTTriggerSet *createTriggerSet(CTFontRef font) {
    static const hb_tag_t substitutions[] = {HB_TAG('r', 'l', 'i', 'g'), HB_TAG('l', 'i', 'g', 'a'),
                                             HB_TAG('c', 'l', 'i', 'g'), HB_TAG('c', 'a', 'l', 't'),
                                             HB_TAG('r', 'c', 'l', 't'), HB_TAG_NONE};
    // the kerning of a 'kern' table is applied without shaping
    static const hb_tag_t positioning[] = {HB_TAG('k', 'e', 'r', 'n'), HB_TAG_NONE};
    KTTriggerSet *set = calloc(1, sizeof(*set));
    if (set == NULL)
        return NULL;
    hb_face_t *face = hb_face_create_for_tables(referenceTable, (void *) CFRetain(font), (hb_destroy_func_t) CFRelease);
    hb_blob_t *morx = hb_face_reference_table(face, HB_TAG('m', 'o', 'r', 'x'));
    hb_blob_t *mort = hb_face_reference_table(face, HB_TAG('m', 'o', 'r', 't'));
    set->all = hb_blob_get_length(morx) != 0 || hb_blob_get_length(mort) != 0;
    hb_blob_destroy(morx);
    hb_blob_destroy(mort);
    if (!set->all) {
        hb_set_t *input = hb_set_create();
        addInputGlyphs(face, HB_OT_TAG_GSUB, substitutions, input);
        addInputGlyphs(face, HB_OT_TAG_GPOS, positioning, input);
        for (hb_codepoint_t glyph = HB_SET_VALUE_INVALID; hb_set_next(input, &glyph) && glyph < 65536;)
            if (glyph != 0)
                set->glyphs[glyph / 8] |= 1 << (glyph % 8);
        hb_set_destroy(input);
    }
    hb_face_destroy(face);
    return set;
}

static const KTTriggerSet *triggerSet(CTFontRef font) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static CFMutableDictionaryRef sets; // font name, glyph count and checksum -> KTTriggerSet *
    const void **slot = KTFontShapingSlot(font);
    if (slot == NULL)
        return NULL;
    const KTTriggerSet *set = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (set != NULL)
        return set;

    CFStringRef name = CTFontCopyPostScriptName(font);
    CFDataRef head = CTFontCopyTable(font, kCTFontTableHead, kCTFontTableOptionNoOptions);
    uint32_t checksum = 0;
    if (head != NULL && CFDataGetLength(head) >= 12)
        memcpy(&checksum, CFDataGetBytePtr(head) + 8, sizeof(checksum));
    CFStringRef key = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@/%ld/%u"), name, (long) CTFontGetGlyphCount(font),
                                               (unsigned) checksum);
    if (head != NULL)
        CFRelease(head);
    if (name != NULL)
        CFRelease(name);

    pthread_mutex_lock(&lock);
    if (sets == NULL)
        sets = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
    set = CFDictionaryGetValue(sets, key);
    if (set == NULL) {
        set = createTriggerSet(font);
        if (set != NULL)
            CFDictionarySetValue(sets, key, set);
    }
    pthread_mutex_unlock(&lock);
    CFRelease(key);
    __atomic_store_n(slot, (const void *) set, __ATOMIC_RELEASE);
    return set;
}

bool KTShapingDefaultsApply(CTFontRef font, const CGGlyph *glyphs, CFIndex count) {
    const KTTriggerSet *set = triggerSet(font);
    if (set == NULL)
        return false;
    if (set->all)
        return true;
    for (CFIndex i = 0; i < count; i++)
        if (set->glyphs[glyphs[i] / 8] & (1 << (glyphs[i] % 8)))
            return true;
    return false;
}

static UTF32Char codePointAt(const UniChar *text, CFIndex length, CFIndex at, CFIndex *units) {
    UniChar c = text[at];
    *units = 1;
    if (c >= 0xD800 && c <= 0xDBFF && at + 1 < length && text[at + 1] >= 0xDC00 && text[at + 1] <= 0xDFFF) {
        *units = 2;
        return 0x10000 + ((c - 0xD800) << 10) + (text[at + 1] - 0xDC00);
    }
    return c;
}

// Whether the font has a glyph for every character of the cluster that needs one.
static bool fontCovers(CTFontRef font, const UniChar *text, CFRange cluster) {
    for (CFIndex i = 0; i < cluster.length;) {
        CFIndex units;
        UTF32Char c = codePointAt(text, cluster.location + cluster.length, cluster.location + i, &units);
        // joiners, variation selectors and tags need no glyph of their own
        if (!(c == 0x200C || c == 0x200D || (c >= 0xFE00 && c <= 0xFE0F) || (c >= 0xE0000 && c <= 0xE0FFF))) {
            CGGlyph glyphs[2] = {0, 0};
            CTFontGetGlyphsForCharacters(font, text + cluster.location + i, glyphs, units);
            if (glyphs[0] == 0)
                return false;
        }
        i += units;
    }
    return true;
}

static bool shapeSpan(const UniChar *text, CFIndex textLength, CFIndex textStart, CFRange item, hb_script_t script,
                      CTFontRef font, bool rightToLeft, hb_language_t language, const hb_feature_t *features,
                      unsigned int featureCount, CGFloat spacing, KTShapedSpanHandler handler, void *context) {
    hb_font_t *shapingFont = copyShapingFont(font);
    hb_buffer_t *buffer = hb_buffer_create();
    // item.location counts from the start of the text, which includes the context around the range
    hb_buffer_add_utf16(buffer, text, (int) textLength, (unsigned int) item.location, (int) item.length);
    hb_buffer_set_direction(buffer, rightToLeft ? HB_DIRECTION_RTL : HB_DIRECTION_LTR);
    hb_buffer_set_script(buffer, script);
    if (language != HB_LANGUAGE_INVALID)
        hb_buffer_set_language(buffer, language);
    // Each glyph keeps the index of its own character (marks and reordered vowels too), as CoreText reports it.
    hb_buffer_set_cluster_level(buffer, HB_BUFFER_CLUSTER_LEVEL_CHARACTERS);
    hb_buffer_guess_segment_properties(buffer);
    // The features of the attributes, then those of the font's own settings: what is asked for by name wins (black-box
    // observation on Mac OS X 10.14.4: liga=0 beats NSLigatureAttributeName 2; test: coretext-default-features).
    hb_feature_t all[64];
    memcpy(all, features, featureCount * sizeof(*all));
    NSArray *settings = (NSArray *) CTFontCopyFeatureSettings(font);
    unsigned int allCount = featureCount + KTFontShapingFeatures(font, settings, all + featureCount, 64 - featureCount);
    [settings release];
    hb_shape(shapingFont, buffer, all, allCount);

    unsigned int count = 0;
    hb_glyph_info_t *info = hb_buffer_get_glyph_infos(buffer, &count);
    hb_glyph_position_t *position = hb_buffer_get_glyph_positions(buffer, &count);
    KTShapedSpan span = {font, CFRangeMake(textStart + item.location, item.length), count};
    span.glyphs = malloc(count * sizeof(*span.glyphs) + 1);
    span.positions = malloc(count * sizeof(*span.positions) + 1);
    span.advances = malloc(count * sizeof(*span.advances) + 1);
    span.indices = malloc(count * sizeof(*span.indices) + 1);
    bool ok = hb_buffer_allocation_successful(buffer) && span.glyphs != NULL && span.positions != NULL &&
              span.advances != NULL && span.indices != NULL;
    if (ok) {
        for (unsigned int i = 0; i < count; i++) {
            span.glyphs[i] = (CGGlyph) info[i].codepoint;
            span.indices[i] = textStart + info[i].cluster;
            CGFloat advance = position[i].x_advance / KT_UNITS_PER_POINT;
            // kerning and tracking add their value once after a base and its marks, which have no advance
            if (spacing != 0 && position[i].x_advance != 0)
                advance += spacing;
            span.positions[i] = CGPointMake(span.width + position[i].x_offset / KT_UNITS_PER_POINT,
                                            position[i].y_offset / KT_UNITS_PER_POINT);
            // As on macOS, the advance of a glyph reaches from where it is drawn, its offset included, to where the
            // next one starts before its own offset. Marks keep none.
            span.advances[i] = CGSizeMake(position[i].x_advance != 0 ? advance - position[i].x_offset / KT_UNITS_PER_POINT
                                                                     : advance, 0);
            span.width += advance;
        }
        ok = handler(context, &span);
    }
    free(span.glyphs);
    free(span.positions);
    free(span.advances);
    free(span.indices);
    hb_buffer_destroy(buffer);
    hb_font_destroy(shapingFont);
    return ok;
}

bool KTShapeRange(CFStringRef string, CFRange range, CFDictionaryRef attributes, CTFontRef font, bool rightToLeft,
                  KTShapedSpanHandler handler, void *context) {
    // some text on each side of the range is the context of the shaping (joining across a change of attributes)
    const CFIndex around = 5;
    CFIndex textStart = range.location > around ? range.location - around : 0;
    CFIndex textEnd = MIN(range.location + range.length + around, CFStringGetLength(string));
    CFIndex textLength = textEnd - textStart;
    UniChar *text = malloc((size_t) textLength * sizeof(*text));
    if (text == NULL)
        return false;
    CFStringGetCharacters(string, CFRangeMake(textStart, textLength), text);

    // What HarfBuzz does by itself is what CoreText does without being asked: common, contextual and required ligatures,
    // contextual alternates and kerning.
    hb_feature_t features[5];
    unsigned int featureCount = 0;
    NSDictionary *values = (NSDictionary *) attributes;
    NSNumber *kern = [values objectForKey: (id) kCTKernAttributeName];
    NSNumber *tracking = [values objectForKey: (id) kCTTrackingAttributeName];
    if (kern != nil && [kern doubleValue] == 0)
        features[featureCount++] = (hb_feature_t){HB_TAG('k', 'e', 'r', 'n'), 0, HB_FEATURE_GLOBAL_START,
                                                  HB_FEATURE_GLOBAL_END};
    // A ligature attribute of 0 switches the common and contextual ligatures off, one of 2 adds the rare ones; without
    // the attribute, tracking switches ligatures off and a kerning does not (black-box observation on Mac OS X 10.14.4;
    // test: coretext-default-features).
    NSNumber *ligatures = [values objectForKey: (id) kCTLigatureAttributeName];
    bool noLigatures = ligatures != nil ? [ligatures intValue] == 0 : [tracking doubleValue] != 0;
    if (noLigatures) {
        features[featureCount++] = (hb_feature_t){HB_TAG('l', 'i', 'g', 'a'), 0, HB_FEATURE_GLOBAL_START,
                                                  HB_FEATURE_GLOBAL_END};
        features[featureCount++] = (hb_feature_t){HB_TAG('c', 'l', 'i', 'g'), 0, HB_FEATURE_GLOBAL_START,
                                                  HB_FEATURE_GLOBAL_END};
    } else if ([ligatures intValue] >= 2) {
        features[featureCount++] = (hb_feature_t){HB_TAG('d', 'l', 'i', 'g'), 1, HB_FEATURE_GLOBAL_START,
                                                  HB_FEATURE_GLOBAL_END};
        features[featureCount++] = (hb_feature_t){HB_TAG('h', 'l', 'i', 'g'), 1, HB_FEATURE_GLOBAL_START,
                                                  HB_FEATURE_GLOBAL_END};
    }
    CGFloat spacing = [(tracking != nil ? tracking : kern) doubleValue];
    NSString *languageName = [values objectForKey: (id) kCTLanguageAttributeName];
    hb_language_t language = languageName != nil ? hb_language_from_string([languageName UTF8String], -1)
                                                 : HB_LANGUAGE_INVALID;

    // Stretches of one script and one font. Common and inherited characters (spaces, punctuation, marks) go with the
    // script before them, or the first one after them.
    bool ok = true;
    CFIndex rangeStart = range.location - textStart, rangeEnd = rangeStart + range.length;
    CFIndex spanStart = rangeStart;
    UScriptCode spanScript = USCRIPT_COMMON;
    CTFontRef spanFont = NULL, fallback = NULL;
    for (CFIndex at = rangeStart; ok && at < rangeEnd;) {
        CFRange composed = CFStringGetRangeOfComposedCharactersAtIndex(string, textStart + at);
        CFRange cluster = CFRangeMake(at, MIN(composed.location + composed.length - textStart, rangeEnd) - at);
        if (cluster.length <= 0)
            cluster.length = 1;

        CFIndex units;
        UTF32Char c = codePointAt(text, textLength, at, &units);
        UErrorCode error = U_ZERO_ERROR;
        UScriptCode script = uscript_getScript((UChar32) c, &error);
        if (U_FAILURE(error) || script == USCRIPT_INHERITED)
            script = USCRIPT_COMMON;

        CTFontRef clusterFont = font;
        bool emoji = c >= 0x1F000;
        if (emoji || !fontCovers(font, text, cluster)) {
            // the fallback found last serves as long as it has the glyphs
            if (fallback == NULL || !fontCovers(fallback, text, cluster)) {
                CFStringRef one = CFStringCreateWithCharacters(NULL, text + cluster.location, cluster.length);
                CTFontRef found = CTFontCreateForString(font, one, CFRangeMake(0, cluster.length));
                CFRelease(one);
                if (found != NULL) {
                    // the previous one stays alive until the stretch that uses it is shaped
                    if (fallback != NULL && fallback == spanFont) {
                        ok = shapeSpan(text, textLength, textStart, CFRangeMake(spanStart, at - spanStart),
                                       hb_script_from_string(uscript_getShortName(spanScript), -1), spanFont,
                                       rightToLeft, language, features, featureCount, spacing, handler, context);
                        spanStart = at;
                        spanFont = NULL;
                        spanScript = USCRIPT_COMMON;
                    }
                    if (fallback != NULL)
                        CFRelease(fallback);
                    fallback = found;
                    clusterFont = found;
                }
            } else {
                clusterFont = fallback;
            }
        }

        bool scriptChanges = script != USCRIPT_COMMON && spanScript != USCRIPT_COMMON && script != spanScript;
        if (ok && spanFont != NULL && (clusterFont != spanFont || scriptChanges)) {
            ok = shapeSpan(text, textLength, textStart, CFRangeMake(spanStart, at - spanStart),
                           hb_script_from_string(uscript_getShortName(spanScript), -1), spanFont, rightToLeft,
                           language, features, featureCount, spacing, handler, context);
            spanStart = at;
            spanScript = USCRIPT_COMMON;
        }
        spanFont = clusterFont;
        if (spanScript == USCRIPT_COMMON)
            spanScript = script;
        at += cluster.length;
    }
    if (ok && spanFont != NULL)
        ok = shapeSpan(text, textLength, textStart, CFRangeMake(spanStart, rangeEnd - spanStart),
                       hb_script_from_string(uscript_getShortName(spanScript), -1), spanFont, rightToLeft, language,
                       features, featureCount, spacing, handler, context);
    if (fallback != NULL)
        CFRelease(fallback);
    free(text);
    return ok;
}
