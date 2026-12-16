/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// -[NSFont fontWithSize:] returns a font with the requested pointSize while
// preserving face/weight/variations/data-provider backing/CoreText attributes,
// and normalizes non-positive/NaN sizes to the receiver's current pointSize
// (including on non-12pt fonts, NaN/zero matrix fonts, screen fonts, and
// toll-free bridged CTFontRef instances). No display needed. No ARC.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expectTrue(BOOL cond, const char *label, const char *detail) {
    printf("%s %s%s%s\n", cond ? "PASS" : "FAIL", label, detail ? ": " : "", detail ? detail : "");
    failures += !cond;
}

static void checkDouble(double got, double expected, double tol, const char *label) {
    BOOL ok = isfinite(got) && fabs(got - expected) <= tol;
    printf("%s %s: %g, expected %g\n", ok ? "PASS" : "FAIL", label, got, expected);
    failures += !ok;
}

static CFDataRef copyFileData(CFURLRef url) {
    if (url == NULL)
        return NULL;
    char path[1024];
    if (!CFURLGetFileSystemRepresentation(url, YES, (UInt8 *) path, sizeof(path)))
        return NULL;
    FILE *fp = fopen(path, "rb");
    if (!fp)
        return NULL;
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    UInt8 buf[65536];
    size_t n;
    while ((n = fread(buf, 1, sizeof(buf), fp)) > 0)
        CFDataAppendBytes(data, buf, (CFIndex) n);
    fclose(fp);
    if (CFDataGetLength(data) == 0) {
        CFRelease(data);
        return NULL;
    }
    return data;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        // 1. Named font sizing + same-size identity
        NSFont *helv = [NSFont fontWithName: @"Helvetica" size: 12];
        expectTrue(helv != nil, "named Helvetica 12 non-nil", NULL);

        NSFont *helv18 = [helv fontWithSize: 18];
        expectTrue(helv18 != nil, "named fontWithSize:18 non-nil", NULL);
        checkDouble(helv18 ? [helv18 pointSize] : -1, 18.0, 1e-6, "named fontWithSize:18 pointSize");
        expectTrue([[helv18 fontName] isEqualToString: [helv fontName]], "named fontWithSize:18 preserves fontName",
                   [[helv18 fontName] UTF8String]);

        NSFont *helv95 = [helv fontWithSize: 9.5];
        checkDouble(helv95 ? [helv95 pointSize] : -1, 9.5, 1e-6, "named fontWithSize:9.5 pointSize");

        NSFont *helvSame = [helv fontWithSize: 12];
        expectTrue(helvSame == helv, "named fontWithSize:12 returns self", NULL);
        checkDouble(helvSame ? [helvSame pointSize] : -1, 12.0, 1e-6, "named fontWithSize:12 pointSize");

        // 2. Non-positive and NaN sizes preserve receiver's non-12pt size + identity
        NSFont *helv18Zero = [helv18 fontWithSize: 0];
        expectTrue(helv18Zero == helv18, "helv18 fontWithSize:0 returns self", NULL);
        checkDouble(helv18Zero ? [helv18Zero pointSize] : -1, 18.0, 1e-6, "helv18 fontWithSize:0 keeps 18");

        NSFont *helv18Neg = [helv18 fontWithSize: -3];
        expectTrue(helv18Neg == helv18, "helv18 fontWithSize:-3 returns self", NULL);
        checkDouble(helv18Neg ? [helv18Neg pointSize] : -1, 18.0, 1e-6, "helv18 fontWithSize:-3 keeps 18");

        NSFont *helv18Nan = [helv18 fontWithSize: NAN];
        expectTrue(helv18Nan == helv18, "helv18 fontWithSize:NAN returns self", NULL);
        checkDouble(helv18Nan ? [helv18Nan pointSize] : -1, 18.0, 1e-6, "helv18 fontWithSize:NAN keeps 18");

        // NaN and zero/negative matrix fonts keep their non-positive / NaN pointSize
        const CGFloat nanMat[6] = { NAN, 0, 0, NAN, 0, 0 };
        NSFont *nanFont = [NSFont fontWithName: @"Helvetica" matrix: nanMat];
        expectTrue(nanFont != nil && isnan([nanFont pointSize]), "matrix NAN font created", NULL);
        NSFont *nanZero = [nanFont fontWithSize: 0];
        expectTrue(nanZero == nanFont && isnan([nanZero pointSize]), "nanFont fontWithSize:0 returns self with NAN", NULL);
        NSFont *nanNeg = [nanFont fontWithSize: -5];
        expectTrue(nanNeg == nanFont && isnan([nanNeg pointSize]), "nanFont fontWithSize:-5 returns self with NAN", NULL);
        NSFont *nanNan = [nanFont fontWithSize: NAN];
        expectTrue(nanNan == nanFont && isnan([nanNan pointSize]), "nanFont fontWithSize:NAN returns self with NAN", NULL);

        const CGFloat zeroMat[6] = { 0, 0, 0, 0, 0, 0 };
        NSFont *zeroFont = [NSFont fontWithName: @"Helvetica" matrix: zeroMat];
        expectTrue(zeroFont != nil && [zeroFont pointSize] == 0, "matrix zero font created", NULL);
        NSFont *zeroScr = [zeroFont screenFont];
        NSFont *zeroScrResized = [zeroScr fontWithSize: 0];
        expectTrue(zeroScrResized != nil && zeroScrResized != zeroScr, "zero screen fontWithSize:0 unwraps", NULL);
        checkDouble(zeroScrResized ? [zeroScrResized pointSize] : -1, 0.0, 1e-6,
                    "zero screen fontWithSize:0 keeps 0 (not 12)");
        expectTrue([zeroScrResized renderingMode] == NSFontAntialiasedRenderingMode,
                   "zero screen fontWithSize:0 renderingMode is Antialiased", NULL);

        // 3. System font and bold weighted system font
        NSFont *sys13 = [NSFont systemFontOfSize: 13];
        expectTrue(sys13 != nil, "systemFontOfSize:13 non-nil", NULL);
        NSFont *sys20 = [sys13 fontWithSize: 20];
        expectTrue(sys20 != nil, "system fontWithSize:20 non-nil", NULL);
        checkDouble(sys20 ? [sys20 pointSize] : -1, 20.0, 1e-6, "system fontWithSize:20 pointSize");
        expectTrue([[sys20 fontName] isEqualToString: [sys13 fontName]], "system fontWithSize:20 preserves fontName",
                   [[sys20 fontName] UTF8String]);

        NSFont *sysBold13 = [NSFont systemFontOfSize: 13 weight: NSFontWeightBold];
        expectTrue(sysBold13 != nil, "systemFontOfSize:13 weight:Bold non-nil", NULL);
        NSDictionary *origTraits = [(NSDictionary *) CTFontCopyTraits((CTFontRef) sysBold13) autorelease];
        double origWeight = [[origTraits objectForKey: (id) kCTFontWeightTrait] doubleValue];
        unsigned int origSym = [[origTraits objectForKey: (id) kCTFontSymbolicTrait] unsignedIntValue];

        NSFont *sysBold20 = [sysBold13 fontWithSize: 20];
        expectTrue(sysBold20 != nil, "weighted bold system fontWithSize:20 non-nil", NULL);
        checkDouble(sysBold20 ? [sysBold20 pointSize] : -1, 20.0, 1e-6, "weighted bold fontWithSize:20 pointSize");
        expectTrue([[sysBold20 fontName] isEqualToString: [sysBold13 fontName]],
                   "weighted bold fontWithSize:20 preserves fontName", [[sysBold20 fontName] UTF8String]);
        NSDictionary *newTraits = [(NSDictionary *) CTFontCopyTraits((CTFontRef) sysBold20) autorelease];
        double newWeight = [[newTraits objectForKey: (id) kCTFontWeightTrait] doubleValue];
        unsigned int newSym = [[newTraits objectForKey: (id) kCTFontSymbolicTrait] unsignedIntValue];
        checkDouble(newWeight, origWeight, 0.05, "weighted bold fontWithSize:20 preserves CTFont weight");
        expectTrue((newSym & kCTFontTraitBold) == (origSym & kCTFontTraitBold),
                   "weighted bold fontWithSize:20 preserves bold symbolic trait", NULL);

        // 4. Screen font (both new size and same size / <=0 reset to non-screen antialiased font)
        NSFont *scr12 = [helv screenFont];
        expectTrue(scr12 != nil, "screenFont non-nil", NULL);
        NSFont *scr16 = [scr12 fontWithSize: 16];
        expectTrue(scr16 != nil, "screen fontWithSize:16 non-nil", NULL);
        checkDouble(scr16 ? [scr16 pointSize] : -1, 16.0, 1e-6, "screen fontWithSize:16 pointSize");
        expectTrue([scr16 renderingMode] == NSFontAntialiasedRenderingMode,
                   "screen fontWithSize:16 renderingMode is Antialiased", NULL);

        NSFont *scrSame = [scr12 fontWithSize: 12];
        expectTrue(scrSame != nil && scrSame != scr12, "screen fontWithSize:12 returns non-screen copy", NULL);
        checkDouble(scrSame ? [scrSame pointSize] : -1, 12.0, 1e-6, "screen fontWithSize:12 pointSize");
        expectTrue([scrSame renderingMode] == NSFontAntialiasedRenderingMode,
                   "screen fontWithSize:12 renderingMode is Antialiased", NULL);

        NSFont *scr18Zero = [[helv18 screenFont] fontWithSize: 0];
        expectTrue(scr18Zero != nil, "18pt screen fontWithSize:0 non-nil", NULL);
        checkDouble(scr18Zero ? [scr18Zero pointSize] : -1, 18.0, 1e-6, "18pt screen fontWithSize:0 pointSize");
        expectTrue([scr18Zero renderingMode] == NSFontAntialiasedRenderingMode,
                   "18pt screen fontWithSize:0 renderingMode is Antialiased", NULL);

        // 5. Toll-free bridged CTFontRef forwarding via KTFont(NSFontMessages)
        CTFontRef ct = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        expectTrue(ct != NULL, "CTFontCreateWithName Helvetica non-null", NULL);
        NSFont *ct18 = [(NSFont *) ct fontWithSize: 18];
        expectTrue(ct18 != nil, "toll-free CTFont fontWithSize:18 non-nil", NULL);
        checkDouble(ct18 ? [ct18 pointSize] : -1, 18.0, 1e-6, "toll-free CTFont fontWithSize:18 pointSize");
        expectTrue([[ct18 fontName] isEqualToString: [(NSFont *) ct fontName]],
                   "toll-free CTFont fontWithSize:18 preserves fontName", [[ct18 fontName] UTF8String]);
        if (ct)
            CFRelease(ct);

        // 6. Unregistered data-provider CTFontRef + cascade list + vertical trait
        CTFontCollectionRef col6 = CTFontCollectionCreateFromAvailableFonts(NULL);
        CFArrayRef faces6 = col6 ? CTFontCollectionCreateMatchingFontDescriptors(col6) : NULL;
        if (col6) CFRelease(col6);
        CFDataRef fontData = NULL;
        if (faces6 != NULL) {
            for (CFIndex i = 0; i < CFArrayGetCount(faces6) && fontData == NULL; i++) {
                CTFontDescriptorRef face = (CTFontDescriptorRef) CFArrayGetValueAtIndex(faces6, i);
                CFURLRef url = CTFontDescriptorCopyAttribute(face, kCTFontURLAttribute);
                fontData = copyFileData(url);
                if (url) CFRelease(url);
            }
            CFRelease(faces6);
        }
        if (fontData != NULL) {
            CTFontDescriptorRef dataDesc = CTFontManagerCreateFontDescriptorFromData(fontData);
            CFRelease(fontData);
            CTFontDescriptorRef fallbacks[1] = {
                CTFontDescriptorCreateWithNameAndSize(CFSTR("Courier"), 14)
            };
            CFArrayRef cascade = CFArrayCreate(NULL, (const void **) fallbacks, 1, &kCFTypeArrayCallBacks);
            if (fallbacks[0]) CFRelease(fallbacks[0]);
            NSDictionary *extraAttrs = @{ (id) kCTFontCascadeListAttribute: (id) cascade };
            CTFontDescriptorRef attrDesc = dataDesc ? CTFontDescriptorCreateCopyWithAttributes(dataDesc, (CFDictionaryRef) extraAttrs) : NULL;
            if (cascade) CFRelease(cascade);
            if (dataDesc) CFRelease(dataDesc);

            CTFontRef dataBase = attrDesc ? CTFontCreateWithFontDescriptor(attrDesc, 14, NULL) : NULL;
            if (attrDesc) CFRelease(attrDesc);
            CTFontRef dataVert = dataBase ? CTFontCreateCopyWithSymbolicTraits(dataBase, 14, NULL, kCTFontTraitVertical, kCTFontTraitVertical) : NULL;
            if (dataBase) CFRelease(dataBase);
            if (dataVert != NULL) {
                NSFont *resized = [(NSFont *) dataVert fontWithSize: 22];
                expectTrue(resized != nil, "data-provider vertical CTFont fontWithSize:22 non-nil", NULL);
                checkDouble(resized ? [resized pointSize] : -1, 22.0, 1e-6, "data-provider CTFont fontWithSize:22 pointSize");
                CGFontRef origCG = CTFontCopyGraphicsFont(dataVert, NULL);
                CGFontRef newCG = resized ? CTFontCopyGraphicsFont((CTFontRef) resized, NULL) : NULL;
                CFStringRef origPS = origCG ? CGFontCopyPostScriptName(origCG) : NULL;
                CFStringRef newPS = newCG ? CGFontCopyPostScriptName(newCG) : NULL;
                expectTrue(origPS != NULL && newPS != NULL && CFEqual(origPS, newPS),
                           "data-provider fontWithSize:22 preserves underlying CGFont PS name", NULL);
                if (origPS) CFRelease(origPS);
                if (newPS) CFRelease(newPS);
                if (origCG) CFRelease(origCG);
                if (newCG) CFRelease(newCG);

                CFArrayRef gotCascade = resized ? CTFontCopyAttribute((CTFontRef) resized, kCTFontCascadeListAttribute) : NULL;
                expectTrue(gotCascade != NULL && CFArrayGetCount(gotCascade) == 1,
                           "data-provider fontWithSize:22 preserves cascade list", NULL);
                if (gotCascade) CFRelease(gotCascade);

                CTFontSymbolicTraits gotSym = resized ? CTFontGetSymbolicTraits((CTFontRef) resized) : 0;
                expectTrue((gotSym & kCTFontTraitVertical) != 0,
                           "data-provider fontWithSize:22 preserves vertical trait", NULL);
                CFRelease(dataVert);
            } else {
                printf("SKIP could not build data-provider vertical font\n");
            }
        } else {
            printf("SKIP no font URL data for data-provider test\n");
        }

        // 7. Variable font variation axes preservation (when an installed variable font exists)
        CTFontCollectionRef col = CTFontCollectionCreateFromAvailableFonts(NULL);
        CFArrayRef faces = col ? CTFontCollectionCreateMatchingFontDescriptors(col) : NULL;
        if (col) CFRelease(col);
        BOOL testedVar = NO;
        if (faces != NULL) {
            for (CFIndex i = 0; i < CFArrayGetCount(faces) && !testedVar; i++) {
                CTFontDescriptorRef face = (CTFontDescriptorRef) CFArrayGetValueAtIndex(faces, i);
                CTFontRef f = CTFontCreateWithFontDescriptor(face, 14, NULL);
                CFArrayRef axes = f ? CTFontCopyVariationAxes(f) : NULL;
                if (axes != NULL && CFArrayGetCount(axes) > 0) {
                    CFDictionaryRef axis = CFArrayGetValueAtIndex(axes, 0);
                    CFNumberRef ident = CFDictionaryGetValue(axis, kCTFontVariationAxisIdentifierKey);
                    CFNumberRef minNum = CFDictionaryGetValue(axis, kCTFontVariationAxisMinimumValueKey);
                    CFNumberRef maxNum = CFDictionaryGetValue(axis, kCTFontVariationAxisMaximumValueKey);
                    CFNumberRef defNum = CFDictionaryGetValue(axis, kCTFontVariationAxisDefaultValueKey);
                    if (ident && minNum && maxNum && defNum) {
                        double mn = 0, mx = 0, df = 0;
                        CFNumberGetValue(minNum, kCFNumberDoubleType, &mn);
                        CFNumberGetValue(maxNum, kCFNumberDoubleType, &mx);
                        CFNumberGetValue(defNum, kCFNumberDoubleType, &df);
                        double targetVal = (fabs(mx - df) > 1.0) ? mx : mn;
                        if (fabs(targetVal - df) > 1e-3) {
                            CTFontDescriptorRef varied = CTFontDescriptorCreateCopyWithVariation(face, ident, targetVal);
                            CTFontRef vf = varied ? CTFontCreateCopyWithAttributes(f, 14, NULL, varied) : NULL;
                            CFDictionaryRef origVar = vf ? CTFontCopyVariation(vf) : NULL;
                            if (origVar != NULL && CFDictionaryGetCount(origVar) > 0) {
                                NSFont *vResized = [(NSFont *) vf fontWithSize: 20];
                                CFDictionaryRef newVar = vResized ? CTFontCopyVariation((CTFontRef) vResized) : NULL;
                                checkDouble(vResized ? [vResized pointSize] : -1, 20.0, 1e-6,
                                            "variable fontWithSize:20 pointSize");
                                expectTrue(newVar != NULL && CFDictionaryGetCount(newVar) == CFDictionaryGetCount(origVar),
                                           "variable fontWithSize:20 preserves variation dict", NULL);
                                if (newVar) CFRelease(newVar);
                                testedVar = YES;
                            }
                            if (origVar) CFRelease(origVar);
                            if (vf) CFRelease(vf);
                            if (varied) CFRelease(varied);
                        }
                    }
                }
                if (axes) CFRelease(axes);
                if (f) CFRelease(f);
            }
            CFRelease(faces);
        }
        if (!testedVar)
            printf("SKIP no installed variable font with non-default axis in test environment\n");
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
