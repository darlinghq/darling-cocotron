// Native host unit test of the gamut test in Onyx2D/O2ColorICC.m, with Onyx2D/O2ColorConversion.m (both plain C).
// o2coloricc-host-shim declares the little of CoreFoundation they use. Build and run on the host:
//   clang -Itests/o2coloricc-host-shim -IOnyx2D/include -x c Onyx2D/O2ColorICC.m Onyx2D/O2ColorConversion.m
//     tests/o2coloricc-host.c -lm -o o2coloricc-host && ./o2coloricc-host
#include <Onyx2D/O2ColorICC.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct __CFData {
    CFIndex length;
    UInt8 bytes[];
};

CFDataRef CFDataCreate(const void *allocator, const UInt8 *bytes, CFIndex length)
{
    struct __CFData *data = malloc(sizeof(*data) + length);
    data->length = length;
    memcpy(data->bytes, bytes, length);
    return data;
}

CFIndex CFDataGetLength(CFDataRef data) { return data->length; }
const UInt8 *CFDataGetBytePtr(CFDataRef data) { return data->bytes; }

CFStringRef CFStringCreateWithBytes(const void *allocator, const UInt8 *bytes, CFIndex length,
                                    CFStringEncoding encoding, unsigned char isExternal)
{
    abort(); // only the profile description needs it
}

static int failures;

static void check(const char *what, bool got, bool expected)
{
    if (got != expected) {
        printf("FAIL: %s: %d, expected %d\n", what, got, expected);
        failures++;
    }
}

static void put32(UInt8 *p, unsigned value)
{
    p[0] = value >> 24;
    p[1] = value >> 16;
    p[2] = value >> 8;
    p[3] = value;
}

// A profile of the header, the tag table and the three colorants only, cut to length bytes.
static bool wide(const char *space, const double colorants[9], size_t length)
{
    static const char *const names[] = {"rXYZ", "gXYZ", "bXYZ"};
    UInt8 p[228] = {0};
    put32(p, length);
    memcpy(p + 16, space, 4);
    memcpy(p + 20, "XYZ ", 4);
    memcpy(p + 36, "acsp", 4);
    put32(p + 128, 3);
    for (int i = 0; i < 3; i++) {
        unsigned offset = 168 + 20 * i;
        memcpy(p + 132 + 12 * i, names[i], 4);
        put32(p + 136 + 12 * i, offset);
        put32(p + 140 + 12 * i, 20);
        memcpy(p + offset, "XYZ ", 4);
        for (int j = 0; j < 3; j++)
            put32(p + offset + 8 + 4 * j, (unsigned) (int) lround(colorants[3 * i + j] * 65536));
    }
    CFDataRef data = CFDataCreate(NULL, p, length);
    bool result = O2ICCProfileIsWideGamutRGB(data);
    free((void *) data);
    return result;
}

// The NTSC triangle shrunk about its centroid to the given fraction of its area.
static bool wideAtRatio(double ratio)
{
    static const double ntsc[3][2] = {{0.67, 0.33}, {0.21, 0.71}, {0.14, 0.08}};
    double colorants[9];
    for (int i = 0; i < 3; i++) {
        double cx = (0.67 + 0.21 + 0.14) / 3, cy = (0.33 + 0.71 + 0.08) / 3;
        double x = cx + sqrt(ratio) * (ntsc[i][0] - cx), y = cy + sqrt(ratio) * (ntsc[i][1] - cy);
        colorants[3 * i] = x;
        colorants[3 * i + 1] = y;
        colorants[3 * i + 2] = 1 - x - y;
    }
    return wide("RGB ", colorants, 228);
}

static void named(const char *name, bool gray, bool expected)
{
    O2ColorProfile profile;
    if (!O2ColorProfileForName(name, &profile)) {
        printf("FAIL: no profile for %s\n", name);
        failures++;
        return;
    }
    check(name, profile.isGray, gray);
    CFDataRef data = O2ColorProfileCopyICCData(&profile, name);
    if (data == NULL) {
        printf("FAIL: no ICC data for %s\n", name);
        failures++;
        return;
    }
    check(name, O2ICCProfileIsWideGamutRGB(data), expected);
    free((void *) data);
}

// calibrated spaces begin
static void calibrated(void)
{
    static const double d65[3] = {0.950456, 1.0, 1.089058};
    static const double srgb[9] = {0.412391, 0.212639, 0.019331, 0.357584, 0.715169, 0.119195,
                                   0.180481, 0.072192, 0.950532};
    static const double p3[9] = {0.486571, 0.228975, 0.0, 0.265668, 0.691739, 0.045113,
                                 0.198217, 0.079287, 1.043944};
    // Primaries 0.7 of the way from sRGB to Display P3: 88% of NTSC relative to D65, 84% once adapted to D50.
    static const double between[9] = {0.467708, 0.226152, 0.006301, 0.289429, 0.69652, 0.064609,
                                      0.193319, 0.077328, 1.018147};
    static const double identity[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
    static const double ap0[9] = {0.952552, 0.343966, 0.0, 0.0, 0.728166, 0.0, 0.000094, -0.072133, 1.008825};
    static const double acesWhite[3] = {0.952646, 1.0, 1.008825};
    static const double noWhite[3] = {0, 0, 0};

    check("calibrated sRGB", O2CalibratedRGBIsWideGamut(srgb, d65), false);
    check("calibrated Display P3", O2CalibratedRGBIsWideGamut(p3, d65), true);
    check("calibrated, adapted to D50", O2CalibratedRGBIsWideGamut(between, d65), false);
    check("calibrated identity", O2CalibratedRGBIsWideGamut(identity, d65), true);
    check("calibrated ACES AP0", O2CalibratedRGBIsWideGamut(ap0, acesWhite), true);
    check("calibrated, zero white point", O2CalibratedRGBIsWideGamut(p3, noWhite), false);
}
// calibrated spaces end

int main(void)
{
    named("kCGColorSpaceSRGB", false, false);
    named("kCGColorSpaceExtendedSRGB", false, false);
    named("kCGColorSpaceLinearSRGB", false, false);
    named("kCGColorSpaceExtendedLinearSRGB", false, false);
    named("kCGColorSpaceDisplayP3", false, true);
    named("kCGColorSpaceExtendedDisplayP3", false, true);
    named("kCGColorSpaceLinearDisplayP3", false, true);
    named("kCGColorSpaceExtendedLinearDisplayP3", false, true);
    named("kCGColorSpaceGenericRGB", false, false);
    named("kCGColorSpaceGenericRGBLinear", false, false);
    named("kCGColorSpaceAdobeRGB1998", false, true);
    named("kCGColorSpaceITUR_709", false, false);
    named("kCGColorSpaceITUR_2020", false, true);
    named("kCGColorSpaceExtendedITUR_2020", false, true);
    named("kCGColorSpaceLinearITUR_2020", false, true);
    named("kCGColorSpaceExtendedLinearITUR_2020", false, true);
    named("kCGColorSpaceGenericGray", true, false);
    named("kCGColorSpaceGenericGrayGamma2_2", true, false);
    named("kCGColorSpaceExtendedGray", true, false);
    named("kCGColorSpaceLinearGray", true, false);
    named("kCGColorSpaceExtendedLinearGray", true, false);

    check("84% of NTSC", wideAtRatio(0.84), false);
    check("86% of NTSC", wideAtRatio(0.86), true);

    // ACES AP0 (SMPTE ST 2065-1) adapted to D50: the blue primary has a negative Y.
    static const double ap0[9] = {0.990883, 0.361894, -0.002713, 0.012241, 0.722511, 0.008248,
                                  -0.038925, -0.084405, 0.819366};
    check("ACES AP0", wide("RGB ", ap0, 228), true);
    check("gray data colour space", wide("GRAY", ap0, 228), false);
    check("CMYK data colour space", wide("CMYK", ap0, 228), false);
    check("colorant past the end", wide("RGB ", ap0, 208), false);
    check("truncated tag table", wide("RGB ", ap0, 140), false);
    check("truncated header", wide("RGB ", ap0, 100), false);
    check("no profile", O2ICCProfileIsWideGamutRGB(NULL), false);

    calibrated();

    if (failures == 0)
        printf("PASS: ICC and calibrated RGB gamut\n");
    return failures ? 1 : 0;
}
