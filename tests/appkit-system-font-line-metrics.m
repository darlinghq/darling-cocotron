// Copyright (C) 2026 Lubos Dolezel
//
// The line metrics of the system font: ascender 1980/2048 and descender 432/2048 of the point size, no leading,
// whatever face of the host draws its glyphs. Black-box measurement through NSFont, CTFont and CGFont on macOS
// 10.14.4 and 26.7.3 (all sizes from 6 to 36 pt, 48, 64, 100 and 1000 pt, several weights, the UI font types; the
// two releases agree), and UIFont in a Mac Catalyst process on macOS 26.7.3. A font asked for by its own name
// keeps the metrics of its face, and the glyph advances of the system font are those of its face.
//
// Not every release offers everything checked here; on a Mac those checks are skipped (in Darling all of them run).
// The test passes on 10.14.4 and 26.7.3 and 27.3. Making a system font again from its PostScript name works on
// 10.14.4 and not on 26.7.3 or 27.3 (not observed between them); the title bar font and UI font type 15 have a
// leading on 26.7.3 and 27.3; the monospaced system font is from 10.15; the bold trait of the system font's
// descriptor gives another family on 10.14.4; and only a stand-in has the advances of another font. Where releases
// differ about line metrics, the older behaviour is followed.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

#define CHECK(condition, ...) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fprintf(stderr, "\n"); \
        failures++; \
    } \
} while (0)

#define NEAR(a, b) (fabs((double) (a) - (double) (b)) < 0.01)

// Whether this is a Mac, and whether its release still makes a system font from its PostScript name, or gives the
// title bar font a leading.
static BOOL onMac, noSystemNames, titleBarHasLeading, noBoldDescriptor;

static void checkSystem(const char *what, NSFont *font, CGFloat size) {
    CHECK(font != nil, "%s %g: no font", what, (double) size);
    if (font == nil)
        return;
    CGFloat ascender = size * 1980.0 / 2048.0;
    CGFloat descender = size * 432.0 / 2048.0;
    CHECK(NEAR([font ascender], ascender), "%s %g (%s): ascender %g, expected %g", what, (double) size,
          [[font fontName] UTF8String], (double) [font ascender], (double) ascender);
    CHECK(NEAR([font descender], -descender), "%s %g (%s): descender %g, expected %g", what, (double) size,
          [[font fontName] UTF8String], (double) [font descender], (double) -descender);
    CHECK(NEAR([font leading], 0), "%s %g: leading %g", what, (double) size, (double) [font leading]);
    NSLayoutManager *manager = [[[NSLayoutManager alloc] init] autorelease];
    CGFloat line = floor(ascender + 0.5) + floor(descender + 0.5);
    CHECK(NEAR([manager defaultLineHeightForFont: font], line), "%s %g: line height %g, expected %g", what,
          (double) size, (double) [manager defaultLineHeightForFont: font], (double) line);
    CTFontRef coreText = (CTFontRef) font;
    CHECK(NEAR(CTFontGetAscent(coreText), ascender) && NEAR(CTFontGetDescent(coreText), descender) &&
          NEAR(CTFontGetLeading(coreText), 0), "%s %g: Core Text metrics %g %g %g", what, (double) size,
          (double) CTFontGetAscent(coreText), (double) CTFontGetDescent(coreText),
          (double) CTFontGetLeading(coreText));
}

// Core Text fonts are asked through Core Text: here a CTFont used as an NSFont does not flip the descent's sign.
static void checkCoreText(const char *what, CTFontRef font, CGFloat size) {
    CHECK(font != NULL && NEAR(CTFontGetAscent(font), size * 1980.0 / 2048.0) &&
          NEAR(CTFontGetDescent(font), size * 432.0 / 2048.0) && NEAR(CTFontGetLeading(font), 0),
          "%s %g: Core Text metrics %g %g %g", what, (double) size, font ? (double) CTFontGetAscent(font) : 0.0,
          font ? (double) CTFontGetDescent(font) : 0.0, font ? (double) CTFontGetLeading(font) : 0.0);
}

// Every way from a system font to another object that stands for it.
static void checkDerived(const char *what, NSFont *font, CGFloat size) {
    checkSystem(what, font, size);
    if (font == nil)
        return;
    if (!noSystemNames || ![[font fontName] hasPrefix: @".SF"])
        checkSystem("by its name", [NSFont fontWithName: [font fontName] size: size], size);
    checkSystem("other size", [font fontWithSize: size + 3], size + 3);
    checkSystem("by its descriptor", [NSFont fontWithDescriptor: [font fontDescriptor] size: size + 1], size + 1);

    CTFontRef copy = CTFontCreateCopyWithAttributes((CTFontRef) font, size + 2, NULL, NULL);
    checkCoreText("copy", copy, size + 2);
    if (!noSystemNames) {
        CFStringRef name = CTFontCopyPostScriptName(copy);
        CTFontRef named = CTFontCreateWithName(name, size, NULL);
        checkCoreText("by PostScript name", named, size);
        CFRelease(name);
        CFRelease(named);
    }
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(copy);
    CTFontRef described = CTFontCreateWithFontDescriptor(descriptor, size, NULL);
    checkCoreText("by descriptor", described, size);
    CFRelease(descriptor);
    CFRelease(described);

    // The graphics font reports the metrics in units of its own em, so rounded to whole units.
    CGFontRef graphics = CTFontCopyGraphicsFont((CTFontRef) font, NULL);
    CGFloat units = CGFontGetUnitsPerEm(graphics);
    CHECK(fabs(CGFontGetAscent(graphics) - units * 1980.0 / 2048.0) <= 0.5 &&
          fabs(CGFontGetDescent(graphics) + units * 432.0 / 2048.0) <= 0.5 && CGFontGetLeading(graphics) == 0,
          "%s: graphics font metrics %d %d %d of %g", what, CGFontGetAscent(graphics), CGFontGetDescent(graphics),
          CGFontGetLeading(graphics), (double) units);
    CTFontRef from = CTFontCreateWithGraphicsFont(graphics, size, NULL, NULL);
    CHECK(fabs(CTFontGetAscent(from) - size * 1980.0 / 2048.0) < 0.01, "%s: from graphics font, ascent %g", what,
          (double) CTFontGetAscent(from));
    CFRelease(from);
    CGFontRelease(graphics);
}

// QUIRK: one line of a string in the system font, or of a text cell, is round(ascender) high plus the descender
// rounded up up to 21 points and to the nearest point above (macOS 26.7.3 and 27.3; up to 16 points on 10.14.4, so the sizes
// between are only checked on newer releases). NSLayoutManager's line height rounds both to the nearest point.
static void test_quirk_string_line_height(BOOL newer) {
    NSLayoutManager *manager = [[[NSLayoutManager alloc] init] autorelease];
    for (int quarter = 16; quarter <= 200; quarter++) {
        CGFloat size = quarter / 4.0;
        if (!newer && size > 16 && size <= 21)
            continue;
        CGFloat ascender = size * 1980.0 / 2048.0;
        CGFloat descender = size * 432.0 / 2048.0;
        CGFloat height = floor(ascender + 0.5) + (size <= 21 ? ceil(descender) : floor(descender + 0.5));
        NSFont *font = [NSFont systemFontOfSize: size];
        NSDictionary *attributes = @{ NSFontAttributeName : font };
        CGFloat one = [@"Hpg" sizeWithAttributes: attributes].height;
        CGFloat two = [@"Hpg\nHpg" sizeWithAttributes: attributes].height;
        CGFloat bounding = [@"Hpg" boundingRectWithSize: NSMakeSize(10000, 10000)
                                                options: NSStringDrawingUsesLineFragmentOrigin
                                             attributes: attributes].size.height;
        NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @"Hpg"] autorelease];
        [cell setFont: font];
        CHECK(NEAR(one, height) && NEAR(two, 2 * height) && NEAR(bounding, height) &&
              NEAR([cell cellSize].height, height), "%g: string %g %g %g cell %g, expected %g", (double) size,
              (double) one, (double) two, (double) bounding, (double) [cell cellSize].height, (double) height);
        CHECK(NEAR([manager defaultLineHeightForFont: font], floor(ascender + 0.5) + floor(descender + 0.5)),
              "%g: layout manager line height %g", (double) size, (double) [manager defaultLineHeightForFont: font]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFontManager *manager = [NSFontManager sharedFontManager];
        onMac = access("/Volumes/SystemRoot", F_OK) != 0;
        NSOperatingSystemVersion release = [[NSProcessInfo processInfo] operatingSystemVersion];
        noSystemNames = onMac && (release.majorVersion > 10 || release.minorVersion > 14);
        titleBarHasLeading = onMac && release.majorVersion >= 26;
        noBoldDescriptor = onMac && release.majorVersion == 10 && release.minorVersion <= 14;
        test_quirk_string_line_height(!onMac || release.majorVersion >= 26);
        CGFloat sizes[] = { 9, 11, 13, 17, 36 };
        for (int i = 0; i < 5; i++) {
            CGFloat size = sizes[i];
            checkDerived("system", [NSFont systemFontOfSize: size], size);
            checkDerived("bold", [NSFont boldSystemFontOfSize: size], size);
            checkDerived("light", [NSFont systemFontOfSize: size weight: NSFontWeightLight], size);
            checkDerived("medium", [NSFont systemFontOfSize: size weight: NSFontWeightMedium], size);
            checkDerived("black", [NSFont systemFontOfSize: size weight: NSFontWeightBlack], size);
            checkDerived("monospaced digit",
                         [NSFont monospacedDigitSystemFontOfSize: size weight: NSFontWeightRegular], size);
            if ([NSFont respondsToSelector: @selector(monospacedSystemFontOfSize:weight:)]) {
                checkDerived("monospaced", [NSFont monospacedSystemFontOfSize: size weight: NSFontWeightRegular],
                             size);
                checkDerived("monospaced bold", [NSFont monospacedSystemFontOfSize: size weight: NSFontWeightBold],
                             size);
            }
            checkDerived("menu", [NSFont menuFontOfSize: size], size);
            checkDerived("menu bar", [NSFont menuBarFontOfSize: size], size);
            checkDerived("message", [NSFont messageFontOfSize: size], size);
            checkDerived("label", [NSFont labelFontOfSize: size], size);
            checkDerived("control content", [NSFont controlContentFontOfSize: size], size);
            if (!titleBarHasLeading)
                checkDerived("title bar", [NSFont titleBarFontOfSize: size], size);
            checkDerived("tool tip", [NSFont toolTipsFontOfSize: size], size);
            checkDerived("palette", [NSFont paletteFontOfSize: size], size);
            checkDerived(".AppleSystemUIFont", [NSFont fontWithName: @".AppleSystemUIFont" size: size], size);

            NSFont *italic = [manager convertFont: [NSFont systemFontOfSize: size] toHaveTrait: NSItalicFontMask];
            checkDerived("italic", italic, size);
            NSFont *unbold = [manager convertFont: [NSFont boldSystemFontOfSize: size]
                                   toNotHaveTrait: NSBoldFontMask];
            checkDerived("unbolded", unbold, size);
            NSFontDescriptor *bold = [[[NSFont systemFontOfSize: size] fontDescriptor]
                    fontDescriptorWithSymbolicTraits: NSFontBoldTrait];
            if (!noBoldDescriptor)
                checkDerived("bold trait of the descriptor", [NSFont fontWithDescriptor: bold size: size], size);
            CTFontRef traits = CTFontCreateCopyWithSymbolicTraits((CTFontRef) [NSFont systemFontOfSize: size], size,
                                                                  NULL, kCTFontTraitBold, kCTFontTraitBold);
            if (traits != NULL) {
                checkCoreText("bold trait", traits, size);
                CFRelease(traits);
            }
        }
        // The UI font types other than the user's two.
        for (CTFontUIFontType type = kCTFontUIFontSystem; type <= kCTFontUIFontControlContent; type++) {
            if (titleBarHasLeading && type == 15)
                continue;
            CTFontRef font = CTFontCreateUIFontForLanguage(type, 13, NULL);
            CHECK(font != NULL && fabs(CTFontGetAscent(font) - 13 * 1980.0 / 2048.0) < 0.01 &&
                  fabs(CTFontGetDescent(font) - 13 * 432.0 / 2048.0) < 0.01 && CTFontGetLeading(font) == 0,
                  "UI font type %d", (int) type);
            if (font != NULL)
                CFRelease(font);
        }

        // The user font is a face under its own name: the host's default one. It has that face's line metrics, which its
        // graphics font reports, and the advances of the system font where the same face draws that.
        NSFont *system = [NSFont systemFontOfSize: 100];
        NSFont *face = [NSFont userFontOfSize: 100];
        CHECK(face != nil && ![[face fontName] hasPrefix: @"."], "no user font under its own name: %s",
              [[face fontName] UTF8String]);
        CGFontRef graphics = CTFontCopyGraphicsFont((CTFontRef) face, NULL);
        CGFloat units = CGFontGetUnitsPerEm(graphics);
        CHECK(NEAR([face ascender], 100 * CGFontGetAscent(graphics) / units) &&
              NEAR([face descender], 100 * CGFontGetDescent(graphics) / units),
              "the user font does not have its face's metrics: %g %g", (double) [face ascender],
              (double) [face descender]);
        CGFontRelease(graphics);
        NSDictionary *a = @{ NSFontAttributeName : system };
        NSDictionary *b = @{ NSFontAttributeName : face };
        // The system font that Darling installs is no host face, so the user font's advances are its own.
        BOOL installed = [[system familyName] isEqualToString: @".AppleSystemUIFont"];
        CHECK(onMac || installed ||
                      NEAR([@"Application" sizeWithAttributes: a].width, [@"Application" sizeWithAttributes: b].width),
              "the advances differ from the face's");
        if (NEAR([face ascender], [system ascender]) && NEAR([face descender], [system descender]))
            fprintf(stderr, "SKIP own metrics: the host's face has the system font's metrics\n");
        NSFont *named = [manager convertFont: face toHaveTrait: NSBoldFontMask];
        CHECK(![[named fontName] hasPrefix: @".AppleSystemUIFont"], "a named face became a system font: %s",
              [[named fontName] UTF8String]);
    }
    if (failures != 0) {
        fprintf(stderr, "FAIL: %d checks\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
