// Copyright (C) 2027 Lubos Dolezel
// CTFontDescriptorCreateMatchingFontDescriptor() gives the face of a family that is closest to the traits asked for, and
// finds a family that every macOS has also when the family name is mandatory. Observed on macOS 27.3. The names of the
// faces are not compared where other fonts stand in for those of macOS.
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;

static double trait(CTFontDescriptorRef face, CFStringRef key) {
    double value = NAN;
    CFDictionaryRef traits = CTFontDescriptorCopyAttribute(face, kCTFontTraitsAttribute);
    CFNumberRef number = traits ? CFDictionaryGetValue(traits, key) : NULL;
    if (number != NULL)
        CFNumberGetValue(number, kCFNumberDoubleType, &value);
    if (traits != NULL)
        CFRelease(traits);
    return value;
}

static void set(CFMutableDictionaryRef traits, CFStringRef key, double value) {
    if (isnan(value))
        return;
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberDoubleType, &value);
    CFDictionarySetValue(traits, key, number);
    CFRelease(number);
}

// NAN and -1 leave a trait out.
static CTFontDescriptorRef match(CFStringRef family, double weight, double width, double slant, int symbolic) {
    CFMutableDictionaryRef traits = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks,
                                                              &kCFTypeDictionaryValueCallBacks);
    set(traits, kCTFontWeightTrait, weight);
    set(traits, kCTFontWidthTrait, width);
    set(traits, kCTFontSlantTrait, slant);
    set(traits, kCTFontSymbolicTrait, symbolic < 0 ? NAN : symbolic);
    const void *keys[] = {kCTFontFamilyNameAttribute, kCTFontTraitsAttribute}, *values[] = {family, traits};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes(attributes);
    CFSetRef mandatory = CFSetCreate(NULL, keys, 1, &kCFTypeSetCallBacks);
    CTFontDescriptorRef face = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, mandatory);
    CFRelease(mandatory);
    CFRelease(descriptor);
    CFRelease(attributes);
    CFRelease(traits);
    return face;
}

static void expect(CFStringRef family, double weight, double width, double slant, int symbolic, double faceWeight,
                   int slanted) {
    char name[64];
    CFStringGetCString(family, name, sizeof(name), kCFStringEncodingUTF8);
    CTFontDescriptorRef face = match(family, weight, width, slant, symbolic);
    if (face == NULL) {
        printf("FAIL: %s %g %g %g %d: no face\n", name, weight, width, slant, symbolic);
        failures++;
        return;
    }
    double gotWeight = trait(face, kCTFontWeightTrait), gotSlant = trait(face, kCTFontSlantTrait);
    if (!(fabs(gotWeight - faceWeight) < 0.02) || (fabs(gotSlant) > 0.01) != slanted) {
        printf("FAIL: %s %g %g %g %d: weight %g slant %g\n", name, weight, width, slant, symbolic, gotWeight, gotSlant);
        failures++;
    }
    CFRelease(face);
}

int main(void) {
    const CFStringRef families[] = {CFSTR("Helvetica"), CFSTR("Arial"), CFSTR("Times"), CFSTR("Times New Roman"),
                                    CFSTR("Courier"), CFSTR("Courier New")};
    for (int i = 0; i < 6; i++) {
        expect(families[i], 0, 0, 0, -1, 0, 0);
        expect(families[i], 0.4, 0, 0, -1, 0.4, 0);
        expect(families[i], 0, 0, 0.07, -1, 0, 1);
        expect(families[i], 0.4, 0, 0.07, -1, 0.4, 1);
        expect(families[i], NAN, NAN, NAN, -1, 0, 0);
        expect(families[i], NAN, NAN, NAN, kCTFontTraitBold, 0.4, 0);
        expect(families[i], NAN, NAN, NAN, kCTFontTraitItalic, 0, 1);
        expect(families[i], NAN, NAN, NAN, kCTFontTraitBold | kCTFontTraitItalic, 0.4, 1);
        expect(families[i], 0, 0, 0, kCTFontTraitBold, 0, 0); // the number counts
        expect(families[i], 0.1, 0, 0, -1, 0, 0);
        expect(families[i], 0.2, 0, 0, -1, 0, 0); // as far from regular as from bold
        expect(families[i], 0.3, 0, 0, -1, 0.4, 0);
        expect(families[i], -0.1, 0, 0, -1, 0, 0);
        expect(families[i], 1, 0, 0, -1, 0.4, 0);
    }
    expect(CFSTR("Helvetica Neue"), 0, 0, 0, -1, 0, 0);
    expect(CFSTR("Helvetica Neue"), 0.4, 0, 0, -1, 0.4, 0);
    expect(CFSTR(".AppleSystemUIFont"), 0, 0, 0, -1, 0, 0);
    expect(CFSTR(".AppleSystemUIFont"), 0.4, 0, 0, -1, 0.4, 0);

    CTFontDescriptorRef none = match(CFSTR("No Such Family"), 0, 0, 0, -1);
    if (none != NULL) {
        printf("FAIL: a family that does not exist has a face\n");
        failures++;
    }
    if (failures == 0)
        printf("PASS\n");
    return failures != 0;
}
