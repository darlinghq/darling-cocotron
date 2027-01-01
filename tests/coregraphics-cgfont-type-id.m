#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

// CFGetTypeID(CGFontRef) must equal CGFontGetTypeID(), served by Darling's CoreGraphics.
int main(void) {
    CFTypeID (*fn)(void) = (CFTypeID (*)(void))dlsym(RTLD_DEFAULT, "CGFontGetTypeID");
    if (fn == NULL) {
        printf("FAIL: CGFontGetTypeID symbol missing\n");
        return 1;
    }
    Dl_info info;
    if (!dladdr((void *)fn, &info) || info.dli_fname == NULL || strstr(info.dli_fname, "CoreGraphics") == NULL) {
        printf("FAIL: CGFontGetTypeID not in CoreGraphics (%s)\n", info.dli_fname ? info.dli_fname : "?");
        return 2;
    }
    CGFontRef font = CGFontCreateWithFontName(CFSTR("Helvetica"));
    if (font == NULL) {
        printf("FAIL: could not create font\n");
        return 3;
    }
    CFTypeID id = fn();
    if (CFGetTypeID(font) != id) {
        printf("FAIL: CFGetTypeID(font)=%lu != CGFontGetTypeID()=%lu\n", (unsigned long)CFGetTypeID(font), (unsigned long)id);
        return 4;
    }
    if (id == CGColorGetTypeID() || id == CGImageGetTypeID()) {
        printf("FAIL: font type id collides with colour/image\n");
        return 5;
    }
    CGFontRelease(font);
    printf("PASS\n");
    return 0;
}
