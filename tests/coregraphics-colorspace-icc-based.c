// CGColorSpaceCreateICCBased makes a colour space from an ICC profile:
// https://developer.apple.com/documentation/coregraphics/1408956-cgcolorspacecreateiccbased
// The profile supplies the space, so the space keeps it (CGColorSpaceCopyICCData gives it back) and is a profile
// space, not a device space (CGColorSpaceGetType, private, answers 6 for it). A profile that cannot be used gives the
// alternate space when it has nComponents components, and NULL otherwise.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static CGDataProviderRef providerOver(CFDataRef data)
{
    return CGDataProviderCreateWithCFData(data);
}

int main(void)
{
    CGColorSpaceRef sRGB = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CFDataRef profile = sRGB != NULL ? CGColorSpaceCopyICCData(sRGB) : NULL;
    CHECK(profile != NULL, "a profile to make spaces from");
    if (profile == NULL)
        return 1;

    // A profile that is no named space's: the space keeps it, whatever the alternate is.
    CFMutableDataRef other = CFDataCreateMutableCopy(NULL, 0, profile);
    CFDataGetMutableBytePtr(other)[127] ^= 0xff; // a reserved header byte: still a profile, no longer a named one
    CGDataProviderRef otherProvider = providerOver(other);
    CGColorSpaceRef space = CGColorSpaceCreateICCBased(3, NULL, otherProvider, NULL);
    CHECK(space != NULL, "ICC-based space from a profile");
    if (space != NULL) {
        CHECK(CGColorSpaceGetModel(space) == kCGColorSpaceModelRGB, "model");
        CHECK(CGColorSpaceGetNumberOfComponents(space) == 3, "components");
        CHECK(CGColorSpaceGetType(space) == 6, "type %d, expected 6", (int) CGColorSpaceGetType(space));
        CFDataRef kept = CGColorSpaceCopyICCData(space);
        CHECK(kept != NULL && CFEqual(kept, other), "the profile comes back");
        if (kept != NULL)
            CFRelease(kept);
        CGColorSpaceRelease(space);
    }

    // The same profile with an alternate that has the right component count: the profile still wins.
    CGColorSpaceRef alternate = CGColorSpaceCreateDeviceRGB();
    space = CGColorSpaceCreateICCBased(3, NULL, otherProvider, alternate);
    CHECK(space != NULL && CGColorSpaceGetType(space) == 6, "profile wins over the alternate");
    if (space != NULL)
        CGColorSpaceRelease(space);

    // The profile of a named space gives that space.
    CGDataProviderRef namedProvider = providerOver(profile);
    space = CGColorSpaceCreateICCBased(3, NULL, namedProvider, NULL);
    CHECK(space != NULL && CGColorSpaceGetType(space) == 6, "profile of a named space");
    if (space != NULL) {
        CHECK(CGColorSpaceEqualToColorSpace(space, sRGB), "the profile of sRGB gives sRGB");
        CGColorSpaceRelease(space);
    }

    // A gray profile gives a gray space of one component.
    CGColorSpaceRef gray = CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
    CFDataRef grayProfile = gray != NULL ? CGColorSpaceCopyICCData(gray) : NULL;
    CHECK(grayProfile != NULL, "a gray profile");
    if (grayProfile != NULL) {
        CGDataProviderRef grayProvider = providerOver(grayProfile);
        space = CGColorSpaceCreateICCBased(1, NULL, grayProvider, NULL);
        CHECK(space != NULL && CGColorSpaceGetModel(space) == kCGColorSpaceModelMonochrome &&
              CGColorSpaceGetType(space) == 6, "gray profile");
        if (space != NULL)
            CGColorSpaceRelease(space);

        // QUIRK (observed on macOS 26.7.3 and 10.14.4): nComponents that the profile does not have gives the
        // alternate when it has nComponents components, and NULL without one.
        space = CGColorSpaceCreateICCBased(3, NULL, grayProvider, NULL);
        CHECK(space == NULL, "component count the profile does not have, no alternate, gives NULL");
        if (space != NULL)
            CGColorSpaceRelease(space);
        space = CGColorSpaceCreateICCBased(3, NULL, grayProvider, alternate);
        CHECK(space == alternate, "component count the profile does not have gives the alternate");
        if (space != NULL)
            CGColorSpaceRelease(space);
        CGDataProviderRelease(grayProvider);
        CFRelease(grayProfile);
    }

    // QUIRK (observed on macOS 26.7.3 and 10.14.4): data that is no profile gives the alternate when it has
    // nComponents components, and NULL otherwise.
    UInt8 junk[200];
    memset(junk, 7, sizeof junk);
    CFDataRef notAProfile = CFDataCreate(NULL, junk, sizeof junk);
    CGDataProviderRef junkProvider = providerOver(notAProfile);
    space = CGColorSpaceCreateICCBased(3, NULL, junkProvider, alternate);
    CHECK(space == alternate, "unusable profile gives the alternate");
    if (space != NULL)
        CGColorSpaceRelease(space);
    space = CGColorSpaceCreateICCBased(4, NULL, junkProvider, alternate);
    CHECK(space == NULL, "alternate with another component count is not used, NULL");
    if (space != NULL)
        CGColorSpaceRelease(space);
    space = CGColorSpaceCreateICCBased(3, NULL, junkProvider, NULL);
    CHECK(space == NULL, "unusable profile without an alternate gives NULL");
    if (space != NULL)
        CGColorSpaceRelease(space);

    // A valid profile of a data colour space Darling does not model (here Lab): macOS gives a space for it, Darling
    // gives the device space of nComponents components when there is no usable alternate (Darling's choice).
    CFMutableDataRef labHeader = CFDataCreateMutableCopy(NULL, 0, profile);
    memcpy(CFDataGetMutableBytePtr(labHeader) + 16, "Lab ", 4);
    CGDataProviderRef labProvider = providerOver(labHeader);
    space = CGColorSpaceCreateICCBased(3, NULL, labProvider, NULL);
    CHECK(space != NULL && CGColorSpaceGetType(space) == 1, "unmodelled profile gives DeviceRGB");
    if (space != NULL)
        CGColorSpaceRelease(space);
    CGDataProviderRelease(labProvider);
    CFRelease(labHeader);

    CHECK(CGColorSpaceCreateICCBased(3, NULL, NULL, NULL) == NULL, "NULL profile");
    CHECK(CGColorSpaceCreateICCBased(2, NULL, otherProvider, NULL) == NULL, "two components");

    CGDataProviderRelease(junkProvider);
    CFRelease(notAProfile);
    CGDataProviderRelease(namedProvider);
    CGDataProviderRelease(otherProvider);
    CGColorSpaceRelease(alternate);
    CGColorSpaceRelease(gray);
    CGColorSpaceRelease(sRGB);
    CFRelease(other);
    CFRelease(profile);

    if (failures == 0)
        printf("PASS: CGColorSpaceCreateICCBased keeps the profile\n");
    return failures ? 1 : 0;
}
