// SPDX-License-Identifier: GPL-3.0-only
// Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
// The span functions of Onyx2D/O2argb32f.m against W3C Compositing and Blending Level 1, written here in the
// specification's own unpremultiplied terms. Run it with onyx2d-blend-mode-formulas-host.sh.
#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/param.h>

typedef O2FLOAT O2Float;
#define RI_ASSERT(x) assert(x) // used by RI_CLAMP
#include "minmax.inc"
#include "argb.inc"
#include "spans.inc"

typedef void (*span_function)(O2argb32f *, O2argb32f *, int);
typedef void (*blend_function)(const double *cb, const double *cs, double *b);

// Sections 10.1.7, 10.1.8 and 10.1.4.
static double dodge(double cb, double cs) { return cb == 0 ? 0 : cs == 1 ? 1 : fmin(1, cb / (1 - cs)); }
static double burn(double cb, double cs) { return cb == 1 ? 1 : cs == 0 ? 0 : 1 - fmin(1, (1 - cb) / cs); }
static double overlay(double cb, double cs) { return cb <= 0.5 ? cs * 2 * cb : cs + (2 * cb - 1) - cs * (2 * cb - 1); }

#define SEPARABLE(name, f) \
    static void name(const double *cb, const double *cs, double *b) { \
        for (int c = 0; c < 3; c++) b[c] = f(cb[c], cs[c]); \
    }
SEPARABLE(refOverlay, overlay)
SEPARABLE(refColorDodge, dodge)
SEPARABLE(refColorBurn, burn)

// Section 10.2, as the specification words it.
static double lumOf(const double *c) { return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]; }

static void setLumOf(const double *color, double l, double *out) {
    double d = l - lumOf(color);
    for (int c = 0; c < 3; c++) out[c] = color[c] + d;
    // ClipColor
    double L = lumOf(out), n = fmin(out[0], fmin(out[1], out[2])), x = fmax(out[0], fmax(out[1], out[2]));
    if (n < 0)
        for (int c = 0; c < 3; c++) out[c] = L + (out[c] - L) * L / (L - n);
    if (x > 1)
        for (int c = 0; c < 3; c++) out[c] = L + (out[c] - L) * (1 - L) / (x - L);
}

static double satOf(const double *c) { return fmax(c[0], fmax(c[1], c[2])) - fmin(c[0], fmin(c[1], c[2])); }

static void setSatOf(const double *color, double s, double *out) {
    int max = 0, min = 0;
    for (int c = 1; c < 3; c++) {
        if (color[c] > color[max]) max = c;
        if (color[c] < color[min]) min = c;
    }
    out[0] = out[1] = out[2] = 0;
    if (color[max] > color[min]) {
        int mid = 3 - max - min;
        out[mid] = (color[mid] - color[min]) * s / (color[max] - color[min]);
        out[max] = s;
    }
}

static void refHue(const double *cb, const double *cs, double *b) {
    double t[3];
    setSatOf(cs, satOf(cb), t);
    setLumOf(t, lumOf(cb), b);
}
static void refSaturation(const double *cb, const double *cs, double *b) {
    double t[3];
    setSatOf(cb, satOf(cs), t);
    setLumOf(t, lumOf(cb), b);
}
static void refColor(const double *cb, const double *cs, double *b) { setLumOf(cs, lumOf(cb), b); }
static void refLuminosity(const double *cb, const double *cs, double *b) { setLumOf(cb, lumOf(cs), b); }

static const struct mode { const char *name; span_function span; blend_function blend; } modes[] = {
    {"Overlay", O2BlendSpanOverlay_ffff, refOverlay},
    {"ColorDodge", O2BlendSpanColorDodge_ffff, refColorDodge},
    {"ColorBurn", O2BlendSpanColorBurn_ffff, refColorBurn},
    {"Hue", O2BlendSpanHue_ffff, refHue},
    {"Saturation", O2BlendSpanSaturation_ffff, refSaturation},
    {"Color", O2BlendSpanColor_ffff, refColor},
    {"Luminosity", O2BlendSpanLuminosity_ffff, refLuminosity},
};

#define TOLERANCE 3e-6 // the span stores single precision, and ColorDodge and ColorBurn divide

static const double colors[][3] = {
    {0, 0, 0}, {1, 1, 1}, {0.5, 0.5, 0.5}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}, {1, 1, 0},
    {0.25, 0.5, 0.75}, {0.75, 0.25, 0.5}, {0.9, 0.1, 0.4}, {0.1, 0.9, 1}, {0.7, 0.7, 0.2}, {0, 0.3, 1},
};
static const double alphas[] = {0, 0.25, 0.5, 1};
#define COUNT(a) ((int) (sizeof(a) / sizeof((a)[0])))

// Every pair of the colours above at every pair of alphas, as one span.
static int checkGrid(const struct mode *mode) {
    int failures = 0;

    for (int si = 0; si < COUNT(colors); si++)
    for (int di = 0; di < COUNT(colors); di++)
    for (int sai = 0; sai < COUNT(alphas); sai++)
    for (int dai = 0; dai < COUNT(alphas); dai++) {
        const double *cs = colors[si], *cb = colors[di];
        double sa = alphas[sai], da = alphas[dai], b[3];
        O2argb32f s = {sa, cs[0] * sa, cs[1] * sa, cs[2] * sa};
        O2argb32f d = {da, cb[0] * da, cb[1] * da, cb[2] * da};
        mode->span(&s, &d, 1);
        double got[4] = {s.r, s.g, s.b, s.a};
        mode->blend(cb, cs, b);
        for (int c = 0; c < 4; c++) {
            // Section 6 with source-over, premultiplied.
            double want = c < 3 ? sa * ((1 - da) * cs[c] + da * b[c]) + da * cb[c] * (1 - sa) : sa + da * (1 - sa);
            if (!(fabs(got[c] - want) <= TOLERANCE) && failures++ == 0)
                fprintf(stderr, "FAIL %s channel %d: Cs %g %g %g as %g, Cb %g %g %g ab %g: got %f, want %f\n",
                        mode->name, c, cs[0], cs[1], cs[2], sa, cb[0], cb[1], cb[2], da, got[c], want);
        }
    }
    if (failures != 0)
        fprintf(stderr, "FAIL %s: %d components differ\n", mode->name, failures);
    return failures != 0;
}

static uint32_t state = 1;
static int random255(int limit) {
    state = state * 1103515245u + 12345u;
    int pick = (state >> 8) % 8;
    // many ends of the range
    return pick == 0 ? 0 : pick == 1 ? limit : (int) ((state >> 16) % (limit + 1));
}

// Random premultiplied bytes, as an 8 bit context feeds the span: the bytes it writes back stay within one of
// the reference and no colour byte exceeds the alpha byte.
static int checkBytes(const struct mode *mode) {
    for (int n = 0; n < 200000; n++) {
        int sa = random255(255), da = random255(255);
        int sp[3] = {random255(sa), random255(sa), random255(sa)};
        int dp[3] = {random255(da), random255(da), random255(da)};
        O2argb32f s = {sa / 255.0f, sp[0] / 255.0f, sp[1] / 255.0f, sp[2] / 255.0f};
        O2argb32f d = {da / 255.0f, dp[0] / 255.0f, dp[1] / 255.0f, dp[2] / 255.0f};
        mode->span(&s, &d, 1);
        double got[3] = {s.r, s.g, s.b}, cs[3], cb[3], b[3];
        for (int c = 0; c < 3; c++) {
            cs[c] = sa ? (double) sp[c] / sa : 0;
            cb[c] = da ? (double) dp[c] / da : 0;
        }
        mode->blend(cb, cs, b);
        for (int c = 0; c < 3; c++) {
            double want = (sp[c] * (1 - da / 255.0) + dp[c] * (1 - sa / 255.0)) + sa * (da / 255.0) * b[c];
            double byte = floor(got[c] * 255 + 0.5);
            if (!(fabs(byte - want) <= 1) || byte > floor(s.a * 255 + 0.5)) {
                fprintf(stderr, "FAIL %s bytes: sa %d da %d channel %d sp %d dp %d: got %f, want %f\n",
                        mode->name, sa, da, c, sp[c], dp[c], got[c] * 255, want);
                return 1;
            }
        }
    }
    return 0;
}

// A colour above its alpha or below 0 is not a premultiplied pixel. It must still give numbers.
static int checkFinite(const struct mode *mode) {
    static const float colorValues[] = {-0.5f, 0, 1e-40f, 0.25f, 0.5f, 1, 1.5f};
    static const float alphaValues[] = {0, 1e-40f, 0.25f, 0.5f, 1};
    for (int n = 0; n < 7 * 7 * 5 * 5; n++) {
        float sp = colorValues[n % 7], dp = colorValues[n / 7 % 7];
        float sa = alphaValues[n / 49 % 5], da = alphaValues[n / 245];
        O2argb32f s = {sa, sp, dp, sa}, d = {da, dp, sp, 0};
        mode->span(&s, &d, 1);
        if (!isfinite(s.r) || !isfinite(s.g) || !isfinite(s.b)) {
            fprintf(stderr, "FAIL %s: sp %g sa %g dp %g da %g gave %g %g %g\n",
                    mode->name, sp, sa, dp, da, s.r, s.g, s.b);
            return 1;
        }
    }
    return 0;
}

// Opaque values worked by hand, so that a mistake shared by the reference and the code shows.
static int checkAnchor(const char *name, span_function span, const double *cs, const double *cb, double r,
                       double g, double b) {
    O2argb32f s = {1, cs[0], cs[1], cs[2]}, d = {1, cb[0], cb[1], cb[2]};
    span(&s, &d, 1);
    if (fabs(s.r - r) <= TOLERANCE && fabs(s.g - g) <= TOLERANCE && fabs(s.b - b) <= TOLERANCE)
        return 0;
    fprintf(stderr, "FAIL anchor %s: got %f %f %f, want %f %f %f\n", name, s.r, s.g, s.b, r, g, b);
    return 1;
}

int main(void) {
    int failures = 0;

    for (int m = 0; m < COUNT(modes); m++)
        failures += checkGrid(&modes[m]) + checkBytes(&modes[m]) + checkFinite(&modes[m]);

    static const double grey[] = {0.25, 0.25, 0.25}, light[] = {0.75, 0.75, 0.75};
    static const double black[] = {0, 0, 0}, white[] = {1, 1, 1};
    failures += checkAnchor("Overlay dark backdrop", O2BlendSpanOverlay_ffff, light, grey, 0.375, 0.375, 0.375);
    failures += checkAnchor("Overlay light backdrop", O2BlendSpanOverlay_ffff, grey, light, 0.625, 0.625, 0.625);
    failures += checkAnchor("ColorDodge", O2BlendSpanColorDodge_ffff, light, grey, 1, 1, 1);
    failures += checkAnchor("ColorDodge black backdrop", O2BlendSpanColorDodge_ffff, white, black, 0, 0, 0);
    failures += checkAnchor("ColorBurn", O2BlendSpanColorBurn_ffff, light, light, 2.0 / 3, 2.0 / 3, 2.0 / 3);
    failures += checkAnchor("ColorBurn white backdrop", O2BlendSpanColorBurn_ffff, black, white, 1, 1, 1);

    // Lum(red) is 0.3. Green with that luminosity is 0.3 / 0.59 of full green.
    static const double red[] = {1, 0, 0}, green[] = {0, 1, 0};
    failures += checkAnchor("Color", O2BlendSpanColor_ffff, green, red, 0, 0.3 / 0.59, 0);
    failures += checkAnchor("Hue", O2BlendSpanHue_ffff, green, red, 0, 0.3 / 0.59, 0);
    // A grey has no saturation, so the result is the backdrop's grey.
    failures += checkAnchor("Saturation", O2BlendSpanSaturation_ffff, grey, red, 0.3, 0.3, 0.3);
    // Red with the luminosity of green is clipped towards that luminosity, 0.59.
    failures += checkAnchor("Luminosity", O2BlendSpanLuminosity_ffff, green, red, 1, 0.29 / 0.7, 0.29 / 0.7);

    // A component above its alpha is taken as the alpha: Color of (1.5, 0.5, 0) is Color of (1, 0.5, 0).
    static const double over[] = {1.5, 0.5, 0}, mid[] = {0.5, 0.5, 0.5};
    failures += checkAnchor("Color above alpha", O2BlendSpanColor_ffff, over, mid, 0.5 + 0.405 * 0.5 / 0.595,
                            0.5 - 0.095 * 0.5 / 0.595, 0);

    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
