/* Copyright (C) 2026 Lubos Dolezel */
/* SwiftUI makes its system fonts from descriptors that name no font: a size and a UI font design trait given to
 * CTFontDescriptorCreateWithAttributesAndOptions(), and a text style with attributes given to
 * CTFontDescriptorCreateWithTextStyleAndAttributes(). CTFontCreateWithFontDescriptor() returned NULL for the first
 * kind and the second did not exist (it aborted). The font a nameless descriptor matches is not documented; the
 * choices are the observed behaviour of macOS 26.7.3 (QUIRK, see CoreText/CTFont.m): the design trait picks the system
 * UI font of that design, and a descriptor without one is Helvetica, whatever its size or weight. */
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

typedef uint32_t CTFontDescriptorOptions;
extern CTFontDescriptorRef CTFontDescriptorCreateWithAttributesAndOptions(CFDictionaryRef, CTFontDescriptorOptions);
extern CTFontDescriptorRef CTFontDescriptorCreateWithTextStyleAndAttributes(CFStringRef, CFStringRef, CFDictionaryRef);
extern const CFStringRef kCTUIFontTextStyleBody, kCTUIFontTextStyleCallout, kCTUIFontTextStyleTitle1, kCTFontContentSizeCategoryL;
extern const CGFloat kCTFontWeightBold;
extern const CFStringRef kCTFontDescriptorTextStyleAttribute;
extern const CFStringRef kCTFontUIFontDesignTrait, kCTFontUIFontDesignDefault, kCTFontUIFontDesignRounded,
        kCTFontUIFontDesignMonospaced, kCTFontUIFontDesignSerif;

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CFDictionaryRef traitsWithWeight(CGFloat weight) {
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberCGFloatType, &weight);
    CFStringRef key = kCTFontWeightTrait;
    CFDictionaryRef traits = CFDictionaryCreate(NULL, (const void **) &key, (const void **) &number, 1,
                                                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(number);
    CFStringRef outer = kCTFontTraitsAttribute;
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, (const void **) &outer, (const void **) &traits, 1,
                                                    &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(traits);
    return attributes;
}

static CFStringRef psName(CTFontRef font) {
    return font != NULL ? CTFontCopyPostScriptName(font) : NULL;
}

static int sameFace(CTFontRef a, CTFontRef b) {
    CFStringRef na = psName(a), nb = psName(b);
    int same = na != NULL && nb != NULL && CFEqual(na, nb);
    if (na != NULL)
        CFRelease(na);
    if (nb != NULL)
        CFRelease(nb);
    return same;
}

static CFDictionaryRef designAttributes(CFStringRef design, int hasWeight, CGFloat weight, int hasSize, CGFloat size) {
    CFMutableDictionaryRef traits = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                              &kCFTypeDictionaryValueCallBacks);
    if (design != NULL)
        CFDictionarySetValue(traits, kCTFontUIFontDesignTrait, design);
    if (hasWeight) {
        CFNumberRef number = CFNumberCreate(NULL, kCFNumberCGFloatType, &weight);
        CFDictionarySetValue(traits, kCTFontWeightTrait, number);
        CFRelease(number);
    }
    CFMutableDictionaryRef attributes = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                                  &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(attributes, kCTFontTraitsAttribute, traits);
    CFRelease(traits);
    if (hasSize) {
        CFNumberRef number = CFNumberCreate(NULL, kCFNumberCGFloatType, &size);
        CFDictionarySetValue(attributes, kCTFontSizeAttribute, number);
        CFRelease(number);
    }
    return attributes;
}

static CTFontRef fontOfAttributes(CFDictionaryRef attributes, CGFloat size) {
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributesAndOptions(attributes, 0x400);
    CTFontRef font = descriptor != NULL ? CTFontCreateWithFontDescriptor(descriptor, size, NULL) : NULL;
    if (descriptor != NULL)
        CFRelease(descriptor);
    return font;
}

/* QUIRK test: a descriptor without a name or family, as observed on macOS 26.7.3. */
static void testNamelessDescriptorQuirk(void) {
    CTFontRef helvetica = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
    CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, 12, NULL);
    CTFontRef emphasized = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, 12, NULL);
    /* the system's monospaced font, which has the system font's line metrics, not the user's fixed pitch font */
    CTFontRef fixed = CTFontCreateWithName(CFSTR(".AppleSystemUIFontMonospaced"), 12, NULL);
    CTFontRef serif = CTFontCreateWithName(CFSTR("serif"), 12, NULL);
    CHECK(helvetica != NULL && system != NULL && emphasized != NULL && fixed != NULL && serif != NULL);

    /* a size alone: the size of the descriptor, the face of the default font; a size given to the call wins */
    CFDictionaryRef attributes;
    CGFloat sizeValue = 14;
    CFNumberRef size = CFNumberCreate(NULL, kCFNumberCGFloatType, &sizeValue);
    CFStringRef key = kCTFontSizeAttribute;
    attributes = CFDictionaryCreate(NULL, (const void **) &key, (const void **) &size, 1,
                                    &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(size);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributesAndOptions(attributes, 0x400);
    CFRelease(attributes);
    CHECK(descriptor != NULL);
    CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
    CHECK(font != NULL && fabs(CTFontGetSize(font) - 14) < 0.001 && sameFace(font, helvetica));
    if (font != NULL)
        CFRelease(font);
    font = CTFontCreateWithFontDescriptor(descriptor, 20, NULL);
    CHECK(font != NULL && fabs(CTFontGetSize(font) - 20) < 0.001);
    if (font != NULL)
        CFRelease(font);
    CFRelease(descriptor);

    /* no size at all: 12 points */
    attributes = designAttributes(NULL, 1, kCTFontWeightBold, 0, 0);
    font = fontOfAttributes(attributes, 0);
    CFRelease(attributes);
    CHECK(font != NULL && fabs(CTFontGetSize(font) - 12) < 0.001);
    /* a weight without a design does not change the face */
    CHECK(font != NULL && sameFace(font, helvetica));
    if (font != NULL)
        CFRelease(font);

    /* the design picks the face; no weight is the regular one, a weight of 0.4 the bold one */
    CFStringRef designs[] = { kCTFontUIFontDesignDefault, kCTFontUIFontDesignRounded, kCTFontUIFontDesignMonospaced,
                              kCTFontUIFontDesignSerif };
    CTFontRef regularFaces[] = { system, system, fixed, serif };
    for (int i = 0; i < 4; i++) {
        attributes = designAttributes(designs[i], 0, 0, 1, 15);
        font = fontOfAttributes(attributes, 0);
        CFRelease(attributes);
        CHECK(font != NULL && fabs(CTFontGetSize(font) - 15) < 0.001);
        CHECK(font != NULL && sameFace(font, regularFaces[i]));
        CHECK(font != NULL && !(CTFontGetSymbolicTraits(font) & kCTFontTraitBold));
        if (font != NULL)
            CFRelease(font);
        attributes = designAttributes(designs[i], 1, kCTFontWeightBold, 1, 15);
        font = fontOfAttributes(attributes, 0);
        CFRelease(attributes);
        CHECK(font != NULL && (CTFontGetSymbolicTraits(font) & kCTFontTraitBold));
        if (font != NULL)
            CFRelease(font);
    }
    attributes = designAttributes(kCTFontUIFontDesignDefault, 1, kCTFontWeightBold, 1, 15);
    font = fontOfAttributes(attributes, 0);
    CFRelease(attributes);
    CHECK(font != NULL && sameFace(font, emphasized));
    if (font != NULL)
        CFRelease(font);
    /* the designs differ from each other */
    CHECK(!sameFace(system, fixed) && !sameFace(system, serif));
}

static void testTextStyleWithAttributes(void) {
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithTextStyleAndAttributes(
            kCTUIFontTextStyleTitle1, kCTFontContentSizeCategoryL, NULL);
    CHECK(descriptor != NULL);
    CTFontRef font = descriptor != NULL ? CTFontCreateWithFontDescriptor(descriptor, 0, NULL) : NULL;
    CHECK(font != NULL);
    if (font != NULL) {
        CHECK(fabs(CTFontGetSize(font) - 22) < 0.001);   /* the macOS size of Title1 */
        CFRelease(font);
    }
    if (descriptor != NULL)
        CFRelease(descriptor);

    CFDictionaryRef attributes = traitsWithWeight(kCTFontWeightBold);
    descriptor = CTFontDescriptorCreateWithTextStyleAndAttributes(kCTUIFontTextStyleBody,
                                                                 kCTFontContentSizeCategoryL, attributes);
    CFRelease(attributes);
    CHECK(descriptor != NULL);
    CFTypeRef style = descriptor != NULL ? CTFontDescriptorCopyAttribute(descriptor, kCTFontDescriptorTextStyleAttribute) : NULL;
    CHECK(style != NULL && CFEqual(style, kCTUIFontTextStyleBody));
    if (style != NULL)
        CFRelease(style);
    if (descriptor != NULL)
        CFRelease(descriptor);

    CHECK(CTFontDescriptorCreateWithTextStyleAndAttributes(CFSTR("not a style"), kCTFontContentSizeCategoryL, NULL) == NULL);
}

// The callout style of the Human Interface Guidelines: 12 points on macOS.
static void testCalloutStyle(void) {
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithTextStyleAndAttributes(
            kCTUIFontTextStyleCallout, kCTFontContentSizeCategoryL, NULL);
    CHECK(descriptor != NULL);
    if (descriptor == NULL)
        return;
    CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
    CHECK(font != NULL && CTFontGetSize(font) == 12);
    if (font != NULL)
        CFRelease(font);
    CFRelease(descriptor);
}

int main(void) {
    testCalloutStyle();
    testNamelessDescriptorQuirk();
    testTextStyleWithAttributes();
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
