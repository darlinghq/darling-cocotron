/* Copyright (C) 2026 Lubos Dolezel */
/* CGFontQuantumZero is a CoreGraphics data symbol that macOS exports and the SDK does not declare. Xcode imports it.
 * All 8 bytes of it are zero on macOS (probe X54). */
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <stdio.h>

int main(void) {
    const unsigned char *quantumZero = dlsym(RTLD_DEFAULT, "CGFontQuantumZero");
    if (quantumZero == NULL) {
        printf("FAILED cgak-cg-quantum-zero: CGFontQuantumZero is not exported\n");
        return 1;
    }
    int failures = 0;
    for (int i = 0; i < 8; i++)
        if (quantumZero[i] != 0) failures++;
    printf(failures ? "FAILED cgak-cg-quantum-zero\n" : "PASS cgak-cg-quantum-zero\n");
    return failures != 0;
}
