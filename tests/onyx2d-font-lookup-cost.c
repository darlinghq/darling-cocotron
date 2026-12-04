// Asking again for an installed font by name, or for a font that covers a character the current font
// lacks, costs about as much as making a font of a graphics font already open: the font system is not
// asked again, and the face is not opened again from its file. The answers stay the same.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <time.h>

static int failures;

static void expect(int condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        failures++;
    }
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec * 1e-9;
}

enum { RUNS = 5, CALLS = 100 };

static int covers(CTFontRef font, UniChar character) {
    CGGlyph glyph = 0;
    return CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) && glyph != 0;
}

static int samePostScriptName(CTFontRef a, CTFontRef b) {
    CFStringRef nameA = CTFontCopyPostScriptName(a), nameB = CTFontCopyPostScriptName(b);
    int same = nameA != NULL && nameB != NULL && CFEqual(nameA, nameB);
    if (nameA != NULL)
        CFRelease(nameA);
    if (nameB != NULL)
        CFRelease(nameB);
    return same;
}

// The fastest of RUNS runs of CALLS calls, in seconds per call. what: 0 a graphics font by name,
// 1 a font of an open graphics font, 2 the font that covers text.
static double timeCalls(int what, CFStringRef name, CGFontRef graphicsFont, CTFontRef font,
                        CFStringRef text) {
    double best = INFINITY;

    for (int run = 0; run < RUNS; run++) {
        double start = now();
        for (int i = 0; i < CALLS; i++) {
            CFTypeRef made = what == 0 ? (CFTypeRef) CGFontCreateWithFontName(name)
                    : what == 1 ? (CFTypeRef) CTFontCreateWithGraphicsFont(graphicsFont, 12, NULL, NULL)
                    : (CFTypeRef) CTFontCreateForString(font, text, CFRangeMake(0, CFStringGetLength(text)));
            if (made != NULL)
                CFRelease(made);
        }
        best = fmin(best, (now() - start) / CALLS);
    }
    return best;
}

int main(void) {
    CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12, NULL);
    expect(system != NULL, "the system font is made");
    if (system == NULL)
        return 1;
    CFStringRef name = CTFontCopyPostScriptName(system);
    CGFontRef graphicsFont = CGFontCreateWithFontName(name);
    expect(graphicsFont != NULL, "the system font's graphics font is made by its PostScript name");
    if (graphicsFont == NULL)
        return 1;

    // The same name gives the same face each time.
    for (int i = 0; i < 3; i++) {
        CGFontRef again = CGFontCreateWithFontName(name);
        CFStringRef againName = again != NULL ? CGFontCopyPostScriptName(again) : NULL;
        expect(againName != NULL && CFEqual(againName, name), "a font made by name again has that name");
        if (againName != NULL)
            CFRelease(againName);
        if (again != NULL)
            CGFontRelease(again);
    }

    double fromGraphicsFont = timeCalls(1, NULL, graphicsFont, NULL, NULL);
    double byName = timeCalls(0, name, NULL, NULL, NULL);
    printf("making a graphics font by name takes %.2f times as long as a font of an open one (%.1f us)\n",
           byName / fromGraphicsFont, byName * 1e6);
    expect(byName < 4 * fromGraphicsFont,
           "making a graphics font by name again takes less than 4 times as long as a font of an open one");

    // A character the system font lacks and another installed font has.
    static const UniChar candidates[] = { 0x25B6, 0x2192, 0x25BE, 0x2699, 0x2603, 0x2620, 0x262F };
    CFStringRef text = NULL;
    CTFontRef substitute = NULL;
    for (size_t i = 0; i < sizeof candidates / sizeof candidates[0] && text == NULL; i++) {
        if (covers(system, candidates[i]))
            continue;
        CFStringRef candidate = CFStringCreateWithCharacters(NULL, &candidates[i], 1);
        CTFontRef found = CTFontCreateForString(system, candidate, CFRangeMake(0, 1));
        if (found != NULL && covers(found, candidates[i])) {
            text = candidate;
            substitute = found;
        } else {
            if (found != NULL)
                CFRelease(found);
            CFRelease(candidate);
        }
    }
    if (text == NULL) {
        printf("SKIP: no installed font covers a character the system font lacks\n");
    } else {
        for (int i = 0; i < 3; i++) {
            CTFontRef again = CTFontCreateForString(system, text, CFRangeMake(0, 1));
            expect(again != NULL && samePostScriptName(again, substitute),
                   "the font that covers the character is the same each time");
            if (again != NULL)
                CFRelease(again);
        }
        double covering = timeCalls(2, NULL, NULL, system, text);
        printf("finding the font for U+%04X takes %.2f times as long as making a font of an open graphics font (%.1f us)\n",
               CFStringGetCharacterAtIndex(text, 0), covering / fromGraphicsFont, covering * 1e6);
        expect(covering < 100 * fromGraphicsFont,
               "finding the font that covers a character again takes less than 100 times as long as making a "
               "font of an open graphics font");
        CFRelease(substitute);
        CFRelease(text);
    }

    CGFontRelease(graphicsFont);
    CFRelease(name);
    CFRelease(system);
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
