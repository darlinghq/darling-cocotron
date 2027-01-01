/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Text shaping with HarfBuzz. Glyphs and advances are those CoreText gives for the font, so that a shaped and an
// unshaped stretch of the same font agree; the rest (substitutions, positions) comes from the font's OpenType tables.
#import "KTShaper.h"
#import "KTCoreTextInternal.h"
#import "KTFontFeatures.h"
#import "KTDefaultIgnorables.h"
#import <Foundation/Foundation.h>
#include <hb.h>
#include <hb-ot.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unicode/uscript.h>

// Positions of HarfBuzz are 32-bit integers. The finer unit keeps the sum of the advances of a line as exact as that of
// the font's own advances; at sizes where it could overflow them, a coarser one is used.
static double unitsPerPoint(CTFontRef font) {
    return CTFontGetSize(font) < 8192 ? 65536.0 : 1024.0;
}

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
    return (hb_position_t) lround(advance.width * unitsPerPoint((CTFontRef) fontData));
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
    int scale = (int) lround(CTFontGetSize(font) * unitsPerPoint(font));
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

CFStringRef KTFontCopyFaceKey(CTFontRef font) {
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
    return key;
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

    CFStringRef key = KTFontCopyFaceKey(font);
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

// What shaping gives for a glyph; `cluster` counts from the start of what was shaped.
typedef struct {
    CGGlyph glyph;
    uint32_t cluster;
    hb_position_t advance, xOffset, yOffset;
} KTGlyph;

typedef struct {
    KTGlyph *glyphs;
    CFIndex count, capacity;
} KTGlyphs;

static bool reserveGlyphs(KTGlyphs *list, CFIndex more) {
    if (list->count + more <= list->capacity)
        return true;
    CFIndex capacity = MAX(list->capacity * 2, list->count + more + 16);
    KTGlyph *glyphs = realloc(list->glyphs, (size_t) capacity * sizeof(*glyphs));
    if (glyphs == NULL)
        return false;
    list->glyphs = glyphs;
    list->capacity = capacity;
    return true;
}

// The words shaped before in a font, so that text met again is not shaped again. A word here is a stretch without
// spaces with the space before and after it, if there is one; longer ones are shaped every time.
#define KT_WORD_LENGTH 18
#define KT_WORD_SLOTS 1024
typedef struct {
    UniChar text[KT_WORD_LENGTH];
    uint8_t length, script;
    uint16_t count;
    KTGlyph *glyphs;
} KTWord;

typedef struct {
    pthread_mutex_t lock;
    KTWord words[KT_WORD_SLOTS];
} KTWordCache;

static hb_user_data_key_t wordCacheKey;

static void freeWordCache(void *data) {
    KTWordCache *cache = data;
    for (int i = 0; i < KT_WORD_SLOTS; i++)
        free(cache->words[i].glyphs);
    pthread_mutex_destroy(&cache->lock);
    free(cache);
}

static bool shapeInto(hb_font_t *font, hb_buffer_t *buffer, const UniChar *text, CFIndex textLength, CFRange item,
                      hb_script_t script, bool rightToLeft, hb_language_t language, const hb_feature_t *features,
                      unsigned int featureCount, KTGlyphs *result) {
    hb_buffer_clear_contents(buffer);
    // item.location counts from the start of the text, which includes the context around the range
    hb_buffer_add_utf16(buffer, text, (int) textLength, (unsigned int) item.location, (int) item.length);
    hb_buffer_set_direction(buffer, rightToLeft ? HB_DIRECTION_RTL : HB_DIRECTION_LTR);
    hb_buffer_set_script(buffer, script);
    if (language != HB_LANGUAGE_INVALID)
        hb_buffer_set_language(buffer, language);
    // Each glyph keeps the index of its own character (marks and reordered vowels too), as CoreText reports it.
    hb_buffer_set_cluster_level(buffer, HB_BUFFER_CLUSTER_LEVEL_CHARACTERS);
    hb_buffer_guess_segment_properties(buffer);
    hb_shape(font, buffer, features, featureCount);

    unsigned int count = 0;
    hb_glyph_info_t *info = hb_buffer_get_glyph_infos(buffer, &count);
    hb_glyph_position_t *position = hb_buffer_get_glyph_positions(buffer, &count);
    if (!hb_buffer_allocation_successful(buffer) || !reserveGlyphs(result, count))
        return false;
    for (unsigned int i = 0; i < count; i++)
        result->glyphs[result->count++] = (KTGlyph){(CGGlyph) info[i].codepoint,
                                                    info[i].cluster - (uint32_t) item.location, position[i].x_advance,
                                                    position[i].x_offset, position[i].y_offset};
    return true;
}

// Appends the glyphs of a word of left-to-right text with the features on by default, from the cache if it has them.
static bool shapeWord(hb_font_t *font, KTWordCache *cache, hb_buffer_t *buffer, const UniChar *word, CFIndex length,
                      hb_script_t script, KTGlyphs *result) {
    uint8_t kind = script == HB_SCRIPT_LATIN;
    KTWord *slot = NULL;
    if (length <= KT_WORD_LENGTH) {
        uint32_t hash = 2166136261u ^ kind;
        for (CFIndex i = 0; i < length; i++)
            hash = (hash ^ word[i]) * 16777619u;
        slot = &cache->words[hash % KT_WORD_SLOTS];
        pthread_mutex_lock(&cache->lock);
        if (slot->length == length && slot->script == kind &&
            memcmp(slot->text, word, (size_t) length * sizeof(*word)) == 0) {
            bool ok = reserveGlyphs(result, slot->count);
            if (ok) {
                memcpy(result->glyphs + result->count, slot->glyphs, slot->count * sizeof(*slot->glyphs));
                result->count += slot->count;
            }
            pthread_mutex_unlock(&cache->lock);
            return ok;
        }
        pthread_mutex_unlock(&cache->lock);
    }
    CFIndex before = result->count;
    if (!shapeInto(font, buffer, word, length, CFRangeMake(0, length), script, false, HB_LANGUAGE_INVALID, NULL, 0,
                   result))
        return false;
    CFIndex count = result->count - before;
    if (slot != NULL && count <= UINT16_MAX) {
        KTGlyph *copy = malloc((size_t) count * sizeof(*copy) + 1);
        if (copy != NULL) {
            memcpy(copy, result->glyphs + before, (size_t) count * sizeof(*copy));
            pthread_mutex_lock(&cache->lock);
            free(slot->glyphs);
            slot->glyphs = copy;
            slot->count = (uint16_t) count;
            slot->length = (uint8_t) length;
            slot->script = kind;
            memcpy(slot->text, word, (size_t) length * sizeof(*word));
            pthread_mutex_unlock(&cache->lock);
        }
    }
    return true;
}

// Shapes the item word by word. Each word is shaped with the space before and after it and the character beyond that
// space, so that what a font does with a space or looks at past it (kerning, forms chosen by a neighbouring capital or
// digit) is there; only rules that look further into the next word are missed. A space between two words comes with the
// first of them. Returns false when the glyphs cannot be taken apart at the spaces: the item is then shaped as a whole.
static bool shapeWords(hb_font_t *font, KTWordCache *cache, hb_buffer_t *buffer, const UniChar *text, CFRange item,
                       hb_script_t script, KTGlyphs *result) {
    CFIndex start = item.location, end = start + item.length;
    KTGlyphs word = {0}, space = {0};
    UniChar single = ' ';
    bool ok = shapeWord(font, cache, buffer, &single, 1, HB_SCRIPT_COMMON, &space) && space.count == 1;
    bool plainSpace = false; // the space before `at` is not one a word was shaped with
    for (CFIndex at = start; ok && at < end;) {
        if (text[at] == ' ') {
            ok = reserveGlyphs(result, 1);
            if (ok) {
                result->glyphs[result->count] = space.glyphs[0];
                result->glyphs[result->count++].cluster = (uint32_t) (at - start);
                plainSpace = true;
                at++;
            }
            continue;
        }
        CFIndex next = at + 1;
        while (next < end && text[next] != ' ')
            next++;
        CFIndex before = at > start && text[at - 1] == ' ', after = next < end;
        // and the character beyond each of these spaces, unless it is half of a surrogate pair
        if (before && at - 1 > start && (text[at - 2] < 0xD800 || text[at - 2] > 0xDFFF))
            before = 2;
        if (after && next + 1 < end && (text[next + 1] < 0xD800 || text[next + 1] > 0xDFFF))
            after = 2;
        CFIndex from = at - before, length = next + after - from, wordEnd = next - from;
        word.count = 0;
        ok = shapeWord(font, cache, buffer, text + from, length, script, &word);
        // the glyphs of the word itself are those from `first` to `last`, and the space after it follows them
        CFIndex first = 0, last;
        while (ok && first < word.count && word.glyphs[first].cluster < (uint32_t) before)
            first++;
        for (last = first; ok && last < word.count && word.glyphs[last].cluster < (uint32_t) wordEnd; last++)
            ;
        ok = ok && first < last && word.glyphs[first].cluster == (uint32_t) before &&
             (!before || (first > 0 && word.glyphs[first - 1].cluster == (uint32_t) before - 1 &&
                          word.glyphs[first - 1].glyph == space.glyphs[0].glyph)) &&
             (!after || (last < word.count && word.glyphs[last].cluster == (uint32_t) wordEnd &&
                         word.glyphs[last].glyph == space.glyphs[0].glyph)) &&
             reserveGlyphs(result, last - first + 1);
        if (!ok)
            break;
        // spaces that no word came before take the kerning with the word after them from that word
        if (before && plainSpace)
            result->glyphs[result->count - 1].advance = word.glyphs[first - 1].advance;
        if (after)
            last++;
        for (CFIndex i = first; i < last; i++) {
            result->glyphs[result->count] = word.glyphs[i];
            result->glyphs[result->count++].cluster += (uint32_t) (from - start);
        }
        plainSpace = false;
        at = next + (after != 0);
    }
    free(word.glyphs);
    free(space.glyphs);
    return ok;
}

// The HarfBuzz fonts made so far, for fonts without feature settings by name, size, variation and matrix: a program may
// make its CTFont anew for every string.
static CFMutableDictionaryRef shapingFonts;
static pthread_mutex_t shapingFontsLock = PTHREAD_MUTEX_INITIALIZER;
#define KT_SHAPING_FONTS 64

static void releaseShapingFont(CFAllocatorRef allocator, const void *value) {
    hb_font_destroy((hb_font_t *) value);
}

// A HarfBuzz font with a word cache, over a copy of `font` that nothing else shapes with (so that the font object and
// the HarfBuzz font do not keep each other alive).
static hb_font_t *createCachedFont(CTFontRef font) {
    CTFontRef copy = CTFontCreateCopyWithAttributes(font, CTFontGetSize(font), NULL, NULL);
    if (copy == NULL)
        return NULL;
    hb_font_t *shapingFont = createFont(copy);
    CFRelease(copy);
    KTWordCache *cache = calloc(1, sizeof(*cache));
    if (cache != NULL) {
        pthread_mutex_init(&cache->lock, NULL);
        // an immutable font takes no user data: the sub-font that carries it is what is shaped with
        hb_font_t *carrier = hb_font_create_sub_font(shapingFont);
        hb_font_destroy(shapingFont);
        shapingFont = carrier;
        if (!hb_font_set_user_data(shapingFont, &wordCacheKey, cache, freeWordCache, true))
            freeWordCache(cache);
        hb_font_make_immutable(shapingFont);
    }
    return shapingFont;
}

// Feature settings as text, in their order: equal settings give equal text. NULL for settings with other values than
// numbers and strings.
static CFStringRef copySettingsText(NSArray *settings) {
    NSMutableString *text = [[NSMutableString alloc] init];
    for (NSDictionary *setting in settings) {
        if (![setting isKindOfClass: [NSDictionary class]]) {
            [text release];
            return NULL;
        }
        NSArray *keys = [[setting allKeys] sortedArrayUsingSelector: @selector(compare:)];
        for (NSString *key in keys) {
            id value = [setting objectForKey: key];
            if (![value isKindOfClass: [NSNumber class]] && ![value isKindOfClass: [NSString class]]) {
                [text release];
                return NULL;
            }
            [text appendFormat: @"%@=%@,", key, value];
        }
        [text appendString: @";"];
    }
    return (CFStringRef) text;
}

// Variation settings as text, by axis. (The description of a dictionary has its address in it.)
static CFStringRef copyVariationText(NSDictionary *variation) {
    NSMutableString *text = [[NSMutableString alloc] init];
    for (NSNumber *axis in [[variation allKeys] sortedArrayUsingSelector: @selector(compare:)])
        [text appendFormat: @"%u=%.6g,", [axis unsignedIntValue], [[variation objectForKey: axis] doubleValue]];
    return (CFStringRef) text;
}

// The HarfBuzz font of a font object, made once; the object keeps a reference until it goes away.
static hb_font_t *shapingFontOf(CTFontRef font) {
    hb_font_t **slot = (hb_font_t **) KTFontShaperSlot(font);
    if (slot == NULL)
        return NULL;
    hb_font_t *result = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (result != NULL)
        return result;

    NSArray *settings = (NSArray *) CTFontCopyFeatureSettings(font);
    CFStringRef key = NULL;
    CFStringRef settingsText = copySettingsText(settings);
    if (settingsText != NULL) {
        CFStringRef name = CTFontCopyPostScriptName(font);
        CFDictionaryRef variation = CTFontCopyVariation(font);
        CFStringRef variationText = copyVariationText((NSDictionary *) variation);
        CGAffineTransform matrix = CTFontGetMatrix(font);
        key = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@/%p/%g/%@/%g,%g,%g,%g/%@"), name, triggerSet(font),
                                       (double) CTFontGetSize(font), variationText,
                                       (double) matrix.a, (double) matrix.b, (double) matrix.c, (double) matrix.d, settingsText);
        CFRelease(variationText);
        CFRelease(settingsText);
        if (variation != NULL)
            CFRelease(variation);
        if (name != NULL)
            CFRelease(name);
    }
    [settings release];

    pthread_mutex_lock(&shapingFontsLock);
    result = __atomic_load_n(slot, __ATOMIC_ACQUIRE);
    if (result == NULL) {
        if (shapingFonts == NULL) {
            CFDictionaryValueCallBacks values = {0, NULL, releaseShapingFont, NULL, NULL};
            shapingFonts = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &values);
        }
        if (key != NULL)
            result = (hb_font_t *) CFDictionaryGetValue(shapingFonts, key);
        if (result != NULL) {
            hb_font_reference(result);
        } else {
            result = createCachedFont(font);
            if (result != NULL && key != NULL) {
                if (CFDictionaryGetCount(shapingFonts) >= KT_SHAPING_FONTS)
                    CFDictionaryRemoveAllValues(shapingFonts);
                CFDictionarySetValue(shapingFonts, key, hb_font_reference(result));
            }
        }
        __atomic_store_n(slot, result, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&shapingFontsLock);
    if (key != NULL)
        CFRelease(key);
    return result;
}

void KTShapingReleaseFont(void *shapingFont) {
    if (shapingFont != NULL)
        hb_font_destroy(shapingFont);
}

// Whether the font has a glyph for every character of the cluster that needs one.
static bool fontCovers(CTFontRef font, const UniChar *text, CFRange cluster) {
    for (CFIndex i = 0; i < cluster.length;) {
        CFIndex units;
        UTF32Char c = codePointAt(text, cluster.location + cluster.length, cluster.location + i, &units);
        // default-ignorable characters (joiners, direction marks, variation selectors, tags) need no glyph of their
        // own, so none of them asks for a fallback font
        if (!((c <= 0xFFFF && KTIsDefaultIgnorableCharacter((unsigned short) c)) || (c >= 0xE0000 && c <= 0xE0FFF))) {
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
    hb_font_t *shapingFont = shapingFontOf(font);
    hb_buffer_t *buffer = hb_buffer_create();
    KTGlyphs shaped = {0};
    // The features of the attributes, then those of the font's own settings: what is asked for by name wins (black-box
    // observation on Mac OS X 10.14.4: liga=0 beats NSLigatureAttributeName 2; test: coretext-default-features).
    hb_feature_t all[64];
    memcpy(all, features, featureCount * sizeof(*all));
    NSArray *settings = (NSArray *) CTFontCopyFeatureSettings(font);
    unsigned int allCount = featureCount + KTFontShapingFeatures(font, settings, all + featureCount, 64 - featureCount);
    [settings release];
    const KTTriggerSet *set = triggerSet(font);
    KTWordCache *cache = shapingFont != NULL ? hb_font_get_user_data(shapingFont, &wordCacheKey) : NULL;
    bool ok = shapingFont != NULL;
    if (ok && cache != NULL && allCount == 0 && !rightToLeft && language == HB_LANGUAGE_INVALID && set != NULL &&
        !set->all && (script == HB_SCRIPT_LATIN || script == HB_SCRIPT_COMMON) &&
        shapeWords(shapingFont, cache, buffer, text, item, script, &shaped)) {
        // cached or shaped word by word
    } else if (ok) {
        shaped.count = 0;
        ok = shapeInto(shapingFont, buffer, text, textLength, item, script, rightToLeft, language, all, allCount,
                       &shaped);
    }
    unsigned int count = (unsigned int) shaped.count;
    KTShapedSpan span = {font, CFRangeMake(textStart + item.location, item.length), count};
    span.glyphs = malloc(count * sizeof(*span.glyphs) + 1);
    span.positions = malloc(count * sizeof(*span.positions) + 1);
    span.advances = malloc(count * sizeof(*span.advances) + 1);
    span.indices = malloc(count * sizeof(*span.indices) + 1);
    ok = ok && span.glyphs != NULL && span.positions != NULL && span.advances != NULL && span.indices != NULL;
    if (ok) {
        double units = unitsPerPoint((CTFontRef) font);
        for (unsigned int i = 0; i < count; i++) {
            const KTGlyph *glyph = &shaped.glyphs[i];
            span.glyphs[i] = glyph->glyph;
            span.indices[i] = textStart + item.location + glyph->cluster;
            CGFloat advance = glyph->advance / units;
            // kerning and tracking add their value once after a base and its marks, which have no advance
            if (spacing != 0 && glyph->advance != 0)
                advance += spacing;
            span.positions[i] = CGPointMake(span.width + glyph->xOffset / units,
                                            glyph->yOffset / units);
            // As on macOS, the advance of a glyph reaches from where it is drawn, its offset included, to where the
            // next one starts before its own offset. Marks keep none.
            span.advances[i] = CGSizeMake(glyph->advance != 0 ? advance - glyph->xOffset / units : advance, 0);
            span.width += advance;
        }
        ok = handler(context, &span);
    }
    free(span.glyphs);
    free(span.positions);
    free(span.advances);
    free(span.indices);
    hb_buffer_destroy(buffer);
    free(shaped.glyphs);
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
    // HarfBuzz does not count the annotation controls among the ignorable characters and would draw the font's
    // missing glyph for them: it gets one that it hides
    for (CFIndex i = 0; i < textLength; i++)
        if (text[i] >= 0xFFF9 && text[i] <= 0xFFFB)
            text[i] = 0x200B;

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

    // Latin text the font has all glyphs for is one stretch: no need to look at it cluster by cluster.
    CFIndex first = range.location - textStart, last = first + range.length;
    bool simple = !rightToLeft && range.length > 0 && range.length <= 512, letters = false;
    for (CFIndex i = first; simple && i < last; i++) {
        simple = text[i] >= 0x20 && text[i] < 0x300 && !(text[i] >= 0x7F && text[i] < 0xA0);
        letters = letters || (text[i] >= 'A' && (text[i] | 0x20) <= 'z' && (text[i] | 0x20) >= 'a') ||
                  (text[i] >= 0xC0 && text[i] != 0xD7 && text[i] != 0xF7);
    }
    if (simple) {
        CGGlyph glyphs[512];
        if (CTFontGetGlyphsForCharacters(font, text + first, glyphs, range.length)) {
            bool shaped = shapeSpan(text, textLength, textStart, CFRangeMake(first, range.length),
                                    letters ? HB_SCRIPT_LATIN : HB_SCRIPT_COMMON, font, false, language, features,
                                    featureCount, spacing, handler, context);
            free(text);
            return shaped;
        }
    }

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
        // a cluster of nothing but an ignorable character stays with the stretch before it
        if (spanFont != NULL && cluster.length == 1 && KTIsDefaultIgnorableCharacter(text[cluster.location]))
            clusterFont = spanFont;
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
