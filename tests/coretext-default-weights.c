/* Copyright (C) 2026 Lubos Dolezel */
/* kCTFontDefaultWeights is a table of doubles that macOS exports and the SDK does not declare; Xcode imports it. On
 * macOS 26.1 it starts with the nine weights from UltraLight to Black (probe X82). */
#include <CoreText/CoreText.h>
#include <dlfcn.h>
#include <stdio.h>

extern const CGFloat kCTFontWeightUltraLight, kCTFontWeightThin, kCTFontWeightLight, kCTFontWeightRegular,
    kCTFontWeightMedium, kCTFontWeightSemibold, kCTFontWeightBold, kCTFontWeightHeavy, kCTFontWeightBlack;

int main(void) {
    const double *table = dlsym(RTLD_DEFAULT, "kCTFontDefaultWeights");
    if (table == NULL) {
        printf("FAILED cgak-ct-default-weights: kCTFontDefaultWeights is not exported\n");
        return 1;
    }
    const double named[] = { kCTFontWeightUltraLight, kCTFontWeightThin, kCTFontWeightLight, kCTFontWeightRegular,
                             kCTFontWeightMedium, kCTFontWeightSemibold, kCTFontWeightBold, kCTFontWeightHeavy,
                             kCTFontWeightBlack };
    int failures = 0;
    for (int i = 0; i < 9; i++)
        if (table[i] != named[i]) failures++;
    if (table[10] != -0.2) failures++;
    printf(failures ? "FAILED cgak-ct-default-weights\n" : "PASS cgak-ct-default-weights\n");
    return failures != 0;
}
