// Copyright (C) 2026 Lubos Dolezel
//
// kCTFontFeatureSettingsAttribute: CTFontCopyFeatureSettings, layout with the settings and
// CTFontCopyGlyphCoverageForFeature. The expected values are those of Mac OS X 10.14.4 with the same fonts (26.7.3
// differs only where noted); the quirk_ checks are what the documentation does not say. Argument: the directory font-features.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

CFBitVectorRef CTFontCopyGlyphCoverageForFeature(CTFontRef font, CFDictionaryRef feature);

static int failures;
static const char *directory;

static CTFontRef load(const char *name)
{
    NSString *path = [NSString stringWithFormat: @"%s/%s.ttf", directory, name];
    CTFontManagerRegisterFontsForURL((CFURLRef) [NSURL fileURLWithPath: path], kCTFontManagerScopeProcess, NULL);
    return CTFontCreateWithName((CFStringRef) [NSString stringWithFormat: @"%s-Regular", name], 100, NULL);
}

static NSNumber *number(int value)
{
    return [NSNumber numberWithInt: value];
}

static id pair(int type, int selector)
{
    return [NSDictionary dictionaryWithObjectsAndKeys: number(type), (id) kCTFontFeatureTypeIdentifierKey,
            number(selector), (id) kCTFontFeatureSelectorIdentifierKey, nil];
}

static id tag(NSString *name, int value)
{
    return [NSDictionary dictionaryWithObjectsAndKeys: name, (id) kCTFontOpenTypeFeatureTag, number(value),
            (id) kCTFontOpenTypeFeatureValue, nil];
}

static CTFontRef withSettings(CTFontRef font, NSArray *settings)
{
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(
            (CFDictionaryRef) [NSDictionary dictionaryWithObject: settings
                                                          forKey: (id) kCTFontFeatureSettingsAttribute]);
    CTFontRef result = CTFontCreateCopyWithAttributes(font, 0, NULL, descriptor);
    CFRelease(descriptor);
    return result;
}

static NSInteger compare(id a, id b, void *unused)
{
    return [a compare: b];
}

// "type/selector" or "tag=value(type/selector)" for each setting, sorted
static NSString *describe(CFArrayRef settings)
{
    if (settings == NULL)
        return @"none";
    NSMutableArray *words = [NSMutableArray array];
    for (NSDictionary *setting in (NSArray *) settings) {
        id type = [setting objectForKey: (id) kCTFontFeatureTypeIdentifierKey];
        id name = [setting objectForKey: (id) kCTFontOpenTypeFeatureTag];
        NSString *both = type == nil ? @"" : [NSString stringWithFormat: @"%d/%d", [type intValue],
                [[setting objectForKey: (id) kCTFontFeatureSelectorIdentifierKey] intValue]];
        [words addObject: name == nil ? both : [NSString stringWithFormat: @"%@=%d(%@)", name,
                [[setting objectForKey: (id) kCTFontOpenTypeFeatureValue] intValue], both]];
    }
    [words sortUsingFunction: compare context: NULL];
    return [words componentsJoinedByString: @" "];
}

static NSString *glyphs(CTFontRef font, NSDictionary *more)
{
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithObject: (id) font
                                                                         forKey: (id) kCTFontAttributeName];
    [attributes addEntriesFromDictionary: more];
    NSAttributedString *string = [[NSAttributedString alloc] initWithString: @"abcde1gfi" attributes: attributes];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) string);
    NSMutableString *text = [NSMutableString string];
    for (id run in (NSArray *) CTLineGetGlyphRuns(line)) {
        CFIndex count = CTRunGetGlyphCount((CTRunRef) run);
        CGGlyph found[32];
        CTRunGetGlyphs((CTRunRef) run, CFRangeMake(0, 0), found);
        for (CFIndex i = 0; i < count; i++)
            [text appendFormat: @"%d ", found[i]];
    }
    CFRelease(line);
    [string release];
    return text;
}

static void expect(const char *what, NSString *got, NSString *wanted)
{
    if (![got isEqualToString: wanted]) {
        printf("FAIL %s: %s, expected %s\n", what, [got UTF8String], [wanted UTF8String]);
        ++failures;
    }
}

// The settings of a copy with `requested` and, when there are some, its layout.
static void check(const char *what, CTFontRef font, NSArray *requested, NSString *settings, NSString *line)
{
    CTFontRef copy = withSettings(font, requested);
    CFArrayRef got = CTFontCopyFeatureSettings(copy);
    expect(what, describe(got), settings);
    if (line != nil)
        expect(what, glyphs(copy, nil), line);
    if (got != NULL)
        CFRelease(got);
    CFRelease(copy);
}

#define ONE(x) [NSArray arrayWithObject: x]
#define TWO(x, y) [NSArray arrayWithObjects: x, y, nil]

static void testAAT(CTFontRef font, CTFontRef other)
{
    expect("no settings", describe(CTFontCopyFeatureSettings(font)), @"none");

    check("common off", font, ONE(pair(1, 3)), @"1/3", @"2 3 4 5 6 18 8 7 9 ");
    check("rare on", font, ONE(pair(1, 4)), @"1/4", @"2 12 13 5 6 18 8 7 9 ");
    check("monospaced", font, ONE(pair(6, 0)), @"6/0", @"2 12 4 5 6 10 8 7 9 ");
    check("quirk_settings_normalisation: a default", font, ONE(pair(6, 1)), @"none", nil);
    check("superiors", font, ONE(pair(10, 1)), @"10/1", @"2 12 4 14 6 18 8 7 9 ");
    check("quirk_settings_normalisation: exclusive", font, TWO(pair(10, 1), pair(10, 2)), @"10/2",
          @"2 12 4 15 6 18 8 7 9 ");
    check("first style", font, ONE(pair(35, 2)), @"35/2", @"2 12 4 5 16 18 8 7 9 ");
    check("second style", font, ONE(pair(35, 4)), @"35/4", @"2 12 4 5 6 18 17 7 9 ");
    check("quirk_settings_normalisation: on then off", font, TWO(pair(35, 2), pair(35, 3)), @"none", nil);
    check("quirk_settings_normalisation: a type the font lacks", font, TWO(pair(999, 1), pair(37, 1)), @"none",
          nil);
    check("superscript tag", font, ONE(tag(@"sups", 1)), @"sups=1(10/1)", @"2 12 4 14 6 18 8 7 9 ");
    check("stylistic set tag", font, ONE(tag(@"ss01", 1)), @"ss01=1(35/2)", @"2 12 4 5 16 18 8 7 9 ");
    check("ligatures off by tag", font, ONE(tag(@"liga", 0)), @"liga=0(1/3)", @"2 3 4 5 6 18 8 7 9 ");
    check("quirk_settings_normalisation: a bare tag", font, ONE(@"dlig"), @"dlig=1(1/4)",
          @"2 12 13 5 6 18 8 7 9 ");
    check("a tag without its pair", font, TWO(tag(@"smcp", 1), tag(@"pnum", 1)), @"none", nil);

    check("other defaults: rare off", other, ONE(pair(1, 5)), @"1/5", nil);
    check("other defaults: the last wins", other, TWO(pair(1, 3), pair(1, 2)), @"1/2", nil);
    check("other defaults: its own default", other, TWO(pair(6, 1), pair(6, 0)), @"none", nil);

    // the ligature attribute still applies
    CTFontRef styled = withSettings(font, ONE(pair(35, 2)));
    NSDictionary *none = [NSDictionary dictionaryWithObject: number(0) forKey: (id) kCTLigatureAttributeName];
    expect("settings and no ligatures", glyphs(styled, none), @"2 3 4 5 16 18 8 7 9 ");

    // the settings stay with copies and descriptors
    CTFontRef larger = CTFontCreateCopyWithAttributes(styled, 50, NULL, NULL);
    expect("a copy", describe(CTFontCopyFeatureSettings(larger)), @"35/2");
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(styled);
    expect("the descriptor",
           describe(CTFontDescriptorCopyAttribute(descriptor, kCTFontFeatureSettingsAttribute)), @"35/2");
    CTFontRef again = CTFontCreateWithFontDescriptor(descriptor, 100, NULL);
    expect("from the descriptor", glyphs(again, nil), @"2 12 4 5 16 18 8 7 9 ");
    CTFontRef added = withSettings(styled, ONE(pair(10, 1)));
    expect("added to a copy", describe(CTFontCopyFeatureSettings(added)), @"10/1 35/2");
    CFRelease(added);
    CFRelease(again);
    CFRelease(descriptor);
    CFRelease(larger);
    CFRelease(styled);
}

static void testOpenType(CTFontRef font)
{
    NSMutableString *types = [NSMutableString string];
    for (NSDictionary *feature in (NSArray *) CTFontCopyFeatures(font)) {
        [types appendFormat: @"%d:", [[feature objectForKey: (id) kCTFontFeatureTypeIdentifierKey] intValue]];
        for (NSDictionary *selector in [feature objectForKey: (id) kCTFontFeatureTypeSelectorsKey])
            [types appendFormat: @"%d%s,",
                    [[selector objectForKey: (id) kCTFontFeatureSelectorIdentifierKey] intValue],
                    [[selector objectForKey: (id) kCTFontFeatureSelectorDefaultKey] boolValue] ? "*" : ""];
        [types appendString: @" "];
    }
    expect("quirk_features_of_opentype_fonts", types,
           @"0:0*, 1:2*,4, 6:1,4*, 10:0*,1, 35:2, 37:0*,1, ");

    check("small capitals", font, ONE(pair(37, 1)), @"37/1", @"11 3 4 5 6 10 8 19 ");
    check("small capitals by tag", font, ONE(tag(@"smcp", 1)), @"smcp=1(37/1)", @"11 3 4 5 6 10 8 19 ");
    check("ligatures off", font, ONE(pair(1, 3)), @"1/3", @"2 3 4 5 6 10 8 7 9 ");
    check("rare ligatures", font, ONE(pair(1, 4)), @"1/4", @"2 12 4 5 6 10 8 19 ");
    check("proportional numbers", font, ONE(pair(6, 1)), @"6/1", @"2 3 4 5 6 18 8 19 ");
    check("superiors", font, ONE(pair(10, 1)), @"10/1", @"2 3 4 14 6 10 8 19 ");
    check("first style", font, ONE(pair(35, 2)), @"35/2", @"2 3 4 5 16 10 8 19 ");
    check("quirk_settings_normalisation: not among the font's", font, TWO(pair(6, 1), pair(6, 0)), @"6/1", nil);
}

static void coverage(CTFontRef font, const char *what, id feature, NSString *wanted)
{
    CFBitVectorRef bits = CTFontCopyGlyphCoverageForFeature(font, (CFDictionaryRef) feature);
    CFIndex count = bits != NULL ? CFBitVectorGetCount(bits) : -1;
    NSMutableString *text = [NSMutableString stringWithFormat: @"%ld:", (long) count];
    for (CFIndex i = 0; i < count; i++)
        if (CFBitVectorGetBitAtIndex(bits, i))
            [text appendFormat: @"%ld,", (long) i];
    expect(what, text, wanted);
    if (bits != NULL)
        CFRelease(bits);
}

static void testCoverage(CTFontRef font, CTFontRef openType)
{
    coverage(font, "coverage of common ligatures", pair(1, 2), @"20:3,");
    coverage(font, "coverage of a selector that turns off", pair(1, 3), @"20:");
    coverage(font, "coverage of rare ligatures", pair(1, 4), @"20:4,");
    coverage(font, "coverage of superiors", pair(10, 1), @"20:5,");
    coverage(font, "coverage of a tag", tag(@"ss01", 1), @"20:6,");
    coverage(font, "coverage of an unknown type", pair(999, 1), @"20:");
    // a vector of no bits on 10.14.4; macOS 26.7.3 has one bit per glyph, none set
    coverage(font, "coverage of nothing", [NSDictionary dictionary], @"0:");
    // the ligature "f i": macOS sets the bit of its first glyph only, so only that one is checked
    CFBitVectorRef ligature = CTFontCopyGlyphCoverageForFeature(openType, (CFDictionaryRef) pair(1, 2));
    expect("OpenType coverage of common ligatures",
           ligature != NULL && CFBitVectorGetCount(ligature) == 20 && CFBitVectorGetBitAtIndex(ligature, 7) &&
                   !CFBitVectorGetBitAtIndex(ligature, 2) ? @"yes" : @"no",
           @"yes");
    if (ligature != NULL)
        CFRelease(ligature);
    coverage(openType, "OpenType coverage of small capitals", tag(@"smcp", 1), @"20:2,");
    coverage(openType, "OpenType coverage of superiors", pair(10, 1), @"20:5,");
}

int main(int argc, char **argv)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    if (argc < 2) {
        printf("FAIL no font directory given\n");
        return 1;
    }
    directory = argv[1];
    CTFontRef font = load("DarlingFeatureTest"), other = load("DarlingDefaultTest");
    CTFontRef openType = load("DarlingOpenTypeTest");

    testAAT(font, other);
    testOpenType(openType);
    testCoverage(font, openType);

    CFRelease(openType);
    CFRelease(other);
    CFRelease(font);
    if (failures == 0)
        printf("PASS\n");
    [pool drain];
    return failures ? 1 : 0;
}
