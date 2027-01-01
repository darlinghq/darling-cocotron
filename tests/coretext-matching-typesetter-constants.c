#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

// CoreText constants against the strings Apple's library has, as printed by a guest probe (a program run in a
// Darling guest that loads Apple's library from the macOS shared cache and prints the exported constant):
// macOS 26.6.2 (25G83).
// Build: clang -framework CoreFoundation coretext-matching-typesetter-constants.c

int main(void) {
    static const struct { const char *name; const char *value; } expected[] = {
        {"kCTFontDescriptorMatchingError", "CTFontDescriptorMatchingError"},
        {"kCTFontDescriptorMatchingTotalAssetSize", "CTFontDescriptorMatchingTotalAssetSize"},
        {"kCTFontDescriptorMatchingTotalDownloadedSize", "CTFontDescriptorMatchingTotalDownloadedSize"},
        {"kCTTypesetterOptionAllowUnboundedLayout", "CTTypesetterOptionAllowUnboundedLayout"},
    };
    void *coreText = dlopen("/System/Library/Frameworks/CoreText.framework/Versions/A/CoreText", RTLD_NOW);
    if (coreText == NULL) {
        printf("FAIL: coretext-matching-typesetter-constants: CoreText did not load: %s\n", dlerror());
        return 1;
    }
    int failures = 0;
    for (unsigned i = 0; i < sizeof expected / sizeof expected[0]; i++) {
        const char *name = expected[i].name;
        CFStringRef *symbol = (CFStringRef *) dlsym(coreText, name);
        char buffer[64];
        if (symbol == NULL) {
            printf("FAIL: coretext-matching-typesetter-constants: %s is not exported\n", name);
            failures++;
        } else if (*symbol == NULL || CFGetTypeID(*symbol) != CFStringGetTypeID() ||
                   !CFStringGetCString(*symbol, buffer, sizeof buffer, kCFStringEncodingUTF8) ||
                   strcmp(buffer, expected[i].value) != 0) {
            printf("FAIL: coretext-matching-typesetter-constants: %s is not \"%s\"\n", name, expected[i].value);
            failures++;
        }
    }
    if (failures == 0)
        printf("PASS: coretext-matching-typesetter-constants\n");
    return failures != 0;
}
