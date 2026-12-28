// CFLAGS: -framework CoreText -framework CoreGraphics -framework Foundation
// CTFontCopyName, and CTFontCopyLocalizedNameByIDWithLanguages, CTFontCopySampleLettersWithLanguages and
// CTFontDescriptorCopyDownloadableFontAttributesForRequests (exported by CoreText, not declared in the SDK headers). The
// names come from a font made here: an installed one with another name table. The answers for names are those of
// macOS 26.7.3; the sample texts are our own.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

extern CFStringRef CTFontCopyLocalizedNameByIDWithLanguages(CTFontRef font, CFIndex nameID, CFArrayRef languages, CFStringRef *actualLanguage);
extern CFArrayRef CTFontCopySampleLettersWithLanguages(CTFontRef font, int kind, CFArrayRef languages);
extern CFStringRef CTFontCopySampleStringWithLanguages(CTFontRef font, int kind, CFArrayRef languages, CFStringRef *actualLanguage);
extern CFArrayRef CTFontDescriptorCopyDownloadableFontAttributesForRequests(CFArrayRef requests);

static int failures;

static void expect(NSString *what, id got, id expected)
{
    if (got == expected || [got isEqual: expected])
        return;
    printf("FAIL: %s: got %s, expected %s\n", [what UTF8String], [[got description] UTF8String], [[expected description] UTF8String]);
    failures++;
}

static void append(NSMutableData *data, uint32_t value, int bytes)
{
    while (bytes-- > 0)
        [data appendBytes: &(uint8_t){ value >> (8 * bytes) } length: 1];
}

struct Name { int platform, encoding, language, nameID; NSString *text; };

static NSData *nameTable(const struct Name *names, int count)
{
    NSMutableData *table = [NSMutableData data], *strings = [NSMutableData data];
    append(table, 0, 2);
    append(table, count, 2);
    append(table, 6 + 12 * count, 2);
    for (int i = 0; i < count; i++) {
        NSData *text = [names[i].text dataUsingEncoding: names[i].platform == 3 ? NSUTF16BigEndianStringEncoding : NSMacOSRomanStringEncoding];
        int fields[] = { names[i].platform, names[i].encoding, names[i].language, names[i].nameID, (int) [text length], (int) [strings length] };
        for (int k = 0; k < 6; k++)
            append(table, fields[k], 2);
        [strings appendData: text];
    }
    [table appendData: strings];
    return table;
}

// The tables of an installed font with this name table.
static CTFontRef createFont(const struct Name *names, int count)
{
    CTFontRef source = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    NSArray *tags = [(NSArray *) CTFontCopyAvailableTables(source, kCTFontTableOptionNoOptions) autorelease];
    NSMutableData *header = [NSMutableData data], *body = [NSMutableData data];
    int tables = (int) [tags count], power = 1, shift = 0;
    while (power * 2 <= tables) { power *= 2; shift++; }
    BOOL compact = [(NSData *) CTFontCopyTable(source, kCTFontTableCFF, kCTFontTableOptionNoOptions) autorelease] != nil;
    append(header, compact ? 'OTTO' : 0x00010000, 4);
    append(header, tables, 2);
    append(header, power * 16, 2);
    append(header, shift, 2);
    append(header, tables * 16 - power * 16, 2);
    for (int i = 0; i < tables; i++) {
        // the array holds the tags themselves
        CTFontTableTag tag = (CTFontTableTag) (uintptr_t) CFArrayGetValueAtIndex((CFArrayRef) tags, i);
        NSData *table = tag == kCTFontTableName ? nameTable(names, count)
                                                : [(NSData *) CTFontCopyTable(source, tag, kCTFontTableOptionNoOptions) autorelease];
        NSMutableData *padded = [NSMutableData dataWithData: table];
        while ([padded length] % 4 != 0)
            append(padded, 0, 1);
        uint32_t sum = 0;
        const uint8_t *bytes = [padded bytes];
        for (NSUInteger k = 0; k < [padded length]; k += 4)
            sum += (uint32_t) bytes[k] << 24 | bytes[k + 1] << 16 | bytes[k + 2] << 8 | bytes[k + 3];
        append(header, tag, 4);
        append(header, sum, 4);
        append(header, 12 + 16 * tables + (uint32_t) [body length], 4);
        append(header, (uint32_t) [table length], 4);
        [body appendData: padded];
    }
    CFRelease(source);
    [header appendData: body];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) header);
    CGFontRef graphicsFont = CGFontCreateWithDataProvider(provider);
    CGDataProviderRelease(provider);
    CTFontRef font = graphicsFont == NULL ? NULL : CTFontCreateWithGraphicsFont(graphicsFont, 12, NULL, NULL);
    CGFontRelease(graphicsFont);
    return font;
}

static void expectName(CTFontRef font, int nameID, NSArray *languages, NSString *name, NSString *language)
{
    CFStringRef actual = NULL;
    NSString *got = [(NSString *) CTFontCopyLocalizedNameByIDWithLanguages(font, nameID, (CFArrayRef) languages, &actual) autorelease];
    NSString *what = [NSString stringWithFormat: @"name %d in %@", nameID, [languages componentsJoinedByString: @","]];
    expect(what, got, name);
    expect([what stringByAppendingString: @", actual language"], (NSString *) actual, language);
}

static NSArray *list(NSString *first, NSString *second)
{
    return [NSArray arrayWithObjects: first, second, nil];
}

static void testNames(void)
{
    const struct Name names[] = {
        { 1, 0, 0, 1, @"Old Name" }, { 1, 0, 0, 6, @"TestFamily" }, { 1, 0, 1, 1, @"Nom" },
        { 3, 1, 0x404, 1, @"測試" }, { 3, 1, 0x409, 1, @"Test Family" }, { 3, 1, 0x409, 4, @"Test Family Full" },
        { 3, 1, 0x409, 6, @"TestFamily" }, { 3, 1, 0x411, 1, @"テスト" },
    };
    CTFontRef font = createFont(names, sizeof(names) / sizeof(*names));
    if (font == NULL) {
        printf("FAIL: the font was not made\n");
        failures++;
        return;
    }
    expectName(font, 1, list(@"en", nil), @"Old Name", @"en");
    expectName(font, 1, list(@"en-GB", nil), @"Old Name", @"en");
    expectName(font, 1, list(@"ja", nil), @"テスト", @"ja");
    expectName(font, 1, list(@"ja-JP", nil), @"テスト", @"ja");
    expectName(font, 1, list(@"ru", @"ja"), @"テスト", @"ja");
    expectName(font, 1, list(@"en", @"ja"), @"Old Name", @"en");
    expectName(font, 1, list(@"zh-Hant", nil), @"測試", @"zh-Hant");
    expectName(font, 1, list(@"zh-Hans", nil), @"測試", @"zh");
    expectName(font, 1, list(@"fr", nil), @"Nom", @"fr");
    expectName(font, 1, list(@"ru", nil), @"Test Family", @"en-US");
    CFStringRef language = NULL;
    NSString *own = [(NSString *) CTFontCopyLocalizedNameByIDWithLanguages(font, 1, (CFArrayRef) [NSLocale preferredLanguages], &language) autorelease];
    expectName(font, 1, [NSArray array], own, (NSString *) language);
    // macOS does not set the language here, Darling gives en-US
    NSString *full = [(NSString *) CTFontCopyLocalizedNameByIDWithLanguages(font, 4, (CFArrayRef) list(@"ja", nil), NULL) autorelease];
    expect(@"the only full name", full, @"Test Family Full");
    expectName(font, 9, list(@"en", nil), nil, nil);
    expectName(font, 1, nil, nil, nil);
    NSString *name = [(NSString *) CTFontCopyLocalizedNameByIDWithLanguages(font, 1, (CFArrayRef) list(@"ja", nil), NULL) autorelease];
    expect(@"no pointer for the actual language", name, @"テスト");
    CFRelease(font);

    const struct Name japanese[] = { { 3, 1, 0x409, 6, @"TestFamily" }, { 3, 1, 0x411, 1, @"テスト" } };
    font = createFont(japanese, 2);
    if (font == NULL) {
        printf("FAIL: the Japanese font was not made\n");
        failures++;
        return;
    }
    expectName(font, 1, list(@"ru", nil), @"テスト", nil);
    CFRelease(font);
}

static void expectKey(CTFontRef font, NSString *what, CFStringRef key, NSString *name)
{
    expect([NSString stringWithFormat: @"%@, %@", what, (NSString *) key], [(NSString *) CTFontCopyName(font, key) autorelease], name);
}

static void expectLocalized(CTFontRef font, CFStringRef key, int nameID)
{
    CFStringRef actual = NULL, language = NULL;
    NSArray *languages = [NSLocale preferredLanguages];
    NSString *name = [(NSString *) CTFontCopyLocalizedNameByIDWithLanguages(font, nameID, (CFArrayRef) languages, &language) autorelease];
    NSString *what = [NSString stringWithFormat: @"localized %@", (NSString *) key];
    expect(what, [(NSString *) CTFontCopyLocalizedName(font, key, &actual) autorelease], name);
    expect([what stringByAppendingString: @", language"], (NSString *) actual, (NSString *) language);
}

// CTFontCopyName does not depend on the language of the user, CTFontCopyLocalizedName does.
static void testKeys(void)
{
    const struct { CFStringRef key; int nameID; } keys[] = {
        { kCTFontCopyrightNameKey, 0 }, { kCTFontUniqueNameKey, 3 }, { kCTFontVersionNameKey, 5 }, { kCTFontTrademarkNameKey, 7 },
        { kCTFontManufacturerNameKey, 8 }, { kCTFontDesignerNameKey, 9 }, { kCTFontDescriptionNameKey, 10 },
        { kCTFontVendorURLNameKey, 11 }, { kCTFontDesignerURLNameKey, 12 }, { kCTFontLicenseNameKey, 13 },
        { kCTFontLicenseURLNameKey, 14 }, { kCTFontSampleTextNameKey, 19 }, { kCTFontPostScriptCIDNameKey, 20 },
    };
    const int count = sizeof(keys) / sizeof(*keys);
    struct Name all[3 * count + 2], french[count + 2];
    for (int i = 0; i < count; i++) {
        int nameID = keys[i].nameID;
        all[i] = (struct Name) { 1, 0, 0, nameID, [NSString stringWithFormat: @"Mac %d", nameID] };
        all[count + i] = (struct Name) { 3, 1, 0x409, nameID, [NSString stringWithFormat: @"Windows %d", nameID] };
        all[2 * count + i] = french[i] = (struct Name) { 3, 1, 0x40c, nameID, [NSString stringWithFormat: @"French %d", nameID] };
    }
    all[3 * count] = french[count] = (struct Name) { 3, 1, 0x40c, 1, @"Made" };
    all[3 * count + 1] = french[count + 1] = (struct Name) { 3, 1, 0x40c, 6, @"MadeFont" };
    const struct Name few[] = { { 3, 1, 0x409, 1, @"Bare" }, { 3, 1, 0x409, 6, @"BareFont" }, { 3, 1, 0x409, 9, @"" } };
    CTFontRef full = createFont(all, 3 * count + 2), foreign = createFont(french, count + 2), bare = createFont(few, 3);
    if (full == NULL || foreign == NULL || bare == NULL) {
        printf("FAIL: a font with names for all keys was not made\n");
        failures++;
        return;
    }
    for (int i = 0; i < count; i++) {
        int nameID = keys[i].nameID;
        expectKey(full, @"English and French", keys[i].key, [NSString stringWithFormat: nameID <= 7 ? @"Mac %d" : @"Windows %d", nameID]);
        expectKey(foreign, @"French only", keys[i].key, [NSString stringWithFormat: @"French %d", nameID]);
        expectKey(bare, @"no such name", keys[i].key, nil);
        expectLocalized(full, keys[i].key, nameID);
        expectLocalized(foreign, keys[i].key, nameID);
        expectLocalized(bare, keys[i].key, nameID);
    }
    expectKey(full, @"no key", CFSTR("Unknown"), nil);
    CFRelease(full);
    CFRelease(foreign);
    CFRelease(bare);
}

static void testLetters(void)
{
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    NSArray *full = [(NSArray *) CTFontCopySampleLettersWithLanguages(font, 0, (CFArrayRef) list(@"en-US", nil)) autorelease];
    NSString *sample = [(NSString *) CTFontCopySampleStringWithLanguages(font, 0, (CFArrayRef) list(@"en-US", nil), NULL) autorelease];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSArray *line in full)
        [lines addObject: [line componentsJoinedByString: @""]];
    expect(@"full sample", [lines componentsJoinedByString: @"\n"], sample);
    expect(@"letters of the first line", [NSNumber numberWithUnsignedInteger: [[full objectAtIndex: 0] count]],
           [NSNumber numberWithUnsignedInteger: [[lines objectAtIndex: 0] length]]);
    expect(@"short sample", [(NSArray *) CTFontCopySampleLettersWithLanguages(font, 1, (CFArrayRef) list(@"en-US", nil)) autorelease],
           [NSArray arrayWithObject: list(@"A", @"a")]);
    expect(@"one letter", [(NSArray *) CTFontCopySampleLettersWithLanguages(font, 2, (CFArrayRef) list(@"en-US", nil)) autorelease],
           [NSArray arrayWithObject: list(@"A", nil)]);
    CFRelease(font);
}

int main(void)
{
    @autoreleasepool {
        testNames();
        testKeys();
        testLetters();
        NSDictionary *request = [NSDictionary dictionaryWithObject: @"Helvetica" forKey: (NSString *) kCTFontNameAttribute];
        expect(@"nothing to download for an installed font",
               [(NSArray *) CTFontDescriptorCopyDownloadableFontAttributesForRequests((CFArrayRef) [NSArray arrayWithObject: request]) autorelease], nil);
        printf(failures ? "FAILED\n" : "PASS: names and letters for Font Book\n");
    }
    return failures != 0;
}
