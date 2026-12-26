// CGColorSpaceEqualToColorSpaceIgnoringRange, the private comparison of colour spaces without their range.
// QUIRK: not documented. The expectations are what macOS 15.8.4 answers on arm64 and x86_64 (black-box observation)
// for every ordered pair of the spaces below and for NULL: only spaces that are the same apart from standard or
// extended range are equal.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

int main(void)
{
    // Spaces of one group are equal, spaces of different groups are not.
    const struct {
        const char *label;
        CFStringRef name;
        int group;
    } named[] = {
        {"SRGB", kCGColorSpaceSRGB, 0},
        {"ExtendedSRGB", kCGColorSpaceExtendedSRGB, 0},
        {"LinearSRGB", kCGColorSpaceLinearSRGB, 1},
        {"ExtendedLinearSRGB", kCGColorSpaceExtendedLinearSRGB, 1},
        {"DisplayP3", kCGColorSpaceDisplayP3, 2},
        {"ExtendedDisplayP3", kCGColorSpaceExtendedDisplayP3, 2},
        {"LinearDisplayP3", kCGColorSpaceLinearDisplayP3, 3},
        {"ExtendedLinearDisplayP3", kCGColorSpaceExtendedLinearDisplayP3, 3},
        {"ITUR_2020", kCGColorSpaceITUR_2020, 4},
        {"ExtendedITUR_2020", kCGColorSpaceExtendedITUR_2020, 4},
        {"LinearITUR_2020", kCGColorSpaceLinearITUR_2020, 5},
        {"ExtendedLinearITUR_2020", kCGColorSpaceExtendedLinearITUR_2020, 5},
        {"GenericGrayGamma2_2", kCGColorSpaceGenericGrayGamma2_2, 6},
        {"ExtendedGray", kCGColorSpaceExtendedGray, 6},
        {"LinearGray", kCGColorSpaceLinearGray, 7},
        {"ExtendedLinearGray", kCGColorSpaceExtendedLinearGray, 7},
        {"GenericRGBLinear", kCGColorSpaceGenericRGBLinear, 8},
        {"ITUR_709", kCGColorSpaceITUR_709, 9},
    };
    enum { NAMED = sizeof(named) / sizeof(named[0]), COUNT = NAMED + 2 };
    const char *labels[COUNT];
    CGColorSpaceRef spaces[COUNT];
    int groups[COUNT];

    for (int i = 0; i < NAMED; i++) {
        labels[i] = named[i].label;
        spaces[i] = CGColorSpaceCreateWithName(named[i].name);
        groups[i] = named[i].group;
    }
    labels[NAMED] = "DeviceRGB";
    spaces[NAMED] = CGColorSpaceCreateDeviceRGB();
    groups[NAMED] = 10;

    // An ICC profile does not hold the range, so the space made from this one belongs with sRGB.
    CFDataRef profile = CGColorSpaceCopyICCData(spaces[1]);
    labels[NAMED + 1] = "ICC(ExtendedSRGB)";
    spaces[NAMED + 1] = profile != NULL ? CGColorSpaceCreateWithICCData(profile) : NULL;
    groups[NAMED + 1] = 0;
    if (profile != NULL)
        CFRelease(profile);

    for (int i = 0; i < COUNT; i++)
        CHECK(spaces[i] != NULL, "%s was not created", labels[i]);
    if (failures)
        return 1;

    for (int i = 0; i < COUNT; i++)
        for (int j = 0; j < COUNT; j++) {
            bool equal = CGColorSpaceEqualToColorSpaceIgnoringRange(spaces[i], spaces[j]);
            CHECK(equal == (groups[i] == groups[j]), "%s and %s: %d", labels[i], labels[j], equal);
        }

    CHECK(!CGColorSpaceEqualToColorSpaceIgnoringRange(NULL, spaces[0]), "NULL and a space are not equal");
    CHECK(!CGColorSpaceEqualToColorSpaceIgnoringRange(spaces[0], NULL), "a space and NULL are not equal");
    CHECK(CGColorSpaceEqualToColorSpaceIgnoringRange(NULL, NULL), "NULL and NULL are equal");

    for (int i = 0; i < COUNT; i++)
        CGColorSpaceRelease(spaces[i]);
    if (failures == 0)
        printf("PASS: colour spaces are compared without their range\n");
    return failures ? 1 : 0;
}
