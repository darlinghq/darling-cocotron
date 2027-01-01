// CGColorSpaceIsWideGamutRGB: "true if the color space is greater than 85% of the NTSC gamut" (Apple's
// documentation). The named RGB expectations follow from the primaries each standard publishes. The false answers
// for NULL, device, indexed, pattern and calibrated spaces, and the true ones for extended-range sRGB, are what
// macOS 10.14.4 answers.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, CGColorSpaceRef space, bool wide)
{
    if (space == NULL) {
        printf("FAIL: %s was not created\n", what);
        failures++;
        return;
    }
    if (CGColorSpaceIsWideGamutRGB(space) != wide) {
        printf("FAIL: %s should%s be wide gamut\n", what, wide ? "" : " not");
        failures++;
    }
    CGColorSpaceRelease(space);
}

#define NAMED(name, wide) expect(#name, CGColorSpaceCreateWithName(name), wide)

int main(void)
{
    NAMED(kCGColorSpaceSRGB, false);
    NAMED(kCGColorSpaceExtendedSRGB, true);
    NAMED(kCGColorSpaceLinearSRGB, false);
    NAMED(kCGColorSpaceExtendedLinearSRGB, true);
    NAMED(kCGColorSpaceITUR_709, false);
    NAMED(kCGColorSpaceITUR_709_PQ, false);
    NAMED(kCGColorSpaceITUR_709_HLG, false);
    NAMED(kCGColorSpaceGenericRGB, false);
    NAMED(kCGColorSpaceGenericRGBLinear, false);
    NAMED(kCGColorSpaceGenericGrayGamma2_2, false);
    NAMED(kCGColorSpaceGenericCMYK, false);
    NAMED(kCGColorSpaceExtendedGray, false);

    NAMED(kCGColorSpaceDisplayP3, true);
    NAMED(kCGColorSpaceExtendedDisplayP3, true);
    NAMED(kCGColorSpaceLinearDisplayP3, true);
    NAMED(kCGColorSpaceExtendedLinearDisplayP3, true);
    NAMED(kCGColorSpaceDisplayP3_PQ, true);
    NAMED(kCGColorSpaceDisplayP3_HLG, true);
    NAMED(kCGColorSpaceAdobeRGB1998, true);
    NAMED(kCGColorSpaceITUR_2020, true);
    NAMED(kCGColorSpaceExtendedITUR_2020, true);
    NAMED(kCGColorSpaceLinearITUR_2020, true);
    NAMED(kCGColorSpaceExtendedLinearITUR_2020, true);
    NAMED(kCGColorSpaceITUR_2020_sRGBGamma, true);
    NAMED(kCGColorSpaceITUR_2100_PQ, true);
    NAMED(kCGColorSpaceITUR_2100_HLG, true);

    // A space made from ICC data is judged by that data.
    CGColorSpaceRef p3 = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    CFDataRef profile = p3 != NULL ? CGColorSpaceCopyICCData(p3) : NULL;
    if (profile != NULL) {
        CFMutableDataRef other = CFDataCreateMutableCopy(NULL, 0, profile);
        CFDataGetMutableBytePtr(other)[127] ^= 0xff; // a reserved header byte: no longer a named profile
        expect("Display P3 ICC data of no named space", CGColorSpaceCreateWithICCData(other), true);
        CFRelease(other);
        CFRelease(profile);
    } else {
        printf("FAIL: no Display P3 profile\n");
        failures++;
    }
    CGColorSpaceRelease(p3);

    // Calibrated spaces give false whatever the matrix is (macOS 10.14.4). D65 white, sRGB and Display P3 matrices.
    const CGFloat white[3] = {0.950456, 1.0, 1.089058};
    const CGFloat srgb[9] = {0.412391, 0.212639, 0.019331, 0.357584, 0.715169, 0.119195, 0.180481, 0.072192, 0.950532};
    const CGFloat p3Matrix[9] = {0.486571, 0.228975, 0.0, 0.265668, 0.691739, 0.045113, 0.198217, 0.079287, 1.043944};
    expect("calibrated sRGB", CGColorSpaceCreateCalibratedRGB(white, NULL, NULL, srgb), false);
    expect("calibrated Display P3", CGColorSpaceCreateCalibratedRGB(white, NULL, NULL, p3Matrix), false);
    expect("calibrated identity", CGColorSpaceCreateCalibratedRGB(white, NULL, NULL, NULL), false);

    expect("device RGB", CGColorSpaceCreateDeviceRGB(), false);
    expect("device gray", CGColorSpaceCreateDeviceGray(), false);
    expect("device CMYK", CGColorSpaceCreateDeviceCMYK(), false);

    CGColorSpaceRef base = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
    const unsigned char palette[3] = {255, 0, 0};
    expect("indexed Display P3", CGColorSpaceCreateIndexed(base, 0, palette), false);
    expect("pattern Display P3", CGColorSpaceCreatePattern(base), false);
    CGColorSpaceRelease(base);

    if (CGColorSpaceIsWideGamutRGB(NULL)) {
        printf("FAIL: NULL should not be wide gamut\n");
        failures++;
    }

    if (failures == 0)
        printf("PASS: CGColorSpaceIsWideGamutRGB\n");
    return failures ? 1 : 0;
}
