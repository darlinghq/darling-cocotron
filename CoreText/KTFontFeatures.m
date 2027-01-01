/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The font features of a font: CTFontCopyFeatures and the settings of kCTFontFeatureSettingsAttribute. A font with AAT
// tables lists its features in 'feat'; which selectors are on by default is in the default flags of the 'morx' (or
// 'mort') table. The layouts of the tables are those of the TrueType Reference Manual. A font with OpenType tables
// only has the features of the registry that its layout features stand for. The substitution itself is HarfBuzz's.
#import "KTFontFeatures.h"
#import "KTShaper.h"
#include <hb-ot.h>
#include <pthread.h>
#include <string.h>

CFStringRef CTFontCopyLocalizedNameByIDWithLanguages(CTFontRef font, CFIndex nameID, CFArrayRef languages,
                                                     CFStringRef *actualLanguage);

#define FEATURE_EXCLUSIVE 0x8000
#define FEATURE_DEFAULT_INDEX 0x4000

static uint16_t be16(const UInt8 *p) {
    return (uint16_t) (p[0] << 8 | p[1]);
}

static uint32_t be32(const UInt8 *p) {
    return (uint32_t) p[0] << 24 | (uint32_t) p[1] << 16 | (uint32_t) p[2] << 8 | p[3];
}

// QUIRK: which selectors are on by default comes from the default flags of the metamorphosis table: those whose entry
// changes nothing when applied to them. That holds for exclusive features too, whatever default the 'feat' table names.
// Not documented. Evidence: black-box observation on Mac OS X 10.14.4 (tier 2) with fonts made for it, through
// ATSUGetFontFeatureSelectors and CTFontCopyFeatures.
// Test: tests/coretext-font-features.m (quirk_default_selectors_from_morx)
typedef enum { KTSettingUnknown, KTSettingChanges, KTSettingDefault } KTSettingState;

// A 'mort' table counts its entries and subtables in 16 bits, a 'morx' table in 32.
static KTSettingState stateOfSetting(CFDataRef morph, BOOL extended, uint16_t type, uint16_t selector) {
    KTSettingState state = KTSettingUnknown;
    if (morph == NULL)
        return state;
    const UInt8 *bytes = CFDataGetBytePtr(morph);
    size_t length = (size_t) CFDataGetLength(morph);
    size_t header = extended ? 16 : 12;
    if (length < 8)
        return state;
    uint32_t chains = be32(bytes + 4);
    size_t at = 8;
    for (uint32_t chain = 0; chain < chains && at + header <= length; chain++) {
        uint32_t defaultFlags = be32(bytes + at);
        uint32_t chainLength = be32(bytes + at + 4);
        uint32_t entries = extended ? be32(bytes + at + 8) : be16(bytes + at + 8);
        for (uint32_t i = 0; i < entries && at + header + (size_t) (i + 1) * 12 <= length; i++) {
            const UInt8 *entry = bytes + at + header + (size_t) i * 12;
            if (be16(entry) != type || be16(entry + 2) != selector)
                continue;
            if (((defaultFlags & be32(entry + 8)) | be32(entry + 4)) != defaultFlags)
                return KTSettingChanges;
            state = KTSettingDefault;
        }
        if (chainLength < header || chainLength > length - at)
            break;
        at += chainLength;
    }
    return state;
}

// The index of the default selector of an exclusive feature: the one 'feat' names unless the metamorphosis table has
// another on by default.
static size_t exclusiveDefault(CFDataRef morph, BOOL extended, uint16_t type, const UInt8 *settings, size_t count,
                               size_t named) {
    if (count == 0 || stateOfSetting(morph, extended, type, be16(settings + named * 4)) == KTSettingDefault)
        return named;
    for (size_t i = 0; i < count; i++)
        if (stateOfSetting(morph, extended, type, be16(settings + i * 4)) == KTSettingDefault)
            return i;
    return named;
}

static void addName(NSMutableDictionary *dictionary, CTFontRef font, CFArrayRef languages, CFStringRef nameKey,
                    NSString *idKey, int16_t nameID) {
    [dictionary setObject: [NSNumber numberWithInt: nameID] forKey: idKey];
    CFStringRef name = CTFontCopyLocalizedNameByIDWithLanguages(font, nameID, languages, NULL);
    if (name != NULL) {
        [dictionary setObject: (NSString *) name forKey: (NSString *) nameKey];
        CFRelease(name);
    }
}

// The registered feature types and selectors that OpenType feature tags stand for, with the names of each.
// QUIRK: an OpenType-only font reports these features, a tag asked for on any font is taken for this pair, and the
// name codes are -100 * (type + 1) for a type and that minus 1 + selector for a selector. Not documented. Evidence:
// black-box observation of CTFontCopyFeatures and CTFontCopyFeatureSettings on Mac OS X 10.14.4 (tier 2) with fonts
// made for it that have one substitution per tag.
// Test: tests/coretext-font-feature-settings.m (quirk_features_of_opentype_fonts)
enum {
    KTEntryDefault = 1,   // on unless it is turned off
    KTEntryExclusive = 2, // the type takes one selector at a time
    KTEntryNoChange = 4,  // the selector that leaves the glyphs as they are
};

typedef struct {
    uint16_t type, selector;
    uint8_t flags;
    const char *tags; // separated by spaces
    NSString *typeName, *name;
} KTRegisteredFeature;

#define NC (KTEntryNoChange | KTEntryDefault | KTEntryExclusive)
#define EX KTEntryExclusive

static const KTRegisteredFeature registry[] = {
    { 0, 0, KTEntryDefault, "", @"All Typographic Features", @"On" },
    { 1, 2, KTEntryDefault, "liga", @"Ligatures", @"Common Ligatures" },
    { 1, 4, 0, "dlig", @"Ligatures", @"Rare Ligatures" },
    { 1, 18, KTEntryDefault, "clig", @"Ligatures", @"Contextual Ligatures" },
    { 1, 22, 0, "hlig", @"Ligatures", @"Historical Ligatures" },
    { 3, 14, 0, "unic", @"Letter Case", @"Unicase" },
    { 4, 0, KTEntryDefault, "vert vrt2", @"Vertical Substitution Forms", @"On" },
    { 6, 0, EX, "tnum", @"Number Spacing", @"Monospaced Numbers" },
    { 6, 1, EX, "pnum", @"Number Spacing", @"Proportional Numbers" },
    { 6, 4, NC, "", @"Number Spacing", @"No Change" },
    { 10, 0, NC, "", @"Vertical Position", @"Normal Vertical Position" },
    { 10, 1, EX, "sups", @"Vertical Position", @"Superiors/Superscripts" },
    { 10, 2, EX, "subs", @"Vertical Position", @"Inferiors/Subscripts" },
    { 10, 3, EX, "ordn", @"Vertical Position", @"Ordinals" },
    { 10, 4, EX, "sinf", @"Vertical Position", @"Scientific Inferiors" },
    { 11, 0, NC, "", @"Contextual Fractional Forms", @"No Fractional Forms" },
    { 11, 1, EX, "afrc", @"Contextual Fractional Forms", @"Vertical" },
    { 11, 2, EX, "frac", @"Contextual Fractional Forms", @"Diagonal" },
    { 14, 4, 0, "zero", @"Typographic Extras", @"Slashed Zero" },
    { 15, 10, 0, "mgrk", @"Mathematical Extras", @"Mathematical Greek Letter Forms" },
    { 17, 0, NC, "", @"Alternates", @"No Alternates" },
    { 17, 1, EX, "aalt", @"Alternates", @"Alternate 1" },
    { 19, 0, NC, "", @"Style Options", @"No Style Options" },
    { 19, 4, EX, "titl", @"Style Options", @"Titling Capitals" },
    { 20, 0, EX, "trad", @"Character Shape", @"Traditional Forms" },
    { 20, 1, EX, "smpl", @"Character Shape", @"Simplified Forms" },
    { 20, 2, EX, "jp78", @"Character Shape", @"JIS1978 Forms" },
    { 20, 3, EX, "jp83", @"Character Shape", @"JIS1983 Forms" },
    { 20, 4, EX, "jp90", @"Character Shape", @"JIS1990 Forms" },
    { 20, 10, EX, "expt", @"Character Shape", @"Expert Forms" },
    { 20, 11, EX, "jp04", @"Character Shape", @"JIS2004 Forms" },
    { 20, 12, EX, "hojo", @"Character Shape", @"Hojo Kanji Forms" },
    { 20, 13, EX, "nlck", @"Character Shape", @"NLC Kanji Forms" },
    { 20, 14, EX, "tnam", @"Character Shape", @"Traditional Name Forms" },
    { 20, 16, NC, "", @"Character Shape", @"No Change" },
    { 21, 0, EX, "onum", @"Number Case", @"Old-Style Figures" },
    { 21, 1, EX, "lnum", @"Number Case", @"Lining Figures" },
    { 21, 2, NC, "", @"Number Case", @"No Change" },
    { 22, 0, EX, "pwid pkna", @"Text Spacing", @"Proportional Widths" },
    { 22, 1, EX, "fwid", @"Text Spacing", @"Full Width" },
    { 22, 2, EX, "hwid", @"Text Spacing", @"Half Width" },
    { 22, 3, EX, "twid", @"Text Spacing", @"Third Width" },
    { 22, 4, EX, "qwid", @"Text Spacing", @"Quarter Width" },
    { 22, 5, EX, "palt valt vpal", @"Text Spacing", @"Alternate Proportional Widths" },
    { 22, 6, EX, "halt vhal", @"Text Spacing", @"Alternate Half Width" },
    { 22, 7, NC, "", @"Text Spacing", @"No Change" },
    { 22, 8, EX, "", @"Text Spacing", @"No Kerning" },
    { 23, 0, NC, "", @"Transliteration", @"None" },
    { 23, 1, EX, "hngl", @"Transliteration", @"Hanja to Hangul" },
    { 28, 2, 0, "ruby", @"Ruby Glyphs", @"On" },
    { 32, 2, 0, "ital", @"Italics", @"On" },
    { 33, 0, 0, "case", @"Case-Sensitive Layout", @"Capital Forms" },
    { 33, 2, 0, "cpsp", @"Case-Sensitive Layout", @"Capital Spacing" },
    { 34, 0, 0, "hkna", @"Optimized Kana Alternates", @"Horizontal Alternates" },
    { 34, 2, 0, "vkna", @"Optimized Kana Alternates", @"Vertical Alternates" },
#define SS(n, tag) { 35, 2 * n, 0, tag, @"Alternative Stylistic Sets", @"Stylistic Set " @#n }
    SS(1, "ss01"), SS(2, "ss02"), SS(3, "ss03"), SS(4, "ss04"), SS(5, "ss05"), SS(6, "ss06"), SS(7, "ss07"),
    SS(8, "ss08"), SS(9, "ss09"), SS(10, "ss10"), SS(11, "ss11"), SS(12, "ss12"), SS(13, "ss13"), SS(14, "ss14"),
    SS(15, "ss15"), SS(16, "ss16"), SS(17, "ss17"), SS(18, "ss18"), SS(19, "ss19"), SS(20, "ss20"),
    { 36, 0, KTEntryDefault, "calt", @"Contextual Alternates", @"Contextual Alternates" },
    { 36, 2, 0, "swsh", @"Contextual Alternates", @"Swash Alternates" },
    { 36, 4, 0, "cswh", @"Contextual Alternates", @"Contextual Swash Alternates" },
    { 37, 0, NC, "", @"Lower Case", @"No Change" },
    { 37, 1, EX, "smcp", @"Lower Case", @"Small Capitals" },
    { 37, 2, EX, "pcap", @"Lower Case", @"Petite Capitals" },
    { 38, 0, NC, "", @"Upper Case", @"No Change" },
    { 38, 1, EX, "c2sc", @"Upper Case", @"Small Capitals" },
    { 38, 2, EX, "c2pc", @"Upper Case", @"Petite Capitals" },
    { 40, 0, 0, "hist", @"Historical Forms", @"On" },
};
#define REGISTRY_SIZE (sizeof(registry) / sizeof(registry[0]))

static BOOL hasTable(CTFontRef font, CTFontTableTag tag) {
    CFDataRef table = CTFontCopyTable(font, tag, kCTFontTableOptionNoOptions);
    if (table != NULL)
        CFRelease(table);
    return table != NULL;
}

static BOOL hasMorphTable(CTFontRef font) {
    return hasTable(font, 'morx') || hasTable(font, 'mort');
}

static hb_blob_t *referenceTable(hb_face_t *face, hb_tag_t tag, void *userData) {
    CFDataRef data = CTFontCopyTable((CTFontRef) userData, (CTFontTableTag) tag, kCTFontTableOptionNoOptions);
    if (data == NULL)
        return NULL;
    return hb_blob_create((const char *) CFDataGetBytePtr(data), (unsigned int) CFDataGetLength(data),
                          HB_MEMORY_MODE_READONLY, (void *) data, (hb_destroy_func_t) CFRelease);
}

static hb_face_t *createFace(CTFontRef font) {
    hb_face_t *face = hb_face_create_for_tables(referenceTable, (void *) CFRetain(font), (hb_destroy_func_t) CFRelease);
    hb_face_set_upem(face, CTFontGetUnitsPerEm(font));
    hb_face_set_glyph_count(face, (unsigned int) CTFontGetGlyphCount(font));
    return face;
}

// The layout features of the font, with the name code a stylistic set has for itself (0 if none).
static NSDictionary *readLayoutTags(CTFontRef font) {
    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    hb_face_t *face = createFace(font);
    static const hb_tag_t layoutTables[] = { HB_OT_TAG_GSUB, HB_OT_TAG_GPOS };
    for (int table = 0; table < 2; table++) {
        unsigned int total = hb_ot_layout_table_get_feature_tags(face, layoutTables[table], 0, NULL, NULL);
        for (unsigned int i = 0; i < total; i++) {
            unsigned int count = 1;
            hb_tag_t tag = 0;
            hb_ot_layout_table_get_feature_tags(face, layoutTables[table], i, &count, &tag);
            if (count == 0)
                continue;
            char text[5] = {0};
            hb_tag_to_string(tag, text);
            NSString *key = [NSString stringWithUTF8String: text];
            if (key == nil)
                continue;
            hb_ot_name_id_t label = HB_OT_NAME_ID_INVALID;
            if (!hb_ot_layout_feature_get_name_ids(face, layoutTables[table], i, &label, NULL, NULL, NULL, NULL))
                label = HB_OT_NAME_ID_INVALID;
            if (label != HB_OT_NAME_ID_INVALID)
                [tags setObject: [NSNumber numberWithUnsignedInt: label] forKey: key];
            else if ([tags objectForKey: key] == nil)
                [tags setObject: [NSNumber numberWithInt: 0] forKey: key];
        }
    }
    hb_face_destroy(face);
    return tags;
}

// The same, read once for each face: fonts with feature settings are often made anew for every string.
static NSDictionary *layoutTags(CTFontRef font) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static NSMutableDictionary *known;
    NSString *key = (NSString *) KTFontCopyFaceKey(font);
    pthread_mutex_lock(&lock);
    NSDictionary *tags = [[known objectForKey: key] retain];
    pthread_mutex_unlock(&lock);
    if (tags == nil) {
        tags = [readLayoutTags(font) copy];
        pthread_mutex_lock(&lock);
        if (known == nil)
            known = [[NSMutableDictionary alloc] init];
        [known setObject: tags forKey: key];
        pthread_mutex_unlock(&lock);
    }
    [key release];
    return [tags autorelease];
}

static NSMutableDictionary *selectorEntry(uint16_t selector, NSString *name, NSNumber *nameID, BOOL isDefault) {
    NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInt: selector], (NSString *) kCTFontFeatureSelectorIdentifierKey,
            nameID, @"CTFeatureSelectorNameID", nil];
    [entry setValue: name forKey: (NSString *) kCTFontFeatureSelectorNameKey];
    if (isDefault)
        [entry setObject: (NSNumber *) kCFBooleanTrue forKey: (NSString *) kCTFontFeatureSelectorDefaultKey];
    return entry;
}

// The features of a font without 'feat': those its OpenType layout features stand for.
static CFArrayRef copyOpenTypeFeatures(CTFontRef font) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSDictionary *tags = layoutTags(font);
    BOOL present[REGISTRY_SIZE];
    BOOL any = NO;
    for (size_t i = 0; i < REGISTRY_SIZE; i++) {
        present[i] = NO;
        for (NSString *tag in [[NSString stringWithUTF8String: registry[i].tags] componentsSeparatedByString: @" "])
            if ([tags objectForKey: tag] != nil)
                present[i] = YES;
        any = any || present[i];
    }
    if (!any) {
        [pool drain];
        return NULL;
    }

    NSMutableArray *features = [[NSMutableArray alloc] init];
    for (size_t first = 0, end = 0; first < REGISTRY_SIZE; first = end) {
        uint16_t type = registry[first].type;
        BOOL used = type == 0;
        for (end = first; end < REGISTRY_SIZE && registry[end].type == type; end++)
            used = used || present[end];
        if (!used)
            continue;
        NSMutableArray *selectors = [NSMutableArray array];
        for (size_t i = first; i < end; i++) {
            const KTRegisteredFeature *entry = &registry[i];
            BOOL kerning = entry->type == 22 && entry->selector == 8 && [tags objectForKey: @"kern"] != nil;
            if (!(present[i] || kerning || type == 0 || (entry->flags & KTEntryNoChange) != 0))
                continue;
            NSString *name = entry->name;
            NSNumber *nameID = [NSNumber numberWithInt: -(100 * (type + 1) + 1 + entry->selector)];
            NSNumber *label = type == 35 ? [tags objectForKey: [NSString stringWithUTF8String: entry->tags]] : nil;
            if ([label intValue] != 0) {
                CFStringRef own = CTFontCopyLocalizedNameByIDWithLanguages(font, [label intValue], NULL, NULL);
                if (own != NULL) {
                    name = [(NSString *) own autorelease];
                    nameID = label;
                }
            }
            [selectors addObject: selectorEntry(entry->selector, name, nameID, (entry->flags & KTEntryDefault) != 0)];
        }
        NSMutableDictionary *feature = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                [NSNumber numberWithInt: type], (NSString *) kCTFontFeatureTypeIdentifierKey,
                registry[first].typeName, (NSString *) kCTFontFeatureTypeNameKey,
                [NSNumber numberWithInt: -100 * (type + 1)], @"CTFeatureTypeNameID",
                selectors, (NSString *) kCTFontFeatureTypeSelectorsKey, nil];
        if ((registry[first].flags & KTEntryExclusive) != 0)
            [feature setObject: (NSNumber *) kCFBooleanTrue forKey: (NSString *) kCTFontFeatureTypeExclusiveKey];
        [features addObject: feature];
    }
    [pool drain];
    return (CFArrayRef) features;
}

CFArrayRef CTFontCopyFeatures(CTFontRef font) {
    if (font == NULL)
        return NULL;
    CFDataRef table = CTFontCopyTable(font, 'feat', kCTFontTableOptionNoOptions);
    if (table == NULL)
        return hasMorphTable(font) ? NULL : copyOpenTypeFeatures(font);
    // callers need not have a pool of their own
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    BOOL extended = YES;
    CFDataRef morph = CTFontCopyTable(font, 'morx', kCTFontTableOptionNoOptions);
    if (morph == NULL) {
        extended = NO;
        morph = CTFontCopyTable(font, 'mort', kCTFontTableOptionNoOptions);
    }
    CFArrayRef languages = CFLocaleCopyPreferredLanguages();

    const UInt8 *bytes = CFDataGetBytePtr(table);
    size_t length = (size_t) CFDataGetLength(table);
    size_t count = length >= 12 ? be16(bytes + 4) : 0;
    NSMutableArray *features = [[NSMutableArray alloc] init];
    for (size_t i = 0; i < count && 12 + (i + 1) * 12 <= length; i++) {
        const UInt8 *record = bytes + 12 + i * 12;
        uint16_t type = be16(record);
        size_t settings = be16(record + 2);
        size_t offset = be32(record + 4);
        uint16_t flags = be16(record + 8);
        if (offset > length || settings > (length - offset) / 4)
            continue;
        BOOL exclusive = (flags & FEATURE_EXCLUSIVE) != 0;
        size_t defaultIndex = (flags & FEATURE_DEFAULT_INDEX) != 0 ? (flags & 0xFF) : 0;
        if (defaultIndex >= settings)
            defaultIndex = 0;
        if (exclusive)
            defaultIndex = exclusiveDefault(morph, extended, type, bytes + offset, settings, defaultIndex);

        NSMutableArray *selectors = [NSMutableArray array];
        for (size_t s = 0; s < settings; s++) {
            const UInt8 *setting = bytes + offset + s * 4;
            uint16_t selector = be16(setting);
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            [entry setObject: [NSNumber numberWithInt: selector]
                      forKey: (NSString *) kCTFontFeatureSelectorIdentifierKey];
            addName(entry, font, languages, kCTFontFeatureSelectorNameKey, @"CTFeatureSelectorNameID",
                    (int16_t) be16(setting + 2));
            if (exclusive ? s == defaultIndex : stateOfSetting(morph, extended, type, selector) == KTSettingDefault)
                [entry setObject: (NSNumber *) kCFBooleanTrue forKey: (NSString *) kCTFontFeatureSelectorDefaultKey];
            [selectors addObject: entry];
        }

        NSMutableDictionary *feature = [NSMutableDictionary dictionary];
        [feature setObject: [NSNumber numberWithInt: type] forKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
        addName(feature, font, languages, kCTFontFeatureTypeNameKey, @"CTFeatureTypeNameID", (int16_t) be16(record + 10));
        if (exclusive)
            [feature setObject: (NSNumber *) kCFBooleanTrue forKey: (NSString *) kCTFontFeatureTypeExclusiveKey];
        [feature setObject: selectors forKey: (NSString *) kCTFontFeatureTypeSelectorsKey];
        [features addObject: feature];
    }

    CFRelease(languages);
    if (morph != NULL)
        CFRelease(morph);
    CFRelease(table);
    [pool drain];
    if ([features count] == 0) {
        [features release];
        return NULL;
    }
    return (CFArrayRef) features;
}

// The description of a feature type among those of a font, when it takes the selector. A type that takes several
// selectors at once lists the even ones; the odd number after one turns it off.
static NSDictionary *featureWithSelector(NSArray *features, int type, int selector, BOOL *exclusive,
                                         BOOL *isDefault) {
    for (NSDictionary *feature in features) {
        if ([[feature objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey] intValue] != type)
            continue;
        *exclusive = [[feature objectForKey: (NSString *) kCTFontFeatureTypeExclusiveKey] boolValue];
        for (NSDictionary *entry in [feature objectForKey: (NSString *) kCTFontFeatureTypeSelectorsKey]) {
            int listed = [[entry objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey] intValue];
            if (listed != (*exclusive ? selector : selector & ~1))
                continue;
            BOOL on = [[entry objectForKey: (NSString *) kCTFontFeatureSelectorDefaultKey] boolValue];
            *isDefault = !*exclusive && (selector & 1) != 0 ? !on : on;
            return feature;
        }
        return nil;
    }
    return nil;
}

// The registry entry that lists an OpenType tag.
static const KTRegisteredFeature *registeredTag(NSString *tag) {
    if ([tag length] != 4)
        return NULL;
    for (size_t i = 0; i < REGISTRY_SIZE; i++)
        if (strstr(registry[i].tags, [tag UTF8String]) != NULL)
            return &registry[i];
    return NULL;
}

// Layout features that layout applies by itself and that no setting turns on or off.
static BOOL isLayoutOnlyTag(NSString *tag) {
    static const char *const layoutOnly = "kern locl rlig mark mkmk ccmp init fina medi med2 fin2 fin3 isol abvm blwm "
                                          "abvf abvs blwf blws half haln nukt akhn rphf pref pstf pres psts vatu cjct "
                                          "rkrf curs dist mset rclt rvrn ljmo vjmo tjmo";
    return [tag length] == 4 && strstr(layoutOnly, [tag UTF8String]) != NULL;
}

static NSString *openTypeTagOfSetting(id setting) {
    id tag = [setting isKindOfClass: [NSString class]]
            ? setting
            : [setting isKindOfClass: [NSDictionary class]]
                    ? [(NSDictionary *) setting objectForKey: (NSString *) kCTFontOpenTypeFeatureTag]
                    : nil;
    return [tag isKindOfClass: [NSString class]] ? tag : nil;
}

static BOOL isNumber(id value) {
    return [value isKindOfClass: [NSNumber class]];
}

// QUIRK: which requests end up as settings. A pair the font does not have is ignored and replaces nothing; a later
// selector of an exclusive type, or the other one of an on and off pair, replaces the earlier; what equals the font's
// default is dropped; an OpenType tag may be given as a bare string, has the value 1 unless one is given and keeps the
// pair it stands for next to it. Not documented. Evidence: black-box observation of CTFontCopyFeatureSettings on
// Mac OS X 10.14.4 (tier 2). Test: tests/coretext-font-feature-settings.m (quirk_settings_normalisation)
NSArray *KTFontMergedFeatureSettings(CTFontRef font, NSArray *current, NSArray *requested) {
    if (![requested isKindOfClass: [NSArray class]] || [requested count] == 0)
        return current;
    NSArray *features = [(NSArray *) CTFontCopyFeatures(font) autorelease];
    BOOL morph = hasMorphTable(font);
    NSDictionary *tags = nil;
    NSMutableArray *settings = [NSMutableArray array];

    // current settings are asked for again, so that they are checked against this font
    NSArray *all = current != nil ? [current arrayByAddingObjectsFromArray: requested] : requested;
    for (id setting in all) {
        NSString *tag = openTypeTagOfSetting(setting);
        NSDictionary *dictionary = [setting isKindOfClass: [NSDictionary class]] ? setting : nil;
        id type = [dictionary objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
        id selector = [dictionary objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey];
        int value = 1;
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        if (tag != nil) {
            id number = [dictionary objectForKey: (NSString *) kCTFontOpenTypeFeatureValue];
            if (isNumber(number))
                value = [number intValue];
            [result setObject: tag forKey: (NSString *) kCTFontOpenTypeFeatureTag];
            [result setObject: [NSNumber numberWithInt: value] forKey: (NSString *) kCTFontOpenTypeFeatureValue];
            const KTRegisteredFeature *entry = registeredTag(tag);
            type = selector = nil;
            if (entry != NULL) {
                int wanted = entry->selector;
                if ([tag isEqualToString: @"aalt"]) {
                    wanted = value;
                } else if (value == 0 && (entry->flags & KTEntryExclusive) == 0) {
                    wanted |= 1;
                } else if (value == 0) {
                    for (size_t i = 0; i < REGISTRY_SIZE; i++)
                        if (registry[i].type == entry->type && (registry[i].flags & KTEntryNoChange) != 0)
                            wanted = registry[i].selector;
                }
                type = [NSNumber numberWithInt: entry->type];
                selector = [NSNumber numberWithInt: wanted];
            }
        }

        BOOL exclusive = NO, isDefault = NO;
        if (isNumber(type) && isNumber(selector)) {
            if (featureWithSelector(features, [type intValue], [selector intValue], &exclusive, &isDefault) == nil)
                continue;
            [result setObject: type forKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
            [result setObject: selector forKey: (NSString *) kCTFontFeatureSelectorIdentifierKey];
        } else {
            // a tag without a registered feature stands for itself in an OpenType font that has it
            if (tag == nil || morph || value == 0 || isLayoutOnlyTag(tag))
                continue;
            if (tags == nil)
                tags = layoutTags(font);
            if ([tags objectForKey: tag] == nil)
                continue;
            type = selector = nil;
        }

        // the new setting takes the place of the ones it contradicts
        for (NSUInteger i = [settings count]; i-- > 0;) {
            NSDictionary *other = [settings objectAtIndex: i];
            id otherType = [other objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
            BOOL replaced;
            if (type != nil && otherType != nil) {
                int otherSelector = [[other objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey] intValue];
                replaced = [otherType intValue] == [type intValue] &&
                        (exclusive || (otherSelector | 1) == ([selector intValue] | 1));
            } else {
                replaced = tag != nil && [tag isEqual: [other objectForKey: (NSString *) kCTFontOpenTypeFeatureTag]];
            }
            if (replaced)
                [settings removeObjectAtIndex: i];
        }
        [settings addObject: result];
    }

    // what the font does anyway is not a setting
    for (NSUInteger i = [settings count]; i-- > 0;) {
        NSDictionary *setting = [settings objectAtIndex: i];
        id type = [setting objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
        BOOL exclusive = NO, isDefault = NO;
        if (type != nil &&
            featureWithSelector(features, [type intValue],
                                [[setting objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey] intValue],
                                &exclusive, &isDefault) != nil &&
            isDefault)
            [settings removeObjectAtIndex: i];
    }
    return [settings count] != 0 ? [NSArray arrayWithArray: settings] : nil;
}

static unsigned int appendShapingFeature(hb_feature_t *features, unsigned int count, unsigned int capacity,
                                         hb_tag_t tag, uint32_t value) {
    if (count < capacity) {
        features[count] = (hb_feature_t){tag, value, HB_FEATURE_GLOBAL_START, HB_FEATURE_GLOBAL_END};
        count++;
    }
    return count;
}

// The OpenType features that a feature dictionary stands for.
static unsigned int featuresOfSetting(NSDictionary *setting, hb_feature_t *features, unsigned int count,
                                      unsigned int capacity) {
    NSString *tag = openTypeTagOfSetting(setting);
    if (tag != nil) {
        id number = [setting isKindOfClass: [NSDictionary class]]
                ? [setting objectForKey: (NSString *) kCTFontOpenTypeFeatureValue]
                : nil;
        return appendShapingFeature(features, count, capacity, hb_tag_from_string([tag UTF8String], -1),
                                    isNumber(number) ? (uint32_t) [number intValue] : 1);
    }
    id type = [setting objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
    id selector = [setting objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey];
    if (!isNumber(type) || !isNumber(selector))
        return count;
    int wantedType = [type intValue], wanted = [selector intValue];
    if (wantedType == 22 && wanted == 8)
        return appendShapingFeature(features, count, capacity, HB_TAG('k', 'e', 'r', 'n'), 0);
    for (size_t i = 0; i < REGISTRY_SIZE; i++) {
        const KTRegisteredFeature *entry = &registry[i];
        BOOL off = (entry->flags & KTEntryExclusive) == 0 && entry->type != 0 && wanted == (entry->selector | 1);
        if (entry->type != wantedType || (entry->selector != wanted && !off))
            continue;
        for (NSString *name in [[NSString stringWithUTF8String: entry->tags] componentsSeparatedByString: @" "])
            if ([name length] == 4)
                count = appendShapingFeature(features, count, capacity, hb_tag_from_string([name UTF8String], 4),
                                             off ? 0 : 1);
    }
    return count;
}

unsigned int KTFontShapingFeatures(CTFontRef font, NSArray *settings, hb_feature_t *features, unsigned int capacity) {
    if (settings == nil || hasMorphTable(font))
        return 0;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    unsigned int count = 0;
    for (NSDictionary *setting in settings)
        count = featuresOfSetting(setting, features, count, capacity);
    [pool drain];
    return count;
}

static void setBE32(UInt8 *p, uint32_t value) {
    p[0] = (UInt8) (value >> 24);
    p[1] = (UInt8) (value >> 16);
    p[2] = (UInt8) (value >> 8);
    p[3] = (UInt8) value;
}

typedef uint32_t (*KTChainFlags)(const void *context, uint32_t defaultFlags, const UInt8 *entries, uint32_t count);

// A copy of the table in which the default flags of each chain are what `flags` returns for it.
static CFDataRef copyMorphWithFlags(CFDataRef table, BOOL extended, KTChainFlags flags, const void *context) {
    size_t length = (size_t) CFDataGetLength(table);
    size_t header = extended ? 16 : 12;
    CFMutableDataRef copy = CFDataCreateMutableCopy(kCFAllocatorDefault, 0, table);
    if (copy == NULL || length < 8)
        return copy;
    UInt8 *bytes = CFDataGetMutableBytePtr(copy);
    uint32_t chains = be32(bytes + 4);
    size_t at = 8;
    for (uint32_t chain = 0; chain < chains && at + header <= length; chain++) {
        uint32_t chainLength = be32(bytes + at + 4);
        uint32_t entries = extended ? be32(bytes + at + 8) : be16(bytes + at + 8);
        if (entries > (length - at - header) / 12)
            break;
        setBE32(bytes + at, flags(context, be32(bytes + at), bytes + at + header, entries));
        if (chainLength < header || chainLength > length - at)
            break;
        at += chainLength;
    }
    return copy;
}

// The flags of a chain with the settings applied to its default flags, as the TrueType Reference Manual describes.
static uint32_t flagsOfSettings(const void *context, uint32_t flags, const UInt8 *entries, uint32_t count) {
    for (NSDictionary *setting in (NSArray *) context) {
        id type = [setting objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
        id selector = [setting objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey];
        if (!isNumber(type) || !isNumber(selector))
            continue;
        for (uint32_t i = 0; i < count; i++) {
            const UInt8 *entry = entries + (size_t) i * 12;
            if (be16(entry) == [type intValue] && be16(entry + 2) == [selector intValue])
                flags = (flags & be32(entry + 8)) | be32(entry + 4);
        }
    }
    return flags;
}

CFDataRef KTFontCopyMorphTable(CFDataRef table, BOOL extended, NSArray *settings) {
    return copyMorphWithFlags(table, extended, flagsOfSettings, settings);
}

// The flags that a pair turns on, or none for a NULL context.
static uint32_t flagsOfPair(const void *context, uint32_t defaultFlags, const UInt8 *entries, uint32_t count) {
    const int *pair = context;
    uint32_t flags = 0;
    for (uint32_t i = 0; pair != NULL && i < count; i++) {
        const UInt8 *entry = entries + (size_t) i * 12;
        if (be16(entry) == pair[0] && be16(entry + 2) == pair[1])
            flags |= be32(entry + 4);
    }
    return flags;
}

// A font whose characters U+F0000 and up stand for its glyphs, so that any glyph can be shaped by itself.
#define GLYPH_CHARACTERS 0xF0000

static hb_bool_t glyphOfCharacter(hb_font_t *font, void *fontData, hb_codepoint_t code, hb_codepoint_t *glyph,
                                  void *userData) {
    *glyph = code >= GLYPH_CHARACTERS ? code - GLYPH_CHARACTERS : 0;
    return code >= GLYPH_CHARACTERS;
}

typedef struct {
    CTFontRef font;
    CFDataRef morph;
    hb_tag_t morphTag;
} KTMorphFace;

static hb_blob_t *referenceMorphFaceTable(hb_face_t *face, hb_tag_t tag, void *userData) {
    const KTMorphFace *info = userData;
    if (tag != info->morphTag)
        return referenceTable(face, tag, (void *) info->font);
    return hb_blob_create((const char *) CFDataGetBytePtr(info->morph), (unsigned int) CFDataGetLength(info->morph),
                          HB_MEMORY_MODE_READONLY, (void *) CFRetain(info->morph), (hb_destroy_func_t) CFRelease);
}

static hb_font_t *createGlyphFont(KTMorphFace *info) {
    hb_face_t *face = hb_face_create_for_tables(referenceMorphFaceTable, info, NULL);
    hb_face_set_upem(face, CTFontGetUnitsPerEm(info->font));
    hb_face_set_glyph_count(face, (unsigned int) CTFontGetGlyphCount(info->font));
    hb_font_t *tables = hb_font_create(face);
    hb_face_destroy(face);
    hb_font_t *font = hb_font_create_sub_font(tables);
    hb_font_destroy(tables);
    hb_font_funcs_t *funcs = hb_font_funcs_create();
    hb_font_funcs_set_nominal_glyph_func(funcs, glyphOfCharacter, NULL, NULL);
    hb_font_set_funcs(font, funcs, NULL, NULL);
    hb_font_funcs_destroy(funcs);
    return font;
}

// Whether two fonts draw the glyph differently.
static BOOL shapesDifferently(hb_font_t *const fonts[2], hb_buffer_t *const buffers[2], uint32_t glyph) {
    const hb_glyph_info_t *info[2];
    unsigned int count[2];
    for (int i = 0; i < 2; i++) {
        hb_codepoint_t character = GLYPH_CHARACTERS + glyph;
        hb_buffer_clear_contents(buffers[i]);
        hb_buffer_add_codepoints(buffers[i], &character, 1, 0, 1);
        hb_buffer_set_direction(buffers[i], HB_DIRECTION_LTR);
        hb_buffer_set_script(buffers[i], HB_SCRIPT_LATIN);
        hb_shape(fonts[i], buffers[i], NULL, 0);
        info[i] = hb_buffer_get_glyph_infos(buffers[i], &count[i]);
    }
    if (count[0] != count[1])
        return YES;
    for (unsigned int i = 0; i < count[0]; i++)
        if (info[0][i].codepoint != info[1][i].codepoint)
            return YES;
    return NO;
}

// The glyphs that the subtables a setting turns on replace when they stand alone. A ligature's glyphs are not found
// this way.
static void addMorphCoverage(CTFontRef font, CFDataRef table, BOOL extended, const int pair[2],
                             CFMutableBitVectorRef coverage, CFIndex glyphs) {
    CFDataRef on = copyMorphWithFlags(table, extended, flagsOfPair, pair);
    CFDataRef off = copyMorphWithFlags(table, extended, flagsOfPair, NULL);
    if (on != NULL && off != NULL) {
        KTMorphFace onFace = { font, on, extended ? HB_TAG('m', 'o', 'r', 'x') : HB_TAG('m', 'o', 'r', 't') };
        KTMorphFace offFace = { font, off, onFace.morphTag };
        hb_font_t *const fonts[2] = { createGlyphFont(&onFace), createGlyphFont(&offFace) };
        hb_buffer_t *const buffers[2] = { hb_buffer_create(), hb_buffer_create() };
        for (CFIndex glyph = 0; glyph < glyphs; glyph++)
            if (shapesDifferently(fonts, buffers, (uint32_t) glyph))
                CFBitVectorSetBitAtIndex(coverage, glyph, 1);
        for (int i = 0; i < 2; i++) {
            hb_buffer_destroy(buffers[i]);
            hb_font_destroy(fonts[i]);
        }
    }
    if (on != NULL)
        CFRelease(on);
    if (off != NULL)
        CFRelease(off);
}

static void addOpenTypeCoverage(CTFontRef font, NSDictionary *feature, CFMutableBitVectorRef coverage,
                                CFIndex glyphs) {
    hb_feature_t wanted[8];
    unsigned int count = featuresOfSetting(feature, wanted, 0, 8);
    hb_tag_t tags[9];
    unsigned int tagCount = 0;
    for (unsigned int i = 0; i < count; i++)
        if (wanted[i].value != 0)
            tags[tagCount++] = wanted[i].tag;
    if (tagCount == 0)
        return;
    tags[tagCount] = HB_TAG_NONE;

    hb_face_t *face = createFace(font);
    hb_set_t *lookups = hb_set_create();
    hb_set_t *input = hb_set_create();
    hb_ot_layout_collect_lookups(face, HB_OT_TAG_GSUB, NULL, NULL, tags, lookups);
    for (hb_codepoint_t lookup = HB_SET_VALUE_INVALID; hb_set_next(lookups, &lookup);)
        hb_ot_layout_lookup_collect_glyphs(face, HB_OT_TAG_GSUB, lookup, NULL, input, NULL, NULL);
    for (hb_codepoint_t glyph = HB_SET_VALUE_INVALID; hb_set_next(input, &glyph);)
        if ((CFIndex) glyph < glyphs)
            CFBitVectorSetBitAtIndex(coverage, glyph, 1);
    hb_set_destroy(input);
    hb_set_destroy(lookups);
    hb_face_destroy(face);
}

// Observed on Mac OS X 10.14.4 (black-box, tier 2): the vector has a bit for every glyph, set for the glyphs a
// substitution of the feature starts from, and an empty dictionary gives a vector of no bits. For an OpenType
// ligature the glyphs after the first are set too here (HarfBuzz gives a lookup's input glyphs together).
// Test: tests/coretext-font-feature-settings.m (testCoverage)
CFBitVectorRef KTFontCopyFeatureCoverage(CTFontRef font, CFDictionaryRef feature) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSDictionary *wanted = (NSDictionary *) feature;
    CFIndex glyphs = [wanted count] != 0 ? CTFontGetGlyphCount(font) : 0;
    CFMutableBitVectorRef coverage = CFBitVectorCreateMutable(kCFAllocatorDefault, glyphs);
    if (coverage == NULL) {
        [pool drain];
        return NULL;
    }
    CFBitVectorSetCount(coverage, glyphs);
    if (glyphs != 0) {
        BOOL extended = YES;
        CFDataRef morph = CTFontCopyTable(font, 'morx', kCTFontTableOptionNoOptions);
        if (morph == NULL) {
            extended = NO;
            morph = CTFontCopyTable(font, 'mort', kCTFontTableOptionNoOptions);
        }
        if (morph == NULL) {
            addOpenTypeCoverage(font, wanted, coverage, glyphs);
        } else {
            // a tag counts as the pair it is taken for
            id type = [wanted objectForKey: (NSString *) kCTFontFeatureTypeIdentifierKey];
            id selector = [wanted objectForKey: (NSString *) kCTFontFeatureSelectorIdentifierKey];
            NSString *tag = openTypeTagOfSetting(wanted);
            const KTRegisteredFeature *entry = tag != nil ? registeredTag(tag) : NULL;
            if (entry != NULL) {
                type = [NSNumber numberWithInt: entry->type];
                selector = [NSNumber numberWithInt: entry->selector];
            }
            if (isNumber(type) && isNumber(selector)) {
                const int pair[2] = { [type intValue], [selector intValue] };
                addMorphCoverage(font, morph, extended, pair, coverage, glyphs);
            }
            CFRelease(morph);
        }
    }
    CFBitVectorRef result = CFBitVectorCreateCopy(kCFAllocatorDefault, coverage);
    CFRelease(coverage);
    [pool drain];
    return result;
}
