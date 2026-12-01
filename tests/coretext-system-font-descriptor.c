/* Copyright (C) 2026 Lubos Dolezel */
/* SwiftUI makes its system fonts from descriptors that name no font: a size and a UI font design trait given to
 * CTFontDescriptorCreateWithAttributesAndOptions(), and a text style with attributes given to
 * CTFontDescriptorCreateWithTextStyleAndAttributes(). CTFontCreateWithFontDescriptor() returned NULL for the first
 * kind and the second did not exist (it aborted). Which font a nameless descriptor matches is Darling's choice (the
 * system UI font); that the font exists and has the size given is the contract. */
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

typedef uint32_t CTFontDescriptorOptions;
extern CTFontDescriptorRef CTFontDescriptorCreateWithAttributesAndOptions(CFDictionaryRef, CTFontDescriptorOptions);
extern CTFontDescriptorRef CTFontDescriptorCreateWithTextStyleAndAttributes(CFStringRef, CFStringRef, CFDictionaryRef);
extern const CFStringRef kCTUIFontTextStyleBody, kCTUIFontTextStyleTitle1, kCTFontContentSizeCategoryL;
extern const CGFloat kCTFontWeightBold;
extern const CFStringRef kCTFontDescriptorTextStyleAttribute;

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

static void testNamelessDescriptor(void) {
    CGFloat sizeValue = 14;
    CFNumberRef size = CFNumberCreate(NULL, kCFNumberCGFloatType, &sizeValue);
    CFStringRef key = kCTFontSizeAttribute;
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, (const void **) &key, (const void **) &size, 1,
                                                    &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(size);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributesAndOptions(attributes, 0x400);
    CFRelease(attributes);
    CHECK(descriptor != NULL);
    CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 0, NULL);
    CHECK(font != NULL);
    if (font != NULL) {
        CHECK(fabs(CTFontGetSize(font) - 14) < 0.001);
        CFRelease(font);
    }
    /* a size given to the call wins over the one in the descriptor */
    font = CTFontCreateWithFontDescriptor(descriptor, 20, NULL);
    CHECK(font != NULL && fabs(CTFontGetSize(font) - 20) < 0.001);
    if (font != NULL)
        CFRelease(font);
    CFRelease(descriptor);

    /* the weight of the traits picks the bold face of the system font */
    CFDictionaryRef bold = traitsWithWeight(kCTFontWeightBold);
    descriptor = CTFontDescriptorCreateWithAttributesAndOptions(bold, 0x400);
    CFRelease(bold);
    font = CTFontCreateWithFontDescriptor(descriptor, 15, NULL);
    CHECK(font != NULL);
    if (font != NULL) {
        CHECK(CTFontGetSymbolicTraits(font) & kCTFontTraitBold);
        CFRelease(font);
    }
    CFRelease(descriptor);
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

int main(void) {
    testNamelessDescriptor();
    testTextStyleWithAttributes();
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
