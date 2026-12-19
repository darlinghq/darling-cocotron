/* Copyright (C) 2026 Lubos Dolezel */
#include <CoreText/CoreText.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

extern const CFStringRef kCTFontDescriptorTextStyleAttribute, kCTFontDescriptorTextStyleRegular;
extern const CGFloat kCTFontWeightBold;
extern CTFontDescriptorRef CTFontDescriptorCreateWithTextStyle(CFStringRef, CFStringRef, CFStringRef);
extern CGFloat CTFontDescriptorGetTextStyleSize(CFStringRef, CFTypeRef, uint32_t, CGFloat *, CGFloat *);

static void requireCondition(Boolean condition, const char *description)
{
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", description);
        exit(1);
    }
}

static void requireStyle(CTFontDescriptorRef descriptor, CFStringRef expected)
{
    requireCondition(descriptor != NULL, "descriptor exists");
    CFTypeRef style = CTFontDescriptorCopyAttribute(descriptor, kCTFontDescriptorTextStyleAttribute);
    requireCondition(style != NULL && CFEqual(style, expected), "descriptor usage");
    CFRelease(style);
}

static void requireRegularFont(CTFontRef font, CGFloat size, CFStringRef systemName)
{
    requireCondition(font != NULL && CTFontGetSize(font) == size, "regular system font size");
    CFStringRef name = CTFontCopyPostScriptName(font);
    requireCondition(name != NULL && CFEqual(name, systemName), "regular system face");
    CFRelease(name);
    CTFontDescriptorRef descriptor = CTFontCopyFontDescriptor(font);
    requireStyle(descriptor, kCTFontDescriptorTextStyleRegular);
    CFRelease(descriptor);
}

int main(void)
{
    requireCondition(CFEqual(kCTFontDescriptorTextStyleRegular, CFSTR("CTFontRegularUsage")), "regular usage constant");
    CGFloat weight = 800, lineSpacing = 900;
    requireCondition(CTFontDescriptorGetTextStyleSize(kCTFontDescriptorTextStyleRegular, NULL,
                                                    UINT32_MAX, &weight, &lineSpacing) == 0 &&
                     weight == 800 && lineSpacing == 900, "legacy usage has no dynamic text metrics");

    CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12, NULL);
    requireCondition(system != NULL, "regular UI font");
    CFStringRef systemName = CTFontCopyPostScriptName(system);
    requireCondition(systemName != NULL, "regular UI font name");
    requireRegularFont(system, 12, systemName);

    CTFontDescriptorRef styled = CTFontDescriptorCreateWithTextStyle(kCTFontDescriptorTextStyleRegular, NULL, NULL);
    requireStyle(styled, kCTFontDescriptorTextStyleRegular);
    CTFontRef font = CTFontCreateWithFontDescriptor(styled, 0, NULL);
    requireRegularFont(font, 12, systemName);
    CFRelease(font);
    CFRelease(styled);

    const void *keys[] = { kCTFontDescriptorTextStyleAttribute, kCTFontNameAttribute };
    const void *values[] = { kCTFontDescriptorTextStyleRegular, CFSTR("CourierNewPSMT") };
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef raw = CTFontDescriptorCreateWithAttributes(attributes);
    CFRelease(attributes);
    requireStyle(raw, kCTFontDescriptorTextStyleRegular);

    int pointSize = 23;
    CFNumberRef size = CFNumberCreate(NULL, kCFNumberIntType, &pointSize);
    const void *sizeKeys[] = { kCTFontSizeAttribute };
    const void *sizeValues[] = { size };
    CFDictionaryRef changes = CFDictionaryCreate(NULL, sizeKeys, sizeValues, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef copy = CTFontDescriptorCreateCopyWithAttributes(raw, changes);
    CFRelease(changes);
    CFRelease(size);
    CFRelease(raw);
    requireStyle(copy, kCTFontDescriptorTextStyleRegular);
    font = CTFontCreateWithFontDescriptor(copy, 0, NULL);
    requireRegularFont(font, 23, systemName);
    CFRelease(font);

    CGFloat boldWeight = kCTFontWeightBold;
    CFNumberRef bold = CFNumberCreate(NULL, kCFNumberCGFloatType, &boldWeight);
    const void *weightKeys[] = { kCTFontWeightTrait };
    const void *weightValues[] = { bold };
    CFDictionaryRef traits = CFDictionaryCreate(NULL, weightKeys, weightValues, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    const void *traitKeys[] = { kCTFontTraitsAttribute };
    const void *traitValues[] = { traits };
    changes = CFDictionaryCreate(NULL, traitKeys, traitValues, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef weighted = CTFontDescriptorCreateCopyWithAttributes(copy, changes);
    CFRelease(changes);
    CFRelease(traits);
    CFRelease(bold);
    CFRelease(copy);
    requireCondition(weighted != NULL, "weighted regular descriptor");
    font = CTFontCreateWithFontDescriptor(weighted, 0, NULL);
    requireCondition(font != NULL && (CTFontGetSymbolicTraits(font) & kCTFontTraitBold) != 0, "regular usage with bold weight");
    CTFontDescriptorRef realized = CTFontCopyFontDescriptor(font);
    requireStyle(realized, CFSTR("CTFontBoldUsage"));
    CFRelease(realized);
    CFRelease(font);
    CFRelease(weighted);

    CFRelease(systemName);
    CFRelease(system);
    puts("PASS: regular CoreText usage resolves and round-trips the system font");
    return 0;
}
