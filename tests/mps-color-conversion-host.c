/* Copyright (C) 2026 Lubos Dolezel
 * Darling is free software under the GNU GPL version 3 or later.
 */
#include <Onyx2D/O2ColorConversion.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

enum { SRGB, LINEAR, P3, BT709, BT2020, GRAY, SPACE_COUNT, SAMPLE_COUNT = 4096 };

static const char *names[] = {"sRGB", "linear sRGB", "Display P3", "BT.709", "BT.2020", "generic gray"};
static const char *profileNames[] = {
    "kCGColorSpaceSRGB", "kCGColorSpaceLinearSRGB", "kCGColorSpaceDisplayP3",
    "kCGColorSpaceITUR_709", "kCGColorSpaceITUR_2020", "kCGColorSpaceGenericGray"
};

// D65 XYZ matrices from the IEC sRGB, Display P3 and ITU primaries and white.
// Gray uses the Y row after the ICC D50 Bradford adaptation.
static const double matrices[][3][3] = {
    {{0.4123907992659595, 0.3575843393838780, 0.1804807884018343},
     {0.2126390058715104, 0.7151686787677560, 0.0721923153607337},
     {0.0193308187155919, 0.1191947797946259, 0.9505321522496607}},
    {{0.4865709486482162, 0.2656676931690930, 0.1982172852343625},
     {0.2289745640697488, 0.6917385218365064, 0.0792869140937450},
     {0.0000000000000000, 0.0451133818589026, 1.0439443689009760}},
    {{0.6369580483012914, 0.1446169035862083, 0.1688809751641721},
     {0.2627002120112671, 0.6779980715188708, 0.0593017164698620},
     {0.0000000000000000, 0.0280726930490874, 1.0609850577107910}},
};

static const double (*referenceMatrix(int space))[3] {
    return matrices[space == P3 ? 1 : (space == BT2020 ? 2 : 0)];
}

static void solveXYZ(const double matrix[3][3], const double xyz[3], double rgb[3]) {
    double a[3][4];
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < 3; j++)
            a[i][j] = matrix[i][j];
        a[i][3] = xyz[i];
    }
    for (int pivot = 0; pivot < 3; pivot++) {
        double scale = a[pivot][pivot];
        for (int j = pivot; j < 4; j++)
            a[pivot][j] /= scale;
        for (int row = 0; row < 3; row++) {
            if (row == pivot)
                continue;
            scale = a[row][pivot];
            for (int j = pivot; j < 4; j++)
                a[row][j] -= a[pivot][j] * scale;
        }
    }
    for (int i = 0; i < 3; i++)
        rgb[i] = a[i][3];
}

static double linearize(int space, double x) {
    switch (space) {
    case LINEAR: return x;
    case GRAY: return pow(x, 1.8);
    case BT709: return x <= 0.081 ? x / 4.5 : pow((x + 0.099) / 1.099, 1.0 / 0.45);
    case BT2020:
        return x <= 4.5 * 0.018053968510807 ? x / 4.5 :
            pow((x + 0.09929682680944) / 1.09929682680944, 1.0 / 0.45);
    default: return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4);
    }
}

static double encode(int space, double x) {
    x = fmin(1.0, fmax(0.0, x));
    switch (space) {
    case LINEAR: return x;
    case GRAY: return pow(x, 1.0 / 1.8);
    case BT709: return x <= 0.018 ? x * 4.5 : 1.099 * pow(x, 0.45) - 0.099;
    case BT2020:
        return x <= 0.018053968510807 ? x * 4.5 : 1.09929682680944 * pow(x, 0.45) - 0.09929682680944;
    default: return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1.0 / 2.4) - 0.055;
    }
}

static void reference(int src, int dst, const double in[3], double out[3]) {
    double linear[3];
    if (src == GRAY) {
        for (int i = 0; i < 3; i++)
            linear[i] = linearize(src, in[0]);
    } else {
        const double (*m)[3] = referenceMatrix(src);
        double xyz[3] = {0, 0, 0};
        for (int j = 0; j < 3; j++) {
            double channel = linearize(src, in[j]);
            for (int row = 0; row < 3; row++)
                xyz[row] += m[row][j] * channel;
        }
        if (dst == GRAY)
            linear[0] = 0.0295424 * xyz[0] + 0.9904844 * xyz[1] - 0.0170491 * xyz[2];
        else
            solveXYZ(referenceMatrix(dst), xyz, linear);
    }
    for (int i = 0; i < (dst == GRAY ? 1 : 3); i++)
        out[i] = encode(dst, linear[i]);
}

static void sample(unsigned i, int space, double value[3]) {
    // All corners, dark values on every axis and a repeatable spread of colors.
    if (space == GRAY) {
        value[0] = (float)i / (SAMPLE_COUNT - 1);
        value[1] = value[2] = 0;
    } else if (i < 512) {
        static const float levels[] = {0, 0.0031308f, 0.018f, 0.04045f, 0.081f, 0.25f, 0.5f, 1};
        for (int j = 0; j < 3; j++)
            value[j] = levels[(i >> (3 * j)) & 7];
    } else {
        uint32_t bits = i * 0x9e3779b9u;
        for (int j = 0; j < 3; j++) {
            bits ^= bits << 13;
            bits ^= bits >> 17;
            bits ^= bits << 5;
            value[j] = (float)(bits >> 8) / 16777215;
        }
    }
}

// Optional native GPU fixture. Match the private CoreGraphics stage layout.
static void writeStage(FILE *file, const O2ColorProfile *profile, bool encodeStage) {
    double m[9];
    O2ColorProfileMatrix(profile, encodeStage, m);
    O2ColorCurve c = O2ColorProfileCurve(profile, encodeStage);
    const float data[] = {m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8],
                          c.breakpoint, c.slope, c.scale, c.bias, c.power, c.multiplier, c.offset};
    const uint32_t flags[] = {encodeStage, !profile->isExtended, profile->transfer == O2ColorTransferSRGB};
    fwrite(data, sizeof(data), 1, file);
    fwrite(flags, sizeof(flags), 1, file);
}

static void writePixel(FILE *file, const double color[3]) {
    const float pixel[] = {color[0], color[1], color[2], 1};
    fwrite(pixel, sizeof(pixel), 1, file);
}

int main(int argc, char **argv) {
    FILE *fixture = argc > 1 ? fopen(argv[1], "wb") : NULL;
    if (argc > 1 && fixture == NULL)
        return 2;

    O2ColorProfile profiles[SPACE_COUNT];
    for (int i = 0; i < SPACE_COUNT; i++) {
        if (!O2ColorProfileForName(profileNames[i], &profiles[i]))
            return 2;
        O2ColorProfileUseStandardTransfer(profileNames[i], &profiles[i]);
    }

    bool ok = true;
    puts("source | destination | maximum float error | maximum 8-bit error (codes)");
    for (int src = 0; src < SPACE_COUNT; src++) {
        for (int dst = 0; dst < SPACE_COUNT; dst++) {
            double maxFloat = 0;
            long maxByte = 0;
            if (fixture) {
                writeStage(fixture, &profiles[src], false);
                writeStage(fixture, &profiles[dst], true);
            }
            for (unsigned i = 0; i < SAMPLE_COUNT; i++) {
                double in[3], actual[3] = {0}, expected[3] = {0};
                sample(i, src, in);
                reference(src, dst, in, expected);
                O2ColorProfileConvert(&profiles[src], &profiles[dst], in, actual);
                if (fixture) {
                    writePixel(fixture, in);
                    fwrite(expected, sizeof(expected), 1, fixture);
                }
                for (int j = 0; j < (dst == GRAY ? 1 : 3); j++) {
                    if (!isfinite(actual[j]))
                        ok = false;
                    maxFloat = fmax(maxFloat, fabs((float)actual[j] - expected[j]));
                    long error = labs(lroundf((float)actual[j] * 255) - lround(expected[j] * 255));
                    if (error > maxByte)
                        maxByte = error;
                }
            }
            printf("%s | %s | %.9g | %ld\n", names[src], names[dst], maxFloat, maxByte);
            ok = ok && maxFloat <= 0.002 && maxByte <= 1;
        }
    }

    O2ColorProfile ext;
    O2ColorProfileForName("kCGColorSpaceExtendedLinearSRGB", &ext);
    const double outside[] = {-0.25, 0.45, 1.5};
    double out[3];
    O2ColorProfileConvert(&ext, &ext, outside, out);
    for (int i = 0; i < 3; i++)
        ok = ok && fabs(outside[i] - out[i]) < 1e-12;
    if (fixture && fclose(fixture) != 0)
        return 2;
    return ok ? 0 : 1;
}
