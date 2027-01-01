// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
// CFLAGS: -fno-objc-arc -framework AppKit -framework CoreText -framework Foundation
//
// -[NSFontDescriptor matchingFontDescriptorsWithMandatoryKeys:] and the method for the best match give descriptors of
// installed fonts, and nil for a name or a family that no font has. The checks hold on macOS 26.7.3, whose fonts have other
// names, so they compare with the fonts that NSFont gives.
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>

static int failures;
static void expect(const char *what, BOOL ok) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static NSFontDescriptor *with(NSDictionary *attributes) {
    return [NSFontDescriptor fontDescriptorWithFontAttributes: attributes];
}

static NSArray *all(NSFontDescriptor *descriptor, NSArray *keys) {
    return [descriptor matchingFontDescriptorsWithMandatoryKeys: keys == nil ? nil : [NSSet setWithArray: keys]];
}

static NSFont *best(NSFontDescriptor *descriptor, NSArray *keys) {
    NSFontDescriptor *match =
            [descriptor matchingFontDescriptorWithMandatoryKeys: keys == nil ? nil : [NSSet setWithArray: keys]];
    return match == nil ? nil : [NSFont fontWithDescriptor: match size: 13];
}

static BOOL isBold(NSFont *font) {
    return ([[font fontDescriptor] symbolicTraits] & NSFontDescriptorTraitBold) != 0;
}

static BOOL sameFont(NSFont *a, NSFont *b) {
    return a != nil && [[a fontName] isEqual: [b fontName]];
}

int main(void) {
    setbuf(stdout, NULL);
    @autoreleasepool {
        [NSApplication sharedApplication];
        // Through a descriptor: where another font stands in for Helvetica, +fontWithName:size: keeps the name asked for
        NSFont *regular = [NSFont fontWithDescriptor: with(@{NSFontNameAttribute: @"Helvetica"}) size: 13];
        NSString *family = [regular familyName];
        NSFontDescriptor *byName = with(@{NSFontNameAttribute: @"Helvetica", NSFontSizeAttribute: @20});
        NSFontDescriptor *byFamily = with(@{NSFontFamilyAttribute: @"Helvetica"});

        expect("a name matches its font", sameFont(best(byName, nil), regular));
        expect("a name matches one font", [all(byName, nil) count] == 1);
        expect("an empty set of keys is like none", sameFont(best(byName, @[]), regular));
        expect("a match has only the name of the font",
              [[[[all(byName, nil) firstObject] fontAttributes] allKeys] isEqual: @[NSFontNameAttribute]]);
        expect("an unknown name matches nothing", best(with(@{NSFontNameAttribute: @"NoSuchFont"}), nil) == nil);
        expect("no match is nil and not an empty array", all(with(@{NSFontNameAttribute: @"NoSuchFont"}), nil) == nil);

        NSArray *members = all(byFamily, nil);
        BOOL sameFamily = [members count] > 1;
        for (NSFontDescriptor *member in members)
            sameFamily = sameFamily && [[[NSFont fontWithDescriptor: member size: 13] familyName] isEqual: family];
        expect("a family matches its fonts", sameFamily);
        expect("the best match of a family is its regular font", sameFont(best(byFamily, nil), regular));
        expect("the case of a family does not matter",
              [all(with(@{NSFontFamilyAttribute: @"helvetica"}), nil) count] == [members count]);
        expect("so does an unknown visible name", all(with(@{NSFontVisibleNameAttribute: @"No Such Font"}), nil) == nil);
        expect("an unknown family matches nothing", all(with(@{NSFontFamilyAttribute: @"NoSuchFamily"}), nil) == nil &&
              best(with(@{NSFontFamilyAttribute: @"NoSuchFamily"}), nil) == nil);

        NSFontDescriptor *boldFace = with(@{NSFontFamilyAttribute: @"Helvetica", NSFontFaceAttribute: @"Bold"});
        expect("a face matches one font", [all(boldFace, nil) count] == 1 && isBold(best(boldFace, nil)));
        expect("it does so as a mandatory key",
              isBold(best(boldFace, @[NSFontFamilyAttribute, NSFontFaceAttribute])));
        NSFontDescriptor *unknownFace = with(@{NSFontFamilyAttribute: @"Helvetica", NSFontFaceAttribute: @"NoSuchFace"});
        expect("a face the family does not have is left out", [all(unknownFace, nil) count] == [members count] &&
              [all(unknownFace, @[NSFontFamilyAttribute, NSFontFaceAttribute]) count] == [members count]);

        NSFontDescriptor *bold = with(@{NSFontFamilyAttribute: @"Helvetica",
                                        NSFontTraitsAttribute: @{NSFontSymbolicTrait: @(NSFontDescriptorTraitBold)}});
        NSArray *boldMembers = all(bold, nil);
        BOOL allBold = [boldMembers count] > 0 && [boldMembers count] < [members count];
        for (NSFontDescriptor *member in boldMembers)
            allBold = allBold && isBold([NSFont fontWithDescriptor: member size: 13]);
        expect("traits keep the fonts that have them", allBold);
        expect("the best match has the traits", isBold(best(bold, nil)));
        expect("mandatory traits match too", isBold(best(bold, @[NSFontTraitsAttribute])));

        expect("a mandatory family matches all its fonts, the best one still has the traits",
               [all(bold, @[NSFontFamilyAttribute]) count] == [members count] && isBold(best(bold, @[NSFontFamilyAttribute])));
        expect("a mandatory key the descriptor does not have matches the default font",
               [all(bold, @[NSFontNameAttribute]) count] == 1 &&
               sameFont(best(bold, @[NSFontNameAttribute]), [NSFont fontWithDescriptor: with(@{}) size: 13]));
        expect("a mandatory size changes nothing",
               isBold(best(boldFace, @[NSFontSizeAttribute])) &&
               [all(byFamily, @[NSFontSizeAttribute]) count] == [members count] &&
               best(with(@{NSFontFamilyAttribute: @"NoSuchFamily"}), @[NSFontSizeAttribute]) == nil);
        expect("a visible name matches its font",
               sameFont(best(with(@{NSFontVisibleNameAttribute: @"Helvetica"}), nil), regular));
        expect("a face alone matches fonts of several families",
               [all(with(@{NSFontFaceAttribute: @"Bold"}), nil) count] > 1 &&
               all(with(@{NSFontFaceAttribute: @"NoSuchFace"}), nil) == nil);

        // -fontDescriptorWithFamily: may keep other names of the font
        NSFontDescriptor *courier =
                [[[NSFont fontWithName: @"Helvetica-Bold" size: 13] fontDescriptor] fontDescriptorWithFamily: @"Courier"];
        expect("the descriptor of a font moved to another family matches that family",
               [[best(courier, nil) familyName] isEqual: [[NSFont fontWithName: @"Courier" size: 13] familyName]]);

        expect("a name with an unknown face matches its font",
               sameFont(best(with(@{NSFontNameAttribute: @"Helvetica", NSFontFaceAttribute: @"NoSuchFace"}), nil), regular));
        NSFontDescriptor *mixed = with(@{NSFontNameAttribute: @"Helvetica-Bold", NSFontFamilyAttribute: @"NoSuchFamily"});
        expect("a name decides over the family", isBold(best(mixed, nil)) && isBold(best(mixed, @[NSFontNameAttribute])));
        expect("not over a mandatory one", best(mixed, @[NSFontFamilyAttribute]) == nil);

        NSFont *fonts[] = {[NSFont systemFontOfSize: 13], [NSFont boldSystemFontOfSize: 13],
                           [NSFont userFixedPitchFontOfSize: 13], [NSFont fontWithName: @"Helvetica-Bold" size: 13]};
        const char *names[] = {"the system font", "the bold system font", "the fixed pitch font", "a bold font"};
        char what[100];
        for (int i = 0; i < 4; i++) {
            snprintf(what, sizeof(what), "the descriptor of %s matches that font", names[i]);
            expect(what, sameFont(best([fonts[i] fontDescriptor], nil),
                                 [NSFont fontWithDescriptor: [fonts[i] fontDescriptor] size: 13]));
        }
        expect("the system font matches with a mandatory family",
               best([fonts[0] fontDescriptor], @[NSFontFamilyAttribute]) != nil);
        expect("no attributes match all fonts", [all(with(@{}), nil) count] > [members count] && best(with(@{}), nil) != nil);

        CTFontDescriptorRef made = CTFontDescriptorCreateWithNameAndSize(CFSTR("Helvetica"), 13);
        expect("a descriptor of CoreText answers too", sameFont(best((NSFontDescriptor *) made, nil), regular));
        CFRelease(made);
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
