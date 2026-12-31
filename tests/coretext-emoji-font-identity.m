// CFLAGS: -framework AppKit -framework CoreText -framework CoreGraphics
// Copyright (C) 2026 Lubos Dolezel
//
// The emoji font has the names of Apple Color Emoji: its UI variant where it stands in for the system font, the plain
// one elsewhere. Its glyphs have no paths, and emoji that follow one another are one run. Passes on Mac OS X 10.14.4.
// macOS 27 gives the same names from a fallback, but no longer opens the UI variant by name. In Darling the installed
// colour emoji font stands in for Apple's; skipped without one.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

extern bool CTFontIsAppleColorEmoji(CTFontRef font);

static int failures;
#define CHECK(condition, what) do { if (!(condition)) { \
    printf("FAIL %s: %s (line %d)\n", [what UTF8String], #condition, __LINE__); failures++; \
} } while (0)

static BOOL same(CFStringRef got, NSString *wanted) {
    BOOL result = got != NULL && [(NSString *) got isEqualToString: wanted];
    if (!result)
        printf("got %s, wanted %s\n", got != NULL ? [(NSString *) got UTF8String] : "NULL", [wanted UTF8String]);
    if (got != NULL)
        CFRelease(got);
    return result;
}

static void checkNames(CTFontRef font, NSString *name, NSString *family, NSString *what) {
    CHECK(font != NULL, what);
    if (font == NULL)
        return;
    CHECK(same(CTFontCopyPostScriptName(font), name), what);
    CHECK(same(CTFontCopyFamilyName(font), family), what);
    CHECK(same(CTFontCopyFullName(font), family), what);
    CHECK(same(CTFontCopyDisplayName(font), family), what);
    CHECK(same(CTFontCopyName(font, kCTFontPostScriptNameKey), name), what);
    CHECK(same(CTFontCopyName(font, kCTFontFamilyNameKey), family), what);
    CHECK(same(CTFontCopyName(font, kCTFontFullNameKey), family), what);

    NSFont *appKit = (NSFont *) font;
    CHECK([[appKit fontName] isEqualToString: name], what);
    CHECK([[appKit familyName] isEqualToString: family], what);
    CHECK([[appKit displayName] isEqualToString: family], what);

    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
    CHECK(same(CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute), name), what);
    CHECK(same(CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute), family), what);
    CHECK(same(CTFontDescriptorCopyAttribute(descriptor, kCTFontDisplayNameAttribute), family), what);

    CGFontRef graphicsFont = CTFontCopyGraphicsFont(font, NULL);
    CHECK(same(CGFontCopyPostScriptName(graphicsFont), name), what);

    CTFontRef copy = CTFontCreateWithFontDescriptor(descriptor, 12, NULL);
    CHECK(same(CTFontCopyPostScriptName(copy), name), what);
    CFRelease(copy);
    copy = CTFontCreateCopyWithAttributes(font, 30, NULL, NULL);
    CHECK(same(CTFontCopyPostScriptName(copy), name), what);
    CFRelease(copy);
    copy = CTFontCreateWithGraphicsFont(graphicsFont, 20, NULL, NULL);
    CHECK(same(CTFontCopyPostScriptName(copy), name), what);
    CFRelease(copy);
    CGFontRelease(graphicsFont);
    CFRelease(descriptor);

    NSFont *byName = [NSFont fontWithName: name size: 14];
    CHECK([[byName fontName] isEqualToString: name], what);
    CHECK([[[NSFont fontWithDescriptor: [byName fontDescriptor] size: 11] fontName] isEqualToString: name], what);
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: byName];
    CHECK([[[NSKeyedUnarchiver unarchiveObjectWithData: data] fontName] isEqualToString: name], what);

    CHECK(CTFontIsAppleColorEmoji(font), what);
    CTFontSymbolicTraits traits = CTFontGetSymbolicTraits(font);
    CHECK((traits & kCTFontColorGlyphsTrait) != 0, what);
    CHECK((traits & kCTFontClassMaskTrait) == kCTFontSymbolicClass, what);
}

// The one run of a line of the text in the font, with this many glyphs, none of which has a path.
static void checkRun(CTFontRef font, NSString *text, CFIndex glyphCount) {
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: (id) font forKey: (id) kCTFontAttributeName];
    NSAttributedString *string = [[[NSAttributedString alloc] initWithString: text attributes: attributes] autorelease];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) string);
    NSArray *runs = (NSArray *) CTLineGetGlyphRuns(line);
    CHECK([runs count] == 1, text);
    if ([runs count] == 1) {
        CTRunRef run = (CTRunRef) [runs objectAtIndex: 0];
        CTFontRef used = CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
        CHECK(CTRunGetGlyphCount(run) == glyphCount, text);
        CHECK(CTRunGetStringRange(run).length == (CFIndex) [text length], text);
        for (CFIndex i = 0; i < CTRunGetGlyphCount(run) && i < glyphCount; i++) {
            CGGlyph glyph = 0;
            CTRunGetGlyphs(run, CFRangeMake(i, 1), &glyph);
            CGPathRef path = CTFontCreatePathForGlyph(used, glyph, NULL);
            CHECK(path == NULL, text);
            CGPathRelease(path);
        }
    }
    CFRelease(line);
}

static void checkFixed(NSFont *font, NSString *text, NSString *name) {
    NSMutableAttributedString *string = [[[NSMutableAttributedString alloc] initWithString: text
            attributes: [NSDictionary dictionaryWithObject: font forKey: NSFontAttributeName]] autorelease];
    [string fixAttributesInRange: NSMakeRange(0, [text length])];
    NSFont *fixed = [string attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
    CHECK([[fixed fontName] isEqualToString: name], text);
}

int main(void) {
    @autoreleasepool {
        NSString *smile = @"\U0001F600";
        CTFontRef system = (CTFontRef) [NSFont systemFontOfSize: 20];
        CTFontRef helvetica = CTFontCreateWithName(CFSTR("Helvetica"), 20, NULL);
        CTFontRef ui = CTFontCreateForString(system, (CFStringRef) smile, CFRangeMake(0, 2));
        CTFontRef plain = CTFontCreateForString(helvetica, (CFStringRef) smile, CFRangeMake(0, 2));
        if ((CTFontGetSymbolicTraits(plain) & kCTFontColorGlyphsTrait) == 0) {
            printf("SKIP: no color emoji font\n");
            return 77;
        }
        NSString *uiName = @".AppleColorEmojiUI", *uiFamily = @".Apple Color Emoji UI";
        NSString *name = @"AppleColorEmoji", *family = @"Apple Color Emoji";
        checkNames(ui, uiName, uiFamily, @"fallback from the system font");
        checkNames(plain, name, family, @"fallback from Helvetica");
        CTFontRef bold = CTFontCreateForString((CTFontRef) [NSFont boldSystemFontOfSize: 20], (CFStringRef) smile,
                CFRangeMake(0, 2));
        checkNames(bold, uiName, uiFamily, @"fallback from the bold system font");

        NSArray *asked = [NSArray arrayWithObjects: name, family, uiName, uiFamily, nil];
        for (NSString *request in asked) {
            BOOL isUI = [request hasPrefix: @"."];
            CTFontRef font = CTFontCreateWithName((CFStringRef) request, 20, NULL);
            checkNames(font, isUI ? uiName : name, isUI ? uiFamily : family, request);
            CFRelease(font);
            CHECK([[[NSFont fontWithName: request size: 20] fontName] isEqualToString: isUI ? uiName : name], request);
            CTFontDescriptorRef query = CTFontDescriptorCreateWithAttributes(
                    (CFDictionaryRef) [NSDictionary dictionaryWithObject: request forKey: (id) kCTFontNameAttribute]);
            CTFontDescriptorRef match = CTFontDescriptorCreateMatchingFontDescriptor(query, NULL);
            CHECK(match != NULL && same(CTFontDescriptorCopyAttribute(match, kCTFontNameAttribute),
                    isUI ? uiName : name), request);
            if (match != NULL)
                CFRelease(match);
            CFRelease(query);
        }

        NSArray *families = [(NSArray *) CTFontManagerCopyAvailableFontFamilyNames() autorelease];
        CHECK([families containsObject: family], family);
        NSFontManager *manager = [NSFontManager sharedFontManager];
        CHECK([[manager availableFontFamilies] containsObject: family], family);
        CHECK(![[manager availableFontFamilies] containsObject: uiFamily], uiFamily);
        NSArray *members = [manager availableMembersOfFontFamily: family];
        CHECK([members count] == 1 && [[[members objectAtIndex: 0] objectAtIndex: 0] isEqualToString: name], family);
        CHECK([[[manager fontWithFamily: family traits: 0 weight: 5 size: 12] fontName] isEqualToString: name], family);

        // A bold copy: the UI variant stays as it is, the plain one has none.
        CTFontRef copy = CTFontCreateCopyWithSymbolicTraits(ui, 0, NULL, kCTFontBoldTrait, kCTFontBoldTrait);
        CHECK(copy != NULL && same(CTFontCopyPostScriptName(copy), uiName), @"bold UI");
        if (copy != NULL)
            CFRelease(copy);
        CHECK(CTFontCreateCopyWithSymbolicTraits(plain, 0, NULL, kCTFontBoldTrait, kCTFontBoldTrait) == NULL,
                @"bold plain");

        // Characters, alone and in sequences, and two of them.
        NSArray *single = [NSArray arrayWithObjects: smile, @"\u2764\uFE0F", @"\U0001F1E8\U0001F1FF",
                @"\U0001F468\u200D\U0001F469\u200D\U0001F467", @"\U0001F44D\U0001F3FD", @"1\uFE0F\u20E3", nil];
        for (NSString *text in single) {
            checkRun(system, text, 1);
            checkRun(helvetica, text, 1);
            checkFixed((NSFont *) system, text, uiName);
            checkFixed((NSFont *) helvetica, text, name);
        }
        checkRun(system, @"\U0001F600\U0001F680", 2);
        checkRun(helvetica, @"\U0001F600\U0001F680", 2);
        checkRun(ui, @"\U0001F600\U0001F680", 2);

        // A glyph with an outline has a path.
        UniChar letter = 'a';
        CGGlyph glyph = 0;
        CTFontGetGlyphsForCharacters(helvetica, &letter, &glyph, 1);
        CGPathRef path = CTFontCreatePathForGlyph(helvetica, glyph, NULL);
        CHECK(path != NULL && !CGPathIsEmpty(path), @"letter");
        CGPathRelease(path);

        CFRelease(bold);
        CFRelease(ui);
        CFRelease(plain);
        CFRelease(helvetica);
    }
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures ? 1 : 0;
}
