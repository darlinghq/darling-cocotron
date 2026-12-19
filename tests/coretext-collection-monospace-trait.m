#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <stdint.h>
#include <stdio.h>

static int g_failures;
#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
        g_failures++; \
    } \
} while (0)

static BOOL descriptorSymbolicTraits(CTFontDescriptorRef desc, uint32_t *outTraits)
{
    CFDictionaryRef traits = NULL;
    CFNumberRef symbolicNum = NULL;
    long long value = 0;
    BOOL ok = NO;

    if (desc == NULL || outTraits == NULL)
        return NO;

    traits = (CFDictionaryRef) CTFontDescriptorCopyAttribute(desc, kCTFontTraitsAttribute);
    if (traits == NULL || CFGetTypeID(traits) != CFDictionaryGetTypeID())
        goto cleanup;

    symbolicNum = (CFNumberRef) CFDictionaryGetValue(traits, kCTFontSymbolicTrait);
    if (symbolicNum == NULL || CFGetTypeID(symbolicNum) != CFNumberGetTypeID())
        goto cleanup;

    if (!CFNumberGetValue(symbolicNum, kCFNumberLongLongType, &value))
        goto cleanup;

    *outTraits = (uint32_t) value;
    ok = YES;

cleanup:
    if (traits != NULL)
        CFRelease(traits);
    return ok;
}

static BOOL copyMatchingDescriptorSymbolicTraits(CFStringRef psName, uint32_t *outTraits)
{
    const void *keys[1];
    const void *values[1];
    CFDictionaryRef attrs = NULL;
    CTFontDescriptorRef query = NULL;
    CFArrayRef matches = NULL;
    BOOL ok = NO;

    if (psName == NULL || outTraits == NULL)
        return NO;

    keys[0] = kCTFontNameAttribute;
    values[0] = psName;
    attrs = CFDictionaryCreate(NULL, keys, values, 1,
                               &kCFTypeDictionaryKeyCallBacks,
                               &kCFTypeDictionaryValueCallBacks);
    if (attrs == NULL)
        goto cleanup;

    query = CTFontDescriptorCreateWithAttributes(attrs);
    if (query == NULL)
        goto cleanup;

    matches = CTFontDescriptorCreateMatchingFontDescriptors(query, NULL);
    if (matches == NULL || CFArrayGetCount(matches) < 1)
        goto cleanup;

    ok = descriptorSymbolicTraits((CTFontDescriptorRef) CFArrayGetValueAtIndex(matches, 0), outTraits);

cleanup:
    if (matches != NULL)
        CFRelease(matches);
    if (query != NULL)
        CFRelease(query);
    if (attrs != NULL)
        CFRelease(attrs);
    return ok;
}

static void probeInstalledFontByPSName(CFStringRef name, int *foundFixedPitch)
{
    uint32_t descTraits = 0;
    if (!copyMatchingDescriptorSymbolicTraits(name, &descTraits))
        return;

    CTFontRef font = CTFontCreateWithName(name, 12.0, NULL);
    CHECK(font != NULL);
    if (font != NULL) {
        CTFontSymbolicTraits ctTraits = CTFontGetSymbolicTraits(font);
        CHECK((descTraits & kCTFontTraitMonoSpace) == (ctTraits & kCTFontTraitMonoSpace));
        if ((ctTraits & kCTFontTraitMonoSpace) != 0)
            (*foundFixedPitch)++;
        CFRelease(font);
    }
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    int foundFixedPitch = 0;
    int checkedNonMono = 0;

    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    CHECK(collection != NULL);
    CFArrayRef descriptors = collection != NULL
            ? CTFontCollectionCreateMatchingFontDescriptors(collection)
            : NULL;
    CHECK(descriptors != NULL && CFArrayGetCount(descriptors) > 0);

    if (descriptors != NULL) {
        CFIndex count = CFArrayGetCount(descriptors);
        for (CFIndex i = 0; i < count; i++) {
            CTFontDescriptorRef desc = (CTFontDescriptorRef) CFArrayGetValueAtIndex(descriptors, i);
            uint32_t descTraits = 0;
            if (!descriptorSymbolicTraits(desc, &descTraits))
                continue;

            if ((descTraits & kCTFontTraitMonoSpace) != 0) {
                CTFontRef ct = CTFontCreateWithFontDescriptor(desc, 12.0, NULL);
                CHECK(ct != NULL);
                if (ct != NULL) {
                    CTFontSymbolicTraits ctTraits = CTFontGetSymbolicTraits(ct);
                    CHECK((ctTraits & kCTFontTraitMonoSpace) != 0);
                    if ((ctTraits & kCTFontTraitMonoSpace) != 0)
                        foundFixedPitch++;
                    CFRelease(ct);
                }
            } else if (checkedNonMono < 16) {
                CTFontRef ct = CTFontCreateWithFontDescriptor(desc, 12.0, NULL);
                CHECK(ct != NULL);
                if (ct != NULL) {
                    CTFontSymbolicTraits ctTraits = CTFontGetSymbolicTraits(ct);
                    CHECK((ctTraits & kCTFontTraitMonoSpace) == 0);
                    CFRelease(ct);
                }
                checkedNonMono++;
            }
        }
        CFRelease(descriptors);
    }
    if (collection != NULL)
        CFRelease(collection);

    CHECK(foundFixedPitch >= 1);

    probeInstalledFontByPSName(CFSTR("Courier"), &foundFixedPitch);
    probeInstalledFontByPSName(CFSTR("DejaVuSansMono"), &foundFixedPitch);
    probeInstalledFontByPSName(CFSTR("LiberationMono"), &foundFixedPitch);
    probeInstalledFontByPSName(CFSTR("Menlo"), &foundFixedPitch);

    CTFontRef fixedFont = CTFontCreateUIFontForLanguage(kCTFontUIFontUserFixedPitch, 12.0, NULL);
    CHECK(fixedFont != NULL);
    if (fixedFont != NULL) {
        CFStringRef fixedPSName = CTFontCopyPostScriptName(fixedFont);
        CTFontSymbolicTraits fontTraits = CTFontGetSymbolicTraits(fixedFont);
        uint32_t descTraits = 0;

        CHECK(fixedPSName != NULL);
        CHECK(copyMatchingDescriptorSymbolicTraits(fixedPSName, &descTraits));
        CHECK((descTraits & kCTFontTraitMonoSpace) == (fontTraits & kCTFontTraitMonoSpace));
        if ((fontTraits & kCTFontTraitMonoSpace) != 0) {
            CHECK((descTraits & kCTFontTraitMonoSpace) != 0);
            foundFixedPitch++;
        }
        if (fixedPSName != NULL)
            CFRelease(fixedPSName);
        CFRelease(fixedFont);
    }

    CHECK(foundFixedPitch >= 1);

    CTFontRef helvFont = CTFontCreateWithName(CFSTR("Helvetica"), 12.0, NULL);
    CHECK(helvFont != NULL);
    if (helvFont != NULL) {
        CFStringRef helvPSName = CTFontCopyPostScriptName(helvFont);
        uint32_t helvDescTraits = 0;
        CHECK(helvPSName != NULL);
        CHECK(copyMatchingDescriptorSymbolicTraits(helvPSName, &helvDescTraits));
        CHECK((helvDescTraits & kCTFontTraitMonoSpace) == 0);
        if (helvPSName != NULL)
            CFRelease(helvPSName);
        CFRelease(helvFont);
    }

    CTFontRef userFont = CTFontCreateUIFontForLanguage(kCTFontUIFontUser, 12.0, NULL);
    CHECK(userFont != NULL);
    if (userFont != NULL) {
        CFStringRef userPSName = CTFontCopyPostScriptName(userFont);
        uint32_t userDescTraits = 0;
        CHECK(userPSName != NULL);
        CHECK(copyMatchingDescriptorSymbolicTraits(userPSName, &userDescTraits));
        CHECK((userDescTraits & kCTFontTraitMonoSpace) == 0);
        if (userPSName != NULL)
            CFRelease(userPSName);
        CFRelease(userFont);
    }

    NSArray *fixedNames = [[NSFontManager sharedFontManager] availableFontNamesWithTraits: NSFixedPitchFontMask];
    CHECK(fixedNames != nil && [fixedNames count] > 0);
    CHECK(![fixedNames containsObject: @"Helvetica"]);

    [pool release];

    if (g_failures == 0)
        printf("PASS\n");
    return g_failures != 0;
}
