/* Copyright (C) 2026 Lubos Dolezel */
/* kCTFontDefaultWeights is a table of doubles that macOS exports and the SDK does not declare; Xcode imports it. On
 * macOS 26.1 it starts with the nine weights from UltraLight to Black (probe X82). */
#include <CoreText/CoreText.h>
#include <dlfcn.h>
#include <math.h>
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
    /* indices 10 to 20; the two entries after them differ between macOS releases and are not pinned (26.7.3 holds 14 and 21
     * there, where 26.1 printed zeros) */
    static const double observed[] = { -0.8, -0.6, -0.4, 0.23, 0.3, 0.56, 0.62, 0.4, 0, 0.707107 };
    if (fabs(table[10] + 0.2) > 1e-6) failures++;
    for (int i = 0; i < 10; i++)
        if (fabs(table[11 + i] - observed[i]) > 1e-6) failures++;
    printf(failures ? "FAILED cgak-ct-default-weights\n" : "PASS cgak-ct-default-weights\n");
    return failures != 0;
}
