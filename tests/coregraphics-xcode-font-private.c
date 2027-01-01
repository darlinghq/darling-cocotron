/* Copyright (C) 2026 Lubos Dolezel */
/* CGFontGetQuantizationLevelWithStyle returns 0x100000001 for the styles 0 to 4 (probe X80), and the private font
 * functions Xcode imports (CGFontGetGlyphIdentifiers, CGGlyphBuilder*) are exported. */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>

int main(void) {
    int failures = 0;
    const char *names[] = { "CGFontGetGlyphIdentifiers", "CGGlyphBuilderCreate", "CGGlyphBuilderLockBitmaps",
                            "CGGlyphBuilderUnlockBitmaps", "CGGlyphBuilderRelease",
                            "CGFontRenderingGetCustomAntialiasingStyle" };
    for (int i = 0; i < 6; i++)
        if (dlsym(RTLD_DEFAULT, names[i]) == NULL) {
            printf("missing %s\n", names[i]);
            failures++;
        }
    uint64_t (*level)(void *, uint32_t) = dlsym(RTLD_DEFAULT, "CGFontGetQuantizationLevelWithStyle");
    if (level == NULL) {
        printf("missing CGFontGetQuantizationLevelWithStyle\n");
        failures++;
    } else {
        CGFontRef font = CGFontCreateWithFontName(CFSTR("DejaVu Sans"));
        for (uint32_t style = 0; style < 5; style++)
            if (level(font, style) != 0x100000001ULL)
                failures++;
        if (font != NULL)
            CGFontRelease(font);
    }
    printf(failures ? "FAILED cgak-cg-font-private\n" : "PASS cgak-cg-font-private\n");
    return failures != 0;
}
