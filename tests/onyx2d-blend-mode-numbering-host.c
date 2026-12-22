// Copyright (C) 2026 Lubos Dolezel
//
// Host-side test of the CGBlendMode numbering and of the HardLight and SoftLight span functions. Run it with onyx2d-blend-mode-numbering-host.sh,
// which extracts the enums, the dispatch switch and the two span functions from the sources.
// The numbers are the declaration order of CGBlendMode in the CGContext.h of Apple's macOS SDK,
// also listed in that order in https://developer.apple.com/documentation/coregraphics/cgblendmode
#include <math.h>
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

// The real span functions, renamed so they do not collide with the markers above.
typedef double O2Float; // O2Geometry.h on 64-bit targets
#include "argb.inc"
#define O2BlendSpanHardLight_ffff realHardLight
#define O2BlendSpanSoftLight_ffff realSoftLight
#include "light.inc"
#undef O2BlendSpanHardLight_ffff
#undef O2BlendSpanSoftLight_ffff

// Reference, written from W3C Compositing and Blending Level 1 in its own
// unpremultiplied terms (sections 10.1.1 to 10.1.3, 10.1.9 and 10.1.10).
static double multiply(double cb, double cs) { return cb * cs; }
static double screen(double cb, double cs) { return cb + cs - cb * cs; }

static double refHardLight(double cb, double cs) {
    return cs <= 0.5 ? multiply(cb, 2 * cs) : screen(cb, 2 * cs - 1);
}

static double refSoftLight(double cb, double cs) {
    if (cs <= 0.5)
        return cb - (1 - 2 * cs) * cb * (1 - cb);
    double d = cb <= 0.25 ? ((16 * cb - 12) * cb + 4) * cb : sqrt(cb);
    return cb + (2 * cs - 1) * (d - cb);
}

// Section 6 with source-over, giving the premultiplied component.
static double composite(double (*b)(double, double), double cb, double ab, double cs, double as) {
    double mixed = (1 - ab) * cs + ab * b(cb, cs);
    return as * mixed + ab * cb * (1 - as);
}

#define TOLERANCE 1e-6 // the span stores single precision

typedef void (*span_function)(O2argb32f *, O2argb32f *, int);

static int checkSpan(const char *name, span_function span, double (*b)(double, double)) {
    // 0.245 and 0.26 sit on both sides of the D(Cb) breakpoint of SoftLight.
    static const double colors[] = {0, 0.1, 0.245, 0.25, 0.26, 0.3, 0.5, 0.7, 0.75, 1};
    const int count = sizeof colors / sizeof colors[0];
    static const double alphas[] = {0, 0.25, 0.5, 1};
    int failures = 0;

    for (int si = 0; si < count; si++)
    for (int di = 0; di < count; di++)
    for (int sai = 0; sai < 4; sai++)
    for (int dai = 0; dai < 4; dai++) {
        double sa = alphas[sai], da = alphas[dai];
        // a different colour in each channel, to catch mixed-up components
        double cs[3] = {colors[si], colors[(si + 3) % count], colors[(si + 5) % count]};
        double cb[3] = {colors[di], colors[(di + 1) % count], colors[(di + 6) % count]};
        O2argb32f s = {sa, cs[0] * sa, cs[1] * sa, cs[2] * sa};
        O2argb32f d = {da, cb[0] * da, cb[1] * da, cb[2] * da};
        span(&s, &d, 1);
        double got[4] = {s.r, s.g, s.b, s.a};
        for (int c = 0; c < 4; c++) {
            double want = c < 3 ? composite(b, cb[c], da, cs[c], sa) : sa + da * (1 - sa);
            if (!(fabs(got[c] - want) <= TOLERANCE)) {
                if (failures++ == 0)
                    fprintf(stderr, "FAIL %s channel %d: Cs %g as %g Cb %g ab %g: got %f, want %f\n",
                            name, c, c < 3 ? cs[c] : 0, sa, c < 3 ? cb[c] : 0, da, got[c], want);
            }
        }
    }
    if (failures != 0)
        fprintf(stderr, "FAIL %s: %d components differ\n", name, failures);
    return failures != 0;
}

// Hand-computed opaque values, so a shared mistake in reference and code shows.
static int checkAnchor(span_function span, double cs, double cb, double want) {
    O2argb32f s = {1, cs, cs, cs}, d = {1, cb, cb, cb};
    span(&s, &d, 1);
    if (fabs(s.r - want) <= TOLERANCE)
        return 0;
    fprintf(stderr, "FAIL anchor Cs %g Cb %g: got %f, want %f\n", cs, cb, s.r, want);
    return 1;
}

int main(void) {
    int failures = 0;

    failures += checkSpan("HardLight", realHardLight, refHardLight);
    failures += checkSpan("SoftLight", realSoftLight, refSoftLight);
    failures += checkAnchor(realHardLight, 0.25, 0.5, 0.25);
    failures += checkAnchor(realHardLight, 0.75, 0.5, 0.75);
    failures += checkAnchor(realSoftLight, 0.25, 0.5, 0.375);
    failures += checkAnchor(realSoftLight, 0.75, 0.5, 0.60355339);
    failures += checkAnchor(realSoftLight, 0.75, 0.25, 0.375);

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
