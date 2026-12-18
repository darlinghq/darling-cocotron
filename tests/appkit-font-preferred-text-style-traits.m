// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// +[NSFont preferredFontForTextStyle:addingSymbolicTraits:] is a private class method that an application was seen to send (a
// selector survey of Notes; not an nm-* run failure). GUESS: the signature (style, traits) -> font is unverified; it answers the style's
// preferred font with the traits added, or that font when no such face exists. The test checks that it answers a font of the same point
// size as +preferredFontForTextStyle:options: for several styles, with and without a bold trait, and that no traits gives a font whose
// symbolic traits include those of the plain style font.
// Build: clang -fobjc-arc -framework AppKit appkit-font-preferred-text-style-traits.m
// Not covered: the trait of the bold result is not checked, because the face may not exist on the system (the method then answers
// the plain font) and Darling's descriptor may not report it; the options argument.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSFontTextStyle styles[] = { NSFontTextStyleBody, NSFontTextStyleTitle1, NSFontTextStyleCaption1 };
        for (size_t i = 0; i < sizeof(styles) / sizeof(styles[0]); i++) {
            NSFont *plain = [NSFont preferredFontForTextStyle:styles[i] options:@{}];
            NSFont *bold = [NSFont preferredFontForTextStyle:styles[i] addingSymbolicTraits:NSFontBoldTrait];
            NSFont *same = [NSFont preferredFontForTextStyle:styles[i] addingSymbolicTraits:0];
            CHECK(plain != nil && bold != nil && same != nil);
            CHECK([bold pointSize] == [plain pointSize]);
            CHECK([same pointSize] == [plain pointSize]);
            CHECK(([[same fontDescriptor] symbolicTraits] & [[plain fontDescriptor] symbolicTraits])
                  == [[plain fontDescriptor] symbolicTraits]);
        }
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
