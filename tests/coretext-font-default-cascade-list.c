/* Copyright (C) 2026 Lubos Dolezel */
/* CTFontCopyDefaultCascadeListForLanguages returns a new array of font descriptors for a valid
 * font (never NULL, empty if the host has no fallback face), with or without a language list,
 * keeps the font's explicit cascade first, and returns NULL for NULL. */
#include <CoreText/CoreText.h>
#include <stdio.h>

static int failures;

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); failures++; } } while (0)

/* Every element is a descriptor with the traits and style name pango dereferences without a NULL
 * check, and no two elements are the same face. */
static void checkDescriptors(CFArrayRef list) {
    for (CFIndex i = 0; list != NULL && i < CFArrayGetCount(list); i++) {
        CTFontDescriptorRef d = (CTFontDescriptorRef) CFArrayGetValueAtIndex(list, i);
        CHECK(CFGetTypeID(d) == CTFontDescriptorGetTypeID());
        CFTypeRef traits = CTFontDescriptorCopyAttribute(d, kCTFontTraitsAttribute);
        CHECK(traits != NULL);
        if (traits != NULL)
            CFRelease(traits);
        CFTypeRef style = CTFontDescriptorCopyAttribute(d, kCTFontStyleNameAttribute);
        CHECK(style != NULL);
        if (style != NULL)
            CFRelease(style);
        CFStringRef name = CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute);
        for (CFIndex j = 0; name != NULL && j < i; j++) {
            CFStringRef other = CTFontDescriptorCopyAttribute(
                    (CTFontDescriptorRef) CFArrayGetValueAtIndex(list, j), kCTFontNameAttribute);
            CHECK(other == NULL || !CFEqual(name, other));
            if (other != NULL)
                CFRelease(other);
        }
        if (name != NULL)
            CFRelease(name);
    }
}

int main(void) {
    CTFontRef base = CTFontCreateWithName(CFSTR("Helvetica"), 14, NULL);
    CHECK(base != NULL);

    CFArrayRef plain = CTFontCopyDefaultCascadeListForLanguages(base, NULL);
    CHECK(plain != NULL);
    CHECK(plain == NULL || CFGetTypeID(plain) == CFArrayGetTypeID());
    checkDescriptors(plain);

    CFArrayRef noLanguages = CFArrayCreate(NULL, NULL, 0, &kCFTypeArrayCallBacks);
    CFArrayRef emptyLanguages = CTFontCopyDefaultCascadeListForLanguages(base, noLanguages);
    CHECK(emptyLanguages != NULL);
    checkDescriptors(emptyLanguages);
    if (emptyLanguages != NULL)
        CFRelease(emptyLanguages);
    CFRelease(noLanguages);

    CFStringRef zh = CFSTR("zh-Hans");
    CFArrayRef languages = CFArrayCreate(NULL, (const void **) &zh, 1, &kCFTypeArrayCallBacks);
    CFArrayRef withLanguage = CTFontCopyDefaultCascadeListForLanguages(base, languages);
    CHECK(withLanguage != NULL);
    checkDescriptors(withLanguage);
    if (withLanguage != NULL && CFArrayGetCount(withLanguage) == 0)
        puts("NOTE empty cascade: no fallback face on this host");

    // The explicit cascade list of the font comes first.
    CFStringRef courier = CFSTR("Courier");
    const void *keys[1] = { kCTFontNameAttribute };
    CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, (const void **) &courier, 1,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef courierDescriptor = CTFontDescriptorCreateWithAttributes(attrs);
    CFArrayRef explicitList = CFArrayCreate(NULL, (const void **) &courierDescriptor, 1,
            &kCFTypeArrayCallBacks);
    const void *keys2[2] = { kCTFontNameAttribute, kCTFontCascadeListAttribute };
    const void *values2[2] = { CFSTR("Helvetica"), explicitList };
    CFDictionaryRef attrs2 = CFDictionaryCreate(NULL, keys2, values2, 2,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attrs2);
    CTFontRef cascaded = CTFontCreateWithFontDescriptor(descriptor, 14, NULL);
    CFArrayRef list = CTFontCopyDefaultCascadeListForLanguages(cascaded, NULL);
    CHECK(list != NULL && CFArrayGetCount(list) >= 1);
    if (list != NULL && CFArrayGetCount(list) >= 1) {
        CFStringRef first = CTFontDescriptorCopyAttribute(
                (CTFontDescriptorRef) CFArrayGetValueAtIndex(list, 0), kCTFontNameAttribute);
        CHECK(first != NULL && CFEqual(first, courier));
        if (first != NULL)
            CFRelease(first);
    }

    CHECK(CTFontCopyDefaultCascadeListForLanguages(NULL, NULL) == NULL);

    if (list != NULL) CFRelease(list);
    CFRelease(cascaded);
    CFRelease(descriptor);
    CFRelease(attrs2);
    CFRelease(explicitList);
    CFRelease(courierDescriptor);
    CFRelease(attrs);
    if (withLanguage != NULL) CFRelease(withLanguage);
    CFRelease(languages);
    if (plain != NULL) CFRelease(plain);
    CFRelease(base);
    if (failures == 0)
        puts("PASS");
    return failures != 0;
}
