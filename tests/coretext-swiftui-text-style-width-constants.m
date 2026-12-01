// Copyright (C) 2026 Lubos Dolezel
//
// CoreText constants that SwiftUI imports (Font.TextStyle.extraLargeTitle, .extraLargeTitle2 and .caption3, and
// Font.Width.compressed) and that were not exported. Their values are not known (not in the public documentation, not
// observed), so this test does not pin them: it checks that each symbol is exported, that each text style is a non-empty
// CFString that differs from every other text style (they are compared as keys), that the width sits where its name puts
// it between the other widths, and that the new styles are unknown to the style metrics like any unknown style:
// CTFontDescriptorCreateWithTextStyle gives NULL for them, and says so on stderr, once for each style.
// Build: clang -framework CoreText -framework Foundation coretext-swiftui-text-style-width-constants.m (no ARC)
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static const char *textStyles[] = {
    "kCTUIFontTextStyleExtraLargeTitle", "kCTUIFontTextStyleExtraLargeTitle2", "kCTUIFontTextStyleCaption3",
    "kCTUIFontTextStyleTitle0", "kCTUIFontTextStyleTitle1", "kCTUIFontTextStyleTitle2", "kCTUIFontTextStyleTitle3",
    "kCTUIFontTextStyleTitle4", "kCTUIFontTextStyleHeadline", "kCTUIFontTextStyleSubhead", "kCTUIFontTextStyleBody",
    "kCTUIFontTextStyleFootnote", "kCTUIFontTextStyleCaption1", "kCTUIFontTextStyleCaption2",
    "kCTUIFontTextStyleShortHeadline", "kCTUIFontTextStyleShortBody", "kCTUIFontTextStyleShortSubhead",
    "kCTUIFontTextStyleShortFootnote", "kCTUIFontTextStyleShortCaption1", "kCTUIFontTextStyleTallBody",
    "kCTUIFontTextStyleCallout", "kCTUIFontTextStyleFootnote2",
};
#define STYLE_COUNT (sizeof(textStyles) / sizeof(textStyles[0]))

static CFStringRef styleValue(const char *symbol) {
    CFStringRef *p = dlsym(RTLD_DEFAULT, symbol);
    return p ? *p : NULL;
}

static CGFloat widthValue(const char *symbol, int *found) {
    CGFloat *p = dlsym(RTLD_DEFAULT, symbol);
    *found = p != NULL;
    return p ? *p : 0;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    CFStringRef values[STYLE_COUNT];
    for (size_t i = 0; i < STYLE_COUNT; i++) {
        values[i] = styleValue(textStyles[i]);
        if (values[i] == NULL || CFGetTypeID(values[i]) != CFStringGetTypeID() || CFStringGetLength(values[i]) == 0) {
            fprintf(stderr, "FAIL %s is missing or not a non-empty CFString\n", textStyles[i]);
            failures++;
            values[i] = NULL;
        }
    }
    for (size_t i = 0; i < STYLE_COUNT; i++) {
        for (size_t j = i + 1; j < STYLE_COUNT; j++) {
            if (values[i] != NULL && values[j] != NULL && CFEqual(values[i], values[j])) {
                fprintf(stderr, "FAIL %s equals %s\n", textStyles[i], textStyles[j]);
                failures++;
            }
        }
    }

    int found[4];
    CGFloat extraCompressed = widthValue("kCTFontWidthExtraCompressed", &found[0]);
    CGFloat compressed = widthValue("kCTFontWidthCompressed", &found[1]);
    CGFloat extraCondensed = widthValue("kCTFontWidthExtraCondensed", &found[2]);
    CGFloat condensed = widthValue("kCTFontWidthCondensed", &found[3]);
    CHECK(found[0] && found[1] && found[2] && found[3]);
    if (found[0] && found[1] && found[2] && found[3]) {
        CHECK(extraCompressed < compressed);
        CHECK(compressed < extraCondensed);
        CHECK(extraCondensed < condensed);
    }

    // The metrics table has no entry for the new styles: size 0 and no descriptor, as for any unknown style.
    // The platform argument is a CTFontTextStylePlatform (an int enum; -1 is -1).
    CGFloat (*styleSize)(CFStringRef, CFTypeRef, int, CGFloat *, CGFloat *) =
        dlsym(RTLD_DEFAULT, "CTFontDescriptorGetTextStyleSize");
    CHECK(styleSize != NULL);
    if (styleSize != NULL) {
        for (size_t i = 0; i < 3; i++) {
            if (values[i] != NULL)
                CHECK(styleSize(values[i], NULL, -1, NULL, NULL) == 0);
        }
        CHECK(styleSize(styleValue("kCTUIFontTextStyleBody"), NULL, -1, NULL, NULL) > 0);
    }

    CTFontDescriptorRef (*withStyle)(CFStringRef, CFStringRef, CFStringRef) = dlsym(RTLD_DEFAULT, "CTFontDescriptorCreateWithTextStyle");
    CHECK(withStyle != NULL);
    if (withStyle != NULL) {
        // stderr goes to a file while the new styles are asked for, twice each.
        char path[] = "/tmp/coretext-text-style-XXXXXX";
        int file = mkstemp(path);
        int saved = dup(STDERR_FILENO);
        CHECK(file >= 0 && saved >= 0);
        fflush(stderr);
        dup2(file, STDERR_FILENO);
        for (size_t i = 0; i < 3; i++) {
            if (values[i] != NULL) {
                CHECK(withStyle(values[i], NULL, NULL) == NULL);
                CHECK(withStyle(values[i], NULL, NULL) == NULL);
            }
        }
        fflush(stderr);
        dup2(saved, STDERR_FILENO);
        close(saved);
        char log[2048] = "";
        ssize_t got = pread(file, log, sizeof log - 1, 0);
        close(file);
        unlink(path);
        CHECK(got > 0);
        for (size_t i = 0; i < 3; i++) {
            char needle[96];
            snprintf(needle, sizeof needle, "%s,", textStyles[i]); // not the name that continues with a 2
            const char *first = strstr(log, needle);
            CHECK(first != NULL && strstr(first + 1, needle) == NULL); // named once, not on the second request
        }
        CTFontDescriptorRef body = withStyle(styleValue("kCTUIFontTextStyleBody"), NULL, NULL);
        CHECK(body != NULL);
        if (body != NULL)
            CFRelease(body);
    }

    [pool drain];
    if (failures == 0)
        printf("CoreText text style and width constants passed\n");
    return failures ? 1 : 0;
}
