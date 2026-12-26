/* CGFontGetParserFont gives the object that libFontParser's functions take for a font: the same pointer on every call,
 * not owned by the caller, and NULL for a NULL font. Also passes on macOS 26.7.3. */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void) {
    void *(*parserFont)(CGFontRef) = (void *(*)(CGFontRef)) dlsym(RTLD_DEFAULT, "CGFontGetParserFont");
    CGFontRef font = CGFontCreateWithFontName(CFSTR("Helvetica"));
    if (parserFont == NULL || font == NULL) {
        printf("FAIL: %s\n", font == NULL ? "no font" : "CGFontGetParserFont is not exported");
        return 1;
    }
    int failures = 0;
    CFIndex before = CFGetRetainCount(font);
    void *parser = parserFont(font);
    if (parser == NULL) { printf("FAIL: no parser font\n"); failures++; }
    if (parserFont(font) != parser) { printf("FAIL: the second call gives another parser font\n"); failures++; }
    if (CFGetRetainCount(font) != before) { printf("FAIL: the call retains the font\n"); failures++; }
    if (parserFont(NULL) != NULL) { printf("FAIL: a NULL font has a parser font\n"); failures++; }
    CGFontRelease(font);
    if (failures == 0) printf("PASS: CGFontGetParserFont\n");
    return failures != 0;
}
