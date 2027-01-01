// CFLAGS: -framework CoreText -framework CoreFoundation
/* CTFontCollectionCreateMatchingFontDescriptorsWithOptions, as CTFontCollection.h describes it: with NULL options it
 * returns the results of CTFontCollectionCreateMatchingFontDescriptors, using the options the collection was created
 * with; no match gives NULL. The options of the call apply to a collection created without any. Whether they replace or
 * add to creation options is not documented and is not checked here. A NULL collection gives NULL.
 * CTFontCollectionCreateMatchingFontDescriptorsForFamily is taken to handle its options the same way (GUESS). */
#include <CoreText/CoreText.h>
#include <dlfcn.h>
#include <stdio.h>

typedef CFArrayRef (*MatchingWithOptions)(CTFontCollectionRef, CFDictionaryRef);

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CFDictionaryRef dictionary1(CFStringRef key, CFTypeRef value) {
    const void *keys[] = {key};
    const void *values[] = {value};
    return CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}

static CTFontDescriptorRef helvetica(CGFloat size) {
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberCGFloatType, &size);
    const void *keys[] = {kCTFontFamilyNameAttribute, kCTFontSizeAttribute};
    const void *values[] = {CFSTR("Helvetica"), number};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attributes);
    CFRelease(attributes);
    CFRelease(number);
    return descriptor;
}

int main(void) {
    MatchingWithOptions matching = (MatchingWithOptions) dlsym(RTLD_DEFAULT,
            "CTFontCollectionCreateMatchingFontDescriptorsWithOptions");
    if (matching == NULL) {
        printf("FAIL CTFontCollectionCreateMatchingFontDescriptorsWithOptions\n");
        return 1;
    }

    // The same faces at two sizes: different descriptors with the same PostScript names.
    CTFontDescriptorRef queries[] = {helvetica(10), helvetica(12)};
    CFArrayRef array = CFArrayCreate(NULL, (const void **) queries, 2, &kCFTypeArrayCallBacks);
    CFDictionaryRef removeDuplicates = dictionary1(kCTFontCollectionRemoveDuplicatesOption, kCFBooleanTrue);
    CTFontCollectionRef collection = CTFontCollectionCreateWithFontDescriptors(array, NULL);
    CTFontCollectionRef deduplicating = CTFontCollectionCreateWithFontDescriptors(array, removeDuplicates);

    CFArrayRef plain = CTFontCollectionCreateMatchingFontDescriptors(collection);
    CFArrayRef withNull = matching(collection, NULL);
    CFArrayRef unique = matching(collection, removeDuplicates);
    CFArrayRef plainDeduplicated = CTFontCollectionCreateMatchingFontDescriptors(deduplicating);
    CFArrayRef nullDeduplicated = matching(deduplicating, NULL);
    CHECK(plain != NULL && withNull != NULL && unique != NULL);
    CHECK(plainDeduplicated != NULL && nullDeduplicated != NULL);
    if (failures == 0) {
        CHECK(CFArrayGetCount(withNull) == CFArrayGetCount(plain));
        CHECK(CFArrayGetCount(unique) < CFArrayGetCount(plain));
        CHECK(CFArrayGetCount(nullDeduplicated) == CFArrayGetCount(plainDeduplicated));
        CHECK(CFArrayGetCount(nullDeduplicated) < CFArrayGetCount(plain));
    }

    CFArrayRef family = CTFontCollectionCreateMatchingFontDescriptorsForFamily(collection, CFSTR("Helvetica"), NULL);
    CFArrayRef familyUnique = CTFontCollectionCreateMatchingFontDescriptorsForFamily(collection, CFSTR("Helvetica"),
                                                                                     removeDuplicates);
    CFArrayRef familyDeduplicated = CTFontCollectionCreateMatchingFontDescriptorsForFamily(deduplicating,
                                                                                           CFSTR("Helvetica"), NULL);
    CHECK(family != NULL && familyUnique != NULL && familyDeduplicated != NULL);
    if (family != NULL && familyUnique != NULL && familyDeduplicated != NULL) {
        CHECK(CFArrayGetCount(familyUnique) < CFArrayGetCount(family));
        CHECK(CFArrayGetCount(familyDeduplicated) == CFArrayGetCount(familyUnique));
    }

    CTFontCollectionRef empty = CTFontCollectionCreateWithFontDescriptors(NULL, NULL);
    CHECK(matching(empty, NULL) == NULL);
    CHECK(matching(empty, removeDuplicates) == NULL);
    CHECK(matching(NULL, NULL) == NULL);
    CHECK(matching(NULL, removeDuplicates) == NULL);

    if (family) CFRelease(family);
    if (familyUnique) CFRelease(familyUnique);
    if (familyDeduplicated) CFRelease(familyDeduplicated);
    if (plain) CFRelease(plain);
    if (withNull) CFRelease(withNull);
    if (unique) CFRelease(unique);
    if (plainDeduplicated) CFRelease(plainDeduplicated);
    if (nullDeduplicated) CFRelease(nullDeduplicated);
    CFRelease(empty);
    CFRelease(collection);
    CFRelease(deduplicating);
    CFRelease(removeDuplicates);
    CFRelease(array);
    CFRelease(queries[0]);
    CFRelease(queries[1]);
    if (failures == 0) printf("PASS: coretext-font-collection-matching-options\n");
    return failures ? 1 : 0;
}
