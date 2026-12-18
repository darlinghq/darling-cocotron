// Copyright (C) 2026 Lubos Dolezel
//
// CoreGraphics exports CGFontGetGlyphIdentifiers (undeclared in the public headers); programs that
// import it must be able to load. See the QUIRK note at its definition in CoreGraphics/CGFont.m.
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
    (void)CTFontGetTypeID(); // keeps CoreText loaded for the lookup below
    static const char *const names[] = {
        "CGFontGetQuantizationLevelWithStyle", "CGFontRenderingGetCustomAntialiasingStyle", "CGFontQuantumZero",
        "CGGlyphBuilderCreate", "CGGlyphBuilderLockBitmaps", "CGGlyphBuilderUnlockBitmaps", "CGGlyphBuilderRelease",
        "CGSGetCurrentCursorLocation", "CGSGetCurrentDisplayMode", "CGSGetDisplayBounds",
        "CGSGetDisplayModeDescriptionOfLength", "CGSInputButtonState", "CTFontCopyImageForGlyph",
    };
    for (unsigned i = 0; i < sizeof names / sizeof *names; i++) {
        if (!dlsym(RTLD_DEFAULT, names[i])) {
            fprintf(stderr, "FAIL: %s is not exported\n", names[i]);
            return 3;
        }
    }
    typedef const void *(*Fn)(CGFontRef);
    Fn fn = (Fn)dlsym(RTLD_DEFAULT, "CGFontGetGlyphIdentifiers");
    if (!fn) {
        fputs("FAIL: CGFontGetGlyphIdentifiers is not exported\n", stderr);
        return 1;
    }
    CGFontRef font = CGFontCreateWithFontName(CFSTR("Helvetica"));
    const void *result = fn(font);
    if (font) CFRelease(font);
    if (result != NULL) {
        fputs("FAIL: expected no identifiers\n", stderr);
        return 2;
    }
    puts("PASS");
    return 0;
}
