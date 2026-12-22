#include <CoreText/CoreText.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

// CoreText constants against the strings Apple's library has, as printed by a guest probe (a program run in a
// Darling guest that loads Apple's library and prints the exported constant): macOS 26.6.2 (25G83), probe G-09.
// AppKit's NSFontCollectionRemoveDuplicatesOption is the same string, so a dictionary keyed by it works with CoreText.
// Build: clang -framework CoreFoundation -framework CoreText coretext-collection-constants.c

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

static CFIndex matchCount(CFArrayRef queries, CFDictionaryRef options) {
    CTFontCollectionRef collection = CTFontCollectionCreateWithFontDescriptors(queries, options);
    CFArrayRef matches = CTFontCollectionCreateMatchingFontDescriptors(collection);
    CFIndex count = matches != NULL ? CFArrayGetCount(matches) : 0;
    if (matches != NULL)
        CFRelease(matches);
    CFRelease(collection);
    return count;
}

// The same faces asked for at two sizes: removing duplicate names leaves fewer matches.
static int appKitKeyRemovesDuplicates(void) {
    void *appKit = dlopen("/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", RTLD_NOW);
    CFStringRef *key = appKit != NULL ? (CFStringRef *) dlsym(appKit, "NSFontCollectionRemoveDuplicatesOption") : NULL;
    if (key == NULL)
        return 0;
    CTFontDescriptorRef descriptors[] = {helvetica(10), helvetica(12)};
    CFArrayRef queries = CFArrayCreate(NULL, (const void **) descriptors, 2, &kCFTypeArrayCallBacks);
    const void *keys[] = {*key};
    const void *values[] = {kCFBooleanTrue};
    CFDictionaryRef options = CFDictionaryCreate(NULL, keys, values, 1, &kCFTypeDictionaryKeyCallBacks,
                                                 &kCFTypeDictionaryValueCallBacks);
    CFIndex unique = matchCount(queries, options);
    int removes = unique > 0 && unique < matchCount(queries, NULL);
    CFRelease(options);
    CFRelease(queries);
    CFRelease(descriptors[0]);
    CFRelease(descriptors[1]);
    return removes;
}

int main(void) {
    static const struct { const char *name; const char *value; } expected[] = {
        {"kCTFontCollectionRemoveDuplicatesOption", "NSCTFontCollectionRemoveDuplicatesOption"},
        {"kCTFontCollectionIncludeDisabledFontsOption", "NSCTFontCollectionIncludeDisabledFontsOption"},
        {"kCTFontDescriptorMatchingPercentage", "CTFontDescriptorMatchingPercentage"},
    };
    int failures = 0;
    for (unsigned i = 0; i < sizeof expected / sizeof expected[0]; i++) {
        const char *name = expected[i].name;
        CFStringRef *symbol = (CFStringRef *) dlsym(RTLD_DEFAULT, name);
        char buffer[64];
        if (symbol == NULL) {
            printf("FAIL: coretext-collection-constants: %s is not exported\n", name);
            failures++;
        } else if (*symbol == NULL || CFGetTypeID(*symbol) != CFStringGetTypeID() ||
                   !CFStringGetCString(*symbol, buffer, sizeof buffer, kCFStringEncodingUTF8) ||
                   strcmp(buffer, expected[i].value) != 0) {
            printf("FAIL: coretext-collection-constants: %s is not \"%s\"\n", name, expected[i].value);
            failures++;
        }
    }
    if (!appKitKeyRemovesDuplicates()) {
        printf("FAIL: coretext-collection-constants: NSFontCollectionRemoveDuplicatesOption has no effect in CoreText\n");
        failures++;
    }
    if (failures == 0)
        printf("PASS: coretext-collection-constants\n");
    return failures != 0;
}
