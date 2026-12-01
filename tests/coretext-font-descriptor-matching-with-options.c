/* CTFontDescriptorCreateMatchingFontDescriptorsWithOptions (exported by macOS CoreText, not declared in the SDK headers) answers the
 * same faces as the plain match, with or without an options dictionary; no match and a NULL descriptor give NULL. The expected
 * results were read on macOS 10.14.4 and 26.7.3 (26.7.3 returns the faces in another order when an options dictionary is passed,
 * so the order is compared only without options). */
#include <CoreText/CoreText.h>
#include <stdio.h>

extern CFArrayRef CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(CTFontDescriptorRef, CFSetRef, CFDictionaryRef);

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CFStringRef nameAt(CFArrayRef a, CFIndex i) {
    return CTFontDescriptorCopyAttribute((CTFontDescriptorRef) CFArrayGetValueAtIndex(a, i), kCTFontNameAttribute);
}

/* The same descriptors, compared by font name. */
static int sameSet(CFArrayRef a, CFArrayRef b) {
    if (CFArrayGetCount(a) != CFArrayGetCount(b))
        return 0;
    for (CFIndex i = 0; i < CFArrayGetCount(a); i++) {
        CFStringRef name = nameAt(a, i);
        int found = 0;
        for (CFIndex j = 0; j < CFArrayGetCount(b) && !found; j++) {
            CFStringRef other = nameAt(b, j);
            found = (name == NULL && other == NULL) || (name != NULL && other != NULL && CFEqual(name, other));
            if (other) CFRelease(other);
        }
        if (name) CFRelease(name);
        if (!found)
            return 0;
    }
    return 1;
}

static int sameOrder(CFArrayRef a, CFArrayRef b) {
    if (CFArrayGetCount(a) != CFArrayGetCount(b))
        return 0;
    for (CFIndex i = 0; i < CFArrayGetCount(a); i++) {
        CFStringRef x = nameAt(a, i), y = nameAt(b, i);
        int same = (x == NULL && y == NULL) || (x != NULL && y != NULL && CFEqual(x, y));
        if (x) CFRelease(x);
        if (y) CFRelease(y);
        if (!same)
            return 0;
    }
    return 1;
}

static CFDictionaryRef dictionary1(CFStringRef key, CFTypeRef value) {
    const void *keys[] = {key};
    const void *values[] = {value};
    return CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}

static void checkMatches(CTFontDescriptorRef descriptor, CFSetRef mandatory, CFDictionaryRef optionSets[], int optionCount) {
    CFArrayRef plain = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, mandatory);
    CFArrayRef withNull = CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(descriptor, mandatory, NULL);
    /* No match is NULL, as for the plain function. */
    CHECK((plain == NULL) == (withNull == NULL));
    if (plain != NULL && withNull != NULL) {
        CHECK(plain != withNull);
        CHECK(sameOrder(plain, withNull));
    }
    for (int i = 0; i < optionCount; i++) {
        CFArrayRef withOptions = CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(descriptor, mandatory, optionSets[i]);
        CHECK((plain == NULL) == (withOptions == NULL));
        if (plain != NULL && withOptions != NULL) {
            CHECK(CFArrayGetTypeID() == CFGetTypeID(withOptions));
            CHECK(sameSet(plain, withOptions));
            CFRelease(withOptions);
        }
    }
    if (plain) CFRelease(plain);
    if (withNull) CFRelease(withNull);
}

int main(void) {
    CFDictionaryRef empty = CFDictionaryCreate(NULL, NULL, NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionaryRef removeDuplicates = dictionary1(kCTFontCollectionRemoveDuplicatesOption, kCFBooleanTrue);
    CFDictionaryRef unknown = dictionary1(CFSTR("NoSuchOption"), kCFBooleanTrue);
    CFDictionaryRef optionSets[] = {empty, removeDuplicates, unknown};

    CFDictionaryRef helvetica = dictionary1(kCTFontFamilyNameAttribute, CFSTR("Helvetica"));
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(helvetica);
    CHECK(descriptor != NULL);
    CFSetRef mandatory = CFSetCreate(NULL, (const void *[]){kCTFontFamilyNameAttribute}, 1, &kCFTypeSetCallBacks);
    checkMatches(descriptor, NULL, optionSets, 3);
    checkMatches(descriptor, mandatory, optionSets, 3);

    /* A family nothing has is NULL with and without options. */
    CFDictionaryRef missing = dictionary1(kCTFontFamilyNameAttribute, CFSTR("NoSuchFamilyForTesting"));
    CTFontDescriptorRef none = CTFontDescriptorCreateWithAttributes(missing);
    CHECK(CTFontDescriptorCreateMatchingFontDescriptors(none, NULL) == NULL);
    CHECK(CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(none, NULL, NULL) == NULL);
    CHECK(CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(none, NULL, empty) == NULL);

    /* A NULL descriptor is NULL. */
    CHECK(CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(NULL, NULL, NULL) == NULL);
    CHECK(CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(NULL, NULL, empty) == NULL);

    /* A descriptor without attributes matches every face; the options do not change the number. */
    CTFontDescriptorRef all = CTFontDescriptorCreateWithAttributes(empty);
    CFArrayRef plainAll = CTFontDescriptorCreateMatchingFontDescriptors(all, NULL);
    CFArrayRef optionsAll = CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(all, NULL, removeDuplicates);
    CHECK((plainAll == NULL) == (optionsAll == NULL));
    if (plainAll != NULL && optionsAll != NULL)
        CHECK(CFArrayGetCount(plainAll) == CFArrayGetCount(optionsAll));
    if (plainAll) CFRelease(plainAll);
    if (optionsAll) CFRelease(optionsAll);

    CFRelease(all);
    CFRelease(none);
    CFRelease(missing);
    CFRelease(mandatory);
    CFRelease(descriptor);
    CFRelease(helvetica);
    CFRelease(unknown);
    CFRelease(removeDuplicates);
    CFRelease(empty);
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
