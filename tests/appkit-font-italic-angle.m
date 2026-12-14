// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling developers
//
// CGFontGetItalicAngle, CTFontGetSlantAngle, and -[NSFont italicAngle] read the
// face's SFNT 'post' italicAngle: 0.0 for upright faces, non-zero for italic/oblique
// faces. The slant trait is -angle/180 (mac probe p14, macOS 26.1).
// Two parts:
//  1. Fixture check (always runs): the DejaVu Sans file reads 0.0, and a copy whose
//     'post' italicAngle is overwritten with -12.5 (16.16 fixed, 0xFFF38000) reads
//     -12.5 through CGFontGetItalicAngle and CTFontGetSlantAngle. FreeType does not
//     verify table checksums, so the patched copy loads. This fails when the angle
//     is hardcoded to 0.
//  2. Installed-fonts check: the three APIs agree for every installed font. Prints
//     SKIP when no installed font has a non-zero slant.
// usage: appkit-font-italic-angle tests/fixtures/fonts/DejaVuSans.ttf
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_failures;

#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
            g_failures++; \
        } \
    } while (0)

static double slantFromTraits(CFDictionaryRef traits, BOOL *found) {
    CFNumberRef num;
    double value = 0.0;

    *found = NO;
    if (traits == NULL)
        return 0.0;
    num = (CFNumberRef) CFDictionaryGetValue(traits, kCTFontSlantTrait);
    if (num != NULL && CFNumberGetValue(num, kCFNumberDoubleType, &value))
        *found = YES;
    return value;
}

static void checkSlantTrait(CGFontRef font, double expected) {
    CTFontRef ct = CTFontCreateWithGraphicsFont(font, 12.0, NULL, NULL);
    CFDictionaryRef traits = ct != NULL ? CTFontCopyTraits(ct) : NULL;
    BOOL found = NO;
    double value = slantFromTraits(traits, &found);

    CHECK(found);
    CHECK(fabs(value - expected) < 1e-6);
    if (traits != NULL)
        CFRelease(traits);
    if (ct != NULL)
        CFRelease(ct);
}

static CGFontRef createFontFromBytes(const unsigned char *bytes, size_t length) {
    NSData *data = [NSData dataWithBytes: bytes length: length];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef) data);
    CGFontRef font = NULL;

    if (provider != NULL) {
        font = CGFontCreateWithDataProvider(provider);
        CGDataProviderRelease(provider);
    }
    return font;
}

// Overwrites the 16.16 italicAngle of the 'post' table; returns NO if there is no 'post' table.
static BOOL patchPostItalicAngle(unsigned char *bytes, size_t length, int32_t fixed) {
    unsigned numTables;
    unsigned t;

    if (length < 12)
        return NO;
    numTables = ((unsigned) bytes[4] << 8) | bytes[5];
    for (t = 0; t < numTables && 12 + (size_t) (t + 1) * 16 <= length; t++) {
        const unsigned char *rec = bytes + 12 + (size_t) t * 16;
        if (memcmp(rec, "post", 4) == 0) {
            size_t offset = ((size_t) rec[8] << 24) | ((size_t) rec[9] << 16) |
                            ((size_t) rec[10] << 8) | rec[11];
            if (offset + 8 > length)
                return NO;
            bytes[offset + 4] = (unsigned char) ((uint32_t) fixed >> 24);
            bytes[offset + 5] = (unsigned char) ((uint32_t) fixed >> 16);
            bytes[offset + 6] = (unsigned char) ((uint32_t) fixed >> 8);
            bytes[offset + 7] = (unsigned char) fixed;
            return YES;
        }
    }
    return NO;
}

static void checkFixture(const char *path) {
    NSData *file = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: path]];
    size_t length = [file length];
    unsigned char *copy;
    CGFontRef upright;
    CGFontRef slanted;
    CTFontRef ct;

    CHECK(file != nil && length > 12);
    if (file == nil || length <= 12)
        return;

    upright = createFontFromBytes((const unsigned char *) [file bytes], length);
    CHECK(upright != NULL);
    if (upright != NULL) {
        CHECK(fabs((double) CGFontGetItalicAngle(upright)) < 1e-6);
        checkSlantTrait(upright, 0.0);
        CFRelease(upright);
    }

    copy = malloc(length);
    CHECK(copy != NULL);
    if (copy == NULL)
        return;
    memcpy(copy, [file bytes], length);
    CHECK(patchPostItalicAngle(copy, length, (int32_t) 0xFFF38000));

    slanted = createFontFromBytes(copy, length);
    CHECK(slanted != NULL);
    if (slanted != NULL) {
        CHECK(fabs((double) CGFontGetItalicAngle(slanted) - (-12.5)) < 1e-6);
        ct = CTFontCreateWithGraphicsFont(slanted, 12.0, NULL, NULL);
        CHECK(ct != NULL);
        if (ct != NULL) {
            CHECK(fabs((double) CTFontGetSlantAngle(ct) - (-12.5)) < 1e-6);
            CFRelease(ct);
        }
        checkSlantTrait(slanted, 12.5 / 180.0);
        CFRelease(slanted);
    }
    free(copy);
}

// QUIRK test (CoreText/CTFont.m, slantThresholdForFamily): a request for a slant trait gives the italic face when it is
// nearer to the italic face's slant than to zero (macOS 26.7.3 and 10.14.4: Helvetica switches at 0.034, half of its
// italic face's 0.0667). For each installed family with an upright and a slanted face, 0.4 of the slanted face's
// slant gives an upright font and 0.6 of it an italic one.
static int checkSlantMatching(CFArrayRef descriptors) {
    NSMutableDictionary *italicSlant = [NSMutableDictionary dictionary];
    NSMutableSet *hasUpright = [NSMutableSet set];
    CFIndex n = CFArrayGetCount(descriptors);
    int tested = 0;

    for (CFIndex i = 0; i < n; i++) {
        CTFontDescriptorRef d = (CTFontDescriptorRef) CFArrayGetValueAtIndex(descriptors, i);
        CFStringRef family = (CFStringRef) CTFontDescriptorCopyAttribute(d, kCTFontFamilyNameAttribute);
        CFDictionaryRef traits = (CFDictionaryRef) CTFontDescriptorCopyAttribute(d, kCTFontTraitsAttribute);
        BOOL found = NO;
        double slant = slantFromTraits(traits, &found);
        CTFontSymbolicTraits sym = 0;
        CFNumberRef symNumber = traits != NULL ? (CFNumberRef) CFDictionaryGetValue(traits, kCTFontSymbolicTrait) : NULL;
        if (symNumber != NULL) {
            int value = 0;
            CFNumberGetValue(symNumber, kCFNumberIntType, &value);
            sym = (CTFontSymbolicTraits) value;
        }
        if (family != NULL && found) {
            if (fabs(slant) < 1e-6 && !(sym & kCTFontTraitItalic) && !(sym & kCTFontTraitBold))
                [hasUpright addObject: (NSString *) family];
            else if (fabs(slant) > 0.05 && fabs(slant) < 0.2 && (sym & kCTFontTraitItalic) && !(sym & kCTFontTraitBold))
                [italicSlant setObject: [NSNumber numberWithDouble: fabs(slant)] forKey: (NSString *) family];
        }
        if (traits != NULL)
            CFRelease(traits);
        if (family != NULL)
            CFRelease(family);
    }
    for (NSString *family in italicSlant) {
        if (![hasUpright containsObject: family] || tested >= 12)
            continue;
        double s = [[italicSlant objectForKey: family] doubleValue];
        for (int below = 0; below < 2; below++) {
            double requested = s * (below ? 0.4 : 0.6);
            CFNumberRef slantNumber = CFNumberCreate(NULL, kCFNumberDoubleType, &requested);
            CFMutableDictionaryRef traits = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            CFDictionarySetValue(traits, kCTFontSlantTrait, slantNumber);
            CFMutableDictionaryRef attrs = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            CFDictionarySetValue(attrs, kCTFontFamilyNameAttribute, family);
            CFDictionarySetValue(attrs, kCTFontTraitsAttribute, traits);
            CTFontDescriptorRef query = CTFontDescriptorCreateWithAttributes(attrs);
            CTFontRef font = CTFontCreateWithFontDescriptor(query, 12.0, NULL);
            BOOL italic = font != NULL && (CTFontGetSymbolicTraits(font) & kCTFontTraitItalic) != 0;
            if (italic == (below != 0)) {
                fprintf(stderr, "FAIL family %s, italic face slant %g, requested %g: italic=%d\n", [family UTF8String], s, requested, italic);
                g_failures++;
            }
            if (font != NULL)
                CFRelease(font);
            CFRelease(query);
            CFRelease(attrs);
            CFRelease(traits);
            CFRelease(slantNumber);
        }
        tested++;
    }
    return tested;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    CFArrayRef descriptors = NULL;
    CFIndex count = 0;
    CFIndex i;
    int nonZeroSlantDescriptors = 0;
    int uprightTested = 0;
    int italicTested = 0;

    if (argc < 2) {
        fprintf(stderr, "usage: appkit-font-italic-angle tests/fixtures/fonts/DejaVuSans.ttf\n");
        return 2;
    }
    checkFixture(argv[1]);

    CHECK(collection != NULL);
    if (collection != NULL)
        descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection);
    CHECK(descriptors != NULL);
    if (descriptors != NULL)
        count = CFArrayGetCount(descriptors);
    CHECK(count > 0);

    for (i = 0; i < count; i++) {
        CTFontDescriptorRef desc = (CTFontDescriptorRef) CFArrayGetValueAtIndex(descriptors, i);
        CFDictionaryRef descTraits = NULL;
        BOOL hasDescSlant = NO;
        double descSlant = 0.0;
        CTFontRef ct = NULL;
        CGFontRef cg = NULL;
        NSFont *nsFromDesc = nil;
        CFStringRef psName = NULL;
        CFDictionaryRef ctTraits = NULL;
        BOOL hasCtSlant = NO;
        double ctSlant = 0.0;
        CGFloat cgAngle;
        CGFloat ctAngle;
        CGFloat nsAngle;

        descTraits = (CFDictionaryRef) CTFontDescriptorCopyAttribute(desc, kCTFontTraitsAttribute);
        descSlant = slantFromTraits(descTraits, &hasDescSlant);
        if (descTraits != NULL)
            CFRelease(descTraits);
        if (hasDescSlant && fabs(descSlant) > 1e-6)
            nonZeroSlantDescriptors++;

        ct = CTFontCreateWithFontDescriptor(desc, 12.0, NULL);
        CHECK(ct != NULL);
        if (ct == NULL)
            continue;

        ctTraits = CTFontCopyTraits(ct);
        ctSlant = slantFromTraits(ctTraits, &hasCtSlant);
        if (ctTraits != NULL)
            CFRelease(ctTraits);
        CHECK(hasCtSlant);

        cg = CTFontCopyGraphicsFont(ct, NULL);
        CHECK(cg != NULL);

        nsFromDesc = [NSFont fontWithDescriptor: (NSFontDescriptor *) desc size: 12.0];
        CHECK(nsFromDesc != nil);

        if (cg != NULL && nsFromDesc != nil && hasCtSlant) {
            cgAngle = CGFontGetItalicAngle(cg);
            ctAngle = CTFontGetSlantAngle(ct);
            nsAngle = [nsFromDesc italicAngle];

            CHECK(fabs((double) cgAngle - (double) ctAngle) < 1e-4);
            CHECK(fabs((double) ctAngle - (double) nsAngle) < 1e-4);

            psName = CTFontCopyPostScriptName(ct);
            if (psName != NULL) {
                NSFont *nsFromName = [NSFont fontWithName: (NSString *) psName size: 12.0];
                if (nsFromName != nil && [[nsFromName fontName] isEqualToString: (NSString *) psName])
                    CHECK(fabs((double) [nsFromName italicAngle] - (double) ctAngle) < 1e-4);
                CFRelease(psName);
            }

            if (fabs(ctSlant) < 1e-6) {
                CHECK(fabs((double) cgAngle) < 1e-4);
                uprightTested++;
            } else if (fabs((double) cgAngle) > 0.1) {
                // A face may carry a slant trait without a post angle (macOS 26.7.3: 14 of 529 fonts, e.g. the
                // Avenir Next italics, give a trait of 0.05 and an angle of 0), so a trait does not demand an angle.
                italicTested++;
            }
        }

        if (cg != NULL)
            CFRelease(cg);
        CFRelease(ct);
    }

    CHECK(uprightTested > 0);
    if (nonZeroSlantDescriptors > 0)
        CHECK(italicTested > 0);
    else
        printf("SKIP: no italic font installed (italic checks not exercised)\n");

    if (descriptors != NULL) {
        int matched = checkSlantMatching(descriptors);
        if (matched == 0)
            printf("SKIP: no family with an upright and an italic face (slant matching not exercised)\n");
        else
            printf("slant matching checked for %d families\n", matched);
        CFRelease(descriptors);
    }
    if (collection != NULL)
        CFRelease(collection);
    [pool release];

    if (g_failures != 0) {
        fprintf(stderr, "FAILED %d checks (upright=%d italic=%d nonZeroDesc=%d)\n",
                g_failures, uprightTested, italicTested, nonZeroSlantDescriptors);
        return 1;
    }
    printf("PASS (upright=%d italic=%d nonZeroDesc=%d)\n",
           uprightTested, italicTested, nonZeroSlantDescriptors);
    return 0;
}
