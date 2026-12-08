// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Darling Developers
//
// -[NSFont fontDescriptor]'s NSFontTraitsAttribute[NSFontSymbolicTrait] and
// -[NSFontDescriptor symbolicTraits] must carry NSFontSymbolicTraits
// (matching CoreText's CTFontGetSymbolicTraits), not NSFontManager's
// NSFontTraitMask (where condensed is 0x10 and monospace is absent), and box
// the Darling traits dictionary entry unsigned.

#import <AppKit/AppKit.h>
#import <CoreText/CTFont.h>
#import <CoreText/CTFontCollection.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

static void checkFont(NSFont *font, const char *label) {
    expect(font != nil, label);
    if (font == nil)
        return;

    NSFontDescriptor *desc = [font fontDescriptor];
    expect(desc != nil, "fontDescriptor non-nil");
    CTFontSymbolicTraits ctSym = CTFontGetSymbolicTraits((CTFontRef) font);
    expect([desc symbolicTraits] == (NSFontSymbolicTraits) ctSym,
           "-[NSFontDescriptor symbolicTraits] matches CTFontGetSymbolicTraits");

    NSDictionary *traits = [desc objectForKey: NSFontTraitsAttribute];
    NSNumber *symNum = [traits objectForKey: NSFontSymbolicTrait];
    BOOL isDarling = NSClassFromString(@"KTFont") != Nil;
    if (isDarling)
        expect(symNum != nil, "NSFontSymbolicTrait is present");
    if (symNum != nil) {
        expect([symNum longLongValue] >= 0,
               "NSFontSymbolicTrait is non-negative");
        expect([symNum unsignedIntValue] == ctSym,
               "NSFontSymbolicTrait matches CTFontGetSymbolicTraits");
        if (isDarling) {
            expect(strcmp([symNum objCType], @encode(int)) != 0,
                   "NSFontSymbolicTrait is not boxed with signed int");
        }
    }
}

static NSFont *findFontWithCTTrait(CTFontSymbolicTraits requiredBit) {
    CTFontCollectionRef collection = CTFontCollectionCreateFromAvailableFonts(NULL);
    if (collection == NULL)
        return nil;
    CFArrayRef descs = CTFontCollectionCreateMatchingFontDescriptors(collection);
    CFRelease(collection);
    if (descs == NULL)
        return nil;

    NSFont *found = nil;
    CFIndex count = CFArrayGetCount(descs);
    for (CFIndex i = 0; i < count; i++) {
        CTFontDescriptorRef ctDesc =
                (CTFontDescriptorRef) CFArrayGetValueAtIndex(descs, i);
        CFStringRef psName =
                (CFStringRef) CTFontDescriptorCopyAttribute(ctDesc, kCTFontNameAttribute);
        if (psName == NULL)
            continue;
        NSFont *candidate = [NSFont fontWithName: (NSString *) psName size: 13.0];
        CFRelease(psName);
        if (candidate != nil &&
            (CTFontGetSymbolicTraits((CTFontRef) candidate) & requiredBit) == requiredBit) {
            found = candidate;
            break;
        }
    }
    CFRelease(descs);
    return found;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFont *sysFont = [NSFont systemFontOfSize: 13.0];
    NSFont *boldFont = [NSFont boldSystemFontOfSize: 13.0];
    NSFont *fixedFont = [NSFont userFixedPitchFontOfSize: 13.0];

    checkFont(sysFont, "systemFontOfSize:");
    checkFont(boldFont, "boldSystemFontOfSize:");
    expect(([[boldFont fontDescriptor] symbolicTraits] & NSFontDescriptorTraitBold) != 0,
           "boldSystemFontOfSize: descriptor has NSFontDescriptorTraitBold");
    checkFont(fixedFont, "userFixedPitchFontOfSize:");

    if (sysFont != nil) {
        CTFontRef verticalCT = CTFontCreateCopyWithSymbolicTraits(
                (CTFontRef) sysFont, 0, NULL, kCTFontTraitVertical, kCTFontTraitVertical);
        expect(verticalCT != NULL, "CTFontCreateCopyWithSymbolicTraits vertical copy non-NULL");
        if (verticalCT != NULL) {
            NSFont *verticalFont = (NSFont *) verticalCT;
            expect((CTFontGetSymbolicTraits(verticalCT) & kCTFontTraitVertical) != 0,
                   "vertical copy has kCTFontTraitVertical");
            checkFont(verticalFont, "vertical copy");
            expect(([[verticalFont fontDescriptor] symbolicTraits] &
                    NSFontDescriptorTraitVertical) != 0,
                   "vertical copy descriptor has NSFontDescriptorTraitVertical");
            CFRelease(verticalCT);
        }
    }

    NSFont *mono = (fixedFont != nil &&
                    (CTFontGetSymbolicTraits((CTFontRef) fixedFont) & kCTFontTraitMonoSpace) != 0)
            ? fixedFont
            : findFontWithCTTrait(kCTFontTraitMonoSpace);
    if (mono != nil) {
        checkFont(mono, "monospace font");
        expect(([[mono fontDescriptor] symbolicTraits] & NSFontDescriptorTraitMonoSpace) != 0,
               "monospace font descriptor has NSFontDescriptorTraitMonoSpace");
    } else {
        fprintf(stderr, "SKIP monospace font (none installed)\n");
    }

    NSFont *condensed = findFontWithCTTrait(kCTFontTraitCondensed);
    if (condensed != nil) {
        checkFont(condensed, "condensed font");
        expect(([[condensed fontDescriptor] symbolicTraits] & NSFontDescriptorTraitCondensed) != 0,
               "condensed font descriptor has NSFontDescriptorTraitCondensed");
    } else {
        fprintf(stderr, "SKIP condensed font (none installed)\n");
    }

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
