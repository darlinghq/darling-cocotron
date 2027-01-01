/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

// Definitions used:
//  - sRGB: IEC 61966-2-1 (Rec. 709 primaries, D65, the piecewise transfer
//    function with the linear segment below 0.04045).
//  - Display P3: the DCI-P3 primaries with the D65 white point and the sRGB
//    transfer function (as published for Display P3).
//  - Rec. ITU-R BT.2020 primaries (D65) and Adobe RGB (1998) primaries with
//    gamma 563/256.
// QUIRK: the following follow what macOS does, not the names or the standards.
// Not documented. Evidence: black-box observation of
// CGColorCreateCopyByMatchingToColorSpace on macOS 26.7.3 (tier 2, probe
// mac-probes/v415-colorspace-matching.c, test impl/V415-tests/
// coregraphics-colorspace-conversion.c): (1) the generic RGB space has gamma 1.8
// and primaries (0.630,0.340), (0.295,0.605), (0.155,0.077) with D65, fitted from
// its conversion to extended linear sRGB; generic RGB linear has the same primaries
// within 1e-3 (fitted separately); (2) ITUR_709 and ITUR_2020 use a pure power
// 2.4 transfer, not the piecewise BT.709 curve; (3) the "gamma 2.2" generic gray
// and extended gray spaces use the sRGB transfer function (generic gray is a
// gamma 1.8 power function, the linear gray spaces are linear); (4) gray conversions take the
// luminance in the D50 profile connection space, after a Bradford adaptation from
// D65 (the Y of the sRGB red primary is 0.2225). Deviations from the observed
// values stay below 0.015 (ICC profile quantisation). Spaces not listed in
// O2ColorProfileForName (DCI-P3, ROMM, ITU-R 2100) have no profile.
// All primaries are given as chromaticities with the D65 white point; between two
// of these spaces the adaptation to D50 cancels.

#include <Onyx2D/O2ColorConversion.h>
#include <math.h>
#include <string.h>

typedef struct {
    double x, y;
} Chromaticity;

static const Chromaticity kD65 = {0.3127, 0.3290};

static void invert3(const double *m, double *r) {
    double a = m[0], b = m[1], c = m[2];
    double d = m[3], e = m[4], f = m[5];
    double g = m[6], h = m[7], i = m[8];
    double det = a * (e * i - f * h) - b * (d * i - f * g) +
                 c * (d * h - e * g);
    r[0] = (e * i - f * h) / det;
    r[1] = (c * h - b * i) / det;
    r[2] = (b * f - c * e) / det;
    r[3] = (f * g - d * i) / det;
    r[4] = (a * i - c * g) / det;
    r[5] = (c * d - a * f) / det;
    r[6] = (d * h - e * g) / det;
    r[7] = (b * g - a * h) / det;
    r[8] = (a * e - b * d) / det;
}

static void setPrimaries(O2ColorProfile *p, Chromaticity r, Chromaticity g,
                         Chromaticity b, Chromaticity white) {
    // Columns: XYZ of each primary at unit luminance, then scaled so that
    // the three sum to the white point.
    double prim[9] = {r.x / r.y, g.x / g.y, b.x / b.y,
                      1,         1,         1,
                      (1 - r.x - r.y) / r.y, (1 - g.x - g.y) / g.y,
                      (1 - b.x - b.y) / b.y};
    double w[3] = {white.x / white.y, 1, (1 - white.x - white.y) / white.y};
    double inv[9];
    invert3(prim, inv);
    double s[3];
    for (int i = 0; i < 3; i++)
        s[i] = inv[i * 3] * w[0] + inv[i * 3 + 1] * w[1] + inv[i * 3 + 2] * w[2];
    double d65[9];
    for (int row = 0; row < 3; row++)
        for (int col = 0; col < 3; col++)
            d65[row * 3 + col] = prim[row * 3 + col] * s[col];
    // Convert to the D50 profile connection space (Bradford adaptation, with
    // the D65 and D50 white points), where the luminance of a gray conversion is
    // taken: this is why the Y of the red primary of sRGB is 0.2225 here and
    // not the 0.2126 of Rec. 709.
    static const double bradford[9] = {1.0478112,  0.0228866, -0.0501270,
                                       0.0295424,  0.9904844, -0.0170491,
                                       -0.0092345, 0.0150436, 0.7521316};
    for (int row = 0; row < 3; row++)
        for (int col = 0; col < 3; col++)
            p->toXYZ[row * 3 + col] = bradford[row * 3] * d65[col] +
                                      bradford[row * 3 + 1] * d65[3 + col] +
                                      bradford[row * 3 + 2] * d65[6 + col];
    invert3(p->toXYZ, p->fromXYZ);
}

static void initProfile(O2ColorProfile *p, bool gray, bool extended,
                        O2ColorTransfer transfer, double gamma) {
    memset(p, 0, sizeof(*p));
    p->isGray = gray;
    p->isExtended = extended;
    p->transfer = transfer;
    p->gamma = gamma;
}

static void setSRGBPrimaries(O2ColorProfile *p) {
    setPrimaries(p, (Chromaticity){0.640, 0.330}, (Chromaticity){0.300, 0.600},
                 (Chromaticity){0.150, 0.060}, kD65);
}

static void setP3Primaries(O2ColorProfile *p) {
    setPrimaries(p, (Chromaticity){0.680, 0.320}, (Chromaticity){0.265, 0.690},
                 (Chromaticity){0.150, 0.060}, kD65);
}

static void setBT2020Primaries(O2ColorProfile *p) {
    setPrimaries(p, (Chromaticity){0.708, 0.292}, (Chromaticity){0.170, 0.797},
                 (Chromaticity){0.131, 0.046}, kD65);
}

static void setAdobePrimaries(O2ColorProfile *p) {
    setPrimaries(p, (Chromaticity){0.640, 0.330}, (Chromaticity){0.210, 0.710},
                 (Chromaticity){0.150, 0.060}, kD65);
}

static void setGenericRGBLinearPrimaries(O2ColorProfile *p) {
    setPrimaries(p, (Chromaticity){0.6296, 0.3406}, (Chromaticity){0.2949, 0.6054},
                 (Chromaticity){0.1551, 0.0762}, kD65);
}

static void setGenericRGBPrimaries(O2ColorProfile *p) {
    setPrimaries(p, (Chromaticity){0.630, 0.340}, (Chromaticity){0.295, 0.605},
                 (Chromaticity){0.155, 0.077}, kD65);
}

bool O2ColorProfileForName(const char *name, O2ColorProfile *p) {
    if (name == NULL)
        return false;
    // Names are kCGColorSpace<Suffix>.
    static const char prefix[] = "kCGColorSpace";
    if (strncmp(name, prefix, sizeof(prefix) - 1) != 0)
        return false;
    const char *n = name + sizeof(prefix) - 1;
    bool extended = strncmp(n, "Extended", 8) == 0;
    if (extended)
        n += 8;
    // "ExtendedLinear..." leaves "Linear..." here.

    if (strcmp(n, "SRGB") == 0) {
        initProfile(p, false, extended, O2ColorTransferSRGB, 0);
        setSRGBPrimaries(p);
    } else if (strcmp(n, "LinearSRGB") == 0) {
        initProfile(p, false, extended, O2ColorTransferLinear, 0);
        setSRGBPrimaries(p);
    } else if (strcmp(n, "DisplayP3") == 0) {
        initProfile(p, false, extended, O2ColorTransferSRGB, 0);
        setP3Primaries(p);
    } else if (strcmp(n, "LinearDisplayP3") == 0) {
        initProfile(p, false, extended, O2ColorTransferLinear, 0);
        setP3Primaries(p);
    } else if (strcmp(n, "GenericRGB") == 0) {
        initProfile(p, false, extended, O2ColorTransferGamma, 1.8);
        setGenericRGBPrimaries(p);
    } else if (strcmp(n, "GenericRGBLinear") == 0) {
        initProfile(p, false, extended, O2ColorTransferLinear, 0);
        setGenericRGBLinearPrimaries(p);
    } else if (strcmp(n, "AdobeRGB1998") == 0) {
        initProfile(p, false, extended, O2ColorTransferGamma, 563.0 / 256.0);
        setAdobePrimaries(p);
    } else if (strcmp(n, "ITUR_709") == 0) {
        initProfile(p, false, extended, O2ColorTransferGamma, 2.4);
        setSRGBPrimaries(p);
    } else if (strcmp(n, "ITUR_2020") == 0) {
        initProfile(p, false, extended, O2ColorTransferGamma, 2.4);
        setBT2020Primaries(p);
    } else if (strcmp(n, "LinearITUR_2020") == 0) {
        initProfile(p, false, extended, O2ColorTransferLinear, 0);
        setBT2020Primaries(p);
    } else if (strcmp(n, "GenericGray") == 0) {
        initProfile(p, true, extended, O2ColorTransferGamma, 1.8);
        setSRGBPrimaries(p);
    } else if (strcmp(n, "GenericGrayGamma2_2") == 0) {
        initProfile(p, true, extended, O2ColorTransferSRGB, 0);
        setSRGBPrimaries(p);
    } else if (strcmp(n, "Gray") == 0 || strcmp(n, "LinearGray") == 0) {
        // "ExtendedGray" is gamma 2.2 as well; the linear variants are linear.
        bool linear = n[0] == 'L';
        initProfile(p, true, extended, linear ? O2ColorTransferLinear
                                              : O2ColorTransferSRGB,
                    0);
        setSRGBPrimaries(p);
    } else {
        return false;
    }
    return true;
}

void O2ColorProfileUseStandardTransfer(const char *name, O2ColorProfile *profile) {
    if (strcmp(name, "kCGColorSpaceITUR_709") == 0)
        profile->transfer = O2ColorTransferITU709;
    if (strcmp(name, "kCGColorSpaceITUR_2020") == 0 ||
        strcmp(name, "kCGColorSpaceExtendedITUR_2020") == 0)
        profile->transfer = O2ColorTransferITU2020;
}

O2ColorCurve O2ColorProfileCurve(const O2ColorProfile *p, bool encode) {
    switch (p->transfer) {
    case O2ColorTransferSRGB:
        return encode ? (O2ColorCurve){0.0031308, 12.92, 1, 0, 1 / 2.4, 1.055, -0.055}
                      : (O2ColorCurve){0.04045, 1 / 12.92, 1 / 1.055, 0.055 / 1.055, 2.4, 1, 0};
    case O2ColorTransferGamma:
        return (O2ColorCurve){0, 1, 1, 0, encode ? 1 / p->gamma : p->gamma, 1, 0};
    case O2ColorTransferITU709:
    case O2ColorTransferITU2020: {
        double alpha = p->transfer == O2ColorTransferITU709 ? 1.099 : 1.09929682680944;
        double beta = p->transfer == O2ColorTransferITU709 ? 0.018 : 0.018053968510807;
        return encode ? (O2ColorCurve){beta, 4.5, 1, 0, 0.45, alpha, 1 - alpha}
                      : (O2ColorCurve){4.5 * beta, 1 / 4.5, 1 / alpha, (alpha - 1) / alpha, 1 / 0.45, 1, 0};
    }
    default:
        return (O2ColorCurve){0, 1, 1, 0, 1, 1, 0};
    }
}

static double applyCurve(O2ColorCurve curve, double x) {
    if (curve.power == 1)
        return x;
    double a = fabs(x);
    double out = a <= curve.breakpoint ? a * curve.slope
        : curve.multiplier * pow(curve.scale * a + curve.bias, curve.power) + curve.offset;
    return copysign(out, x);
}

static double clamp01(double v) {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

void O2ColorProfileMatrix(const O2ColorProfile *p, bool encode, double matrix[9]) {
    if (!p->isGray) {
        memcpy(matrix, encode ? p->fromXYZ : p->toXYZ, 9 * sizeof(double));
        return;
    }
    memset(matrix, 0, 9 * sizeof(double));
    if (encode) {
        matrix[1] = 1;
    } else {
        for (int i = 0; i < 9; i++)
            matrix[i / 3 * 3] += p->toXYZ[i];
    }
}

static double product(const double *row, const double *v) {
    return row[0] * v[0] + row[1] * v[1] + row[2] * v[2];
}

void O2ColorProfileToXYZ(const O2ColorProfile *p, const double *in, double xyz[3]) {
    double matrix[9], linear[3] = {0};
    O2ColorCurve curve = O2ColorProfileCurve(p, false);
    O2ColorProfileMatrix(p, false, matrix);
    for (int i = 0; i < (p->isGray ? 1 : 3); i++)
        linear[i] = applyCurve(curve, p->isExtended ? in[i] : clamp01(in[i]));
    for (int i = 0; i < 3; i++)
        xyz[i] = product(matrix + 3 * i, linear);
}

void O2ColorProfileFromXYZ(const O2ColorProfile *p, const double xyz[3], double *out) {
    double matrix[9];
    O2ColorCurve curve = O2ColorProfileCurve(p, true);
    O2ColorProfileMatrix(p, true, matrix);
    for (int i = 0; i < (p->isGray ? 1 : 3); i++) {
        double v = applyCurve(curve, product(matrix + 3 * i, xyz));
        out[i] = p->isExtended ? v : clamp01(v);
    }
}

void O2ColorProfileConvert(const O2ColorProfile *source,
                           const O2ColorProfile *destination, const double *in,
                           double *out) {
    double xyz[3];
    O2ColorProfileToXYZ(source, in, xyz);
    O2ColorProfileFromXYZ(destination, xyz, out);
}
