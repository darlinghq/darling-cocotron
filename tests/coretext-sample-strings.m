// CFLAGS: -framework CoreText -framework Foundation
// CTFontCopySampleStringWithLanguages and CTCopySampleStringForLanguage (exported by CoreText, not declared in the SDK
// headers) give sample texts. The texts are our own, so this program is for Darling only. A font that is missing (Darling has
// those of the host) is skipped.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

extern CFStringRef CTCopySampleStringForLanguage(CFStringRef language, int kind);
extern CFStringRef CTFontCopySampleStringWithLanguages(CTFontRef font, int kind, CFArrayRef languages, CFStringRef *actualLanguage);

#define LATIN @"AaBbCcDdEeFfGgHhIiJj\nKkLlMmNnOoPpQqRrSsTt\nUuVvWwXxYyZz\n0123456789"

static int failures;

static void expect(NSString *what, NSString *got, NSString *expected)
{
    if (got == expected || [got isEqualToString: expected])
        return;
    printf("FAIL: %s: got \"%s\", expected \"%s\"\n", [what UTF8String], [got UTF8String], [expected UTF8String]);
    failures++;
}

static void expectLanguage(NSString *language, int kind, NSString *expected)
{
    NSString *got = [(NSString *) CTCopySampleStringForLanguage((CFStringRef) language, kind) autorelease];
    expect([NSString stringWithFormat: @"language %@, kind %d", language, kind], got, expected);
}

// The full sample has all letters of the range, and lines short enough for a preview.
static void expectLetters(NSString *language, unichar first, unichar last)
{
    NSString *got = [(NSString *) CTCopySampleStringForLanguage((CFStringRef) language, 0) autorelease];
    for (unichar c = first; c <= last; c++) {
        if ([got rangeOfString: [NSString stringWithCharacters: &c length: 1] options: NSLiteralSearch].location == NSNotFound) {
            printf("FAIL: the sample of %s has no U+%04X\n", [language UTF8String], c);
            failures++;
        }
    }
    for (NSString *line in [got componentsSeparatedByString: @"\n"]) {
        if ([line length] == 0 || [line length] > 20) {
            printf("FAIL: the sample of %s has a line of %d characters\n", [language UTF8String], (int) [line length]);
            failures++;
        }
    }
}

// expectedLanguage is nil where it is not compared
static void expectFont(CTFontRef font, int kind, NSArray *languages, NSString *expected, NSString *expectedLanguage)
{
    CFStringRef actual = NULL;
    NSString *got = [(NSString *) CTFontCopySampleStringWithLanguages(font, kind, (CFArrayRef) languages, &actual) autorelease];
    NSString *what = [NSString stringWithFormat: @"%@, kind %d, languages %@", [(NSString *) CTFontCopyPostScriptName(font) autorelease],
                                                 kind, languages == nil ? @"NULL" : [languages componentsJoinedByString: @","]];
    expect(what, got, expected);
    if (expectedLanguage != nil)
        expect([what stringByAppendingString: @", actual language"], (NSString *) actual, expectedLanguage);
}

static void testLanguages(void)
{
    expectLanguage(@"en", 0, LATIN);
    expectLanguage(@"en", 1, @"Aa");
    expectLanguage(@"en", 2, @"A");
    expectLanguage(@"en", 3, @"");
    expectLanguage(@"en", -1, @"");
    expectLanguage(nil, 0, LATIN);
    expectLanguage(@"en_US", 0, LATIN);
    expectLanguage(@"EN", 1, @"Aa");
    expectLanguage(@"xx", 0, @"");
    expectLanguage(@"", 0, @"");
    expectLanguage(@"ru", 1, @"Аа");
    expectLetters(@"ru-RU", 0x410, 0x44f);
    expectLanguage(@"el", 1, @"Αα");
    expectLanguage(@"el", 2, @"Α");
    expectLetters(@"he", 0x5d0, 0x5ea);
    expectLetters(@"ar", 0x641, 0x64a);
    expectLanguage(@"ja", 1, @"あ");
    expectLanguage(@"ko", 2, @"가");
    expectLanguage(@"zh", 1, @"爱");
    expectLanguage(@"zh-Hans-CN", 1, @"爱");
    expectLanguage(@"zh-Hans-HK", 1, @"爱");
    expectLanguage(@"zh-Hant-HK", 1, @"卜");
    expectLanguage(@"zh_TW", 1, @"卜");
}

static void testFonts(void)
{
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    expectFont(font, 0, nil, LATIN, @"en");
    expectFont(font, 1, nil, @"Aa", @"en");
    expectFont(font, 2, nil, @"A", @"en");
    expectFont(font, 5, nil, @"A", @"en");
    expectFont(font, 1, @[], @"Aa", @"en");
    expectFont(font, 1, @[@"en-US"], @"Aa", @"en");
    expectFont(font, 1, @[@"xx"], @"Aa", nil);
    expectFont(font, 1, @[@"fr", @"en"], @"Aa", @"fr");
    expect(@"no place for the language", [(NSString *) CTFontCopySampleStringWithLanguages(font, 1, NULL, NULL) autorelease], @"Aa");
    CFRelease(font);
    expect(@"no font", (NSString *) CTFontCopySampleStringWithLanguages(NULL, 1, NULL, NULL), nil);

    // a font with Greek and Cyrillic letters: Helvetica on macOS, DejaVu Sans on many hosts
    for (NSString *name in @[@"Helvetica", @"DejaVuSans"]) {
        font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
        UniChar letters[] = {0x3ac, 0x3a9, 0x416, 0x42a};
        CGGlyph glyphs[4];
        if ([[(NSString *) CTFontCopyPostScriptName(font) autorelease] isEqualToString: name] &&
            CTFontGetGlyphsForCharacters(font, letters, glyphs, 4)) {
            expectFont(font, 1, @[@"ru", @"en"], @"Аа", @"ru");
            expectFont(font, 1, @[@"xx", @"ru"], @"Аа", @"ru");
            expectFont(font, 1, @[@"el"], @"Αα", @"el");
            expectFont(font, 1, @[@"en"], @"Aa", @"en");
            expectFont(font, 1, nil, @"Aa", @"en");
        } else {
            printf("SKIP: %s\n", [name UTF8String]);
        }
        CFRelease(font);
    }

    // fonts made for one script: name, language, short sample
    NSArray *scripts = @[
        @[@"HiraginoSans-W3", @"ja", @"あ"], @[@"GeezaPro", @"ar", @"ا"], @[@"ArialHebrew", @"he", @"א"], @[@"Thonburi", @"th", @"ก"],
        @[@"PingFangSC-Regular", @"zh-Hans", @"爱"], @[@"PingFangTC-Regular", @"zh-Hant", @"卜"], @[@"AppleSDGothicNeo-Regular", @"ko", @"가"],
        @[@"NotoSansArabic-Regular", @"ar", @"ا"], @[@"NotoSansHebrew-Regular", @"he", @"א"], @[@"NotoSansThai-Regular", @"th", @"ก"],
        @[@"NotoSansDevanagari-Regular", @"hi", @"अ"],
    ];
    for (NSArray *script in scripts) {
        font = CTFontCreateWithName((CFStringRef) [script objectAtIndex: 0], 12, NULL);
        if ([[(NSString *) CTFontCopyPostScriptName(font) autorelease] isEqualToString: [script objectAtIndex: 0]]) {
            // a list of just "en" is no choice of a language
            expectFont(font, 1, @[@"en"], [script objectAtIndex: 2], [script objectAtIndex: 1]);
            expectFont(font, 1, nil, [script objectAtIndex: 2], [script objectAtIndex: 1]);
            expectFont(font, 1, @[[script objectAtIndex: 1]], [script objectAtIndex: 2], [script objectAtIndex: 1]);
        } else {
            printf("SKIP: %s\n", [[script objectAtIndex: 0] UTF8String]);
        }
        CFRelease(font);
    }

    for (NSString *name in @[@"AppleColorEmoji", @"NotoColorEmoji"]) {
        font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
        if ([[(NSString *) CTFontCopyPostScriptName(font) autorelease] isEqualToString: name]) {
            expectFont(font, 1, @[@"en-US"], @"🍇", @"");
            expectFont(font, 2, nil, @"🍇", @"");
        } else {
            printf("SKIP: %s\n", [name UTF8String]);
        }
        CFRelease(font);
    }
}

int main(void)
{
    @autoreleasepool {
        testLanguages();
        testFonts();
    }
    if (failures == 0)
        printf("PASS: coretext-sample-strings\n");
    return failures != 0;
}
