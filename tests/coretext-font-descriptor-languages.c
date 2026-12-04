// Copyright (C) 2026 Darling developers
//
// A kCTFontLanguagesAttribute array in a query descriptor keeps the installed faces that support the
// languages (https://developer.apple.com/documentation/coretext/kctfontlanguagesattribute), as the
// language sets of the platform's font database say. Which faces support which language depends on the
// fonts installed, so the checks compare the answers with each other and with the unfiltered list.
// GUESS: a query with several languages needs a face that supports all of them; macOS was not probed.
// Build: clang -framework CoreText -framework CoreFoundation coretext-font-descriptor-languages.c
#include <CoreText/CoreText.h>
#include <stdio.h>

static int failures;
#define EXPECT(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

// The faces matching a descriptor made of the given family (or NULL) and languages (or NULL).
static CFArrayRef match(CFStringRef family, const void **languages, CFIndex languageCount) {
    CFMutableDictionaryRef attributes = CFDictionaryCreateMutable(kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
                                                                  &kCFTypeDictionaryValueCallBacks);
    if (family != NULL)
        CFDictionarySetValue(attributes, kCTFontFamilyNameAttribute, family);
    if (languages != NULL) {
        CFArrayRef array = CFArrayCreate(kCFAllocatorDefault, languages, languageCount, &kCFTypeArrayCallBacks);
        CFDictionarySetValue(attributes, kCTFontLanguagesAttribute, array);
        CFRelease(array);
    }
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attributes);
    CFArrayRef faces = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, NULL);
    CFRelease(descriptor);
    CFRelease(attributes);
    return faces;
}

static CFArrayRef matchLanguage(CFStringRef language) {
    const void *languages[] = {language};
    return match(NULL, languages, 1);
}

static CFIndex countOf(CFArrayRef faces) {
    return faces == NULL ? 0 : CFArrayGetCount(faces);
}

static int contains(CFArrayRef faces, CFStringRef name) {
    for (CFIndex i = 0; faces != NULL && i < CFArrayGetCount(faces); i++) {
        CFStringRef other = CTFontDescriptorCopyAttribute((CTFontDescriptorRef) CFArrayGetValueAtIndex(faces, i), kCTFontNameAttribute);
        int same = other != NULL && CFEqual(other, name);
        if (other != NULL)
            CFRelease(other);
        if (same)
            return 1;
    }
    return 0;
}

static int subset(CFArrayRef part, CFArrayRef whole) {
    for (CFIndex i = 0; part != NULL && i < CFArrayGetCount(part); i++) {
        CFStringRef name = CTFontDescriptorCopyAttribute((CTFontDescriptorRef) CFArrayGetValueAtIndex(part, i), kCTFontNameAttribute);
        int found = name != NULL && contains(whole, name);
        if (name != NULL)
            CFRelease(name);
        if (!found)
            return 0;
    }
    return 1;
}

int main(void) {
    CFArrayRef all = match(NULL, NULL, 0);
    EXPECT(countOf(all) > 0, "the unfiltered match lists the installed faces");

    CFArrayRef english = matchLanguage(CFSTR("en"));
    CFArrayRef japanese = matchLanguage(CFSTR("ja"));
    CFArrayRef arabic = matchLanguage(CFSTR("ar"));
    EXPECT(countOf(english) > 0 && countOf(japanese) > 0 && countOf(arabic) > 0, "en, ja and ar each have a face");
    EXPECT(subset(english, all) && subset(japanese, all) && subset(arabic, all), "the faces are installed faces");
    EXPECT(countOf(japanese) < countOf(all), "ja is a strict subset of the installed faces (%ld of %ld)", (long) countOf(japanese),
           (long) countOf(all));
    EXPECT(countOf(arabic) < countOf(all), "ar is a strict subset of the installed faces");
    EXPECT(countOf(japanese) != countOf(english) || !subset(japanese, english), "ja and en differ");
    EXPECT(countOf(arabic) != countOf(english) || !subset(arabic, english), "ar and en differ");

    // The tag is a BCP 47 tag: region and script subtags are understood, case does not matter.
    CFArrayRef japaneseRegion = matchLanguage(CFSTR("ja-JP"));
    EXPECT(countOf(japaneseRegion) == countOf(japanese), "ja-JP is ja");
    CFArrayRef simplified = matchLanguage(CFSTR("zh-Hans"));
    CFArrayRef traditional = matchLanguage(CFSTR("zh-Hant"));
    EXPECT(countOf(simplified) > 0 && countOf(traditional) > 0, "the Chinese scripts have faces");
    // A face whose language set holds only one Chinese region is not a face for the other one. That can
    // only be seen on a machine with faces for just one of them, so say so when there are none.
    if (subset(simplified, traditional) && subset(traditional, simplified))
        printf("SKIP: zh-Hans and zh-Hant faces are the same here (no face covers only one), so their difference is not checked\n");
    else
        EXPECT(countOf(simplified) != countOf(traditional) || !subset(simplified, traditional), "zh-Hans and zh-Hant differ");

    // Every one of several languages is needed.
    const void *both[] = {CFSTR("en"), CFSTR("ja")};
    CFArrayRef englishAndJapanese = match(NULL, both, 2);
    EXPECT(countOf(englishAndJapanese) > 0 && subset(englishAndJapanese, english) && subset(englishAndJapanese, japanese),
           "en and ja: faces that support both");

    // Other attributes still apply: a face's own family with a language it supports, and one it does not.
    CFStringRef japaneseName = CTFontDescriptorCopyAttribute((CTFontDescriptorRef) CFArrayGetValueAtIndex(japanese, 0), kCTFontFamilyNameAttribute);
    const void *ja[] = {CFSTR("ja")};
    CFArrayRef inFamily = match(japaneseName, ja, 1);
    EXPECT(countOf(inFamily) > 0 && subset(inFamily, japanese), "a family and a language it supports");
    CFRelease(japaneseName);
    for (CFIndex i = 0; i < CFArrayGetCount(all); i++) {
        CFStringRef name = CTFontDescriptorCopyAttribute((CTFontDescriptorRef) CFArrayGetValueAtIndex(all, i), kCTFontNameAttribute);
        if (name != NULL && !contains(japanese, name)) {
            CFStringRef family = CTFontDescriptorCopyAttribute((CTFontDescriptorRef) CFArrayGetValueAtIndex(all, i), kCTFontFamilyNameAttribute);
            CFArrayRef none = match(family, ja, 1);
            // a family can have faces of both kinds: only a family without any ja face must match nothing
            EXPECT(subset(none, japanese), "a family filtered by ja has only ja faces");
            if (none != NULL)
                CFRelease(none);
            CFRelease(family);
            CFRelease(name);
            break;
        }
        if (name != NULL)
            CFRelease(name);
    }

    // No face supports a language fontconfig does not know, or a tag with no language.
    CFArrayRef unknown = matchLanguage(CFSTR("zz"));
    EXPECT(unknown == NULL, "an unknown language matches nothing");
    CFArrayRef malformed = matchLanguage(CFSTR("-"));
    EXPECT(malformed == NULL, "a tag without a language matches nothing");

    if (failures == 0)
        printf("PASS: font descriptor languages\n");
    return failures != 0;
}
