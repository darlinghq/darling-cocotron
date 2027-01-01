// CGColorSpaceCreateWithColorSyncProfile makes the colour space of a ColorSync profile. A profile that ColorSync gives
// by name gives the named colour space of CoreGraphics, with the same ICC data; kCGColorSpaceExtendedRange gives its
// extended form. NULL and an object that is no profile give NULL. Observed on macOS 26.7.3; also passes there.
// https://developer.apple.com/documentation/coregraphics/cgcolorspacecreatewithcolorsyncprofile(_:_:)
#include <ColorSync/ColorSync.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Exported by CoreGraphics; declared here because no public header of macOS has it.
bool CGColorSpaceEqualToColorSpace(CGColorSpaceRef space1, CGColorSpaceRef space2);

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static bool hasName(CGColorSpaceRef space, CFStringRef name)
{
    CFStringRef own = space != NULL ? CGColorSpaceCopyName(space) : NULL;
    bool same = own != NULL && name != NULL && CFEqual(own, name);
    if (own != NULL)
        CFRelease(own);
    return same;
}

static bool hasData(CGColorSpaceRef space, ColorSyncProfileRef profile)
{
    CFDataRef mine = space != NULL ? CGColorSpaceCopyICCData(space) : NULL;
    CFDataRef theirs = ColorSyncProfileCopyData(profile, NULL);
    bool same = mine != NULL && theirs != NULL && CFEqual(mine, theirs);
    if (mine != NULL)
        CFRelease(mine);
    if (theirs != NULL)
        CFRelease(theirs);
    return same;
}

static CGColorSpaceRef make(ColorSyncProfileRef profile, CFTypeRef key, CFTypeRef value)
{
    CFDictionaryRef options = CFDictionaryCreate(NULL, &key, &value, key != NULL ? 1 : 0,
                                                 &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CGColorSpaceRef space = CGColorSpaceCreateWithColorSyncProfile(profile, options);
    CFRelease(options);
    return space;
}

static void namedProfile(CFStringRef profileName, CFStringRef spaceName, CFStringRef extendedName,
                         CGColorSpaceModel model, size_t components)
{
    char text[64] = "";
    CFStringGetCString(spaceName, text, sizeof text, kCFStringEncodingASCII);
    ColorSyncProfileRef profile = ColorSyncProfileCreateWithName(profileName);
    CHECK(profile != NULL, "%s: no ColorSync profile", text);
    if (profile == NULL)
        return;

    CGColorSpaceRef space = CGColorSpaceCreateWithColorSyncProfile(profile, NULL);
    CHECK(space != NULL, "%s: no space", text);
    if (space != NULL) {
        CHECK(CGColorSpaceGetModel(space) == model, "%s: model %d", text, (int) CGColorSpaceGetModel(space));
        CHECK(CGColorSpaceGetNumberOfComponents(space) == components, "%s: components", text);
        CHECK(hasName(space, spaceName), "%s: name", text);
        CHECK(hasData(space, profile), "%s: ICC data differs from the profile's", text);
        CGColorSpaceRef named = CGColorSpaceCreateWithName(spaceName);
        CHECK(named != NULL && CFEqual(space, named), "%s: not equal to the named space", text);
        CGColorSpaceRef platform = CGColorSpaceCreateWithPlatformColorSpace(profile);
        CHECK(platform != NULL && CFEqual(space, platform), "%s: not equal to the platform colour space", text);
        CGColorSpaceRelease(platform);
        CGColorSpaceRelease(named);
        CGColorSpaceRelease(space);
    }

    const struct { const char *label; CFTypeRef key, value; } same[] = {
        {"empty options", NULL, NULL},
        {"extended range false", kCGColorSpaceExtendedRange, kCFBooleanFalse},
        {"extended range not a boolean", kCGColorSpaceExtendedRange, CFSTR("text")},
        {"an unknown key", CFSTR("ourUnknownKey"), kCFBooleanTrue},
    };
    for (size_t i = 0; i < sizeof same / sizeof same[0]; i++) {
        CGColorSpaceRef other = make(profile, same[i].key, same[i].value);
        CHECK(hasName(other, spaceName), "%s: %s", text, same[i].label);
        CGColorSpaceRelease(other);
    }

    CGColorSpaceRef extended = make(profile, kCGColorSpaceExtendedRange, kCFBooleanTrue);
    CHECK(extended != NULL && CGColorSpaceGetModel(extended) == model, "%s: a space with extended range", text);
    // No extended name is asked of the profiles whose space has no named extended form.
    if (extendedName != NULL) {
        CHECK(hasName(extended, extendedName), "%s: extended name", text);
        CHECK(hasData(extended, profile), "%s: ICC data of the extended space", text);
        CGColorSpaceRef standard = CGColorSpaceCreateWithName(spaceName);
        CHECK(extended != NULL && standard != NULL && !CGColorSpaceEqualToColorSpace(extended, standard),
              "%s: the extended space equals the standard one", text);
        CGColorSpaceRelease(standard);
    }
    CGColorSpaceRelease(extended);
    CFRelease(profile);
}

// A profile that is not the one of a named space: sRGB with the date in its header changed.
static void otherProfile(void)
{
    ColorSyncProfileRef sRGB = ColorSyncProfileCreateWithName(kColorSyncSRGBProfile);
    CFDataRef data = sRGB != NULL ? ColorSyncProfileCopyData(sRGB, NULL) : NULL;
    CHECK(data != NULL, "the sRGB profile data");
    if (data == NULL)
        return;
    CFMutableDataRef changed = CFDataCreateMutableCopy(NULL, 0, data);
    CFDataGetMutableBytePtr(changed)[35] ^= 1;
    ColorSyncProfileRef profile = ColorSyncProfileCreate(changed, NULL);
    CHECK(profile != NULL, "a profile from the changed data");
    if (profile != NULL) {
        CGColorSpaceRef space = CGColorSpaceCreateWithColorSyncProfile(profile, NULL);
        CHECK(space != NULL && CGColorSpaceGetModel(space) == kCGColorSpaceModelRGB, "an RGB space");
        if (space != NULL) {
            CFStringRef name = CGColorSpaceCopyName(space);
            CHECK(name == NULL, "no name");
            if (name != NULL)
                CFRelease(name);
            CHECK(hasData(space, profile), "the profile's data comes back");
            CGColorSpaceRelease(space);
        }
        CFRelease(profile);
    }
    CFRelease(changed);
    CFRelease(data);
    CFRelease(sRGB);
}

// ColorSync of macOS gives a CMYK profile by name; where it does not, a bare CMYK profile header stands in.
static void cmykExtended(void)
{
    ColorSyncProfileRef profile = ColorSyncProfileCreateWithName(kColorSyncGenericCMYKProfile);
    if (profile == NULL) {
        UInt8 bytes[132] = {0};
        bytes[3] = sizeof bytes;
        memcpy(bytes + 16, "CMYK", 4);
        memcpy(bytes + 36, "acsp", 4);
        CFDataRef data = CFDataCreate(NULL, bytes, sizeof bytes);
        profile = ColorSyncProfileCreate(data, NULL);
        CFRelease(data);
    }
    CHECK(profile != NULL, "a CMYK profile");
    if (profile == NULL)
        return;
    CGColorSpaceRef space = CGColorSpaceCreateWithColorSyncProfile(profile, NULL);
    CHECK(space != NULL && CGColorSpaceGetModel(space) == kCGColorSpaceModelCMYK &&
          CGColorSpaceGetNumberOfComponents(space) == 4, "a CMYK space");
    CGColorSpaceRelease(space);
    CHECK(make(profile, kCGColorSpaceExtendedRange, kCFBooleanTrue) == NULL, "no CMYK space with extended range");
    CFRelease(profile);
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    namedProfile(kColorSyncSRGBProfile, kCGColorSpaceSRGB, kCGColorSpaceExtendedSRGB, kCGColorSpaceModelRGB, 3);
    namedProfile(kColorSyncAdobeRGB1998Profile, kCGColorSpaceAdobeRGB1998, NULL, kCGColorSpaceModelRGB, 3);
    namedProfile(kColorSyncITUR2020Profile, kCGColorSpaceITUR_2020, kCGColorSpaceExtendedITUR_2020,
                 kCGColorSpaceModelRGB, 3);
    namedProfile(kColorSyncGenericRGBProfile, kCGColorSpaceGenericRGB, NULL, kCGColorSpaceModelRGB, 3);
    namedProfile(kColorSyncGenericGrayProfile, kCGColorSpaceGenericGray, NULL, kCGColorSpaceModelMonochrome, 1);
    namedProfile(kColorSyncGenericGrayGamma22Profile, kCGColorSpaceGenericGrayGamma2_2, kCGColorSpaceExtendedGray,
                 kCGColorSpaceModelMonochrome, 1);
    otherProfile();
    cmykExtended();

    CHECK(CGColorSpaceCreateWithColorSyncProfile(NULL, NULL) == NULL, "NULL profile");
    CHECK(make(NULL, kCGColorSpaceExtendedRange, kCFBooleanTrue) == NULL, "NULL profile with options");
    CHECK(CGColorSpaceCreateWithColorSyncProfile((ColorSyncProfileRef) CFSTR("text"), NULL) == NULL, "a string");
    CHECK(CGColorSpaceCreateWithColorSyncProfile((ColorSyncProfileRef) kCFBooleanTrue, NULL) == NULL, "a boolean");

    if (failures == 0)
        puts("PASS: coregraphics-colorspace-colorsync-profile");
    return failures != 0;
}
