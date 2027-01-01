#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

// CoreGraphics constants against the strings Apple's library has, as printed by a guest probe (a program run in a
// Darling guest that loads Apple's library and prints the exported constant): macOS 26.6.2 (25G83), probe G-10.
// Build: clang -framework CoreFoundation -framework CoreGraphics coregraphics-pdf-color-constants.c
int main(void) {
    static const struct { const char *name; const char *value; } expected[] = {
        {"kCGPDFContextOutputIntents", "kCGPDFContextOutputIntents"},
        {"kCGPDFXTrapped", "Trapped"},
        {"kCGPDFXVersion", "GTS_PDFXVersion"},
        {"kCGColorTransformBlackPointCompensation", "kCGColorTransformBlackPointCompensation"},
    };
    int failures = 0;
    for (unsigned i = 0; i < sizeof expected / sizeof expected[0]; i++) {
        const char *name = expected[i].name;
        CFStringRef *symbol = (CFStringRef *) dlsym(RTLD_DEFAULT, name);
        char buffer[64];
        if (symbol == NULL) {
            printf("FAIL: coregraphics-pdf-color-constants: %s is not exported\n", name);
            failures++;
        } else if (*symbol == NULL || CFGetTypeID(*symbol) != CFStringGetTypeID() ||
                   !CFStringGetCString(*symbol, buffer, sizeof buffer, kCFStringEncodingUTF8) ||
                   strcmp(buffer, expected[i].value) != 0) {
            printf("FAIL: coregraphics-pdf-color-constants: %s is not \"%s\"\n", name, expected[i].value);
            failures++;
        }
    }
    if (failures == 0)
        printf("PASS: coregraphics-pdf-color-constants\n");
    return failures != 0;
}
