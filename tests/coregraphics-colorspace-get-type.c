// CGColorSpaceGetType, the private integer kind of a colour space.
// QUIRK: the values were observed black-box on macOS 26.1 (probe p16): device gray 0, device RGB 1,
// device CMYK 2, calibrated gray 3, calibrated RGB 4, Lab 5, every named or ICC profile space 6,
// indexed 7, pattern 9. The generic XYZ space cannot be created here, so its row is not checked.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdint.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void expectType(const char *what, CGColorSpaceRef space, int32_t expected)
{
    CHECK(space != NULL, "%s: the space was not created", what);
    if (space == NULL)
        return;
    int32_t type = CGColorSpaceGetType(space);
    CHECK(type == expected, "%s: type %d, expected %d", what, (int) type, (int) expected);
}

static void expectNamed(const char *what, CFStringRef name)
{
    CGColorSpaceRef space = CGColorSpaceCreateWithName(name);
    expectType(what, space, 6);
    if (space != NULL)
        CGColorSpaceRelease(space);
}

int main(void)
{
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGColorSpaceRef cmyk = CGColorSpaceCreateDeviceCMYK();
    expectType("DeviceGray", gray, 0);
    expectType("DeviceRGB", rgb, 1);
    expectType("DeviceCMYK", cmyk, 2);

    expectNamed("sRGB", kCGColorSpaceSRGB);
    expectNamed("DisplayP3", kCGColorSpaceDisplayP3);
    expectNamed("ExtendedSRGB", kCGColorSpaceExtendedSRGB);
    expectNamed("LinearSRGB", kCGColorSpaceLinearSRGB);
    expectNamed("GenericGrayGamma2_2", kCGColorSpaceGenericGrayGamma2_2);
    expectNamed("ExtendedGray", kCGColorSpaceExtendedGray);
    expectNamed("GenericCMYK", kCGColorSpaceGenericCMYK);
    expectNamed("ITUR_2020", kCGColorSpaceITUR_2020);

    // A space made from an ICC profile: the profile of a named space gives that space, any other profile
    // is kept as it is. Both are profile spaces.
    CGColorSpaceRef sRGB = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CFDataRef profile = sRGB != NULL ? CGColorSpaceCopyICCData(sRGB) : NULL;
    CHECK(profile != NULL, "a profile to make spaces from");
    if (profile != NULL) {
        CGColorSpaceRef fromNamed = CGColorSpaceCreateWithICCData(profile);
        expectType("ICC data of a named space", fromNamed, 6);

        CFMutableDataRef other = CFDataCreateMutableCopy(NULL, 0, profile);
        CFDataGetMutableBytePtr(other)[127] ^= 0xff; // a reserved header byte: still a profile, no longer a named one
        CGColorSpaceRef fromOther = CGColorSpaceCreateWithICCData(other);
        expectType("ICC data of no named space", fromOther, 6);
        if (fromOther != NULL) {
            CHECK(CGColorSpaceGetName(fromOther) == NULL, "the other profile space has no name");
            CGColorSpaceRelease(fromOther);
        }
        if (fromNamed != NULL)
            CGColorSpaceRelease(fromNamed);
        CFRelease(other);
        CFRelease(profile);
    }
    if (sRGB != NULL)
        CGColorSpaceRelease(sRGB);

    const CGFloat white[3] = {0.95, 1.0, 1.09}, black[3] = {0, 0, 0}, gamma[3] = {2.2, 2.2, 2.2};
    const CGFloat matrix[9] = {0.41, 0.21, 0.02, 0.36, 0.72, 0.12, 0.18, 0.07, 0.95}, range[4] = {-100, 100, -100, 100};
    CGColorSpaceRef calGray = CGColorSpaceCreateCalibratedGray(white, black, 2.2);
    CGColorSpaceRef calRGB = CGColorSpaceCreateCalibratedRGB(white, black, gamma, matrix);
    CGColorSpaceRef lab = CGColorSpaceCreateLab(white, black, range);
    expectType("CalibratedGray", calGray, 3);
    expectType("CalibratedRGB", calRGB, 4);
    expectType("Lab", lab, 5);

    const unsigned char palette[6] = {1, 2, 3, 4, 5, 6};
    CGColorSpaceRef indexed = CGColorSpaceCreateIndexed(rgb, 1, palette);
    expectType("Indexed(DeviceRGB)", indexed, 7);

    CGColorSpaceRef pattern = CGColorSpaceCreatePattern(rgb);
    CGColorSpaceRef plainPattern = CGColorSpaceCreatePattern(NULL);
    expectType("Pattern(DeviceRGB)", pattern, 9);
    expectType("Pattern(NULL)", plainPattern, 9);

    // QUIRK: a NULL space gives -1 (observed on macOS 26.7.3 and 10.14.4).
    int32_t nullType = CGColorSpaceGetType(NULL);
    CHECK(nullType == -1, "NULL space: type %d, expected -1", (int) nullType);

    if (failures == 0)
        printf("PASS: CGColorSpaceGetType gives the observed value for every space that can be created\n");
    return failures ? 1 : 0;
}
