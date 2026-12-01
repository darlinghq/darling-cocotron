/* CTFontDescriptorCreateMatchingFontDescriptorsWithOptions answers the same faces as the plain match, with or
 * without an options dictionary. */
#include <CoreText/CoreText.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); return 1; } } while (0)

int main(void) {
    const void *keys[] = {kCTFontFamilyNameAttribute};
    const void *values[] = {CFSTR("Helvetica")};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 1,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attributes);
    CHECK(descriptor != NULL);

    CFArrayRef plain = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, NULL);
    CFArrayRef withNull = CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(descriptor, NULL, NULL);
    CFDictionaryRef options = CFDictionaryCreate(NULL, NULL, NULL, 0,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFArrayRef withOptions = CTFontDescriptorCreateMatchingFontDescriptorsWithOptions(descriptor, NULL, options);
    // No match is NULL, as for the plain function.
    CHECK((plain == NULL) == (withNull == NULL));
    CHECK((plain == NULL) == (withOptions == NULL));
    if (plain != NULL) {
        CHECK(CFArrayGetCount(plain) == CFArrayGetCount(withNull));
        CHECK(CFArrayGetCount(plain) == CFArrayGetCount(withOptions));
        CFRelease(plain);
        CFRelease(withNull);
        CFRelease(withOptions);
    }
    CFRelease(options);
    CFRelease(descriptor);
    CFRelease(attributes);
    puts("PASS");
    return 0;
}
