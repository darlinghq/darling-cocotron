// Tests weight and trait resolution across CTFontCreateWithFontDescriptor,
// CTFontDescriptorCreateCopyWithSymbolicTraits, CTFontDescriptorCreateWithTextStyle,
// +[NSFont systemFontOfSize:weight:], and +[NSFont fontWithDescriptor:size:].
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

extern const CFStringRef kCTFontCSSWeightAttribute;
extern const CGFloat kCTFontWeightRegular;
extern const CGFloat kCTFontWeightLight;
extern const CGFloat kCTFontWeightMedium;
extern const CGFloat kCTFontWeightSemibold;
extern const CGFloat kCTFontWeightBold;
extern const CFStringRef kCTFontUIFontDesignTrait;
extern const CFStringRef kCTFontUIFontDesignDefault;
extern const CFStringRef kCTFontUIFontDesignMonospaced;
extern const CFStringRef kCTFontUIFontDesignSerif;
extern CTFontDescriptorRef CTFontDescriptorCreateWithTextStyle(CFStringRef style, CFStringRef sizeCategory, CFStringRef language);
extern const CFStringRef kCTUIFontTextStyleHeadline;
extern const CFStringRef kCTUIFontTextStyleBody;

static int g_failures;
#define CHECK(cond) do { \
        if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static CGFloat weightOfCTFont(CTFontRef font) {
    CGFloat weight = -1000.0;
    CFDictionaryRef traits = font != NULL ? CTFontCopyTraits(font) : NULL;
    CFNumberRef num = traits != NULL ? CFDictionaryGetValue(traits, kCTFontWeightTrait) : NULL;
    if (num != NULL)
        CFNumberGetValue(num, kCFNumberCGFloatType, &weight);
    if (traits != NULL)
        CFRelease(traits);
    return weight;
}

static BOOL samePSName(CTFontRef a, CTFontRef b) {
    if (a == NULL || b == NULL)
        return NO;
    CFStringRef na = CTFontCopyPostScriptName(a);
    CFStringRef nb = CTFontCopyPostScriptName(b);
    BOOL same = na != NULL && nb != NULL && CFEqual(na, nb);
    if (na != NULL)
        CFRelease(na);
    if (nb != NULL)
        CFRelease(nb);
    return same;
}

static CTFontRef createFontWithFamilyAndWeight(CFStringRef family, CGFloat weight, CGFloat size) {
    NSDictionary *traits = [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: weight]
                                                       forKey: (NSString *) kCTFontWeightTrait];
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
            (id) family, (NSString *) kCTFontFamilyNameAttribute,
            traits, (NSString *) kCTFontTraitsAttribute,
            nil];
    CTFontDescriptorRef desc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attrs);
    CTFontRef font = desc != NULL ? CTFontCreateWithFontDescriptor(desc, size, NULL) : NULL;
    if (desc != NULL)
        CFRelease(desc);
    return font;
}

static NSString *findMultiWeightFamily(void) {
    CFArrayRef families = CTFontManagerCopyAvailableFontFamilyNames();
    NSString *found = nil;
    for (CFIndex i = 0; families != NULL && i < CFArrayGetCount(families); i++) {
        CFStringRef family = (CFStringRef) CFArrayGetValueAtIndex(families, i);
        CTFontRef reg = createFontWithFamilyAndWeight(family, kCTFontWeightRegular, 14);
        CTFontRef bold = createFontWithFamilyAndWeight(family, kCTFontWeightBold, 14);
        if (reg != NULL && bold != NULL &&
            !(CTFontGetSymbolicTraits(reg) & kCTFontTraitBold) &&
            (CTFontGetSymbolicTraits(bold) & kCTFontTraitBold) &&
            weightOfCTFont(bold) > weightOfCTFont(reg) + 0.1) {
            found = [[(NSString *) family retain] autorelease];
        }
        if (reg != NULL)
            CFRelease(reg);
        if (bold != NULL)
            CFRelease(bold);
        if (found != nil)
            break;
    }
    if (families != NULL)
        CFRelease(families);
    return found;
}

int main(void) {
    @autoreleasepool {
        // 1. CTFontCreateWithFontDescriptor with kCTFontWeightTrait on Helvetica.
        CTFontRef helvReg = createFontWithFamilyAndWeight(CFSTR("Helvetica"), kCTFontWeightRegular, 14);
        CTFontRef helvBold = createFontWithFamilyAndWeight(CFSTR("Helvetica"), kCTFontWeightBold, 14);
        CHECK(helvReg != NULL && helvBold != NULL);
        CHECK(!(CTFontGetSymbolicTraits(helvReg) & kCTFontTraitBold));
        CHECK((CTFontGetSymbolicTraits(helvBold) & kCTFontTraitBold) != 0);
        CHECK(weightOfCTFont(helvBold) > weightOfCTFont(helvReg) + 0.1);
        CHECK(!samePSName(helvReg, helvBold));
        if (helvReg != NULL)
            CFRelease(helvReg);
        if (helvBold != NULL)
            CFRelease(helvBold);

        // 2. CTFontCreateWithFontDescriptor with kCTFontNameAttribute + kCTFontTraitBold.
        NSDictionary *boldTraitDict = [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedInt: kCTFontTraitBold]
                                                                  forKey: (NSString *) kCTFontSymbolicTrait];
        NSDictionary *nameAndBoldAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                @"Helvetica", (NSString *) kCTFontNameAttribute,
                boldTraitDict, (NSString *) kCTFontTraitsAttribute,
                nil];
        CTFontDescriptorRef nameAndBoldDesc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) nameAndBoldAttrs);
        CTFontRef nameAndBoldFont = nameAndBoldDesc != NULL ? CTFontCreateWithFontDescriptor(nameAndBoldDesc, 15, NULL) : NULL;
        CHECK(nameAndBoldFont != NULL);
        CHECK((CTFontGetSymbolicTraits(nameAndBoldFont) & kCTFontTraitBold) != 0);
        CHECK(fabs(CTFontGetSize(nameAndBoldFont) - 15.0) < 0.001);
        if (nameAndBoldDesc != NULL)
            CFRelease(nameAndBoldDesc);
        if (nameAndBoldFont != NULL)
            CFRelease(nameAndBoldFont);

        // 3. CTFontCreateWithFontDescriptor with kCTFontCSSWeightAttribute (400 vs 700).
        NSDictionary *cssRegAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                @"Helvetica", (NSString *) kCTFontFamilyNameAttribute,
                [NSNumber numberWithDouble: 400.0], (NSString *) kCTFontCSSWeightAttribute,
                nil];
        NSDictionary *cssBoldAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                @"Helvetica", (NSString *) kCTFontFamilyNameAttribute,
                [NSNumber numberWithDouble: 700.0], (NSString *) kCTFontCSSWeightAttribute,
                nil];
        CTFontDescriptorRef cssRegDesc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) cssRegAttrs);
        CTFontDescriptorRef cssBoldDesc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) cssBoldAttrs);
        CTFontRef cssRegFont = CTFontCreateWithFontDescriptor(cssRegDesc, 14, NULL);
        CTFontRef cssBoldFont = CTFontCreateWithFontDescriptor(cssBoldDesc, 14, NULL);
        CHECK(cssRegFont != NULL && cssBoldFont != NULL);
        CHECK(!(CTFontGetSymbolicTraits(cssRegFont) & kCTFontTraitBold));
        CHECK((CTFontGetSymbolicTraits(cssBoldFont) & kCTFontTraitBold) != 0);
        CHECK(weightOfCTFont(cssBoldFont) > weightOfCTFont(cssRegFont) + 0.1);
        CFRelease(cssRegDesc);
        CFRelease(cssBoldDesc);
        CFRelease(cssRegFont);
        CFRelease(cssBoldFont);

        // 4. Multi-weight installed family check if present.
        NSString *multiFamily = findMultiWeightFamily();
        if (multiFamily != nil) {
            CTFontRef fReg = createFontWithFamilyAndWeight((CFStringRef) multiFamily, kCTFontWeightRegular, 14);
            CTFontRef fBold = createFontWithFamilyAndWeight((CFStringRef) multiFamily, kCTFontWeightBold, 14);
            CHECK(fReg != NULL && fBold != NULL);
            CHECK(!(CTFontGetSymbolicTraits(fReg) & kCTFontTraitBold));
            CHECK((CTFontGetSymbolicTraits(fBold) & kCTFontTraitBold) != 0);
            if (fReg != NULL)
                CFRelease(fReg);
            if (fBold != NULL)
                CFRelease(fBold);
        }

        // 5. CTFontDescriptorCreateCopyWithSymbolicTraits updates weight and CSS weight attributes.
        NSDictionary *baseCssAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                @"Helvetica", (NSString *) kCTFontNameAttribute,
                [NSNumber numberWithDouble: 400.0], (NSString *) kCTFontCSSWeightAttribute,
                nil];
        CTFontDescriptorRef baseDesc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) baseCssAttrs);
        CTFontDescriptorRef toggledBold = CTFontDescriptorCreateCopyWithSymbolicTraits(
                baseDesc, kCTFontTraitBold, kCTFontTraitBold);
        CHECK((CTFontDescriptorGetSymbolicTraits(toggledBold) & kCTFontTraitBold) != 0);
        NSDictionary *toggledTraits = [(NSDictionary *) CTFontDescriptorCopyAttribute(toggledBold, kCTFontTraitsAttribute) autorelease];
        NSNumber *toggledWeight = [toggledTraits objectForKey: (NSString *) kCTFontWeightTrait];
        NSNumber *toggledCSS = [(NSNumber *) CTFontDescriptorCopyAttribute(toggledBold, kCTFontCSSWeightAttribute) autorelease];
        CHECK(toggledWeight != nil && fabs([toggledWeight doubleValue] - kCTFontWeightBold) < 1e-4);
        CHECK(toggledCSS != nil && fabs([toggledCSS doubleValue] - 700.0) < 1.0);
        CTFontRef toggledBoldFont = CTFontCreateWithFontDescriptor(toggledBold, 14, NULL);
        CHECK(toggledBoldFont != NULL && (CTFontGetSymbolicTraits(toggledBoldFont) & kCTFontTraitBold) != 0);
        if (toggledBoldFont != NULL)
            CFRelease(toggledBoldFont);

        CTFontDescriptorRef toggledClear = CTFontDescriptorCreateCopyWithSymbolicTraits(
                toggledBold, 0, kCTFontTraitBold);
        CHECK(!(CTFontDescriptorGetSymbolicTraits(toggledClear) & kCTFontTraitBold));
        NSDictionary *clearedTraits = [(NSDictionary *) CTFontDescriptorCopyAttribute(toggledClear, kCTFontTraitsAttribute) autorelease];
        NSNumber *clearedWeight = [clearedTraits objectForKey: (NSString *) kCTFontWeightTrait];
        NSNumber *clearedCSS = [(NSNumber *) CTFontDescriptorCopyAttribute(toggledClear, kCTFontCSSWeightAttribute) autorelease];
        CHECK(clearedWeight != nil && fabs([clearedWeight doubleValue] - kCTFontWeightRegular) < 1e-4);
        CHECK(clearedCSS != nil && fabs([clearedCSS doubleValue] - 400.0) < 1.0);
        CTFontRef clearedFont = CTFontCreateWithFontDescriptor(toggledClear, 14, NULL);
        CHECK(clearedFont != NULL && !(CTFontGetSymbolicTraits(clearedFont) & kCTFontTraitBold));
        if (clearedFont != NULL)
            CFRelease(clearedFont);
        CFRelease(toggledClear);
        CFRelease(toggledBold);
        CFRelease(baseDesc);

        // 6. UI font design + weight in nameless descriptor, and text styles.
        NSDictionary *uiBoldTraits = [NSDictionary dictionaryWithObjectsAndKeys:
                (id) kCTFontUIFontDesignDefault, (NSString *) kCTFontUIFontDesignTrait,
                [NSNumber numberWithDouble: kCTFontWeightBold], (NSString *) kCTFontWeightTrait,
                nil];
        CTFontDescriptorRef uiBoldDesc = CTFontDescriptorCreateWithAttributes(
                (CFDictionaryRef) [NSDictionary dictionaryWithObject: uiBoldTraits
                                                              forKey: (NSString *) kCTFontTraitsAttribute]);
        CTFontRef uiBoldFont = CTFontCreateWithFontDescriptor(uiBoldDesc, 16, NULL);
        CHECK(uiBoldFont != NULL && (CTFontGetSymbolicTraits(uiBoldFont) & kCTFontTraitBold) != 0);
        CFRelease(uiBoldDesc);
        if (uiBoldFont != NULL)
            CFRelease(uiBoldFont);

        CTFontDescriptorRef headlineDesc = CTFontDescriptorCreateWithTextStyle(kCTUIFontTextStyleHeadline, NULL, NULL);
        CTFontDescriptorRef bodyDesc = CTFontDescriptorCreateWithTextStyle(kCTUIFontTextStyleBody, NULL, NULL);
        CHECK(headlineDesc != NULL && bodyDesc != NULL);
        CTFontRef headlineFont = CTFontCreateWithFontDescriptor(headlineDesc, 0, NULL);
        CTFontRef bodyFont = CTFontCreateWithFontDescriptor(bodyDesc, 0, NULL);
        CHECK(headlineFont != NULL && (CTFontGetSymbolicTraits(headlineFont) & kCTFontTraitBold) != 0);
        CHECK(bodyFont != NULL && !(CTFontGetSymbolicTraits(bodyFont) & kCTFontTraitBold));
        if (headlineFont != NULL)
            CFRelease(headlineFont);
        if (bodyFont != NULL)
            CFRelease(bodyFont);
        if (headlineDesc != NULL)
            CFRelease(headlineDesc);
        if (bodyDesc != NULL)
            CFRelease(bodyDesc);

        // 7. NSFont +systemFontOfSize:weight: and +monospacedSystemFontOfSize:weight:.
        NSFont *sysReg = [NSFont systemFontOfSize: 15 weight: NSFontWeightRegular];
        NSFont *sysSemi = [NSFont systemFontOfSize: 15 weight: NSFontWeightSemibold];
        NSFont *sysBold = [NSFont systemFontOfSize: 15 weight: NSFontWeightBold];
        NSFont *sysLight = [NSFont systemFontOfSize: 15 weight: NSFontWeightLight];
        CHECK(sysReg != nil && fabs([sysReg pointSize] - 15.0) < 0.001);
        CHECK(sysSemi != nil && fabs([sysSemi pointSize] - 15.0) < 0.001);
        CHECK(sysBold != nil && fabs([sysBold pointSize] - 15.0) < 0.001);
        CHECK(sysLight != nil && fabs([sysLight pointSize] - 15.0) < 0.001);
        CHECK(!(CTFontGetSymbolicTraits((CTFontRef) sysReg) & kCTFontTraitBold));
        CHECK((CTFontGetSymbolicTraits((CTFontRef) sysSemi) & kCTFontTraitBold) != 0);
        CHECK((CTFontGetSymbolicTraits((CTFontRef) sysBold) & kCTFontTraitBold) != 0);
        CHECK(weightOfCTFont((CTFontRef) sysBold) > weightOfCTFont((CTFontRef) sysReg) + 0.1);

        NSFont *monoBold = [NSFont monospacedSystemFontOfSize: 14 weight: NSFontWeightBold];
        CHECK(monoBold != nil && fabs([monoBold pointSize] - 14.0) < 0.001);
        CHECK((CTFontGetSymbolicTraits((CTFontRef) monoBold) & kCTFontTraitBold) != 0);
        CHECK((CTFontGetSymbolicTraits((CTFontRef) monoBold) & kCTFontTraitMonoSpace) != 0);

        // 8. NSFont +fontWithDescriptor:size: honors weight and symbolic traits and size fallback.
        NSDictionary *nsBoldTraits = [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: NSFontWeightBold]
                                                                 forKey: NSFontWeightTrait];
        NSFontDescriptor *nsBoldDesc = [NSFontDescriptor fontDescriptorWithFontAttributes:
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Helvetica", NSFontFamilyAttribute,
                        nsBoldTraits, NSFontTraitsAttribute,
                        [NSNumber numberWithDouble: 18.0], NSFontSizeAttribute,
                        nil]];
        NSFont *nsBoldFont = [NSFont fontWithDescriptor: nsBoldDesc size: 16];
        CHECK(nsBoldFont != nil && fabs([nsBoldFont pointSize] - 16.0) < 0.001);
        CHECK((CTFontGetSymbolicTraits((CTFontRef) nsBoldFont) & kCTFontTraitBold) != 0);

        NSFont *nsSizedFromDesc = [NSFont fontWithDescriptor: nsBoldDesc size: 0];
        CHECK(nsSizedFromDesc != nil && fabs([nsSizedFromDesc pointSize] - 18.0) < 0.001);
        CHECK((CTFontGetSymbolicTraits((CTFontRef) nsSizedFromDesc) & kCTFontTraitBold) != 0);

        NSFontDescriptor *nsRegDesc = [NSFontDescriptor fontDescriptorWithFontAttributes:
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Helvetica", NSFontFamilyAttribute,
                        [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: NSFontWeightRegular]
                                                    forKey: NSFontWeightTrait], NSFontTraitsAttribute,
                        nil]];
        NSFont *nsRegFont = [NSFont fontWithDescriptor: nsRegDesc size: 16];
        CHECK(nsRegFont != nil && fabs([nsRegFont pointSize] - 16.0) < 0.001);
        CHECK(!(CTFontGetSymbolicTraits((CTFontRef) nsRegFont) & kCTFontTraitBold));
        CHECK([NSFont fontWithDescriptor: nil size: 12] == nil);

        // 9. Clearing bold from CSS weight 700 without initial symbolic trait, and preserving heavier weights.
        CTFontDescriptorRef cssOnlyBold = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Helvetica", (NSString *) kCTFontFamilyNameAttribute,
                        [NSNumber numberWithDouble: 700.0], (NSString *) kCTFontCSSWeightAttribute,
                        nil]);
        CTFontDescriptorRef cssCleared = CTFontDescriptorCreateCopyWithSymbolicTraits(cssOnlyBold, 0, kCTFontTraitBold);
        CTFontRef cssClearedFont = CTFontCreateWithFontDescriptor(cssCleared, 14, NULL);
        CHECK(cssClearedFont != NULL && !(CTFontGetSymbolicTraits(cssClearedFont) & kCTFontTraitBold));
        if (cssClearedFont != NULL)
            CFRelease(cssClearedFont);
        CFRelease(cssCleared);
        CFRelease(cssOnlyBold);

        CTFontDescriptorRef heavyDesc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Helvetica", (NSString *) kCTFontFamilyNameAttribute,
                        [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: 0.56]
                                                    forKey: (NSString *) kCTFontWeightTrait],
                        (NSString *) kCTFontTraitsAttribute,
                        nil]);
        CTFontDescriptorRef heavyWithBold = CTFontDescriptorCreateCopyWithSymbolicTraits(
                heavyDesc, kCTFontTraitBold, kCTFontTraitBold);
        NSDictionary *heavyTraits = [(NSDictionary *) CTFontDescriptorCopyAttribute(heavyWithBold, kCTFontTraitsAttribute) autorelease];
        NSNumber *heavyWeight = [heavyTraits objectForKey: (NSString *) kCTFontWeightTrait];
        CHECK(heavyWeight != nil && [heavyWeight doubleValue] > 0.5);
        CFRelease(heavyWithBold);
        CFRelease(heavyDesc);

        // 10. NSFontDescriptor -fontDescriptorWithFamily:, -fontDescriptorWithFace:, family-only bold clearing, negative size.
        NSFontDescriptor *helvDesc = [[NSFont fontWithName: @"Helvetica" size: 12] fontDescriptor];
        NSFontDescriptor *switchedFamily = [helvDesc fontDescriptorWithFamily: @"Courier"];
        NSFont *courierFromDesc = [NSFont fontWithDescriptor: switchedFamily size: 14];
        CHECK(courierFromDesc != nil);
        // The family switch gives what the family name gives on its own (a fixed-pitch face where the installed
        // stand-in for Courier is flagged as one; not every installed monospace family is).
        NSFont *courierByName = [NSFont fontWithName: @"Courier" size: 14];
        CHECK(courierByName != nil && [[courierFromDesc familyName] isEqualToString: [courierByName familyName]]);
        CHECK((CTFontGetSymbolicTraits((CTFontRef) courierFromDesc) & kCTFontTraitMonoSpace) ==
              (CTFontGetSymbolicTraits((CTFontRef) courierByName) & kCTFontTraitMonoSpace));

        NSFontDescriptor *facedBold = [helvDesc fontDescriptorWithFace: @"Bold"];
        NSFont *helvFaceBold = [NSFont fontWithDescriptor: facedBold size: 14];
        CHECK(helvFaceBold != nil && (CTFontGetSymbolicTraits((CTFontRef) helvFaceBold) & kCTFontTraitBold) != 0);

        NSFontDescriptor *familyBoldThenClear = [[NSFontDescriptor fontDescriptorWithFontAttributes:
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Helvetica", NSFontFamilyAttribute,
                        [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: NSFontWeightBold]
                                                    forKey: NSFontWeightTrait], NSFontTraitsAttribute,
                        nil]] fontDescriptorWithSymbolicTraits: 0];
        NSFont *familyClearedFont = [NSFont fontWithDescriptor: familyBoldThenClear size: 14];
        CHECK(familyClearedFont != nil && !(CTFontGetSymbolicTraits((CTFontRef) familyClearedFont) & kCTFontTraitBold));

        NSFontDescriptor *negSizeDesc = [NSFontDescriptor fontDescriptorWithFontAttributes:
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Helvetica", NSFontFamilyAttribute,
                        [NSNumber numberWithDouble: -5.0], NSFontSizeAttribute,
                        nil]];
        NSFont *negSizeFont = [NSFont fontWithDescriptor: negSizeDesc size: 0];
        CHECK(negSizeFont != nil && fabs([negSizeFont pointSize] - 12.0) < 0.001);

        // 11. Vertical trait survives kCTFontVariationAttribute and malformed non-string name does not crash.
        CTFontDescriptorRef vertVarDesc = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)
                [NSDictionary dictionaryWithObjectsAndKeys:
                        @"Adwaita Sans", (NSString *) kCTFontFamilyNameAttribute,
                        [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedInt: kCTFontTraitVertical]
                                                    forKey: (NSString *) kCTFontSymbolicTrait],
                        (NSString *) kCTFontTraitsAttribute,
                        [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: 700.0]
                                                    forKey: [NSNumber numberWithUnsignedInt: 0x77676874]],
                        (NSString *) kCTFontVariationAttribute,
                        nil]);
        CTFontRef vertVarFont = CTFontCreateWithFontDescriptor(vertVarDesc, 14, NULL);
        CHECK(vertVarFont != NULL && (CTFontGetSymbolicTraits(vertVarFont) & kCTFontTraitVertical) != 0);
        if (vertVarFont != NULL)
            CFRelease(vertVarFont);
        CFRelease(vertVarDesc);

        CTFontDescriptorRef nonStringName = CTFontDescriptorCreateWithAttributes((CFDictionaryRef)
                [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 42]
                                            forKey: (NSString *) kCTFontNameAttribute]);
        CTFontRef safeFont = CTFontCreateWithFontDescriptor(nonStringName, 14, NULL);
        CHECK(safeFont != NULL);
        if (safeFont != NULL)
            CFRelease(safeFont);
        CFRelease(nonStringName);
    }
    if (g_failures) {
        printf("%d failure(s)\n", g_failures);
        return 1;
    }
    printf("ok\n");
    return 0;
}
