/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// The font features of a font with AAT tables: CTFontCopyFeatures, from the 'feat' table. Which selectors are on by
// default is in the default flags of the 'morx' (or 'mort') table. The layouts of the tables are those of the TrueType
// Reference Manual.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>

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

CFArrayRef CTFontCopyFeatures(CTFontRef font) {
    if (font == NULL)
        return NULL;
    CFDataRef table = CTFontCopyTable(font, 'feat', kCTFontTableOptionNoOptions);
    if (table == NULL)
        return NULL;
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
