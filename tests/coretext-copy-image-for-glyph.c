/* Copyright (C) 2026 Lubos Dolezel */
/* CTFontCopyImageForGlyph is a CoreText function that macOS exports and the SDK does not declare. Xcode imports it.
 * Darling draws no bitmap glyphs, so it returns no image, which is what macOS returned for an outline glyph, for an
 * invalid glyph and for a NULL font (probe X58). */
#include <CoreText/CoreText.h>
#include <dlfcn.h>
#include <stdio.h>

typedef CGImageRef (*CopyImageFn)(CTFontRef, CGGlyph, CFDictionaryRef);

int main(void) {
    CopyImageFn copyImage = (CopyImageFn)dlsym(RTLD_DEFAULT, "CTFontCopyImageForGlyph");
    if (copyImage == NULL) {
        printf("FAILED cgak-ct-copy-image: CTFontCopyImageForGlyph is not exported\n");
        return 1;
    }
    CTFontRef font = CTFontCreateWithName(CFSTR("DejaVu Sans"), 16, NULL);
    UniChar letter = 'A';
    CGGlyph glyph = 0;
    if (font == NULL || !CTFontGetGlyphsForCharacters(font, &letter, &glyph, 1)) {
        printf("FAILED cgak-ct-copy-image: no font\n");
        return 1;
    }
    int failures = 0;
    if (copyImage(font, glyph, NULL) != NULL) failures++;
    if (copyImage(font, 0xffff, NULL) != NULL) failures++;
    if (copyImage(NULL, glyph, NULL) != NULL) failures++;
    CFRelease(font);
    printf(failures ? "FAILED cgak-ct-copy-image\n" : "PASS cgak-ct-copy-image\n");
    return failures != 0;
}
