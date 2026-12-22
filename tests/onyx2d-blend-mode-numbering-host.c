// Copyright (C) 2026 Lubos Dolezel
//
// Host-side test of the CGBlendMode numbering. Run it with onyx2d-blend-mode-numbering-host.sh,
// which extracts the enums and the dispatch switch from the sources.
// The numbers are the declaration order of CGBlendMode in the CGContext.h of Apple's macOS SDK,
// also listed in that order in https://developer.apple.com/documentation/coregraphics/cgblendmode
#include <stdio.h>

#include "cg-enum.inc"
#include "o2-enum.inc"

#define MODES(X) \
    X(0, Normal) X(1, Multiply) X(2, Screen) X(3, Overlay) X(4, Darken) X(5, Lighten) \
    X(6, ColorDodge) X(7, ColorBurn) X(8, SoftLight) X(9, HardLight) X(10, Difference) \
    X(11, Exclusion) X(12, Hue) X(13, Saturation) X(14, Color) X(15, Luminosity) \
    X(16, Clear) X(17, Copy) X(18, SourceIn) X(19, SourceOut) X(20, SourceAtop) \
    X(21, DestinationOver) X(22, DestinationIn) X(23, DestinationOut) X(24, DestinationAtop) \
    X(25, XOR) X(26, PlusDarker) X(27, PlusLighter)

#define SPAN(n, name) static void O2BlendSpan##name##_ffff(void) {}
MODES(SPAN)
#include "stubs.inc"

struct dispatch {
    void (*_blend_argb8u_PRE)(void);
    void (*_blend_argb32f_PRE)(void);
    void (*_writeCoverage_argb8u_PRE)(void);
};

static void select_span(struct dispatch *self, O2BlendMode blendMode) {
#include "switch.inc"
}

int main(void) {
    int failures = 0;

#define CHECK(n, name) do { \
        struct dispatch d = {0}; \
        /* CGContextSetBlendMode casts the CG number to O2BlendMode. */ \
        select_span(&d, (O2BlendMode) n); \
        if (kCGBlendMode##name != n || kO2BlendMode##name != n || \
            d._blend_argb32f_PRE != O2BlendSpan##name##_ffff) { \
            fprintf(stderr, "FAIL %d " #name ": CG %d, O2 %d, %s span function\n", n, \
                    (int) kCGBlendMode##name, (int) kO2BlendMode##name, \
                    d._blend_argb32f_PRE == O2BlendSpan##name##_ffff ? "right" : "wrong"); \
            failures++; \
        } \
    } while (0);
    MODES(CHECK)

    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
