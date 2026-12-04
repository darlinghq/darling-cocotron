// A graphics font made for the name of an installed font, and the font that covers a character the current
// font lacks, are made once and handed out again: the font system is not asked again and the face is not
// opened again from its file. The answers stay the same until fonts are registered, and the memory kept for
// them has a bound. The test compares the objects handed out, not the time it takes to get them.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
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

static int covers(CTFontRef font, UniChar character) {
    CGGlyph glyph = 0;
    return CTFontGetGlyphsForCharacters(font, &character, &glyph, 1) && glyph != 0;
}

// The graphics font of the font that covers text, which the caller releases.
static CGFontRef coveringGraphicsFont(CTFontRef base, CFStringRef text) {
    CTFontRef found = CTFontCreateForString(base, text, CFRangeMake(0, CFStringGetLength(text)));
    CGFontRef graphicsFont = found != NULL ? CTFontCopyGraphicsFont(found, NULL) : NULL;
    if (found != NULL)
        CFRelease(found);
    return graphicsFont;
}

static CTFontRef systemFont;
static CFStringRef systemName;
static CFStringRef coverText;

static void *hammer(void *argument) {
    CGFontRef first = CGFontCreateWithFontName(systemName);
    for (int i = 0; i < 300; i++) {
        CGFontRef again = CGFontCreateWithFontName(systemName);
        if (again != first)
            __sync_fetch_and_add(&failures, 1);
        if (again != NULL)
            CGFontRelease(again);
        if (coverText != NULL) {
            CGFontRef covering = coveringGraphicsFont(systemFont, coverText);
            if (covering == NULL)
                __sync_fetch_and_add(&failures, 1);
            else
                CGFontRelease(covering);
        }
        // names that fontconfig only matches loosely, from several threads
        char buffer[64];
        snprintf(buffer, sizeof buffer, "HammerName-%ld-%d", (long) argument, i % 7);
        CFStringRef other = CFStringCreateWithCString(NULL, buffer, kCFStringEncodingUTF8);
        CGFontRef otherFont = CGFontCreateWithFontName(other);
        if (otherFont != NULL)
            CGFontRelease(otherFont);
        CFRelease(other);
    }
    if (first != NULL)
        CGFontRelease(first);
    return NULL;
}

int main(void) {
    systemFont = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12, NULL);
    expect(systemFont != NULL, "the system font is made");
    if (systemFont == NULL)
        return 1;
    systemName = CTFontCopyPostScriptName(systemFont);
    CGFontRef byName = CGFontCreateWithFontName(systemName);
    expect(byName != NULL, "the system font's graphics font is made by its PostScript name");
    if (byName == NULL)
        return 1;

    // The same name gives the same font, with the name it was asked for, retained for the caller (Create rule).
    CFIndex retainsBefore = CFGetRetainCount(byName);
    for (int i = 0; i < 3; i++) {
        CGFontRef again = CGFontCreateWithFontName(systemName);
        CFStringRef againName = again != NULL ? CGFontCopyPostScriptName(again) : NULL;
        expect(again == byName, "the same name gives the same graphics font");
        expect(againName != NULL && CFEqual(againName, systemName), "a font made by name again has that name");
        if (againName != NULL)
            CFRelease(againName);
        if (again != NULL)
            CGFontRelease(again);
    }
    expect(CFGetRetainCount(byName) == retainsBefore, "each font made by name is released by its caller");

    // A character the system font lacks and another installed font has.
    static const UniChar candidates[] = { 0x25B6, 0x2192, 0x25BE, 0x2699, 0x2603, 0x2620, 0x262F };
    CFStringRef text = NULL;
    CGFontRef covering = NULL;
    for (size_t i = 0; i < sizeof candidates / sizeof candidates[0] && text == NULL; i++) {
        if (covers(systemFont, candidates[i]))
            continue;
        CFStringRef candidate = CFStringCreateWithCharacters(NULL, &candidates[i], 1);
        CTFontRef found = CTFontCreateForString(systemFont, candidate, CFRangeMake(0, 1));
        if (found != NULL && covers(found, candidates[i])) {
            text = candidate;
            covering = CTFontCopyGraphicsFont(found, NULL);
        } else {
            CFRelease(candidate);
        }
        if (found != NULL)
            CFRelease(found);
    }
    if (text == NULL) {
        printf("SKIP: no installed font covers a character the system font lacks\n");
    } else {
        expect(covering != NULL, "the covering font has a graphics font");
        for (int i = 0; i < 3; i++) {
            CGFontRef again = coveringGraphicsFont(systemFont, text);
            expect(again == covering, "the font that covers the character is the same each time");
            if (again != NULL)
                CGFontRelease(again);
        }
        // Another text that the same face covers gives the same font as well (one font for each face).
        UniChar second[2] = { CFStringGetCharacterAtIndex(text, 0), CFStringGetCharacterAtIndex(text, 0) };
        CFStringRef doubled = CFStringCreateWithCharacters(NULL, second, 2);
        CGFontRef again = coveringGraphicsFont(systemFont, doubled);
        expect(again == covering, "another text that the same face covers gives the same font");
        if (again != NULL)
            CGFontRelease(again);
        CFRelease(doubled);
        coverText = text;
    }

    // Timing is shown, not checked: it depends on the load of the machine.
    double start = now();
    for (int i = 0; i < 100; i++) {
        CGFontRef again = CGFontCreateWithFontName(systemName);
        CGFontRelease(again);
    }
    printf("making a graphics font by name: %.1f us\n", (now() - start) / 100 * 1e6);
    if (coverText != NULL) {
        start = now();
        for (int i = 0; i < 100; i++) {
            CGFontRef again = coveringGraphicsFont(systemFont, coverText);
            if (again != NULL)
                CGFontRelease(again);
        }
        printf("finding the font that covers a character: %.1f us\n", (now() - start) / 100 * 1e6);
    }

    // The memory kept is bounded: after many names that were asked for once, the first font is no longer the
    // one handed out. (The names are not installed fonts; they resolve to the closest installed font.)
    CGFontRef bounded = CGFontCreateWithFontName(CFSTR("BoundTest-first"));
    if (bounded != NULL) {
        for (int i = 0; i < 3000; i++) {
            char buffer[64];
            snprintf(buffer, sizeof buffer, "BoundTest-%d", i);
            CFStringRef other = CFStringCreateWithCString(NULL, buffer, kCFStringEncodingUTF8);
            CGFontRef font = CGFontCreateWithFontName(other);
            if (font != NULL)
                CGFontRelease(font);
            CFRelease(other);
        }
        CGFontRef again = CGFontCreateWithFontName(CFSTR("BoundTest-first"));
        expect(again != NULL && again != bounded, "the fonts kept for names are bounded");
        if (again != NULL)
            CGFontRelease(again);
        CGFontRelease(bounded);
    } else {
        printf("SKIP: a name that is no installed font gives no font\n");
    }

    // Fonts from several threads at once.
    // the threads count their own mismatches in the same counter
    pthread_t threads[6];
    int before = failures;
    for (long t = 0; t < 6; t++)
        pthread_create(&threads[t], NULL, hammer, (void *) t);
    for (int t = 0; t < 6; t++)
        pthread_join(threads[t], NULL);
    expect(failures == before, "the same fonts are handed out to every thread");

    // Registering a font file drops what was kept: the font for a name is made again (the font file of
    // the system font is already known, so only the cache is observed).
    CFURLRef url = CTFontCopyAttribute(systemFont, kCTFontURLAttribute);
    if (url != NULL) {
        CFErrorRef error = NULL;
        CGFontRef beforeRegistration = CGFontCreateWithFontName(systemName);
        int registered = CTFontManagerRegisterFontsForURL(url, kCTFontManagerScopeProcess, &error);
        CGFontRef afterRegistration = CGFontCreateWithFontName(systemName);
        if (registered) {
            expect(afterRegistration != NULL, "the font is made by name after a font file was registered");
            expect(afterRegistration != beforeRegistration, "registering a font file drops the fonts kept for names");
            if (covering != NULL) {
                CGFontRef coveringAfter = coveringGraphicsFont(systemFont, coverText);
                expect(coveringAfter != NULL, "the covering font is found after a font file was registered");
                if (coveringAfter != NULL)
                    CGFontRelease(coveringAfter);
            }
        } else {
            printf("SKIP: the font file of the system font was not registered\n");
        }
        if (beforeRegistration != NULL)
            CGFontRelease(beforeRegistration);
        if (afterRegistration != NULL)
            CGFontRelease(afterRegistration);
        if (error != NULL)
            CFRelease(error);
        CFRelease(url);
    }

    if (covering != NULL)
        CGFontRelease(covering);
    CGFontRelease(byName);
    CFRelease(systemName);
    CFRelease(systemFont);
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
